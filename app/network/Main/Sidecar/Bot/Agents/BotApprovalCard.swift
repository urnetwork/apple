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
    @EnvironmentObject private var themeManager: ThemeManager

    let approval: BotApprovalsScreen.Approval
    let controller: BotApprovalsController?

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            KitAttentionCard(
                title: sidecarText("bot_agents_needs_approval"),
                request: AnyHashable([approval.isTainted.description] + (approval.request?.asked ?? []))
            ) {
                if approval.isTainted {
                    Text(verbatim: sidecarText("private_outside"))
                        .font(themeManager.currentTheme.kitDetailFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                }
                if let request = approval.request {
                    ApprovalRequest(approval: request)
                    ApprovalFileRows(approval: request)
                }
            } acts: {
                if approval.request?.isRetired == true {
                    KitNote(text: sidecarText("approval_retired"), tone: .caution)
                        .padding(.horizontal, -KitSpace.edge)
                }
                if let request = approval.request, !(request.reasons + request.instead).isEmpty {
                    // the margin that they bring is the card's already
                    VStack(alignment: .leading, spacing: KitSpace.s) {
                        ApprovalNotes(notes: request.reasons, tone: .caution)
                        // what helps where this device takes no yes
                        ApprovalNotes(notes: request.instead)
                    }
                    .padding(.horizontal, -KitSpace.edge)
                }
                if approval.offersApprove, let code = approval.request?.unlockCode, !code.isEmpty {
                    KitNote(text: UnlockWords.code(code))
                        .padding(.horizontal, -KitSpace.edge)
                }
                if approval.offersApprove && approval.mailSession {
                    KitDecision(refuse: approve, accept: sendForSession)
                    if approval.canDeny { KitButton(action: deny) }
                } else if approval.offersApprove && approval.canDeny {
                    KitDecision(refuse: deny, accept: approve)
                } else if approval.offersApprove {
                    KitButton(action: approve)
                } else if approval.canDeny {
                    KitButton(action: deny)
                }
            }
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
        let label = approval.mailSession ? sidecarText("approval_mail_send_one") : sidecarText("bot_run_approve")
        return KitAction(label: label, isEnabled: canDecide && approval.canApprove, needsAll: true) {
            controller?.approve(approval)
        }
    }

    private var sendForSession: KitAction {
        KitAction(label: sidecarText("burner_send"), isEnabled: canDecide && approval.canApprove, needsAll: true) {
            controller?.sendForSession(approval)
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
            if let request = approval.request, !(request.reasons + request.instead).isEmpty {
                return nil
            }
            if approval.offersApprove || approval.canDeny {
                return nil
            }
            return BotApprovalWords.elsewhere(
                approval.devices, hasMore: approval.hasMoreDevices, whyId: approval.request?.elsewhereId ?? ""
            )
        case SdkSidecarApprovalsOutcomeChanged, SdkSidecarApprovalsOutcomeUnknown:
            return sidecarText("settings_approvals_changed")
        case SdkSidecarApprovalsOutcomePresence:
            return PresenceWords.text(approval.outcomePresenceId) ?? sidecarText("settings_approvals_presence")
        case SdkSidecarApprovalsOutcomeUnlock:
            return UnlockWords.outcome(approval.outcomeUnlockId)
        case SdkSidecarApprovalsOutcomeNotHere:
            return elsewhere
        case SdkSidecarApprovalsOutcomeRefused:
            return StorageWords.notReady(approval.outcomeReasonId, deviceName: "")
                ?? (approval.outcomeText.isEmpty ? sidecarText("something_went_wrong") : approval.outcomeText)
        default:
            return BotApprovalWords.outcome(approval.outcomeId)
        }
    }
}

/// Where an approval that this device may not decide can be.
enum BotApprovalWords {
    /// What came of a decision that this device made. Only one that was recorded
    /// says so: of an outcome that this build doesn't know, nobody can.
    static func outcome(_ id: String) -> String {
        switch id {
        case SdkSidecarApprovalsOutcomeDone: return sidecarText("settings_approvals_recorded")
        case SdkSidecarApprovalsOutcomeCosign: return sidecarText("approval_outcome_cosign")
        case SdkSidecarApprovalsOutcomeEnded: return sidecarText("approval_outcome_ended")
        // the list says so of it until the answer is out
        case SdkSidecarApprovalsOutcomeUnsent: return sidecarText("bot_run_approval_unsent")
        case SdkSidecarApprovalsOutcomeFiles: return sidecarText("approval_files_first")
        default: return sidecarText("approval_outcome_unknown")
        }
    }

    /// With why this device can't sign the answer, an SdkSidecarPresenceKey*.
    /// That says to use another device, so that one is named only where it is
    /// known.
    static func elsewhere(_ devices: [String], hasMore: Bool, whyId: String) -> String {
        guard let why = PresenceWords.elsewhere(whyId) else { return elsewhere(devices, hasMore: hasMore) }
        return devices.isEmpty ? why : why + "\n" + elsewhere(devices, hasMore: hasMore)
    }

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

/// An approval that this device may not decide: what is asked, whole, and why
/// or where to decide. One that is cut says so.
struct BotApprovalElsewhere: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let approval: BotThreadApproval

    var body: some View {
        KitAttentionCard(
            title: sidecarText("bot_run_approval_title"),
            request: AnyHashable([approval.isTainted.description] + approval.request.asked)
        ) {
            let about = [
                approval.isTainted ? sidecarText("private_outside") : nil,
                approval.isParked ? sidecarText("bot_run_carries_on") : nil,
                approval.isUnsent ? sidecarText("bot_run_approval_unsent") : nil,
                approval.request.reasons.isEmpty && !approval.isUnsent
                    ? BotApprovalWords.elsewhere(approval.devices, hasMore: approval.hasMoreDevices) : nil,
            ].compactMap { $0 }
            if !about.isEmpty {
                Text(verbatim: about.joined(separator: "\n\n"))
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
            }
            ApprovalRequest(approval: approval.request, isCut: approval.isShortened)
            if !approval.request.reasons.isEmpty {
                // the margin that they bring is the card's already
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    ApprovalNotes(notes: approval.request.reasons, tone: .caution)
                }
                .padding(.horizontal, -KitSpace.edge)
            }
        } acts: {
        }
    }
}
