//
//  BotApprovalCard.swift
//  URnetwork
//
//  What an agent asks the person to approve, with the decisions this device
//  may make: beside a run (DESIGN-UI T1) and at the head of the agents' feed
//  (T5). The act is shown whole, as the decision signs it, and never cut, with
//  where its content came from beside the decision.
//

import SwiftUI
import URnetworkSdk

struct BotApprovalCard: View {
    let approval: BotApprovalsScreen.Approval
    let controller: BotApprovalsController?

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            KitAttention(
                title: sidecarText("bot_agents_needs_approval"),
                message: approval.isTainted ? sidecarText("private_outside") : nil,
                command: approval.text,
                actions: approval.canApprove ? [approve] : approval.canDeny ? [deny] : [],
                refuse: approval.canApprove && approval.canDeny ? deny : nil
            )
            if let line {
                KitNote(text: line)
                    .onAppear { KitAnnouncement.say(line) }
                    .onChange(of: line) { KitAnnouncement.say($0) }
            }
        }
    }

    private var canDecide: Bool { !approval.isDeciding && controller != nil }

    private var deny: KitAction {
        KitAction(label: sidecarText("bot_run_deny"), isEnabled: canDecide) { controller?.deny(approval) }
    }

    private var approve: KitAction {
        KitAction(label: sidecarText("bot_run_approve"), isEnabled: canDecide, needsAll: true) {
            controller?.approve(approval)
        }
    }

    private var elsewhere: String {
        BotApprovalWords.elsewhere(approval.devices, hasMore: approval.hasMoreDevices)
    }

    /// Who may decide it where this device may not, or what came of the last
    /// decision.
    private var line: String? {
        switch approval.outcomeId {
        case "":
            return approval.canApprove || approval.canDeny ? nil : elsewhere
        case SdkSidecarApprovalsOutcomeChanged, SdkSidecarApprovalsOutcomeUnknown:
            return sidecarText("settings_approvals_changed")
        case SdkSidecarApprovalsOutcomePresence:
            return sidecarText("settings_approvals_presence")
        case SdkSidecarApprovalsOutcomeNotHere:
            return elsewhere
        case SdkSidecarApprovalsOutcomeRefused:
            return approval.outcomeText.isEmpty ? sidecarText("something_went_wrong") : approval.outcomeText
        default:
            return sidecarText("settings_approvals_recorded")
        }
    }
}

/// Where an approval that this device may not decide can be.
enum BotApprovalWords {
    static func elsewhere(_ devices: [String], hasMore: Bool) -> String {
        let names = devices.map(sidecarName)
        switch names.count {
        case 0: return sidecarText("bot_run_request_elsewhere")
        case 1: return sidecarText("bot_run_answer_on_one", names[0])
        case _ where hasMore: return sidecarText("bot_run_answer_on_more", names[0], names[1])
        case 2: return sidecarText("bot_run_answer_on_two", names[0], names[1])
        default: return sidecarText("bot_run_answer_on_three", names[0], names[1], names[2])
        }
    }
}

/// An approval that this device may not decide: what is asked, whole, and
/// where to decide. One that is cut says so.
struct BotApprovalElsewhere: View {
    let approval: BotThreadApproval

    var body: some View {
        KitAttention(
            title: sidecarText("bot_run_approval_title"),
            message: [
                approval.isTainted ? sidecarText("private_outside") : nil,
                approval.isParked ? sidecarText("bot_run_carries_on") : nil,
                BotApprovalWords.elsewhere(approval.devices, hasMore: approval.hasMoreDevices),
                approval.isShortened ? sidecarText("bot_run_approval_cut") : nil,
            ].compactMap { $0 }.joined(separator: "\n\n"),
            command: approval.text,
            actions: []
        )
    }
}
