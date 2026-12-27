//
//  FileEditorPicker.swift
//  URnetwork
//
//  Where a file goes that the person shares or saves a copy of: the system's
//  own sheet over the page, or the one of a link for it, one at a time. Only
//  the person's Share, Share by link and Export lead here, after the warning. The sdk's worker waits for the answer, so
//  each is answered, by the page's going too.
//

import SwiftUI
import UniformTypeIdentifiers
import URnetworkSdk

final class FileEditorPicker: ObservableObject {
    /// What the person pressed.
    enum Use {
        case share
        /// a link that people and devices of the network open it by
        case link
        case copy
    }

    struct Request: Identifiable {
        let id: UUID
        let name: String
        let content: Data
        /// the copy that is shared, nil for one that is saved
        let shared: URL?
        /// `shared` is for a link
        var isLink = false
    }

    /// A request, and who waits for it.
    private final class Waiting {
        let request: Request
        let answered = DispatchSemaphore(value: 0)
        /// "" where it went nowhere
        var destination = ""

        init(_ request: Request) {
            self.request = request
        }
    }

    /// The main thread's.
    @Published private(set) var request: Request?

    private let lock = NSLock()
    private var waiting: Waiting?
    /// for the request that comes next
    private var nextUse = Use.share
    var use: Use {
        get { lock.withLock { nextUse } }
        set { lock.withLock { nextUse = newValue } }
    }
    /// The link of the request is being made, so it counts as shared if the
    /// page goes. The main thread's.
    private var isLinkRunning = false

    /// The page is there to show a sheet over. The main thread's.
    var isShown = false {
        didSet {
            // nobody answers any more
            if !isShown, let id = lock.withLock({ waiting?.request.id }) {
                finish(id, isLinkRunning ? Self.link : nil)
            }
        }
    }

    // MARK: on the sdk's worker

    private struct Packet: Decodable {
        let name: String
        /// base64 in the JSON
        let content: Data
    }

    /// "" for one that was not made, which the sdk takes for a refusal.
    func place(_ fileJson: String?, isShared: Bool) -> String {
        guard !Thread.isMainThread, let fileJson,
              let packet = try? JSONDecoder().decode(Packet.self, from: Data(fileJson.utf8)) else { return "" }
        let id = UUID()
        let isLink = isShared && use == .link
        var shared: URL?
        if isShared {
            guard let url = isLink
                ? FileLinkFiles.stage(packet.name, packet.content)
                : FileEditorShares.stage(packet.name, packet.content, id: id) else { return "" }
            shared = url
        }
        let next = Waiting(Request(
            id: id, name: packet.name, content: packet.content, shared: shared, isLink: isLink
        ))
        // a link's copy goes with its sheet, or here where there never was one
        let drop = {
            FileEditorShares.delete(id)
            if isLink, let shared {
                FileLinkFiles.drop(shared)
            }
        }
        let isFirst: Bool = lock.withLock {
            guard waiting == nil else { return false }
            waiting = next
            return true
        }
        guard isFirst else {
            drop()
            return ""
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isWaiting(for: id) else { return }
            guard self.isShown else { return self.finish(id, nil) }
            self.request = next.request
        }
        next.answered.wait()
        if next.destination.isEmpty {
            drop()
        }
        return next.destination
    }

    private func isWaiting(for id: UUID) -> Bool {
        lock.withLock { waiting?.request.id == id }
    }

    // MARK: on the main thread

    /// It went to an app, by the name that the system gives for it.
    func shared(_ request: Request, with target: String) {
        finish(request.id, Destination(kind: "share", target: target))
    }

    /// The copy is where the person said, which is written down nowhere.
    func saved(_ request: Request) {
        finish(request.id, Destination(kind: "folder", target: nil))
    }

    func cancel(_ request: Request) {
        finish(request.id, nil)
    }

    /// How far the link of `request` is, an SdkSidecarFileLinkStep*: one that
    /// was made is a file that was shared.
    func linked(_ request: Request, stepId: String) {
        isLinkRunning = stepId == SdkSidecarFileLinkStepRuns
        if stepId == SdkSidecarFileLinkStepDone {
            finish(request.id, Self.link)
        }
    }

    private static var link: Destination {
        Destination(kind: "share", target: sidecarText("filelink_title"))
    }

