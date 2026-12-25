//
//  SidecarGoAppEngines.swift
//  URnetwork
//
//  The hidden web views that the app builds and runs Go apps in
//  (DESIGN-COMPUTE.md section 58, CO-194): an app may not make machine code,
//  and the system's web engine may. The sdk asks for one (GoAppEngineHost),
//  gives it its page and speaks with that page by messages; this holds the web
//  view and passes them on.
//
//  The page is the only thing that loads. It has a store of its own that is
//  never written down, a rule that blocks every address but the page's, and
//  the page's own policy, which lets nothing connect. All it can ask the app
//  for is a file of the Go toolchain, by name, in an engine opened to build.
//
//  Never in the tunnel extension, which has no web engine and little memory,
//  nor in an iPhone and iPad app that is built without Go apps.
//

#if !UR_PHONE_GO_APPS_OFF
import Compression
import WebKit
#if os(iOS)
import UIKit
#else
import AppKit
#endif
@preconcurrency import URnetworkSdk

/// The sdk's way to an engine. Any thread.
final class SidecarGoAppEngineHost: NSObject, SdkGoAppEngineHostProtocol {
    /// Where the Go compiler and its library are, each file compressed with
    /// gzip (CO-193).
    private let toolchainFolder: URL?

    init(toolchain: URL? = Bundle.main.resourceURL?.appendingPathComponent("goapp")) {
        toolchainFolder = toolchain
        super.init()
    }

    func hasGoToolchain() -> Bool {
        guard let toolchainFolder else { return false }
        return FileManager.default.fileExists(atPath: toolchainFolder.appendingPathComponent("manifest.json.z").path)
    }

    func openGoAppEngine(
        _ page: Data?, toolchain: Bool, listener: SdkGoAppEngineListenerProtocol?
    ) -> SdkGoAppEngineProtocol? {
        guard let page, let listener else { return nil }
        // the binding's bytes are the sdk's again once this returns
        let files = toolchain ? toolchainFolder.map(SidecarGoAppToolchain.init(folder:)) : nil
        return SidecarGoAppEngine(page: Data([UInt8](page)), toolchain: files, listener: listener)
    }
}

/// One engine as the sdk holds it: what it is told, in order, on the main
/// thread.
private final class SidecarGoAppEngine: NSObject, SdkGoAppEngineProtocol, @unchecked Sendable {
    /// main thread
    nonisolated(unsafe) private var view: SidecarGoAppWebView?

    init(page: Data, toolchain: SidecarGoAppToolchain?, listener: SdkGoAppEngineListenerProtocol) {
        super.init()
        // one thread at a time, and never the main one: the sdk may hold it up
        // for as long as it reads
        let answers = DispatchQueue(label: "network.ur.sidecar.goapp", qos: .userInitiated)
        nonisolated(unsafe) let listener = listener
        onMain { engine in
            engine.view = SidecarGoAppWebView(
                page: page,
                toolchain: toolchain,
                received: { message in answers.async { listener.received(message) } },
                ended: { reason in answers.async { listener.ended(reason) } }
            )
        }
    }

    func send(_ message: Data?) {
        guard let message else { return }
        let copy = Data([UInt8](message))
        onMain { $0.view?.send(copy) }
    }

    func close() {
        onMain {
            $0.view?.close(reason: SidecarGoAppEngineEnd.closed)
            $0.view = nil
        }
    }

    private func onMain(_ act: @escaping @MainActor (SidecarGoAppEngine) -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { act(self) }
        }
    }
}

/// Why an engine is gone, in the sdk's words (GoAppEngineListener.Ended).
private enum SidecarGoAppEngineEnd {
    static let closed = "closed"
    static let lost = "lost"
}

@MainActor
private final class SidecarGoAppWebView: NSObject {
    private static let scheme = "goapp"
    private static let pageAddress = URL(string: "goapp://engine/engine.html")!
    private static let channel = "urEngine"
    /// The page answers a stop at once, since nothing runs on its thread. Past
    /// this the web view goes, and with it its process.
    private static let stopSeconds: TimeInterval = 0.6
    /// Everything is blocked, then the page and the script it makes for its
    /// Worker are let in.
    private static let rules = """
    [{"trigger":{"url-filter":".*"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"^goapp://engine/engine\\\\.html$"},"action":{"type":"ignore-previous-rules"}},
     {"trigger":{"url-filter":"^blob:"},"action":{"type":"ignore-previous-rules"}}]
    """

