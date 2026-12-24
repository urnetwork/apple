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

/// The files the person picked last: they are being copied, or one of them
/// couldn't be.
@MainActor
final class ComposePicks: ObservableObject {
    @Published private(set) var isBusy = false
    @Published private(set) var hasFailed = false

    func attach(_ picked: Result<[URL], Error>, maxByteCount: Int64, to controller: ComposeController?) {
        guard case .success(let files) = picked, let controller else {
            hasFailed = true
            return
        }
        guard !files.isEmpty, !isBusy else { return }
        isBusy = true
        hasFailed = false
        Task {
            var hasFailed = false
            for file in files {
                let copy = await Task.detached { Self.copy(file, maxByteCount: maxByteCount) }.value
                if let copy {
                    controller.attachCopy(file.lastPathComponent, at: copy.path)
                } else {
                    hasFailed = true
                }
            }
            self.hasFailed = hasFailed
            isBusy = false
        }
    }

    nonisolated private static func copy(_ file: URL, maxByteCount: Int64) -> URL? {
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
        NSFileCoordinator().coordinate(readingItemAt: file, options: .withoutChanges, error: &refusal) { file in
            copy = try? MailFiles.copy(file, into: MailFiles.picked, maxByteCount: maxByteCount)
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
        if file.isReading {
            return .busy
        }
        if screen.isLocked {
            return .none
        }
        return .act(KitAction(label: String(localized: "Remove")) { controller?.removeFile(file.id) })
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
