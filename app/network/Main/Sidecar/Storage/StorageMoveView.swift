//
//  StorageMoveView.swift
//  URnetwork
//
//  Moving storage (DESIGN-UI ST7 to ST16): what moves and where, a clash at a
//  time, how it goes, and what came of it. The migration bar (ST1) opens it,
//  and so does the purchase of a Team (decision 1322), whose storage has to be
//  on our servers: the settings before the payment, the rest after it.
//

import SwiftUI
import URnetworkSdk

struct StorageMoveView: View {
    /// the page of the purchase is under this one
    let isForTeam: Bool
    let open: SidecarAccountOpen

    var body: some View {
        SidecarScreen(open: { StorageMoveController($0, isForTeam: isForTeam) }) { screen, controller in
            let screen = screen ?? StorageMoveScreen()
            Group {
                if screen.shown.body == .content, let move = screen.move,
                   move.stepId == SdkSidecarStorageMoveStepOffer {
                    StorageMoveOffer(move: move, screen: screen, controller: controller, onLeave: open.back)
                } else {
                    StorageMovePage(
                        screen: screen, controller: controller,
                        onPay: { if isForTeam { open.back() } else { open(.team(.plan)) } },
                        onCredit: { open(.computeBalance(.home)) }
                    )
                }
            }
            // what the person typed and opened is of one controller
            .id(controller.map { ObjectIdentifier($0) })
            .keepsAwake(.move, screen.move?.needsScreen == true)
        }
    }
}

private struct StorageMovePage: View {
    let screen: StorageMoveScreen
    let controller: StorageMoveController?
    let onPay: () -> Void
    let onCredit: () -> Void

    @State private var isLostAsked = false

    /// what the person chose here, each with what it was chosen of, which it
    /// doesn't outlive
    @State private var chosenPlace: (moveKey: String, placeKey: String)?
    @State private var chosenAnswer: (clashVersion: Int64, choiceId: String)?

    private var isIdle: Bool { screen.actId.isEmpty && controller != nil }

