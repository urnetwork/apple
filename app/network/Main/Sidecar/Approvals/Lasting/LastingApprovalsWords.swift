//
//  LastingApprovalsWords.swift
//  URnetwork
//
//  What the ids of the lasting approvals say (owner decision 1277).
//

import Foundation
import URnetworkSdk

enum LastingApprovalsWords {
    typealias Approval = LastingApprovalsScreen.Approval

    /// The kinds that have words of their own. A template is named by the act
    /// it repeats.
    static let kindWordsIds: [String: String] = [
        SdkSidecarStandingKindProgramShare: "approval_act_program_share",
        SdkSidecarStandingKindProgramSchedule: "approval_act_program_schedule",
        SdkSidecarStandingKindRepository: "approval_act_git_repository_use",
        SdkSidecarStandingKindAlwaysFinish: "agent_prefs_standing",
        SdkSidecarStandingKindListen: "approval_act_listen",
        SdkSidecarStandingKindPublish: "approval_act_publish",
        SdkSidecarStandingKindForward: "approval_act_forward",
        SdkSidecarStandingKindRoute: "approvals_lasting_route",
        SdkSidecarStandingKindDevice: "approvals_lasting_shell",
        SdkSidecarStandingKindNetwork: "approval_act_share",
        SdkSidecarStandingKindAccess: "approval_act_access_request",
        SdkSidecarStandingKindExpose: "approval_act_expose",
        SdkSidecarStandingKindEgress: "approval_act_egress_change",
        SdkSidecarStandingKindGroupAddress: "approval_act_alias_create",
        SdkSidecarStandingKindSpendingLimit: "approval_act_compute_budget_raise",
        SdkSidecarStandingKindMailServer: "approval_act_mail_tls_unauthenticated",
        SdkSidecarStandingKindAssistant: "approval_act_assistant_use",
    ]

    /// What was approved, in a few words. A kind that this version doesn't
    /// know is some access.
    static func title(_ approval: Approval) -> String {
        if approval.kindId == SdkSidecarStandingKindTemplate {
            return PendingApprovalWords.title(kindId: SdkSidecarApprovalKindRequest, actionId: approval.actionId)
        }
        return sidecarText(kindWordsIds[approval.kindId] ?? "approval_act_access_request")
    }

    /// The name of a template's act that this version has no words for.
    static func unnamedAct(_ approval: Approval) -> String? {
        guard approval.kindId == SdkSidecarStandingKindTemplate else { return nil }
        return PendingApprovalWords.unnamedAct(kindId: SdkSidecarApprovalKindRequest, actionId: approval.actionId)
    }

    /// What it is for, as somebody else named it: text, never a link. Nil
    /// where nothing on record says so.
    static func name(_ approval: Approval) -> String? {
        guard !approval.name.isEmpty else { return nil }
        switch approval.kindId {
        case SdkSidecarStandingKindProgramShare, SdkSidecarStandingKindProgramSchedule,
             SdkSidecarStandingKindAssistant:
            return sidecarName(approval.name)
        default:
            // a host, a repository, a socket, a port, an address, a domain, an amount
            return sidecarAddress(approval.name)
        }
    }

    /// How a device reaches the internet by it, or whose spending limit it is
    /// and for how long that counts. Nil for every other kind, and nothing of a
    /// value that this version doesn't know.
    static func setting(_ approval: Approval) -> String? {
        switch approval.kindId {
        case SdkSidecarStandingKindEgress:
            switch approval.egressModeId {
            case SdkSidecarStandingEgressExits: return sidecarText("approval_word_internet_chosen")
            case SdkSidecarStandingEgressNone: return sidecarText("approval_word_internet_none")
            default: return nil
            }
        case SdkSidecarStandingKindSpendingLimit:
            var period: String?
            switch approval.periodId {
            case SdkSidecarStandingPeriodDay: period = sidecarText("approval_word_per_day")
            case SdkSidecarStandingPeriodMonth: period = sidecarText("approval_word_per_month")
            default: break
            }
            return KitRules.facts([period, approval.forAgentName.isEmpty ? nil : sidecarName(approval.forAgentName)])
        default:
            return nil
        }
    }