    private struct Destination: Encodable {
        let kind: String
        let target: String?
    }

    private func finish(_ id: UUID, _ destination: Destination?) {
        let done = lock.withLock { () -> Waiting? in
            guard let waiting, waiting.request.id == id else { return nil }
            self.waiting = nil
            return waiting
        }
        guard let done else { return }
        if let destination, let data = try? JSONEncoder().encode(destination) {
            done.destination = String(decoding: data, as: UTF8.self)
        }
        done.answered.signal()
        if request?.id == id {
            request = nil
        }
    }
}

/// The sidecar has one place to hand a file to: the page that asked last.
final class FileEditorHost: NSObject, SdkSidecarFileHostProtocol {
    static let shared = FileEditorHost()

    /// Where the copies are that another app opens: a folder that holds nothing
    /// else, which the sdk empties itself. Nil where the system gives none.
    static let elsewhere: URL? = {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("elsewhere", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else {
            return nil
        }
        return folder
    }()

    private let lock = NSLock()
    private weak var picker: FileEditorPicker?

    /// The person pressed Share or Export on the page of `picker`.
    func isAsked(from picker: FileEditorPicker) {
        lock.withLock { self.picker = picker }
    }

    // on the sdk's worker
    func share(_ fileJson: String?, error: NSErrorPointer) -> String { place(fileJson, isShared: true) }
    func export(_ fileJson: String?, error: NSErrorPointer) -> String { place(fileJson, isShared: false) }

    private func place(_ fileJson: String?, isShared: Bool) -> String {
        lock.withLock { picker }?.place(fileJson, isShared: isShared) ?? ""
    }
}

/// The copies that are shared: each in a folder of its own that only this app
/// reads. An app may still read one after its sheet closed, so they go at the
/// next start.
enum FileEditorShares {
    private static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("shared-files", isDirectory: true)
    /// those of an earlier start go once, before the first of this one
    private static let clean: Void = {
        try? FileManager.default.removeItem(at: folder)
    }()

    /// At the app's start.
    static func cleanUp() {
        _ = clean
    }

    static func stage(_ name: String, _ content: Data, id: UUID) -> URL? {
        cleanUp()
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0") else { return nil }
        let folder = place(id)
        do {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            let url = folder.appendingPathComponent(name, isDirectory: false)
            #if os(iOS)
            try content.write(to: url, options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try content.write(to: url, options: .withoutOverwriting)
            #endif
            return url
        } catch {
            delete(id)
            return nil
        }
    }

    static func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: place(id))
    }

    private static func place(_ id: UUID) -> URL {
        folder.appendingPathComponent(id.uuidString, isDirectory: true)
    }
}

/// The copy that the system's own save sheet writes.
// the app has a FileDocument of its own: what a page of text shows
private struct FileEditorDocument: SwiftUI.FileDocument {
    static var readableContentTypes: [UTType] { [.data] }

    let content: Data

    init(_ content: Data) {
        self.content = content
    }

    init(configuration: ReadConfiguration) throws {
        content = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: content)
    }
}

extension View {
    /// Shows what `picker` is asked for over this page.
    func fileEditorPicker(_ picker: FileEditorPicker) -> some View {
        modifier(FileEditorPickerSheets(picker: picker))
    }
}

private struct FileEditorPickerSheets: ViewModifier {
    @ObservedObject var picker: FileEditorPicker
    /// what the save sheet is up for, until it answered
    @State private var saving: FileEditorPicker.Request?
    @State private var isSaving = false

    /// what a link is made for, until its sheet is closed: the request is
    /// answered as soon as the link is there
    @State private var linking: Linking?

    private struct Linking {
        let request: FileEditorPicker.Request
        let pick: FileLinkPick
    }

    private var sharing: FileEditorPicker.Request? {
        picker.request.flatMap { $0.shared == nil || $0.isLink ? nil : $0 }
    }

