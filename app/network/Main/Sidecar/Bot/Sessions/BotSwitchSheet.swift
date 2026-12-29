//
//  BotSwitchSheet.swift
//  URnetwork
//
//  Going on here with a session that no one runs now (DESIGN-UI T10): where
//  it last ran and where it will, the model it goes on with, offered again
//  where the old one can't run here, and everything that comes over with it,
//  before the person agrees to exactly that plan.
//

import SwiftUI
import URnetworkSdk

/// What going on with a session opens over a page: the plan of the switch,
/// and at the end the agent that T1 takes, or the page of a session that
/// another harness has open.
struct BotSessionOpening: ViewModifier {
    @Environment(\.botOpenRemote) private var openRemote

    let screen: BotSessionsScreen?
    let controller: BotSessionsController?
    let onOpen: (String) -> Void

    func body(content: Content) -> some View {
        content
            .sidecarSheet(screen?.switching, id: \.key, onClose: { controller?.dismissSwitch() }) { switching in
                BotSwitchSheet(switching: switching, controller: controller)
            }
            .onChange(of: screen?.openAgentId ?? "") { agentId in
                guard !agentId.isEmpty else { return }
                controller?.openTaken()
                onOpen(agentId)
            }
            .onChange(of: screen?.joined) { joined in
                guard let joined else { return }
                controller?.leaveJoined()
                openRemote(joined)
            }
    }
}

struct BotSwitchSheet: View {
    @State private var isChoosingModel = false

    let switching: BotSessionsScreen.Switching
    let controller: BotSessionsController?

    private var isSending: Bool { switching.stateId == SdkSidecarSessionSwitchSending }
    private var isPlanning: Bool { switching.stateId == SdkSidecarSessionSwitchPlanning }

    var body: some View {
        KitSheet(heading: sidecarText(
            "bot_sessions_switch_title", BotSessionWords.name(switching.label, key: switching.key)
        ), request: BotSwitchWords.asked(switching)) {
            KitSection {
                switch switching.stateId {
                // with another model the plan that was read stays until the
                // next one is there: the end of what only loads is no end
                case SdkSidecarSessionSwitchFinding,
                     SdkSidecarSessionSwitchPlanning where !switching.hasPlan:
                    KitSkeleton(count: 3)
                case SdkSidecarSessionSwitchRefused where BotSwitchWords.isNotChecked(switching):
                    notChecked
                case SdkSidecarSessionSwitchRefused:
                    KitMessage(
                        text: BotSwitchWords.refusal(switching) ?? sidecarText("bot_sessions_switch_failed"),
                        isInCard: true
                    )
                default:
                    plan
                }
            }
        } foot: {
            let cancel = KitAction(label: String(localized: "Cancel"), isEnabled: !isSending) {
                controller?.dismissSwitch()
            }
            if let proceed = continueFromLastChecked {
                // the person's own press, never made for them
                KitButtonPair(secondary: cancel, primary: proceed)
            } else if switching.stateId == SdkSidecarSessionSwitchRefused {
                KitButton(action: cancel, isFullWidth: true)
            } else {
                KitButtonPair(secondary: cancel, primary: agree, isBusy: isSending)
            }
        }
        // once it was sent it is not put away before its answer
        .sheetWaits(isSending)
        .signedInSheet(isPresented: $isChoosingModel) {
            BotModelChoiceSheet(onCancel: { isChoosingModel = false }) { model in
                isChoosingModel = false
                controller?.chooseModel(model)
            }
        }
    }

    /// Waits until all that comes over was on the screen (decision 1156).
    var agree: KitAction {
        KitAction(
            label: sidecarText("bot_sessions_switch_action"), isEnabled: switching.canSwitch, needsAll: true
        ) { controller?.confirmSwitch(switching.plan) }
    }

    /// Nil but where it was refused and a part of it was checked.
    var continueFromLastChecked: KitAction? {
        guard switching.stateId == SdkSidecarSessionSwitchRefused, BotSwitchWords.isNotChecked(switching),
              !switching.isFromLastChecked, let at = switching.lastCheckedAt else { return nil }
        return KitAction(label: sidecarText("sessions_not_checked_start", BotSwitchWords.time(at))) {
            controller?.planFromLastChecked()
        }
    }

