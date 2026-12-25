//
//  BotAttachedCards.swift
//  URnetwork
//
//  The runs in other harnesses as the chat shows them (DESIGN-UI T19): each
//  prompt that waits for the person here, whole (T21), then a line for the
//  others.
//

import SwiftUI
import URnetworkSdk

struct BotAttachedCards: View {
    /// how many lines before it says how many more there are
    private static let most = 3

    let runs: [BotAttachedScreen.Run]
    let controller: BotAttachedController?
    /// opens the list, at the run of this id, "" for none
    let onOpen: (_ runId: String) -> Void

    var body: some View {
        let others = runs.filter { !$0.isAsking }
        ForEach(runs.filter(\.isAsking)) { BotAttachedAsk(run: $0, controller: controller) }
        if !others.isEmpty {
            KitGroup {
                ForEach(others.suffix(Self.most)) { run in
                    BotAttachedRow(run: run) { onOpen(run.id) }
                }
                if Self.most < others.count {
                    KitRow(title: sidecarText("bot_agents_show_all"), end: .go(runs.count.formatted())) { onOpen("") }
                }
            }
        }
    }
}

/// A harness's prompt as it shows it, for this once (T21). Deny is first, and
/// Allow is never a key's.
struct BotAttachedAsk: View {
    let run: BotAttachedScreen.Run
    let controller: BotAttachedController?

    var body: some View {
        if let prompt = run.prompt {
            let title = KitRules.facts([run.harness, prompt.deviceName, run.session]) ?? ""
            let canAnswer = prompt.canAnswer && controller != nil
            KitAttention(title: title, command: prompt.text, actions: [
                KitAction(label: String(localized: "Allow"), isEnabled: canAnswer, needsAll: true) {
                    controller?.answer(run, prompt, isAllowed: true)
                },
            ], refuse: KitAction(label: sidecarText("bot_run_deny"), isEnabled: canAnswer) {
                controller?.answer(run, prompt, isAllowed: false)
            })
            // another prompt of the same run is another card
            .id(prompt.id)
            .onAppear { KitAnnouncement.say(title) }
        }
    }
}

struct BotAttachedRow: View {
    let run: BotAttachedScreen.Run
    var isSelected = false
    let onOpen: () -> Void

    var body: some View {
        KitRow(
            title: run.task.isEmpty ? run.session : run.task,
            supporting: KitRules.facts([
                run.deviceName, run.harness, run.stateId == SdkSidecarAttachedWorking ? run.tool : nil,
            ]),
            end: .status(BotAttachedWords.dot(run), BotAttachedWords.state(run)),
            isSelected: isSelected,
            pill: ModelTierWords.pill(run.tierId),
            action: onOpen
        )
    }
}

enum BotAttachedWords {
    static func dot(_ run: BotAttachedScreen.Run) -> KitDot {
        if run.stateId == SdkSidecarAttachedFailed {
            return .failed
        }
        if run.stateId == SdkSidecarAttachedWaiting || run.isAway {
            return .caution
        }
        return run.stateId == SdkSidecarAttachedWorking ? .working : .idle
    }

    /// Where a run is, in a word.
    static func state(_ run: BotAttachedScreen.Run) -> String {
        switch run.stateId {
        case SdkSidecarAttachedQueued: return sidecarText("attached_queued")
        case SdkSidecarAttachedWorking: return sidecarText("bot_agent_status_working")
        case SdkSidecarAttachedWaiting: return sidecarText("bot_agent_status_waiting")
        case SdkSidecarAttachedFinished: return sidecarText("bot_work_step_done")
        case SdkSidecarAttachedFailed: return sidecarText("bot_run_tool_failed")
        case SdkSidecarAttachedStopped: return sidecarText("bot_run_stopped")
        default: return sidecarText("bot_agent_status_unknown")
        }
    }

    static func facts(_ run: BotAttachedScreen.Run) -> [KitFact] {
        let facts: [(String, String?, KitPill?)] = [
            (sidecarText("bot_agent_status"), KitRules.facts([state(run), run.hasEnded ? nil : run.tool]), nil),
            (sidecarText("bot_wait_holds_session"), KitRules.facts([run.session, run.project]), nil),
            (sidecarText("bot_agent_model"), KitRules.facts([run.model, run.effort]), ModelTierWords.pill(run.tierId)),
            (String(localized: "Sent"), run.sentAt.map { sidecarWhen($0) }, nil),
        ]
        return facts.compactMap { label, value, pill in
            guard let value, !value.isEmpty else { return nil }
            return KitFact(label: label, value: value, pill: pill)
        }
    }

    /// Why the run waits or ended as it did, and what can't be done from here.
    static func notes(_ run: BotAttachedScreen.Run) -> [String] {
        let isStuck = !run.hasEnded && !run.canStop && run.sendingId.isEmpty && run.failedId.isEmpty
        return [
            run.stateId == SdkSidecarAttachedQueued && 0 < run.position
                ? sidecarText("attached_position", run.position) : nil,
            run.isAway ? sidecarText("attached_away", sidecarName(run.deviceName)) : nil,
            run.startsAfterTurn && !run.hasEnded ? sidecarText("attached_turn") : nil,
            run.reason,
            run.stopReason,
            run.prompt.flatMap(prompt),
            run.failedId.isEmpty ? nil : failure(run.failedId),
            isStuck ? sidecarText("attached_no_stop") : nil,
        ].compactMap { $0 }.filter { !$0.isEmpty }
    }

    /// A prompt that is not to be answered here.
    private static func prompt(_ prompt: BotAttachedScreen.Prompt) -> String? {
        switch prompt.stateId {
        case SdkSidecarAttachedPromptAnswered: return sidecarText("bot_run_request_answered")
        case SdkSidecarAttachedPromptElsewhere: return sidecarText("bot_run_request_elsewhere")
        case SdkSidecarAttachedPromptThere: return sidecarText("attached_wait", sidecarName(prompt.deviceName))
        default: return nil
        }
    }

    /// Why something wasn't taken.
    static func failure(_ failedId: String) -> String {
        switch failedId {
        case SdkSidecarAttachedFailedOffline: return sidecarText("bot_thr_offline")
        case SdkSidecarAttachedFailedChanged: return sidecarText("bot_thr_changed")
        case SdkSidecarAttachedFailedUnsure: return sidecarText("attached_failed")
        default: return sidecarText("bot_thr_refused")
        }
    }

    /// The filters over a long list: each state that is in it.
    static func filters(_ screen: BotAttachedScreen) -> [KitOption<String>] {
        let counts: [(String, String, Int)] = [
            (SdkSidecarAttachedFilterWorking, sidecarText("bot_agent_status_working"), screen.workingCount),
            (SdkSidecarAttachedFilterQueued, sidecarText("attached_queued"), screen.queuedCount),
            (SdkSidecarAttachedFilterEnded, sidecarText("bot_work_step_done"), screen.endedCount),
        ]
        let needsYou = screen.needsYouCount <= 0 ? [] : [KitOption(
            id: SdkSidecarAttachedFilterNeedsYou, label: sidecarText("bot_work_needs_you", screen.needsYouCount)
        )]
        return needsYou + counts.filter { 0 < $0.2 }.map {
            KitOption(id: $0.0, label: sidecarText("bot_sessions_group_count", $0.1, $0.2))
        }
    }
}
