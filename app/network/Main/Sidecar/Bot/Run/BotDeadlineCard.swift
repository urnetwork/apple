//
//  BotDeadlineCard.swift
//  URnetwork
//
//  The run's deadline over its transcript (DESIGN-UI T1, T33): where the first
//  pass stands, when it is due, and more time and Stop now in view.
//

import SwiftUI
import URnetworkSdk

struct BotDeadlineCard: View {
    let deadline: BotDeadlineScreen
    let card: BotDeadlineScreen.Card
    let controller: BotDeadlineController?
    /// no room for the actions under the time: they are in the row's menu, but
    /// for a first pass that waits for the person's word
    var isFolded = false
    /// a phone on its side has the width for the actions beside the time, and
    /// no height for them under it
    let isBeside: Bool
    let onOpen: () -> Void
    /// asks for another time
    let onChange: () -> Void

    private static let shortMinutes = 15
    private static let longMinutes = 60

    var body: some View {
        let actions = actions
        let isInMenu = isFolded && !card.canReview && !actions.isEmpty
        VStack(alignment: .leading, spacing: KitSpace.s) {
            KitGroup {
                if isInMenu {
                    time(end: isIdle ? .menu(actions, label: sidecarText("bot_deadline_extend")) : .busy)
                } else if isBeside && !actions.isEmpty {
                    HStack(spacing: 0) {
                        time(end: isIdle ? .go() : .busy)
                        self.decide(actions)
                            .fixedSize()
                    }
                } else {
                    time(end: isIdle ? .go() : .busy)
                    if !actions.isEmpty {
                        decide(actions)
                    }
                }
            }
            if !deadline.failedActId.isEmpty {
                BotNotTaken(reasonId: deadline.failedReasonId.isEmpty ? "failed" : deadline.failedReasonId)
            }
        }
    }

    private var isIdle: Bool { deadline.actId.isEmpty }

    private func time(end: KitEnd) -> some View {
        KitRow(
            title: BotDeadlineWords.title(card),
            supporting: BotDeadlineWords.facts(card),
            end: end,
            action: onOpen
        )
    }

    private func decide(_ actions: [KitAction]) -> some View {
        KitActions(actions: actions, menuLabel: sidecarText("bot_deadline_extend"), lead: .text)
            .padding(.horizontal, KitSpace.s)
            .padding(.bottom, KitSpace.xs)
    }

    private var actions: [KitAction] {
        let isEnabled = isIdle && controller != nil
        func act(_ label: String, isDanger: Bool = false, _ run: @escaping (BotDeadlineController) -> Void) -> KitAction {
            KitAction(label: label, isDanger: isDanger, isEnabled: isEnabled) {
                if let controller {
                    run(controller)
                }
            }
        }
        var actions: [KitAction] = []
        if card.canReview {
            actions.append(act(sidecarText("bot_deadline_reviewed")) { $0.review(card) })
        }
        if card.canExtend {
            actions.append(act(BotRunWords.more(minutes: Self.shortMinutes)) { $0.extend(card, minutes: Self.shortMinutes) })
        }
        if card.canStop {
            actions.append(act(sidecarText("bot_deadline_stop"), isDanger: true) { $0.stopRun(card) })
        }
        if card.canExtend {
            actions.append(act(BotRunWords.more(minutes: Self.longMinutes)) { $0.extend(card, minutes: Self.longMinutes) })
        }
        if card.canChangeDue {
            actions.append(act(String(localized: "Change")) { _ in onChange() })
            if card.dueAt != nil {
                actions.append(act(sidecarText("bot_deadline_none")) { $0.removeDue(card) })
            }
        }
        return actions
    }
}

/// A run without a deadline says what it understood by its goal alone, which
/// opens the whole (T33).
struct BotIntentRow: View {
    let intent: BotDeadlineScreen.Intent
    var isShort = false
    let onOpen: () -> Void

    var body: some View {
        KitGroup {
            KitRow(
                title: sidecarText("plan_understood"),
                supporting: intent.goal.isEmpty ? intent.ask : intent.goal,
                end: .go(),
                supportingLines: isShort ? 1 : 2,
                action: onOpen
            )
        }
    }
}

enum BotDeadlineWords {
    static func title(_ card: BotDeadlineScreen.Card) -> String {
        if card.phaseId == SdkSidecarRunStopped {
            return sidecarText("bot_run_stopped")
        }
        if 0 < card.overdueMinutes {
            return sidecarText("bot_deadline_overdue", BotRunWords.wait(minutes: card.overdueMinutes))
        }
        if card.readyAt != nil {
            return sidecarText("bot_deadline_ready")
        }
        if card.isSkeletonWorking {
            return sidecarText("bot_deadline_skeleton")
        }
        if 0 < card.remainingMinutes {
            return sidecarText("bot_deadline_estimate", BotRunWords.wait(minutes: card.remainingMinutes))
        }
        return sidecarText("bot_deadline_first")
    }

    /// When it is due, when the first pass came, and how much of what it does
    /// now is done.
    static func facts(_ card: BotDeadlineScreen.Card) -> String? {
        var part: String?
        if card.readyAt != nil {
            if 0 < card.laterCount {
                part = sidecarText("bot_deadline_later") + " "
                    + sidecarText("bot_work_of", card.laterKeptCount, card.laterCount)
            }
        } else if 0 < card.firstCount {
            part = sidecarText("bot_work_of", card.firstCheckedCount, card.firstCount)
        }
        return KitRules.facts([
            card.readyAt != nil && card.dueAt == nil ? nil : due(card),
            card.readyAt.map { sidecarText("bot_deadline_delivered", BotRunWords.clock($0)) },
            part,
        ])
    }

    /// When the run is due and who said so: the person, or the agent's own
    /// proposal.
    static func due(_ card: BotDeadlineScreen.Card) -> String {
        guard let dueAt = card.dueAt else { return sidecarText("bot_deadline_none") }
        let from: String?
        switch card.dueFromId {
        case SdkSidecarRunDuePerson: from = sidecarText("bot_agents_you")
        case SdkSidecarRunDueProposal: from = sidecarText("plan_agent_proposal")
        case SdkSidecarRunDueDefault: from = sidecarText("bot_deadline_default")
        case SdkSidecarRunDueProgram: from = sidecarText("bot_agent_program")
        case SdkSidecarRunDueParent: from = sidecarText("bot_deadline_parent")
        case SdkSidecarRunDueSpec: from = sidecarText("bot_deadline_spec")
        default: from = nil
        }
        return KitRules.facts([sidecarText("bot_deadline_due", BotRunWords.clock(dueAt)), from]) ?? ""
    }

    static func pass(_ kindId: String) -> String {
        switch kindId {
        case SdkSidecarRunResultFirstPass: return sidecarText("bot_deadline_first")
        case SdkSidecarRunResultNotKept: return sidecarText("bot_deadline_tried")
        default: return sidecarText("bot_deadline_later")
        }
    }
}