    private let page: Data
    private let toolchain: SidecarGoAppToolchain?
    private let received: (Data) -> Void
    private let ended: (String) -> Void
    private let files = DispatchQueue(label: "network.ur.sidecar.goapp.files", qos: .userInitiated)

    private var webView: WKWebView?
    private var isReady = false
    private var isGone = false
    private var waiting: [Data] = []
    private var stopWatch: Task<Void, Never>?

    init(
        page: Data, toolchain: SidecarGoAppToolchain?,
        received: @escaping (Data) -> Void, ended: @escaping (String) -> Void
    ) {
        self.page = page
        self.toolchain = toolchain
        self.received = received
        self.ended = ended
        super.init()
        guard let store = WKContentRuleListStore.default() else {
            close(reason: SidecarGoAppEngineEnd.lost)
            return
        }
        store.compileContentRuleList(forIdentifier: "goapp", encodedContentRuleList: Self.rules) { [weak self] list, _ in
            MainActor.assumeIsolated {
                guard let self, !self.isGone else { return }
                // without the rule nothing loads
                guard let list else {
                    self.close(reason: SidecarGoAppEngineEnd.lost)
                    return
                }
                self.load(list)
            }
        }
    }

    private func load(_ list: WKContentRuleList) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(SidecarGoAppPage(address: Self.pageAddress, page: page), forURLScheme: Self.scheme)
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.allowsAirPlayForMediaPlayback = false
        configuration.userContentController.add(list)
        // it holds what it is given, so it is given something that lets go
        configuration.userContentController.add(SidecarGoAppChannel(view: self), name: Self.channel)
        // runs on as it is outside of a window too
        if #available(iOS 17.0, macOS 14.0, *) {
            configuration.preferences.inactiveSchedulingPolicy = .none
        }
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
        webView.navigationDelegate = self
        self.webView = webView
        hide(webView)
        webView.load(URLRequest(url: Self.pageAddress))
    }

#if os(iOS)
    /// Before iOS 17 a web view outside of a window is held still, so this one
    /// is in it, one point large behind everything else.
    private func hide(_ webView: WKWebView) {
        webView.isUserInteractionEnabled = false
        webView.isAccessibilityElement = false
        webView.accessibilityElementsHidden = true
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        (windows.first(where: \.isKeyWindow) ?? windows.first)?.insertSubview(webView, at: 0)
    }
#else
    /// The app runs on with its windows closed, so the web view is in none of
    /// them. Before macOS 14, which holds such a web view still, it has a
    /// window of its own that nobody sees.
    private func hide(_ webView: WKWebView) {
        if #available(macOS 14.0, *) { return }
        let window = NSWindow(contentRect: webView.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.isExcludedFromWindowsMenu = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.setAccessibilityElement(false)
        window.contentView = webView
        window.orderBack(nil)
        self.window = window
    }

    private var window: NSWindow?
#endif

    func send(_ message: Data) {
        guard !isGone else { return }
        guard isReady, let webView else {
            waiting.append(message)
            return
        }
        if SidecarGoAppMessage.type(of: message) == "stop" {
            stopWatch?.cancel()
            stopWatch = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(Self.stopSeconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.close(reason: SidecarGoAppEngineEnd.lost)
            }
        }
        // in order: the web view runs them as they are asked
        webView.callAsyncJavaScript(
            "urEngineReceive(message)", arguments: ["message": message.base64EncodedString()],
            in: nil, in: .page, completionHandler: nil
        )
    }

    /// Ends the web view, and tells the sdk once.
    func close(reason: String) {
        guard !isGone else { return }
        isGone = true
        stopWatch?.cancel()
        waiting = []
        if let webView {
            webView.stopLoading()
            webView.navigationDelegate = nil
            webView.configuration.userContentController.removeAllScriptMessageHandlers()
            webView.removeFromSuperview()
        }
#if os(macOS)
        window?.close()
        window = nil
#endif
        // the last hold on it, and its process ends with it
        webView = nil
        ended(reason)
    }

    fileprivate func receive(_ text: String) {
        guard !isGone, let message = Data(base64Encoded: text) else { return }
        switch SidecarGoAppMessage.type(of: message) {
        case "want":
            give(SidecarGoAppMessage.head(of: message))
            return
        case "ended":
            stopWatch?.cancel()
        case "ready":
            isReady = true
            received(message)
            let held = waiting
            waiting = []
            held.forEach(send)
            return
        default:
            break
        }
        received(message)
    }

    /// Sends the toolchain's file that the page asks for, in parts, or says
    /// that there is none.
    private func give(_ head: [String: Any]) {
        guard let name = head["name"] as? String else { return }
        let isPlain = head["plain"] as? Bool ?? false
        let toolchain = toolchain
        files.async { [weak self] in
            let hand: @Sendable ([String: any Sendable], Data) -> Void = { more, part in
                let message = SidecarGoAppMessage.encode(more.merging(["type": "file", "name": name]) { old, _ in old }, part)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.send(message) }
                }
            }
            do {
                guard let toolchain else { throw SidecarGoAppFileError() }
                try toolchain.read(name, unpacked: isPlain) { part, isLast in hand(["last": isLast], part) }
            } catch {
                hand(["missing": true], Data())
            }
        }
    }
}

