//
//  TakeoutView.swift
//  URnetwork
//
//  Account > Storage > Take everything out: a copy that ordinary programs can
//  open, of all that the person has. Only the person starts it, nothing is
//  chosen ahead, and the saved logins least of all.
//

import SwiftUI
import UniformTypeIdentifiers
import URnetworkSdk

struct TakeoutView: View {
    var body: some View {
        SidecarScreen(open: TakeoutController.init) { screen, controller in
            TakeoutPage(screen: screen ?? TakeoutScreen(), controller: controller)
                // what the person typed and picked is of one controller
                .id(controller.map { ObjectIdentifier($0) })
        }
    }
}

/// The row in Storage, on every plan.
struct TakeoutRow: View {
    let onOpen: () -> Void

    var body: some View {
        SidecarScreen(isPart: true, open: TakeoutController.init) { screen, _ in
            KitRow(
                title: sidecarText("takeout_title"), supporting: TakeoutWords.row(screen ?? TakeoutScreen()), end: .go(),
                action: onOpen
            )
        }
    }
}

private struct TakeoutPage: View {
    private enum Choosing {
        case begin
        case goOn
    }

    @Environment(\.openURL) private var openURL

    let screen: TakeoutScreen
    let controller: TakeoutController?

    @State private var isChoosingFolder = false
    @State private var choosing = Choosing.begin
    /// the picked folder that the copy begins in once it was looked at, "" for
    /// none
    @State private var pickedPath = ""
    @State private var word = ""
    /// the phone asks for its unlock
    @State private var isUnlocking = false
    @State private var wasNotUnlocked = false
    @State private var showsAllLeft = false
    @State private var showsAllMissing = false

