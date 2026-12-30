//
//  StorageMoveView.swift
//  URnetwork
//
//  Moving storage (DESIGN-UI ST7 to ST16): to our servers for a plan, home to
//  this device, to another of the person's devices, and two storages that become
//  one. What the page says and offers comes from the sdk in its order; a clash,
//  the places, the devices and the repos are lists of their own. The migration
//  bar (ST1) opens it, the purchase of a Team (decision 1322), and Storage.
//

import SwiftUI
import URnetworkSdk

struct StorageMoveView: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    /// what the page was opened for. A Team's is over the page of the purchase
    let look: StorageMoveLook?
    let open: SidecarAccountOpen

    var body: some View {
        SidecarScreen(open: { StorageMoveController($0, lookingFor: look) }) { screen, controller in
            let screen = screen ?? StorageMoveScreen()
            // the computer that the storage goes to restarts on the way, and opens
            // with the person's unlock
            SidecarScreen(isPart: true, open: StorageEnclaveController.init) { line, enclave in
                StorageMovePage(
                    screen: screen, controller: controller, enclave: .init(line: line, controller: enclave),
                    onMachine: { open(.cloud(.machines(machineId: $0))) }
                ) { act, move in go(act, for: move) }
                    // what the person typed and opened is of one controller
                    .id(controller.map { ObjectIdentifier($0) })
                    .keepsAwake(.move, screen.move?.needsScreen == true)
            }
        }
    }

    /// The page that a button opens.
    private func go(_ act: StorageAct, for move: StorageMoveScreen.Move) {
        switch act {
        case .press, .unlockEnclave: break
        // Account's first page has the plan and its purchase
        case .plan: deepLinkRouter.open(.place(.account([])))
        case .payment:
            if look == .team {
                open.back()
            } else if move.planId == SdkSidecarStorageMovePlanPro {
                deepLinkRouter.open(.place(.account([])))
            } else {
                open(.team(.plan))
            }
        case .credit: open(.computeBalance(.home))
        case .home: open(.storage(.moveTo(.home)))
        case .takeout: open(.storage(.takeout))
        case .export: open(.storage(.export))
        case .support:
            // Support opens with the message in its field, for the person to read
            // and send
            SupportOffer.shared.write(StorageMoveWords.toSupport(move))
            deepLinkRouter.open(.place(.support([])))
        case .leave: open.back()
        case .devices: open(.otherDevices(.home))
        case .copies: open(.storage(.copies))
        }
    }
}

struct StorageMovePage: View {
    /// The computer in the person's cloud that the storage goes to, or comes from.
    struct Enclave {
        var line: StorageEnclaveLine?
        var controller: StorageEnclaveController?
    }

    @EnvironmentObject private var host: SidecarHost
    @StateObject private var lock = StorageMoveLock()

    let screen: StorageMoveScreen
    let controller: StorageMoveController?
    var enclave = Enclave()
    /// the computer's page among the person's cloud machines, by its key
    var onMachine: (String) -> Void = { _ in }
    /// a page that a button opens
    let onOpen: (StorageAct, StorageMoveScreen.Move) -> Void

    /// the button whose question is open, and the one that was pressed last
    @State private var askedId: String?
    @State private var pressedId = ""

    /// what the person chose here, with what it was chosen of, which it doesn't
    /// outlive
    @State private var chosenAnswer: (clashVersion: Int64, choiceId: String)?

    private var isIdle: Bool { screen.actId.isEmpty && controller != nil && !lock.isAsking }

    /// Nil while there is none to show.
    private var move: StorageMoveScreen.Move? { screen.shown.body == .content ? screen.move : nil }

    var body: some View {
        Group {
            if let move, move.isAsked {
                asked(move)
            } else {
                page
            }
        }
        .sidecarSheet(askedButton, id: \.id, onClose: { askedId = nil }) { button in
            if let move {
                StorageMoveQuestion(
                    button: button, move: move, isBusy: isBusy(button), isEnabled: isIdle && button.isEnabled,
                    onStay: { askedId = nil }, onAct: { act(button, move) }
                )
            }
        }
        .kitOnChange(of: screen.actId) { actId in
            if actId.isEmpty {
                // what became of it stands on the page
                askedId = nil
            }
        }
        .kitOnChange(of: offersUnlock) { offersUnlock in
            // its last reading can be a minute old, from before it started
            // again, and Unlock would stay off until the next one
            if offersUnlock {
                enclave.controller?.refresh()
            }
        }
        .kitOnChange(of: move.flatMap(StorageMoveWords.news)) { news in
            if let news {
                KitAnnouncement.say(news)
            }
        }
        .kitOnChange(of: move.flatMap(StorageMoveWords.lostStop)) { stop in
            if let stop {
                KitAnnouncement.say(stop)
            }
        }
    }