    func body(content: Content) -> some View {
        shares(content)
            .kitOnChange(of: picker.request?.id) { _ in
                guard let request = picker.request, request.shared == nil else {
                    isSaving = false
                    if let request = picker.request, request.isLink, let file = request.shared {
                        linking = Linking(request: request, pick: FileLinkPick(copy: file))
                    }
                    return
                }
                saving = request
                isSaving = true
            }
            .fileExporter(
                isPresented: $isSaving, document: saving.map { FileEditorDocument($0.content) }, contentType: .data,
                defaultFilename: saving?.name
            ) { result in
                guard let saving else { return }
                self.saving = nil
                if case .success = result {
                    picker.saved(saving)
                } else {
                    picker.cancel(saving)
                }
            }
            .signedInSheet(isPresented: Binding(
                get: { linking != nil },
                set: { isUp in
                    if !isUp {
                        endLinking()
                    }
                }
            )) {
                if let linking {
                    FileEditorLinkSheet(request: linking.request, pick: linking.pick, picker: picker, onClose: endLinking)
                }
            }
            .onChange(of: isSaving) { isUp in
                // the system doesn't say that its sheet was closed without a
                // choice; one that was made is said by now
                guard !isUp, let left = saving else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    picker.cancel(left)
                    if saving?.id == left.id {
                        saving = nil
                    }
                }
            }
    }

    private func endLinking() {
        guard let linking else { return }
        self.linking = nil
        picker.cancel(linking.request)
        linking.pick.drop()
    }

    #if os(iOS)
    private func shares(_ content: Content) -> some View {
        content.sheet(item: Binding(
            get: { sharing },
            set: { _ in
                if let sharing {
                    picker.cancel(sharing)
                }
            }
        )) { request in
            FileEditorShareSheet(url: request.shared) { target in
                if let target {
                    picker.shared(request, with: target)
                } else {
                    picker.cancel(request)
                }
            }
            .presentationDetents([.medium, .large])
        }
    }
    #else
    private func shares(_ content: Content) -> some View {
        content.background(alignment: .topTrailing) {
            FileEditorShareAnchor(request: sharing, picker: picker)
                .frame(width: 1, height: 1)
        }
    }
    #endif
}

/// A link for the page's file, with a controller of its own.
private struct FileEditorLinkSheet: View {
    let request: FileEditorPicker.Request
    let pick: FileLinkPick
    let picker: FileEditorPicker
    let onClose: () -> Void

    var body: some View {
        SidecarScreen(open: FileLinksController.init) { screen, controller in
            let screen = screen ?? FileLinksScreen()
            FileLinkMakeSheet(screen: screen, controller: controller, pick: pick, onClose: onClose)
                .kitOnChange(of: screen.makeStepId) { picker.linked(request, stepId: $0) }
        }
    }
}

#if os(iOS)
import UIKit

private struct FileEditorShareSheet: UIViewControllerRepresentable {
    let url: URL?
    /// where it went, nil where it went nowhere
    let onDone: (String?) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let sheet = UIActivityViewController(activityItems: url.map { [$0] } ?? [], applicationActivities: nil)
        sheet.completionWithItemsHandler = { activity, isDone, _, _ in
            onDone(isDone ? activity?.rawValue ?? "" : nil)
        }
        return sheet
    }

    func updateUIViewController(_ sheet: UIActivityViewController, context: Context) {}
}

#elseif os(macOS)
import AppKit

/// Where the system's menu of apps to share with opens from.
private struct FileEditorShareAnchor: NSViewRepresentable {
    let request: FileEditorPicker.Request?
    let picker: FileEditorPicker

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.show(request, over: view, for: picker)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator: NSObject, NSSharingServicePickerDelegate {
        private var request: FileEditorPicker.Request?
        private weak var picker: FileEditorPicker?
        private var menu: NSSharingServicePicker?

        func show(_ request: FileEditorPicker.Request?, over view: NSView, for picker: FileEditorPicker) {
            guard request?.id != self.request?.id else { return }
            self.request = request
            self.picker = picker
            guard let request, let url = request.shared else {
                menu = nil
                return
            }
            let menu = NSSharingServicePicker(items: [url])
            menu.delegate = self
            self.menu = menu
            // the page is being drawn now
            DispatchQueue.main.async { [weak view] in
                guard let view, view.window != nil, self.request?.id == request.id else {
                    return picker.cancel(request)
                }
                menu.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
            }
        }

        nonisolated func sharingServicePicker(
            _ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?
        ) {
            let target = service?.title
            MainActor.assumeIsolated {
                guard let request else { return }
                if let target {
                    picker?.shared(request, with: target)
                } else {
                    picker?.cancel(request)
                }
            }
        }
    }
}
#endif