    static func host(_ approval: Approval) -> String? {
        approval.hostName.isEmpty ? nil : sidecarAddress(approval.hostName)
    }

    /// The computer it was given for, or the one that access goes to.
    static func device(_ approval: Approval) -> String? {
        let name = approval.targetDeviceName.isEmpty ? approval.deviceName : approval.targetDeviceName
        return name.isEmpty ? nil : sidecarText("approvals_lasting_for", sidecarName(name))
    }

    static func uses(_ approval: Approval) -> String? {
        approval.useCount == 0
            ? nil : sidecarText("approvals_lasting_uses", Int(approval.useLeftCount), Int(approval.useCount))
    }

    static func end(_ approval: Approval) -> String {
        guard let expiresAt = approval.expiresAt else { return sidecarText("approvals_lasting_no_end") }
        return sidecarText("bot_thr_until", date(expiresAt))
    }

    /// Where and when the yes was given; or that nobody asked, where the
    /// person set it up.
    static func approved(_ approval: Approval) -> String {
        guard let approvedAt = approval.approvedAt else { return sidecarText("approvals_lasting_no_record") }
        var place: String?
        if !approval.approvedOnName.isEmpty {
            place = sidecarText(
                approval.isOwnKey ? "approvals_lasting_own_key" : "approvals_lasting_on",
                sidecarName(approval.approvedOnName)
            )
        }
        return KitRules.facts([place, date(approvedAt)]) ?? ""
    }

    /// Its line in the list: what it is for, on which computer, and until when.
    static func facts(_ approval: Approval) -> String? {
        KitRules.facts([
            unnamedAct(approval), name(approval), setting(approval), host(approval), device(approval), uses(approval),
            end(approval),
        ])
    }

    static func ended(_ ended: LastingApprovalsScreen.Ended) -> String? {
        let approval = ended.approval
        let when = ended.endedAt.map(date)
        let place = ended.endedOnName.isEmpty
            ? when : when.map { sidecarText("approvals_lasting_ended_on", sidecarName(ended.endedOnName), $0) }
        return KitRules.facts([
            unnamedAct(approval), name(approval), setting(approval), host(approval), device(approval), place,
        ])
    }

    /// What it is and what it is for, as the question before a Take back and
    /// what came of one name it.
    static func what(_ approval: Approval) -> String {
        KitRules.facts([
            title(approval), unnamedAct(approval), name(approval), setting(approval), host(approval), device(approval),
        ]) ?? ""
    }

    /// Why there is no Take back here.
    static func blocked(_ approval: Approval) -> String {
        if approval.blockedId == SdkSidecarStandingBlockedElsewhere, !approval.endsOnName.isEmpty {
            return sidecarText("approvals_lasting_elsewhere", sidecarName(approval.endsOnName))
        }
        switch approval.blockedId {
        case SdkSidecarStandingBlockedAdmin: return sidecarText("approvals_lasting_admin")
        case SdkSidecarStandingBlockedApprover: return sidecarText("approvals_lasting_approver")
        default: return sidecarText("approvals_lasting_device")
        }
    }

    /// What came of a Take back of `approval`, by the sdk's id.
    static func outcome(_ id: String, of approval: Approval?) -> String {
        let isBlock = id == SdkSidecarStandingOutcomeElsewhere || id == SdkSidecarStandingOutcomeDevice
        if isBlock, let approval, !approval.blockedId.isEmpty {
            return blocked(approval)
        }
        return sidecarText(outcomeWordsId(id))
    }