extension SidecarGoAppWebView: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        decisionHandler(navigationAction.request.url == Self.pageAddress ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        close(reason: SidecarGoAppEngineEnd.lost)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        close(reason: SidecarGoAppEngineEnd.lost)
    }

    /// It crashed, or the system took it for want of memory.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        close(reason: SidecarGoAppEngineEnd.lost)
    }
}

private final class SidecarGoAppChannel: NSObject, WKScriptMessageHandler {
    private weak var view: SidecarGoAppWebView?

    init(view: SidecarGoAppWebView) {
        self.view = view
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let text = message.body as? String else { return }
        view?.receive(text)
    }
}

/// Answers the page's own address with the page, and every other with nothing.
private final class SidecarGoAppPage: NSObject, WKURLSchemeHandler {
    private let address: URL
    private let page: Data

    init(address: URL, page: Data) {
        self.address = address
        self.page = page
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let isPage = urlSchemeTask.request.url == address
        let headers = ["Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store"]
        guard let url = urlSchemeTask.request.url,
              let response = HTTPURLResponse(url: url, statusCode: isPage ? 200 : 403, httpVersion: "HTTP/1.1", headerFields: headers)
        else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(isPage ? page : Data())
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}

/// The messages of the sdk's page (goapp/message.mjs): the length of a JSON
/// head, little endian, the head, then bytes.
private enum SidecarGoAppMessage {
    static func head(of message: Data) -> [String: Any] {
        guard 4 <= message.count else { return [:] }
        let count = message.prefix(4).reversed().reduce(0) { $0 << 8 | Int($1) }
        guard count <= message.count - 4 else { return [:] }
        let bytes = message.dropFirst(4).prefix(count)
        return (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any] ?? [:]
    }

    static func type(of message: Data) -> String {
        head(of: message)["type"] as? String ?? ""
    }

    static func encode(_ head: [String: any Sendable], _ bytes: Data) -> Data {
        let headBytes = (try? JSONSerialization.data(withJSONObject: head)) ?? Data("{}".utf8)
        var message = withUnsafeBytes(of: UInt32(headBytes.count).littleEndian) { Data($0) }
        message.append(headBytes)
        message.append(bytes)
        return message
    }
}

private struct SidecarGoAppFileError: Error {}

/// The files of the toolchain that a build asks for by name.
private struct SidecarGoAppToolchain: Sendable {
    let folder: URL
    private static let partByteCount = 1024 * 1024

    /// Hands a file on in parts, compressed as it lies there or unpacked. The
    /// last part may be empty.
    func read(_ name: String, unpacked: Bool, hand: (_ part: Data, _ isLast: Bool) -> Void) throws {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        let isName = parts.allSatisfy { part in
            !part.isEmpty && part != "." && part != ".." && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "_+.-".contains($0)) }
        }
        guard isName else { throw SidecarGoAppFileError() }
        let file = try FileHandle(forReadingFrom: folder.appendingPathComponent("\(name).z"))
        defer { try? file.close() }
        guard unpacked else {
            while let part = try file.read(upToCount: Self.partByteCount), !part.isEmpty {
                hand(part, false)
            }
            hand(Data(), true)
            return
        }
        // before iOS 16.4, whose web engine can't: Compression knows the
        // deflate inside of gzip, not gzip's own ten bytes before it. Our build
        // writes no name or comment there
        guard let start = try file.read(upToCount: 10), start.count == 10, start.starts(with: [0x1f, 0x8b, 8, 0]) else {
            throw SidecarGoAppFileError()
        }
        let filter = try InputFilter(.decompress, using: .zlib) { try file.read(upToCount: $0) }
        while let part = try filter.readData(ofLength: Self.partByteCount), !part.isEmpty {
            hand(part, false)
        }
        hand(Data(), true)
    }
}
#endif
