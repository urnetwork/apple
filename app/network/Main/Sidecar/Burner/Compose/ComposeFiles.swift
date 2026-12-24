//
//  ComposeFiles.swift
//  URnetwork
//
//  The files that go along with a message (DESIGN-UI B12). The person picks
//  them in the system's own dialog; each is copied for the sdk, which seals it
//  beside the draft and removes the copy.
//

import SwiftUI
import URnetworkSdk

/// The files the person picked last, on their way into the message.
@MainActor
final class ComposePicks: ObservableObject {
    @Published private(set) var isBusy = false
    /// the system's dialog gave no files
    @Published private(set) var hasFailed = false
    private var copies: [String: PickedFile] = [:]

    func attach(_ picked: Result<[URL], Error>, maxByteCount: Int64, to controller: ComposeController?) {
        guard case .success(let files) = picked, let controller else {
            hasFailed = true
            return
        }
        guard !files.isEmpty, !isBusy else { return }
        isBusy = true
        hasFailed = false
        // each has its row before the first is copied, so that the message never
        // goes without one unsaid
        let expected = files.map { file in
            (id: controller.expectCopy(file.lastPathComponent), file: PickedFile(file, maxByteCount: maxByteCount))
        }
        copies = Dictionary(expected.map { ($0.id, $0.file) }) { $1 }
        Task {
            for (id, file) in expected {
                let copy = await Task.detached { file.copy() }.value
                controller.attachExpected(id, at: copy?.path ?? "")
            }
            copies = [:]
            isBusy = false
        }
    }

    /// The person took its row off.
    func stop(_ id: String) { copies[id]?.stop() }
}

/// One file that the person picked. It is copied on one thread, and stopped from
/// any.
private final class PickedFile: @unchecked Sendable {
    private let file: URL
    private let maxByteCount: Int64
    private let coordinator = NSFileCoordinator()
    private let lock = NSLock()
    private var hasStopped = false

    init(_ file: URL, maxByteCount: Int64) {
        self.file = file
        self.maxByteCount = maxByteCount
    }

    func stop() {
        lock.lock()
        hasStopped = true
        lock.unlock()
        // one that is still coming from the cloud
        coordinator.cancel()
    }

    private var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return hasStopped
    }

    /// nil where it couldn't be read, or was stopped.
    func copy() -> URL? {
        guard !isStopped else { return nil }
        // it can be read only inside the scope
        let isScoped = file.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                file.stopAccessingSecurityScopedResource()
            }
        }
        var copy: URL?
        var refusal: NSError?
        // one that is in the cloud comes here first
        coordinator.coordinate(readingItemAt: file, options: .withoutChanges, error: &refusal) { file in
            copy = try? MailFiles.copy(
                file,
                into: MailFiles.picked,
                maxByteCount: maxByteCount,
                isStopped: { self.isStopped }
            )
        }
        return copy
    }
}

/// Attaches files, and says before any is chosen how much one message takes.
struct ComposeAttachButton: View {
    let screen: ComposeScreen
    @ObservedObject var picks: ComposePicks
    let controller: ComposeController?

    @State private var isPicking = false

    var body: some View {
        if screen.isFilesOnReceiver {
            KitNote(text: sidecarText(
                "burner_attach_other_device",
                screen.receiver.isEmpty ? sidecarText("burner_provider_other_device") : screen.receiver
            ))
        } else if screen.canAttach || picks.isBusy {
            KitButton(
                action: KitAction(label: sidecarText("burner_attach_files", burnerSize(screen.filesMaxByteCount))) {
                    isPicking = true
                },
                weight: .text,
                isBusy: picks.isBusy
            )
            .fileImporter(isPresented: $isPicking, allowedContentTypes: [.data], allowsMultipleSelection: true) {
                picks.attach($0, maxByteCount: screen.filesMaxByteCount, to: controller)
            }
        }
    }
}

/// What goes along, a row each, with Remove. One that isn't attached stands
/// among them, for the person to take off.
struct ComposeFileRows: View {
    let screen: ComposeScreen
    let picks: ComposePicks
    let controller: ComposeController?

    var body: some View {
        if !screen.files.isEmpty {
            KitGroup {
                ForEach(screen.files) { file in
                    KitRow(
                        title: burnerOwn(file.name),
                        supporting: facts(file),
                        end: end(file),
                        leading: {
                            KitRowIcon(systemImage: file.isMissing ? "exclamationmark.triangle" : "paperclip")
                        }
                    )
                }
            }
        }
    }

    private func facts(_ file: ComposeScreen.File) -> String? {
        if file.isMissing {
            return sidecarText("burner_attach_missing")
        }
        if file.isReading {
            return sidecarText("burner_attach_adding")
        }
        return KitRules.facts([file.format, burnerSize(file.byteCount)])
    }

    private func end(_ file: ComposeScreen.File) -> KitEnd {
        if screen.isLocked {
            return .none
        }
        return .act(KitAction(label: String(localized: "Remove")) {
            controller?.removeFile(file.id)
            picks.stop(file.id)
        })
    }
}

extension ComposeWords {
    /// Why a file isn't attached, nil where every one is.
    static func attach(_ screen: ComposeScreen, hasPickFailed: Bool) -> String? {
        switch screen.attachErrorId {
        case SdkSidecarMailAttachTooLarge:
            return sidecarText("burner_attach_too_large", burnerOwn(screen.attachErrorName), burnerSize(screen.filesMaxByteCount))
        case SdkSidecarMailAttachTooMany:
            return sidecarText("burner_attach_too_many", burnerOwn(screen.attachErrorName), screen.fileMaxCount)
        case "":
            return hasPickFailed ? sidecarText("burner_attach_failed") : nil
        default:
            return sidecarText("burner_attach_failed")
        }
    }
}