    /// Whether the move waits for its enclave, with the button that opens it.
    private var offersUnlock: Bool {
        move.map { shown($0).contains { $0.act == .unlockEnclave } } ?? false
    }

    /// Gone with its button.
    private var askedButton: StorageButton? {
        move.flatMap { shown($0).first { $0.id == askedId && !$0.question.isEmpty } }
    }

    // MARK: a yes that means a lot

    /// Nothing has moved. The press waits until all of it was on the screen.
    private func asked(_ move: StorageMoveScreen.Move) -> some View {
        KitScreen(title: sidecarText("storage_move_title")) {
            StorageNotice(id: screen.noticeId, text: screen.noticeText) { controller?.dismissNotice() }
            StorageLinesView(lines: move.lines, from: move.from, to: move.to)
            places(move, title: nil)
            others(move)
            KitRequestEnd()
        }
        .kitFoot(isShown: hasFoot(move), request: AnyHashable(move.lines)) { foot(move) }
    }

    // MARK: every other step

    private var page: some View {
        let words = KitReadWords.page(empty: sidecarText("storage_move_none"), failed: sidecarText("storage_unread"))
        return KitWindowList(
            rows: screen.repos,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() }
        ) { repo in
            KitRow(
                title: repo.name.isEmpty
                    ? StorageMoveWords.kind(repo.kindId) ?? sidecarText("storage_kind_files")
                    : repo.name,
                supporting: KitRules.facts([StorageMoveWords.kind(repo.kindId), sidecarSize(repo.byteCount), repo.text]),
                end: StorageMoveWords.state(repo.stateId).map { .value($0) } ?? .none
            )
        } head: {
            StorageNotice(id: screen.noticeId, text: screen.noticeText) { controller?.dismissNotice() }
            KitSection {
                KitRead(shown: screen.shown, words: words, onRetry: { controller?.refresh() }) {
                    if let move {
                        about(move)
                    }
                }
            }
            if let move {
                // whatever the move waits for: one that it comes out of can be
                // locked too, and the move then waits for that device
                if screen.clash == nil, let line = enclave.line {
                    // the move is what is on this page
                    StorageEnclaveNotice(
                        line: line, controller: enclave.controller, onMachine: onMachine, onMove: nil,
                        isUnlockedBelow: offersUnlock
                    )
                }
                others(move)
                if screen.clash == nil, move.isReviewed {
                    places(move, title: sidecarText("storage_move_where"))
                }
                devices(move)
                if move.stepId == SdkSidecarStorageMoveStepLost {
                    lost(move)
                }
            }
        }
        .kitPage(title: sidecarText("storage_move_title"))
        .kitFoot(isShown: move.map(hasFoot) ?? false) {
            if let move {
                foot(move)
            }
        }
    }

    @ViewBuilder
    private func about(_ move: StorageMoveScreen.Move) -> some View {
        if 1 < screen.moves.count {
            KitSectionTitle(text: sidecarText("storage_move_which"))
                .padding(.bottom, KitSpace.gap(.tight))
            KitGroup {
                ForEach(screen.moves) { choice in
                    KitRow(
                        title: StorageMoveWords.ends(from: choice.from, to: choice.to),
                        supporting: sidecarSize(choice.byteCount),
                        end: .choice(isChosen: choice.id == move.key),
                        isWhole: true,
                        action: { controller?.choose(choice) }
                    )
                }
            }
            .padding(.bottom, KitSpace.gap(.block))
        }
        if let clash = screen.clash {
            KitGroup { KitFacts(facts: StorageMoveWords.clash(clash, in: move)) }
            KitGroup {
                ForEach(clash.choiceIds, id: \.self) { id in
                    KitRow(
                        title: StorageMoveWords.choice(id),
                        supporting: StorageMoveWords.meaning(of: id, clash: clash, in: move),
                        end: .choice(isChosen: id == answer(to: clash)),
                        isEnabled: isIdle,
                        isWhole: true,
                        action: { chosenAnswer = (clash.version, id) }
                    )
                }
            }
            .padding(.top, KitSpace.gap(.block))
        } else {
            StorageLinesView(
                lines: move.lines, from: move.from, to: move.to, barWordId: "storage_move_title",
                startsSection: 1 < screen.moves.count
            )
            if move.isReviewed {
                KitGroup { KitFacts(facts: StorageMoveWords.facts(move)) }
                    .padding(.top, move.lines.isEmpty ? 0 : KitSpace.gap(.block))
            }
            if move.stepId == SdkSidecarStorageMoveStepSettings {
                KitPageNote(sidecarText("storage_move_settings"))
            }
        }
    }

    // MARK: its lists

    /// Where it can go. Choosing one moves nothing.
    @ViewBuilder
    private func places(_ move: StorageMoveScreen.Move, title: String?) -> some View {
        if 1 < move.places.count {
            KitSection(title: title) {
                KitGroup {
                    ForEach(move.places) { place in
                        KitRow(
                            title: StorageMoveWords.choice(of: place),
                            supporting: StorageMoveWords.about(place),
                            end: .choice(isChosen: place.id == move.to?.id),
                            isEnabled: isIdle && place.blockedId.isEmpty,
                            isWhole: true,
                            action: { controller?.choose(place) }
                        ) {
                            StorageMovePlaceIcon(place: place)
                        }
                    }
                }
            }
        }
    }

    /// Each device's own part of a move to a plan, which it brings in itself.
    @ViewBuilder
    private func devices(_ move: StorageMoveScreen.Move) -> some View {
        let steps = [SdkSidecarStorageMoveStepMoving, SdkSidecarStorageMoveStepDone]
        if steps.contains(move.stepId), 1 < move.devices.count {
            KitSection(title: sidecarText("storage_move_devices_title")) {
                KitGroup {
                    ForEach(move.devices) { device in
                        KitRow(
                            title: StorageMoveWords.deviceName(device),
                            supporting: StorageMoveWords.deviceState(device), isWhole: true
                        )
                    }
                }
            }
        }
    }

    /// What stands in the way of going on without the device that did the moving.
    @ViewBuilder
    private func lost(_ move: StorageMoveScreen.Move) -> some View {
        if !move.turnOn.isEmpty {
            StorageMoveTurnOnRows(move: move)
        }
        if !move.left.isEmpty {
            KitSection(title: StorageMoveWords.leftTitle(move)) { StorageMoveLeftRows(move: move) }
        }
    }

    private func answer(to clash: StorageMoveScreen.Clash) -> String {
        chosenAnswer.flatMap { $0.clashVersion == clash.version ? $0.choiceId : nil } ?? ""
    }

    // MARK: its buttons

    /// Those that this build knows, in their order.
    private func shown(_ move: StorageMoveScreen.Move) -> [StorageButton] {
        move.buttons.filter { $0.act != nil && StorageLineWords.button($0.wordId) != nil }
    }

    private func primary(_ move: StorageMoveScreen.Move) -> StorageButton? { shown(move).first(where: \.isPrimary) }

    private func leave(_ move: StorageMoveScreen.Move) -> StorageButton? { shown(move).first { $0.act == .leave } }

    private func hasFoot(_ move: StorageMoveScreen.Move) -> Bool {
        screen.clash != nil || primary(move) != nil || leave(move) != nil
            || move.stepId == SdkSidecarStorageMoveStepSettings && (move.canStart || move.canResume || move.canPause)
    }

    /// The page's one filled button, with the one that leaves beside it.
    @ViewBuilder
    private func foot(_ move: StorageMoveScreen.Move) -> some View {
        if let clash = screen.clash {
            let choiceId = answer(to: clash)
            KitButton(
                action: KitAction(label: String(localized: "Continue"), isEnabled: !choiceId.isEmpty && isIdle) {
                    controller?.answer(clash, choiceId: choiceId)
                },
                weight: .primary, isFullWidth: true, isBusy: !screen.actId.isEmpty
            )
        } else if let primary = primary(move) {
            if let leave = leave(move) {
                KitButtonPair(secondary: action(leave, move), primary: action(primary, move), isBusy: isBusy(primary))
            } else {
                KitButton(
                    action: action(primary, move), weight: .primary, isFullWidth: true, isBusy: isBusy(primary)
                )
            }
        } else if let leave = leave(move) {
            KitButton(action: action(leave, move), isFullWidth: true)
        } else if move.stepId == SdkSidecarStorageMoveStepSettings {
            // the sdk has no buttons for it: its cards are the app's
            settings(move)
        }
    }

    @ViewBuilder
    private func settings(_ move: StorageMoveScreen.Move) -> some View {
        if move.canStart {
            KitButton(
                action: KitAction(label: sidecarText("migration_bar_move"), isEnabled: isIdle) {
                    controller?.press(SdkSidecarStorageActionStart, of: move)
                },
                weight: .primary, isFullWidth: true, isBusy: !screen.actId.isEmpty
            )
        } else if move.canResume {
            KitButton(
                action: KitAction(label: sidecarText("templates_resume"), isEnabled: isIdle) {
                    controller?.press(SdkSidecarStorageActionResume, of: move)
                },
                weight: .primary, isFullWidth: true, isBusy: !screen.actId.isEmpty
            )
        } else if move.canPause {
            KitButton(
                action: KitAction(label: sidecarText("storage_move_pause"), isEnabled: isIdle) {
                    controller?.press(SdkSidecarStorageActionPause, of: move)
                },
                isFullWidth: true, isBusy: !screen.actId.isEmpty
            )
        }
    }

    /// The quiet ones, under what the page says.
    @ViewBuilder
    private func others(_ move: StorageMoveScreen.Move) -> some View {
        let inFoot = [primary(move)?.id, leave(move)?.id].compactMap { $0 }
        let others = screen.clash == nil ? shown(move).filter { !inFoot.contains($0.id) } : []
        if !others.isEmpty {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    ForEach(others) { button in
                        KitButton(action: action(button, move), weight: .text, isBusy: isBusy(button))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func isBusy(_ button: StorageButton) -> Bool {
        button.act == .unlockEnclave
            ? enclave.line?.isUnlocking == true : !screen.actId.isEmpty && button.id == pressedId
    }

    private func action(_ button: StorageButton, _ move: StorageMoveScreen.Move) -> KitAction {
        let isPress = button.act == .press
        // it waits until the computer can be unlocked, which its line tells
        let isLocked = button.act == .unlockEnclave && enclave.line?.canUnlock != true
        return KitAction(
            label: StorageLineWords.button(button.wordId) ?? "", isDanger: button.isDanger,
            isEnabled: button.isEnabled && !isLocked && (isIdle || !isPress), needsAll: isPress && button.isPrimary && move.isAsked
        ) {
            if button.question.isEmpty {
                act(button, move)
            } else {
                askedId = button.id
            }
        }
    }

    /// Of what was shown: with another plan by then nothing moves. The device's
    /// own lock comes first where the button says so.
    private func act(_ button: StorageButton, _ move: StorageMoveScreen.Move) {
        guard let act = button.act else { return }
        if act == .unlockEnclave {
            // the sdk asks for the person at this device itself
            enclave.controller?.unlock()
            return
        }
        guard act == .press else {
            onOpen(act, move)
            return
        }
        let press = {
            pressedId = button.id
            controller?.press(button.actionId, of: move)
        }
        if button.asksPresence {
            lock.ask(StorageMoveWords.prompt(button, of: move), on: host) { press() }
        } else {
            press()
        }
    }
}

/// The mark of a place that the storage can go to.
private struct StorageMovePlaceIcon: View {
    let place: StorageMoveScreen.Place

    var body: some View {
        if place.storeId == SdkSidecarStorageStoreHosted {
            Image("ur.symbols.connector.fill")
                .foregroundColor(ThemePalette.textMutedColor)
                .frame(width: KitSpace.icon, height: KitSpace.icon)
        } else {
            KitRowIcon(systemImage: place.isEnclave ? "memorychip" : place.isPhone ? "iphone" : "desktopcomputer")
        }
    }
}