    private var isWaiting: Bool { !pickedPath.isEmpty || isUnlocking || screen.isReadingPlace || !screen.actId.isEmpty }
    private var isIdle: Bool { controller != nil && !isWaiting }
    /// typed where it is asked for. The core says whether it is the word
    private var hasWord: Bool { screen.askedWord.isEmpty || !typedWord.isEmpty }
    private var typedWord: String { word.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var error: String? {
        wasNotUnlocked ? sidecarText("takeout_error_unlock") : TakeoutWords.error(screen.errorId)
    }

    var body: some View {
        KitScreen(title: sidecarText("takeout_title"), primary: primary, isBusy: isWaiting && screen.stage != .running) {
            KitRead(
                shown: screen.shown,
                words: .page(
                    empty: sidecarText("takeout_error_unavailable"),
                    failed: sidecarText("takeout_error_failed"),
                    unavailable: sidecarText("takeout_error_unavailable"),
                    notAllowed: sidecarText("takeout_error_unavailable")
                ),
                onRetry: { controller?.retry() }
            ) {
                switch screen.stage {
                case .ready: ready
                case .running: running
                case .stopped: stopped
                case .done: done
                }
            }
        }
        // each time it comes into sight, and once there is a controller
        .task { controller?.measure() }
        .task(id: screen.asksDeviceUnlock) { askForWordInstead() }
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { chosen in
            if case .success(let folder) = chosen {
                picked(folder)
            }
        }
        .kitOnChange(of: screen.version) { _ in beginIfReady() }
        .kitOnChange(of: screen.stage) { stage in
            if stage == .done {
                KitAnnouncement.say(TakeoutWords.ended(screen))
            } else if stage == .stopped {
                KitAnnouncement.say(sidecarText("takeout_stopped"))
            }
        }
        .kitOnChange(of: error) { words in
            if let words { KitAnnouncement.say(words) }
        }
    }

    private var primary: KitAction? {
        switch screen.stage {
        case .ready:
            return KitAction(
                label: sidecarText("takeout_begin"),
                isEnabled: isIdle && hasWord && screen.stateId == SdkSidecarTakeoutStateReady
            ) {
                if screen.goesOnWithWord {
                    unlocked { controller?.begin(word: typedWord) }
                } else {
                    choosing = .begin
                    isChoosingFolder = true
                }
            }
        case .running:
            return nil
        case .stopped:
            return KitAction(label: sidecarText("takeout_go_on"), isEnabled: isIdle && hasWord && screen.canGoOn) {
                unlocked { controller?.goOn(word: typedWord) }
            }
        case .done:
            return KitAction(label: String(localized: "Done"), isEnabled: controller != nil) { controller?.putAway() }
        }
    }

    // MARK: before it begins

    @ViewBuilder
    private var ready: some View {
        KitPageNote(sidecarText("takeout_about"))
        if screen.isPlanEnded {
            KitPageNote(sidecarText("takeout_plan_ended"))
        }
        if screen.stateId == SdkSidecarTakeoutStateCounting {
            KitSection {
                KitProgressLines(progress: .indefinite, dot: .working, words: sidecarText("takeout_measuring"))
            }
        }
        let parts = screen.parts.compactMap { part in
            TakeoutWords.part(part.id).map { KitOption(id: part.id, label: $0) }
        }
        if !parts.isEmpty {
            KitSection(note: TakeoutWords.size(screen.byteCount, isAbout: screen.isAbout)) {
                KitGroup {
                    ForEach(parts) { part in
                        KitRow(title: part.label, end: .value(size(ofPart: part.id)))
                    }
                }
            }
        }
        if !screen.isWhole {
            KitSection {
                KitNote(text: sidecarText("takeout_missing_now"), tone: .caution)
            }
            missing
        }
        left
        if screen.offersLogins {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("takeout_logins"),
                        end: .toggle(isOn: screen.hasLogins) { controller?.setLogins($0) },
                        isEnabled: isIdle
                    )
                }
                KitNote(text: sidecarText("takeout_logins_warning"), tone: .caution)
                    .padding(.top, KitSpace.gap(.tight))
            }
        }
        KitSection {
            KitNote(text: sidecarText("takeout_plain"), tone: .caution)
        }
        if 0 < screen.partByteCount {
            KitPageNote(sidecarText("takeout_parts", sidecarSize(screen.partByteCount)))
        }
        askedWord
        if let room = TakeoutWords.room(screen) {
            KitSection {
                KitNote(text: room, tone: screen.hasRoom ? nil : .caution)
            }
        }
        whyNot
    }

    private func size(ofPart id: String) -> String {
        screen.parts.first { $0.id == id }.map { TakeoutWords.size($0.byteCount, isAbout: $0.isAbout) } ?? ""
    }

    /// What the line above it speaks of. That there is something is never folded
    /// away.
    @ViewBuilder
    private var missing: some View {
        let lines = Array(screen.missing.enumerated()).filter { TakeoutWords.missing($0.element) != nil }
        if !lines.isEmpty {
            let most = 5
            KitSection {
                KitGroup {
                    ForEach(showsAllMissing ? lines : Array(lines.prefix(most)), id: \.offset) { _, missing in
                        KitRow(
                            title: TakeoutWords.missing(missing) ?? "",
                            supporting: missing.count <= 0 ? nil : sidecarText("takeout_missing_count", missing.count),
                            end: missing.byteCount <= 0 ? .none : .value(sidecarSize(missing.byteCount)),
                            isWhole: true
                        )
                    }
                }
                .privacySensitive()
                if most < lines.count, !showsAllMissing {
                    KitButton(
                        action: KitAction(label: sidecarText("bot_run_show_more")) { showsAllMissing = true },
                        weight: .text
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var left: some View {
        let lines = screen.left.compactMap { left in
            TakeoutWords.left(left).map { KitOption(id: left.id, label: $0) }
        }
        if !lines.isEmpty {
            let most = 3
            KitSection(title: sidecarText("takeout_left_title")) {
                KitGroup {
                    ForEach(showsAllLeft ? lines : Array(lines.prefix(most))) { line in
                        KitRow(title: line.label, isWhole: true)
                    }
                }
                if most < lines.count, !showsAllLeft {
                    KitButton(action: KitAction(label: sidecarText("bot_run_show_more")) { showsAllLeft = true }, weight: .text)
                }
            }
        }
    }

    /// On a device that can't ask for its own unlock.
    @ViewBuilder
    private var askedWord: some View {
        if !screen.askedWord.isEmpty {
            KitSection {
                BotFormField(
                    label: TakeoutWords.typed(screen.askedWord), value: word, kind: .name, isEnabled: isIdle
                ) { word = $0 }
            }
        }
    }

    @ViewBuilder
    private var whyNot: some View {
        if let error {
            KitSection {
                KitNote(text: error, tone: .danger)
            }
        }
    }

    // MARK: while it runs, and after

    @ViewBuilder
    private var running: some View {
        KitSection {
            KitProgressLines(
                progress: screen.share.map { .filled(KitPart(filled: $0)) } ?? .indefinite, dot: .working,
                words: TakeoutWords.progress(screen), activity: TakeoutWords.activity(screen)
            )
        }
        #if os(iOS)
        KitPageNote(sidecarText("storage_export_open_app"))
        #endif
        whyNot
        KitSection {
            KitButton(
                action: KitAction(label: String(localized: "Cancel"), isEnabled: screen.canCancel && isIdle) {
                    controller?.cancel()
                },
                isBusy: screen.actId == "cancel"
            )
        }
    }

    @ViewBuilder
    private var stopped: some View {
        KitSection {
            KitMessage(
                text: sidecarText("takeout_stopped") + "\n" + sidecarText("takeout_stopped_line"), isInCard: true
            )
        }
        whyNot
        askedWord
        KitSection {
            if screen.needsFolder {
                KitButton(action: KitAction(label: sidecarText("storage_export_choose"), isEnabled: isIdle && hasWord) {
                    choosing = .goOn
                    isChoosingFolder = true
                })
            }
            KitButton(
                action: KitAction(label: sidecarText("takeout_start_over"), isEnabled: isIdle) { controller?.startOver() },
                weight: .text
            )
        }
    }

    @ViewBuilder
    private var done: some View {
        if let done = screen.done {
            if screen.isWhole {
                KitSection {
                    KitProgressLines(
                        dot: .good, words: TakeoutWords.done(screen),
                        activity: sidecarText("takeout_done_line", sidecarSize(done.byteCount))
                    )
                }
            } else {
                KitSection {
                    KitNote(text: TakeoutWords.done(screen), tone: .caution)
                }
                missing
                KitPageNote(TakeoutWords.more(screen))
                KitPageNote(sidecarText("takeout_done_line", sidecarSize(done.byteCount)))
            }
            if 0 < done.unreadCount {
                KitSection {
                    KitNote(text: sidecarText("takeout_left_unread", done.unreadCount), tone: .caution)
                }
            }
            if !done.folder.isEmpty {
                KitSection {
                    KitButton(action: KitAction(label: sidecarText("takeout_open_folder")) {
                        openURL(URL(fileURLWithPath: done.folder, isDirectory: true))
                    })
                }
            }
        }
    }

    // MARK: beginning

    private func picked(_ folder: URL) {
        guard let controller else { return }
        wasNotUnlocked = false
        switch choosing {
        case .begin:
            pickedPath = controller.choose(folder)
            beginIfReady()
        case .goOn:
            unlocked { controller.goOn(in: folder, word: typedWord) }
        }
    }

    /// The person pressed the button and picked the folder: the copy begins as
    /// soon as it is known that the folder does.
    private func beginIfReady() {
        guard !pickedPath.isEmpty, let controller else { return }
        switch screen.picked(pickedPath) {
        case .waits:
            return
        case .refused:
            pickedPath = ""
        case .begins:
            pickedPath = ""
            unlocked { controller.begin(word: typedWord) }
        }
    }

    /// A device that has no unlock asks for a word that the person types. One
    /// that has it is never let off.
    @discardableResult
    private func askForWordInstead() -> Bool {
        guard let controller, screen.asksDeviceUnlock, DeviceUnlock.isMissing else { return false }
        controller.cannotUnlock()
        return true
    }

    /// A phone asks for its own unlock right before; without it nothing is done.
    /// A Mac's is asked for by the core.
    private func unlocked(_ act: @escaping () -> Void) {
        wasNotUnlocked = false
        guard screen.asksDeviceUnlock else {
            act()
            return
        }
        // the passcode was turned off meanwhile
        if askForWordInstead() { return }
        isUnlocking = true
        Task {
            let isUnlocked = await DeviceUnlock.ask(sidecarText("takeout_title"))
            isUnlocking = false
            if isUnlocked {
                act()
            } else {
                wasNotUnlocked = true
            }
        }
    }
}