    private var notChecked: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            KitPlainText(text: sidecarText("sessions_not_checked_title"))
            ForEach(BotSwitchWords.notChecked(switching), id: \.self) { KitPlainNote(text: $0) }
        }
        .onAppear { KitAnnouncement.say(sidecarText("sessions_not_checked_title")) }
    }

    private var plan: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if switching.stateId == SdkSidecarSessionSwitchFailed {
                KitMessage(
                    text: BotSessionWords.refusal(switching.errorId) ?? sidecarText("bot_run_start_failed"),
                    isInCard: true
                )
            }
            if let from = BotSwitchWords.fromLastChecked(switching) {
                KitPlainNote(text: from)
            }
            KitGroup {
                KitFacts(facts: [
                    KitFact(
                        label: sidecarText("bot_sessions_switch_from"),
                        value: switching.isHere || switching.deviceName.isEmpty
                            ? BotSessionWords.unnamed(isHere: switching.isHere) : switching.deviceName
                    ),
                    KitFact(label: sidecarText("bot_sessions_switch_to"), value: sidecarText("bot_run_this_device")),
                ])
                KitRow(
                    title: sidecarText("bot_run_models_title"),
                    supporting: switching.model.isEmpty ? nil : switching.model,
                    end: isPlanning ? .busy : .go(),
                    isEnabled: !isSending && !isPlanning,
                    action: { isChoosingModel = true }
                )
            }
            ForEach(BotSwitchWords.lines(switching), id: \.self) { KitNote(text: $0) }
        }
    }
}

enum BotSwitchWords {
    /// Why it can't go on here, and on which device its agent is still at
    /// work.
    static func refusal(_ switching: BotSessionsScreen.Switching) -> String? {
        if switching.errorId == SdkSidecarSessionErrorLive, !switching.isHere, !switching.deviceName.isEmpty {
            return sidecarText("bot_sessions_switch_live_on", sidecarName(switching.deviceName))
        }
        return BotSessionWords.refusal(switching.errorId)
    }

    static func isNotChecked(_ switching: BotSessionsScreen.Switching) -> Bool {
        switching.errorId == SdkSidecarSessionErrorNotChecked
    }

    static func time(_ at: Date) -> String {
        at.formatted(date: .abbreviated, time: .shortened)
    }

    /// Why it can't go on from here, and from where a new session could.
    static func notChecked(_ switching: BotSessionsScreen.Switching) -> [String] {
        [
            sidecarText("sessions_not_checked_body", sidecarName(switching.notCheckedDeviceName)),
            switching.lastCheckedAt.map { sidecarText("sessions_not_checked_last", time($0)) }
                ?? sidecarText("sessions_not_checked_none"),
        ]
    }

    /// Over a plan that starts at the last checked part.
    static func fromLastChecked(_ switching: BotSessionsScreen.Switching) -> String? {
        guard switching.isFromLastChecked, let at = switching.lastCheckedAt else { return nil }
        return sidecarText("sessions_not_checked_last", time(at))
    }

    /// What Switch agrees to, nil while there is nothing to agree to. The model
    /// isn't among it: another one starts nothing again.
    static func asked(_ switching: BotSessionsScreen.Switching) -> AnyHashable? {
        guard switching.hasPlan, switching.stateId != SdkSidecarSessionSwitchRefused else { return nil }
        return AnyHashable(
            [switching.key, switching.isHere ? "" : switching.deviceName, fromLastChecked(switching) ?? ""]
                + lines(switching)
        )
    }

    /// What going on with it here means, and what comes over with it.
    static func lines(_ switching: BotSessionsScreen.Switching) -> [String] {
        [
            sidecarText("bot_sessions_switch_line"),
            switching.isOldModelHere
                ? nil : sidecarText("bot_sessions_switch_model_elsewhere", sidecarName(switching.oldModel)),
            switching.isTainted ? sidecarText("bot_sessions_switch_tainted") : nil,
            switching.isPrivate ? sidecarText("bot_sessions_switch_private") : nil,
            switching.isLimitedUse ? sidecarText("bot_sessions_switch_limited") : nil,
            switching.isCut ? sidecarText("bot_sessions_switch_cut") : nil,
        ].compactMap { $0 }
    }
}
