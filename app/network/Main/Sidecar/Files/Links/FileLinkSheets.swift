//
//  FileLinkSheets.swift
//  URnetwork
//
//  Making a link for one file, and getting the file of a link that was sent.
//  The link is a secret and is drawn nowhere: the one sheet copies or sends it,
//  the other takes it in dots.
//

import SwiftUI
import URnetworkSdk

// MARK: a new link

struct FileLinkMakeSheet: View {
    let screen: FileLinksScreen
    let controller: FileLinksController?
    @ObservedObject var pick: FileLinkPick
    let onClose: () -> Void

    @State private var isCopied = false
    @State private var useCount = Int64(SdkSidecarFileLinkUsesOnce)
    @State private var millis = Int64(SdkSidecarFileLinkDay)
    /// the link was here
    @State private var isMade = false

    private var isRunning: Bool { screen.makeStepId == SdkSidecarFileLinkStepRuns }
    private var isDone: Bool { screen.makeStepId == SdkSidecarFileLinkStepDone }

    var body: some View {
        Group {
            if isDone {
                made
            } else {
                form
            }
        }
        .secretForm()
        // the file is being read; and the link is given here alone, so until it
        // was copied only Done takes it away
        .sheetHeld(isRunning || isDone && !isCopied)
        .onAppear { isMade = isDone }
        .kitOnChange(of: screen.makeStepId) { stepId in
            if stepId == SdkSidecarFileLinkStepDone {
                isMade = true
                // the link has a copy of its own
                pick.drop()
            } else if stepId.isEmpty, isMade {
                // the link is forgotten here
                onClose()
            }
        }
    }

    // MARK: what it is to be

    private var form: some View {
        KitSheet(heading: sidecarText("filelink_make")) {
            if let problem {
                KitSection {
                    KitMessage(text: problem, isInCard: true)
                        .onAppear { KitAnnouncement.say(problem) }
                }
            }
            KitSection {
                KitPlainText(text: sidecarName(pick.name))
                KitPlainText(text: sidecarText("filelink_who"))
                if !screen.whileId.isEmpty {
                    KitNote(text: FileLinksWords.lives(screen.whileId))
                }
            }
            KitSection(title: sidecarText("filelink_uses")) {
                KitChoice(
                    label: sidecarText("filelink_uses"),
                    options: FileLinksWords.useCounts.map { KitOption(id: $0, label: FileLinksWords.uses($0)) },
                    selected: useCount
                ) { useCount = $0 }
            }
            KitSection(title: sidecarText("filelink_ends")) {
                KitChoice(
                    label: sidecarText("filelink_ends"),
                    options: FileLinksWords.lasts.map { KitOption(id: $0, label: FileLinksWords.lasts($0)) },
                    selected: millis
                ) { millis = $0 }
            }
            if isRunning {
                KitSection {
                    KitProgressLines(progress: .indefinite, dot: .working, words: sidecarText("filelink_making"))
                }
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !isRunning, run: onClose),
                primary: KitAction(label: action, isEnabled: canMake, run: make),
                isBusy: isRunning || pick.state == .copying
            )
        }
        .disabled(isRunning)
    }

    private var problem: String? {
        if pick.state == .failed {
            return sidecarText("filelink_error_no_file")
        }
        return screen.makeStepId == SdkSidecarFileLinkStepFailed ? FileLinksWords.error(screen.makeErrorId) : nil
    }

    private var action: String {
        screen.makeStepId == SdkSidecarFileLinkStepFailed && FileLinksWords.canTryAgain(screen.makeErrorId)
            ? String(localized: "Try again") : sidecarText("filelink_make_button")
    }

    private var canMake: Bool {
        guard case .ready = pick.state else { return false }
        // what keeps it working was said
        return controller != nil && !screen.whileId.isEmpty && !isRunning
    }

    private func make() {
        guard case .ready(let file) = pick.state else { return }
        controller?.make(of: file, name: pick.name, useCount: useCount, millis: millis)
    }

    // MARK: it is there, once

    private var made: some View {
        KitSheet(heading: sidecarText("filelink_made")) {
            KitSection {
                KitPlainText(text: sidecarText("filelink_made_line"))
                KitPlainText(text: sidecarText("filelink_made_how"))
                if let facts = FileLinksWords.made(screen) {
                    KitNote(text: facts)
                }
            }
        } foot: {
            VStack(spacing: KitSpace.s) {
                SecretSendButton(
                    label: sidecarText("filelink_send"), title: sidecarText("filelink_title"),
                    secret: controller?.madeLink() ?? ""
                )
                KitButton(
                    action: KitAction(label: String(localized: "Copy link"), isEnabled: controller != nil, run: copy),
                    isFullWidth: true
                )
                KitButton(action: KitAction(label: String(localized: "Done"), run: onClose), isFullWidth: true)
            }
        }
    }

    private func copy() {
        guard let link = controller?.madeLink(), !link.isEmpty, KitCopy.copy(link, isSecret: true) else { return }
        isCopied = true
        KitAnnouncement.say(String(localized: "Copied"))
    }
}

