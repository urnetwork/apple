//
//  GitKeyForm.swift
//  URnetwork
//
//  T80: a new SSH key, or one that the person has. Of a key they bring the
//  form shows where it came from and nothing else: it is in no field, no saved
//  state and no log, and its bytes are overwritten when the form closes or
//  another key is picked.
//

import SwiftUI
import UniformTypeIdentifiers
import URnetworkSdk

/// A key that the person brought, for as long as the form is open: a wrong
/// passphrase needs it again.
struct GitBroughtKey {
    /// far more than any private key has. The sdk has the exact bound
    static let maxByteCount = 64 * 1024

    /// the file's, or that it was copied
    let name: String
    let bytes: PrivateBytes

    /// The file's, which stays where it is. Nil where it can't be a key.
    static func read(_ document: URL) async -> GitBroughtKey? {
        await Task.detached(priority: .userInitiated) { readNow(document) }.value
    }

    static func readNow(_ document: URL) -> GitBroughtKey? {
        let isScoped = document.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                document.stopAccessingSecurityScopedResource()
            }
        }
        return PrivateBytes(file: document, most: maxByteCount).map {
            GitBroughtKey(name: document.lastPathComponent, bytes: $0)
        }
    }

    /// What was copied last, read at the person's press alone.
    static func pasted(from pasteboard: KitCopy.Pasteboard = .general) -> GitBroughtKey? {
        #if os(iOS)
        let text = pasteboard.string
        #elseif os(macOS)
        let text = pasteboard.string(forType: .string)
        #endif
        guard let text, text.contains(where: { !$0.isWhitespace }), text.utf8.count <= maxByteCount else { return nil }
        return GitBroughtKey(name: sidecarText("git_key_pasted"), bytes: PrivateBytes(text))
    }
}

@MainActor
final class GitKeyForm: ObservableObject {
    @Published var isBringing = false
    @Published var name: String
    @Published private(set) var brought: GitBroughtKey?
    /// what was picked or copied can't be a key
    @Published private(set) var isUnreadable = false
    let passphrase = SecretEntry()

    init(name: String) {
        self.name = name
    }

    var canSend: Bool { !isBringing || brought != nil }

    /// In the place of the one before, nil for one that can't be a key.
    func take(_ key: GitBroughtKey?) {
        brought?.bytes.clear()
        brought = key
        isUnreadable = key == nil
    }

    func send(replacing keyId: String, _ controller: GitController?) {
        if !isBringing {
            controller?.makeKey(replacing: keyId, name: name)
        } else if let brought {
            controller?.bringKey(
                replacing: keyId, name: name, key: brought.bytes.copy(), passphrase: passphrase.bytes()
            )
        }
    }

    func clear() {
        take(nil)
        isUnreadable = false
        passphrase.clear()
    }
}

/// A further key, one in the place of `replaced`, or the first one, which
/// `before` says what for.
struct GitKeySheet: View {
    @StateObject private var form: GitKeyForm
    @State private var isChoosing = false

    let heading: String
    let screen: GitScreen
    let controller: GitController?
    let replaced: GitScreen.Key?
    let before: String?
    let onClose: () -> Void

    init(
        heading: String,
        screen: GitScreen,
        controller: GitController?,
        replaced: GitScreen.Key? = nil,
        before: String? = nil,
        onClose: @escaping () -> Void
    ) {
        self.heading = heading
        self.screen = screen
        self.controller = controller
        self.replaced = replaced
        self.before = before
        self.onClose = onClose
        _form = StateObject(wrappedValue: GitKeyForm(name: replaced?.name ?? ""))
    }

    /// A refusal that is the passphrase's stands at its field.
    private var passphraseRefusal: String? {
        let refusalId = screen.notice.isRefused ? screen.notice.refusalId : ""
        guard refusalId == SdkSidecarGitRefusedKeyPassphrase || refusalId == SdkSidecarGitRefusedWrongPassphrase else {
            return nil
        }
        return GitWords.refusal(refusalId)
    }

    var body: some View {
        KitSheet(heading: heading) {
            KitPageNote(before)
            KitSection(note: form.isBringing ? sidecarText("git_key_bring_note") : sidecarText("git_key_make_note")) {
                KitChoice(
                    label: heading,
                    options: [
                        KitOption(id: false, label: sidecarText("git_key_make")),
                        KitOption(id: true, label: sidecarText("git_key_bring")),
                    ],
                    selected: form.isBringing
                ) { form.isBringing = $0 }
            }
            if form.isBringing {
                KitSection { bring }
            }
            BotFormField(label: sidecarText("git_key_name"), value: form.name, isEnabled: !screen.isActing) {
                form.name = $0
            }
            .padding(.top, KitSpace.gap(.block))
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if !form.isBringing || passphraseRefusal == nil {
                    GitFormNotice(notice: screen.notice)
                }
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                    primary: KitAction(label: act, isEnabled: form.canSend && !screen.isActing) {
                        form.send(replacing: replaced?.id ?? "", controller)
                    },
                    isBusy: screen.actId == SdkSidecarGitActSaveKey
                )
            }
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.data, .item]) { chosen in
            if case .success(let document) = chosen {
                let form = form
                Task { @MainActor in form.take(await GitBroughtKey.read(document)) }
            }
        }
        .secretForm()
        .onDisappear { form.clear() }
    }

    private var act: String {
        if replaced != nil {
            return sidecarText("git_key_replace")
        }
        return form.isBringing ? sidecarText("add") : sidecarText("git_key_make")
    }

    private var bring: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            KitActions(
                actions: [
                    KitAction(label: String(localized: "Choose file"), isEnabled: !screen.isActing) { isChoosing = true },
                    KitAction(label: String(localized: "Paste"), isEnabled: !screen.isActing) {
                        form.take(GitBroughtKey.pasted())
                    },
                ],
                menuLabel: sidecarText("git_key_bring")
            )
            if form.isUnreadable {
                KitNote(text: sidecarText("git_refused_key_not_private"), tone: .danger)
                    .onAppear { KitAnnouncement.say(sidecarText("git_refused_key_not_private")) }
            } else if let brought = form.brought {
                let ready = sidecarText("git_key_chosen", sidecarName(brought.name))
                KitMessage(text: ready, isInCard: true)
                    .onAppear { KitAnnouncement.say(ready) }
            }
            SecretField(
                label: sidecarText("git_passphrase"), entry: form.passphrase,
                note: passphraseRefusal ?? sidecarText("git_passphrase_note"), isWrong: passphraseRefusal != nil,
                isEnabled: !screen.isActing
            )
        }
    }
}

/// Why a form's own act wasn't done, over its buttons.
struct GitFormNotice: View {
    let notice: GitScreen.Notice

    var body: some View {
        if !notice.isDone, let words = GitWords.notice(notice) {
            KitNote(text: words, tone: .danger)
                .onAppear { KitAnnouncement.say(words) }
                .onChange(of: words) { KitAnnouncement.say($0) }
        }
    }
}
