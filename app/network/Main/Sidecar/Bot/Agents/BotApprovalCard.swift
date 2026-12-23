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
                actions: actions,
                leadIndex: approval.canApprove && approval.canDeny ? 1 : 0
            )
            if let line {
                KitNote(text: line)
                    .onAppear { KitAnnouncement.say(line) }
                    .onChange(of: line) { KitAnnouncement.say($0) }
            }
        }
    }

    /// Deny first, as on the approval's own page.
    private var actions: [KitAction] {
        let isEnabled = !approval.isDeciding && controller != nil
        var actions: [KitAction] = []
        if approval.canDeny {
            actions.append(KitAction(label: sidecarText("bot_run_deny"), isEnabled: isEnabled) {
                controller?.deny(approval)
            })
        }
        if approval.canApprove {
            actions.append(KitAction(label: sidecarText("bot_run_approve"), isEnabled: isEnabled) {
                controller?.approve(approval)
            })
        }
        return actions
    }

    /// Who may decide it where this device may not, or what came of the last
    /// decision.
    private var line: String? {
        switch approval.outcomeId {
        case "":
            return approval.canApprove || approval.canDeny ? nil : sidecarText("bot_run_approval_elsewhere")
        case SdkSidecarApprovalsOutcomeChanged, SdkSidecarApprovalsOutcomeUnknown:
            return sidecarText("settings_approvals_changed")
        case SdkSidecarApprovalsOutcomePresence:
            return sidecarText("settings_approvals_presence")
        case SdkSidecarApprovalsOutcomeNotHere:
            return sidecarText("bot_run_approval_elsewhere")
        case SdkSidecarApprovalsOutcomeRefused:
            return approval.outcomeText.isEmpty ? sidecarText("something_went_wrong") : approval.outcomeText
        default:
            return sidecarText("settings_approvals_recorded")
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
                sidecarText("bot_run_approval_elsewhere"),
                approval.isShortened ? sidecarText("bot_run_approval_cut") : nil,
            ].compactMap { $0 }.joined(separator: "\n\n"),
            command: approval.text,
            actions: []
        )
    }
}