/// Hands a link or a code to the system's own sheet, which shows `title` and not
/// the secret.
struct SecretSendButton: View {
    let label: String
    let title: String
    let secret: String

    var body: some View {
        KitButton(action: KitAction(label: label, isEnabled: !secret.isEmpty) {}, weight: .primary, isFullWidth: true)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .overlay {
                ShareLink(item: secret, preview: SharePreview(title)) {
                    Color.clear
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(secret.isEmpty)
                .accessibilityLabel(Text(verbatim: label))
            }
    }
}

// MARK: a link that was sent

struct FileLinkOpenSheet: View {
    let screen: FileLinksScreen
    let controller: FileLinksController?
    let onClose: () -> Void

    @StateObject private var entry = SecretEntry()
    @StateObject private var fetch = FileLinkFetch()
    @State private var name = ""
    @State private var isPlacing = false
    /// it is where the person said
    @State private var isPlaced = false
    /// why it isn't there, in the system's words
    @State private var placeProblem: String?
    /// there is no room for it on this device, or no place
    @State private var hasNoPlace = false

    private var isRunning: Bool { screen.openStepId == SdkSidecarFileLinkStepRuns }
    private var fileName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canGet: Bool {
        controller != nil && !isRunning && FileLinksController.isLink(entry.text) && FileLinkFiles.isName(fileName)
    }

    var body: some View {
        KitSheet(heading: isPlaced ? sidecarText("filelink_got") : sidecarText("filelink_open")) {
            if let problem {
                KitSection {
                    KitMessage(text: problem, isInCard: true)
                        .onAppear { KitAnnouncement.say(problem) }
                }
            }
            if isPlaced {
                KitSection {
                    KitPlainText(text: sidecarName(fetch.file?.lastPathComponent ?? fileName))
                }
            } else if isRunning {
                KitSection {
                    KitProgressLines(
                        progress: FileLinksWords.progress(screen), dot: .working, words: FileLinksWords.came(screen),
                        activity: sidecarText("filelink_getting")
                    )
                }
            } else if fetch.file == nil {
                KitSection {
                    SecretField(label: sidecarText("filelink_paste"), entry: entry, isEnabled: controller != nil)
                }
                KitSection {
                    BotFormField(
                        label: sidecarText("filelink_name"), value: name, kind: .name,
                        note: sidecarText("filelink_name_line")
                    ) { name = $0 }
                }
            }
        } foot: {
            foot
        }
        .secretForm()
        .interactiveDismissDisabled(isRunning)
        .kitOnChange(of: screen.openStepId) { _ in arrive() }
        .onAppear(perform: arrive)
        .onDisappear(perform: leave)
        .fileMover(isPresented: $isPlacing, file: fetch.file) { result in
            switch result {
            case .success:
                placeProblem = nil
                isPlaced = true
                KitAnnouncement.say(sidecarText("filelink_got"))
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled {
                    placeProblem = error.localizedDescription
                }
            }
        }
    }

    private var problem: String? {
        if let placeProblem {
            return placeProblem
        }
        if hasNoPlace {
            return sidecarText("filelink_error_no_space")
        }
        return screen.openStepId == SdkSidecarFileLinkStepFailed ? FileLinksWords.error(screen.openErrorId) : nil
    }

    @ViewBuilder
    private var foot: some View {
        if isPlaced {
            KitButton(
                action: KitAction(label: String(localized: "Done"), run: onClose), weight: .primary, isFullWidth: true
            )
        } else if fetch.file != nil {
            // the system's sheet was closed without a place
            KitButtonPair(secondary: cancel, primary: KitAction(label: String(localized: "Save")) { isPlacing = true })
        } else {
            KitButtonPair(
                secondary: cancel, primary: KitAction(label: action, isEnabled: canGet, run: get), isBusy: isRunning
            )
        }
    }

    /// Of a file that comes too: what came of it goes.
    private var cancel: KitAction {
        KitAction(label: String(localized: "Cancel"), run: onClose)
    }

    private var action: String {
        screen.openStepId == SdkSidecarFileLinkStepFailed && FileLinksWords.canTryAgain(screen.openErrorId)
            ? String(localized: "Try again") : sidecarText("filelink_get")
    }

    private func get() {
        guard let file = fetch.target() else {
            hasNoPlace = true
            return
        }
        hasNoPlace = false
        controller?.open(entry.text, into: file)
    }

    /// All of it is here: it goes where the person says.
    private func arrive() {
        guard screen.openStepId == SdkSidecarFileLinkStepDone, fetch.file == nil else { return }
        entry.clear()
        fetch.arrived(as: fileName)
        isPlacing = fetch.file != nil
    }

    private func leave() {
        entry.clear()
        controller?.closeOpened()
        fetch.drop()
    }
}
