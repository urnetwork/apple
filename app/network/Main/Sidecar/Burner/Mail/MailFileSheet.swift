//
//  MailFileSheet.swift
//  URnetwork
//
//  A file that came with a message (DESIGN-UI B12): what it is, what is wrong
//  with it, Save and Open. It goes where the person puts it, or to the app
//  they choose, by the system's own dialogs. Nothing of it opens by itself.
//

import SwiftUI
import URnetworkSdk

/// A file as the sdk wrote it for this app alone, or why it did not.
struct MailFileCopy {
    /// nil where it couldn't be read
    let url: URL?
    /// the system can't warn before it opens
    let isUnmarked: Bool
    /// an SdkSidecarMailFileCopy* value, "" for a file
    let errorId: String
    /// the device that is away, "" where its name isn't known
    let receiver: String

    static let failed = MailFileCopy(url: nil, isUnmarked: false, errorId: SdkSidecarMailFileCopyFailed, receiver: "")
}

struct MailFileSheet: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let file: MessageScreen.File
    let read: () async -> MailFileCopy
    /// Removes what was read, and ends a reading under way.
    let drop: () -> Void

    /// What became of Save or Open.
    private enum Step: Equatable {
        case none
        case reading
        case saved
        case notSaved
        case notOpened
        case notRead(errorId: String, receiver: String)
    }

    @State private var step = Step.none
    /// said once for the file, before it opens or once it is saved
    @State private var saysUnmarked = false
    #if os(iOS)
    @State private var handed: MailFileHanded?
    #endif

    var body: some View {
        KitSheet(heading: name) {
            KitSection {
                KitNote(text: KitRules.facts([file.format, burnerSize(file.byteCount)]) ?? "")
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    if file.disagrees {
                        BurnerLine(text: otherKind, tone: .danger)
                    }
                    if file.runs {
                        BurnerLine(text: sidecarText("burner_file_runs"), tone: .danger)
                    }
                    if let words {
                        BurnerLine(text: words)
                    }
                    if saysUnmarked {
                        BurnerLine(text: sidecarText("burner_file_unmarked"))
                    }
                }
                .padding(.top, KitSpace.s)
            }
        } foot: {
            let saving = KitAction(label: String(localized: "Save"), isEnabled: step != .reading, run: save)
            if file.canOpen {
                KitButtonPair(
                    secondary: saving,
                    primary: KitAction(label: sidecarText("migration_bar_open"), isEnabled: step != .reading, run: open)
                )
            } else {
                KitButton(action: saving, weight: file.runs || file.disagrees ? .secondary : .primary, isFullWidth: true)
            }
        }
        .onChange(of: words) { words in
            if let words {
                KitAnnouncement.say(words)
            }
        }
        #if os(iOS)
        .sheet(item: $handed) { handed in
            MailFileHandOver(handed: handed) { isDone in
                self.handed = nil
                if handed.isSaving {
                    step = isDone ? .saved : .none
                    drop()
                }
            }
            .ignoresSafeArea()
        }
        #endif
        .onDisappear {
            if step == .reading {
                drop()
            }
        }
    }

    private var name: String {
        file.name.isEmpty ? sidecarText("burner_attachment") : burnerOwn(file.name)
    }

    /// Its name says one kind of file and its content is another.
    private var otherKind: String {
        if file.format.isEmpty || file.nameFormat.isEmpty || file.format == file.nameFormat {
            return sidecarText("burner_file_other_kind")
        }
        return sidecarText("burner_file_name_says", file.nameFormat, file.format)
    }

    private var words: String? {
        switch step {
        case .none:
            return nil
        case .reading:
            return sidecarText("burner_file_reading")
        case .saved:
            return sidecarText("burner_file_saved")
        case .notSaved:
            return sidecarText("burner_file_save_failed")
        case .notOpened:
            return String(localized: "Something went wrong. Please try again later.")
        case .notRead(SdkSidecarMailFileCopyGone, _):
            return sidecarText("burner_gone")
        case .notRead(SdkSidecarMailFileCopyOffline, let receiver):
            return sidecarText(
                "burner_search_device_offline",
                receiver.isEmpty ? sidecarText("burner_provider_other_device") : receiver
            )
        case .notRead:
            return sidecarText("burner_file_failed")
        }
    }

    /// The file on this device, nil once the page says why there is none.
    @MainActor
    private func copied() async -> (url: URL, isUnmarked: Bool)? {
        step = .reading
        let copy = await read()
        guard let url = copy.url else {
            step = .notRead(errorId: copy.errorId, receiver: copy.receiver)
            return nil
        }
        return (url, copy.isUnmarked)
    }

    #if os(iOS)
    // the system asks where, or which app, once it has the file

    private func save() { hand(isSaving: true) }
    private func open() { hand(isSaving: false) }

    private func hand(isSaving: Bool) {
        Task { @MainActor in
            guard let copy = await copied() else { return }
            step = .none
            handed = MailFileHanded(url: copy.url, isSaving: isSaving)
        }
    }
    #elseif os(macOS)
    private func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = file.name
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.begin { response in
            guard response == .OK, let target = panel.url else { return }
            Task { @MainActor in
                guard let copy = await copied() else { return }
                let saved = await Task.detached { Self.save(copy.url, to: target) }.value
                step = saved == nil ? .notSaved : .saved
                saysUnmarked = saved == .unmarked
                drop()
            }
        }
    }

    private enum Saved {
        case marked
        case unmarked
    }

    /// The system copies it, so that its mark as a file from outside goes
    /// along, and then the copy is marked: the disk may hold no such marks.
    nonisolated private static func save(_ file: URL, to target: URL) -> Saved? {
        let files = FileManager.default
        guard files.fileExists(atPath: target.path) else {
            do {
                try files.copyItem(at: file, to: target)
            } catch {
                try? files.removeItem(at: target)
                return nil
            }
            return marked(target)
        }
        // the person chose to replace this one: whole, or it stays as it was
        do {
            let folder = try files.url(
                for: .itemReplacementDirectory,
                in: .userDomainMask,
                appropriateFor: target,
                create: true
            )
            defer { try? files.removeItem(at: folder) }
            let next = folder.appendingPathComponent(target.lastPathComponent)
            try files.copyItem(at: file, to: next)
            _ = try files.replaceItemAt(target, withItemAt: next, options: .usingNewMetadataOnly)
        } catch {
            return nil
        }
        return marked(target)
    }

    nonisolated private static func marked(_ target: URL) -> Saved {
        SdkMarkSavedSidecarMailFile(target.path) ? .marked : .unmarked
    }

    private func open() {
        Task { @MainActor in
            guard let copy = await copied() else { return }
            if copy.isUnmarked, !saysUnmarked {
                // nothing warns after this, so the person hears it first. The
                // next press opens it
                step = .none
                saysUnmarked = true
                return
            }
            // it stays until the message is left: the app that opens it reads
            // it when it likes
            step = NSWorkspace.shared.open(copy.url) ? .none : .notOpened
        }
    }
    #endif
}

#if os(iOS)
/// A file on its way to a place, or to an app, that the person chooses.
private struct MailFileHanded: Identifiable {
    let url: URL
    let isSaving: Bool
    var id: URL { url }
}

/// The system's own page to save a copy of the file, or to choose an app.
private struct MailFileHandOver: UIViewControllerRepresentable {
    let handed: MailFileHanded
    let onEnd: (_ isDone: Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onEnd: onEnd) }

    func makeUIViewController(context: Context) -> UIViewController {
        if handed.isSaving {
            let picker = UIDocumentPickerViewController(forExporting: [handed.url], asCopy: true)
            picker.delegate = context.coordinator
            return picker
        }
        let apps = UIActivityViewController(activityItems: [handed.url], applicationActivities: nil)
        let coordinator = context.coordinator
        apps.completionWithItemsHandler = { _, isDone, _, _ in coordinator.onEnd(isDone) }
        return apps
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onEnd: (Bool) -> Void
        init(onEnd: @escaping (Bool) -> Void) { self.onEnd = onEnd }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { onEnd(true) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onEnd(false) }
    }
}
#endif