    /// One that this version doesn't know took nothing back that it can say.
    static func outcomeWordsId(_ id: String) -> String {
        switch id {
        case SdkSidecarStandingOutcomeDone: return "approvals_lasting_done"
        case SdkSidecarStandingOutcomeDoneUntold: return "approvals_lasting_done_untold"
        case SdkSidecarStandingOutcomeGone: return "approvals_lasting_gone"
        case SdkSidecarStandingOutcomeUnread: return "approvals_lasting_unread"
        case SdkSidecarStandingOutcomeOffline: return "bot_thr_offline"
        case SdkSidecarStandingOutcomeNotConfirmed: return "approvals_lasting_not_confirmed"
        case SdkSidecarStandingOutcomeNoKey: return "other_device_no_key_here"
        case SdkSidecarStandingOutcomeUnsure: return "approvals_lasting_unsure"
        // it stands until the person says yes to one more request
        case SdkSidecarStandingOutcomeAsks: return "approvals_lasting_asks"
        case SdkSidecarViewUpdateRequired: return "ur_older_than_app"
        default: return "approvals_lasting_still"
        }
    }

    /// The question before Take back.
    static func ask(_ approval: Approval) -> String {
        approval.kindId == SdkSidecarStandingKindAssistant
            ? sidecarText("assistants_remove_ask", sidecarName(approval.name)) : sidecarText("approvals_lasting_ask")
    }

    /// What the person agrees to with Take back: what changes, and what stays.
    static func consequence(_ approval: Approval) -> String {
        switch approval.kindId {
        case SdkSidecarStandingKindProgramShare:
            // the device that answers the link stops, not the program
            let host = approval.hostName.isEmpty ? approval.deviceName : approval.hostName
            return host.isEmpty
                ? sidecarText("approvals_lasting_ask_body") : sidecarText("programs_revoke_body", sidecarAddress(host))
        case SdkSidecarStandingKindProgramSchedule:
            return sidecarText("programs_unschedule_body")
        case SdkSidecarStandingKindRepository:
            return sidecarText("git_repository_remove_note") + "\n" + sidecarText("git_repository_remove_copies")
        case SdkSidecarStandingKindAlwaysFinish, SdkSidecarStandingKindTemplate:
            return sidecarText("approvals_lasting_ask_body")
        case SdkSidecarStandingKindNetwork:
            return sidecarText("approvals_lasting_ask_network")
        case SdkSidecarStandingKindExpose:
            return sidecarText("approvals_lasting_ask_expose")
        case SdkSidecarStandingKindEgress:
            return sidecarText("approvals_lasting_ask_egress")
        case SdkSidecarStandingKindGroupAddress:
            return sidecarText("approvals_lasting_ask_address")
        case SdkSidecarStandingKindSpendingLimit:
            return sidecarText("approvals_lasting_ask_limit")
        case SdkSidecarStandingKindMailServer:
            return sidecarText("approvals_lasting_ask_mail_server")
        case SdkSidecarStandingKindAssistant:
            return sidecarText("assistants_remove_body")
        default:
            let device = approval.deviceName.isEmpty ? approval.targetDeviceName : approval.deviceName
            return device.isEmpty
                ? sidecarText("approvals_lasting_ask_body") : sidecarText("approvals_lasting_ask_access", sidecarName(device))
        }
    }

    static func group(_ id: String) -> String {
        switch id {
        case SdkSidecarStandingGroupAssistants: return sidecarText("assistants_title")
        case SdkSidecarStandingGroupPrograms: return sidecarText("bot_programs_title")
        case SdkSidecarStandingGroupRepositories: return sidecarText("git_repositories")
        case SdkSidecarStandingGroupRepeated: return sidecarText("approvals_lasting_several")
        case SdkSidecarStandingGroupNetworks: return sidecarText("approvals_lasting_networks")
        default: return String(localized: "Devices")
        }
    }

    private static func date(_ at: Date) -> String {
        at.formatted(date: .abbreviated, time: .shortened)
    }
}
