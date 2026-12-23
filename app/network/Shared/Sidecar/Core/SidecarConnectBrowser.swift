//
//  SidecarConnectBrowser.swift
//  URnetwork
//
//  Signs the person in to another service on an iPhone or iPad
//  (DESIGN-COMPUTE.md 25.5): it opens the page, answers the address the page
//  came back by, and says when the person left it. The sdk keeps the rest of
//  the sign-in.
//
//  The address carries the service's code, so it is never logged, and neither
//  is an error, whose words could have it.
//

#if os(iOS)
import AuthenticationServices
import UIKit
import URnetworkSdk

final class SidecarConnectBrowser: NSObject, SdkSidecarConnectHostProtocol {

    /// The sdk calls it off the main thread and waits.
    func open(_ requestJson: String?, error: NSErrorPointer) -> String {
        guard let page = SidecarBrowserPage(requestJson: requestJson ?? "") else {
            return left(error)
        }
        let visit = SidecarBrowserVisit()
        DispatchQueue.main.async {
            MainActor.assumeIsolated { visit.start(page) }
        }
        let answer = visit.wait(seconds: page.seconds)
        DispatchQueue.main.async {
            MainActor.assumeIsolated { visit.close() }
        }
        return answer ?? left(error)
    }

    /// Android's account picker, which iOS has none of. The sdk goes on with
    /// a page.
    func authorize(_ requestJson: String?, error: NSErrorPointer) -> String {
        left(error)
    }

    private func left(_ error: NSErrorPointer) -> String {
        error?.pointee = NSError(
            domain: "network.ur.sidecar.connect", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "the sign-in was left"]
        )
        return ""
    }
}

/// One page, from its opening to its end.
private final class SidecarBrowserVisit: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let ended = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var answer: String?

    /// it holds the session, which holds its presentation provider weakly
    @MainActor private var session: ASWebAuthenticationSession?
    @MainActor private var window: UIWindow?

    @MainActor
    func start(_ page: SidecarBrowserPage) {
        guard let scheme = page.returnScheme else {
            UIApplication.shared.open(page.url) { [weak self] isOpen in
                self?.end(isOpen ? "" : nil)
            }
            return
        }
        guard let window = Self.frontWindow() else {
            end(nil)
            return
        }
        self.window = window
        let session = ASWebAuthenticationSession(url: page.url, callbackURLScheme: scheme) { [weak self] address, _ in
            self?.end(address?.absoluteString)
        }
        session.presentationContextProvider = self
        self.session = session
        if !session.start() {
            end(nil)
        }
    }

    /// Nil where the person left the page, or its time is over.
    func wait(seconds: TimeInterval) -> String? {
        // by the clock on the wall, since the phone may sleep meanwhile
        _ = ended.wait(wallTimeout: .now() + seconds)
        return lock.withLock { answer }
    }

    /// Takes a page away whose time is over.
    @MainActor
    func close() {
        session?.cancel()
        session = nil
        window = nil
    }

    private func end(_ answer: String?) {
        lock.withLock { self.answer = answer }
        ended.signal()
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated { window ?? ASPresentationAnchor() }
    }

    @MainActor
    private static func frontWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let front = scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
        return front?.windows.first { $0.isKeyWindow } ?? front?.windows.first
    }
}
#endif