    var body: some View {
        let words = KitReadWords.page(empty: sidecarText("storage_move_none"), failed: sidecarText("storage_unread"))
        KitWindowList(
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
                    if let move = screen.move {
                        about(move)
                    }
                }
            }
            if screen.shown.body == .content, let move = screen.move {
                if screen.clash == nil, move.canStart, 1 < move.places.count {
                    places(move)
                }
                if let help = help(move) {
                    KitSection {
                        KitButton(action: help.action, weight: .text, isBusy: screen.actId == help.actId)
                    }
                }
                ForEach(Array(StorageMoveWords.notes(move).enumerated()), id: \.offset) { _, note in
                    KitPageNote(note)
                }
                if move.stepId == SdkSidecarStorageMoveStepLost {
                    lost(move)
                }
            }
        }
        .kitPage(title: sidecarText("storage_move_title"))
        .kitFoot(isShown: foot != nil) {
            if let foot {
                KitButton(action: foot.action, weight: foot.weight, isFullWidth: true, isBusy: !screen.actId.isEmpty)
            }
        }
        .sidecarSheet(
            isLostAsked && screen.move?.stepId == SdkSidecarStorageMoveStepLost ? screen.move : nil, id: \.key,
            onClose: { isLostAsked = false }
        ) { move in
            StorageMoveLostSheet(
                move: move, isBusy: screen.actId == SdkSidecarStorageMoveActGoOnWithout, isEnabled: isIdle,
                onWait: { isLostAsked = false }, onGoOn: { controller?.goOnWithoutDevice(move) }
            )
        }
        .onChange(of: screen.actId) { [actId = screen.actId] _ in
            if actId == SdkSidecarStorageMoveActGoOnWithout {
                // what became of it stands on the page
                isLostAsked = false
            }
        }
        .onChange(of: screen.move.flatMap(StorageMoveWords.waits)) { waits in
            if let waits {
                KitAnnouncement.say(waits)
            }
        }
    }

    /// What helps with what the move waits for.
    private func help(_ move: StorageMoveScreen.Move) -> (action: KitAction, actId: String?)? {
        guard move.stepId == SdkSidecarStorageMoveStepMoving else { return nil }
        switch move.waitsForId {
        case SdkSidecarStorageMoveWaitsForUnmetered where move.canUseMobileData:
            return (
                KitAction(label: sidecarText("storage_move_use_mobile_data"), isEnabled: isIdle) {
                    controller?.useMobileData(move)
                },
                SdkSidecarStorageMoveActMobileData
            )
        case SdkSidecarStorageMoveWaitsForCredit:
            return (KitAction(label: sidecarText("compute_add_credit"), run: onCredit), nil)
        default:
            return nil
        }
    }

    /// The device that did the moving hasn't been heard from for a day.
    @ViewBuilder
    private func lost(_ move: StorageMoveScreen.Move) -> some View {
        if let blocked = StorageMoveWords.blocked(move) {
            KitPageNote(blocked)
        } else {
            KitSection {
                KitButton(
                    action: KitAction(label: sidecarText("storage_move_lost_go_on"), isEnabled: isIdle) {
                        isLostAsked = true
                    },
                    weight: .text
                )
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
            state(move)
        }
    }

    @ViewBuilder
    private func state(_ move: StorageMoveScreen.Move) -> some View {
        let progress = KitRules.progress(done: move.movedByteCount, failed: 0, total: move.byteCount)
        let moved = StorageMoveWords.moved(move)
        let isWaiting = move.isAway || !move.waitsForId.isEmpty
        switch move.stepId {
        case SdkSidecarStorageMoveStepNew, SdkSidecarStorageMoveStepReview, SdkSidecarStorageMoveStepClash,
             SdkSidecarStorageMoveStepSettings:
            KitGroup { KitFacts(facts: StorageMoveWords.facts(move)) }
        case SdkSidecarStorageMoveStepAccount:
            // it takes about a minute, and nobody can say how far it is
            KitProgressLines(
                dot: isWaiting ? .waiting : .working, words: sidecarText("storage_move_account"),
                activity: StorageMoveWords.activity(move)
            )
        case SdkSidecarStorageMoveStepUnpaid:
            KitProgressLines(dot: .good, words: StorageMoveWords.unpaid(move))
        case SdkSidecarStorageMoveStepMoving, SdkSidecarStorageMoveStepLost:
            KitProgressLines(
                progress: progress, dot: isWaiting ? .waiting : .working, words: moved,
                activity: StorageMoveWords.activity(move)
            )
        case SdkSidecarStorageMoveStepFailed:
            KitProgressLines(progress: progress, dot: .failed, words: moved, activity: StorageMoveWords.failed(move))
        case SdkSidecarStorageMoveStepDone:
            KitProgressLines(dot: .good, words: StorageMoveWords.done(move))
        default:
            // paused, or a step that this build doesn't know
            KitProgressLines(progress: progress, dot: .idle, words: moved, activity: sidecarText("burner_paused"))
        }
    }

    private func places(_ move: StorageMoveScreen.Move) -> some View {
        KitSection(title: sidecarText("storage_move_where")) {
            KitGroup {
                ForEach(move.places) { place in
                    KitRow(
                        title: StorageMoveWords.place(place),
                        end: .choice(isChosen: place.id == placeKey(of: move)),
                        isEnabled: isIdle,
                        isWhole: true,
                        action: { chosenPlace = (move.key, place.id) }
                    )
                }
            }
        }
    }

    /// Where it goes: what the person chose, else the one place there is; ""
    /// for not chosen yet.
    private func placeKey(of move: StorageMoveScreen.Move) -> String {
        if let chosenPlace, chosenPlace.moveKey == move.key,
           move.places.contains(where: { $0.id == chosenPlace.placeKey }) {
            return chosenPlace.placeKey
        }
        return move.to?.id ?? (move.places.count == 1 ? move.places[0].id : "")
    }

    private func answer(to clash: StorageMoveScreen.Clash) -> String {
        chosenAnswer.flatMap { $0.clashVersion == clash.version ? $0.choiceId : nil } ?? ""
    }

    /// The one act of the step it is at.
    private var foot: (action: KitAction, weight: KitWeight)? {
        guard let move = screen.move else { return nil }
        if let clash = screen.clash {
            let choiceId = answer(to: clash)
            return (
                KitAction(label: String(localized: "Continue"), isEnabled: !choiceId.isEmpty && isIdle) {
                    controller?.answer(clash, choiceId: choiceId)
                },
                .primary
            )
        }
        if move.stepId == SdkSidecarStorageMoveStepUnpaid {
            return (KitAction(label: sidecarText("storage_move_unpaid_action"), run: onPay), .primary)
        }
        guard StorageMoveWords.knownStepIds.contains(move.stepId) else { return nil }
        if move.canStart {
            let placeKey = placeKey(of: move)
            return (
                KitAction(label: sidecarText("migration_bar_move"), isEnabled: (move.to != nil || !placeKey.isEmpty) && isIdle) {
                    controller?.start(move, to: placeKey)
                },
                .primary
            )
        }
        if move.canResume {
            let isFailed = move.stepId == SdkSidecarStorageMoveStepFailed
            return (
                KitAction(
                    label: isFailed ? String(localized: "Try again") : sidecarText("templates_resume"), isEnabled: isIdle
                ) { controller?.resume(move) },
                .primary
            )
        }
        if move.canPause {
            return (KitAction(label: sidecarText("storage_move_pause"), isEnabled: isIdle) { controller?.pause(move) }, .secondary)
        }
        return nil
    }
}
