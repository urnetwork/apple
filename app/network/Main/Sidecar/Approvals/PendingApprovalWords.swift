//
//  PendingApprovalWords.swift
//  URnetwork
//
//  What the ids of an approval say. The sdk names each kind, act and line by
//  an id; the words are the app's.
//

import Foundation
import URnetworkSdk

enum PendingApprovalWords {
    /// the decisions, as a screen's decidingId names them
    static let approving = SdkSidecarDecisionApprove
    static let denying = SdkSidecarDecisionDeny
    static let revoking = SdkSidecarDecisionRevoke

    /// A line that says nothing to a person but which item it is.
    static func isForSupport(_ field: PendingApproval.Field) -> Bool {
        field.id == SdkSidecarApprovalFieldProposal
    }

    /// What an item is, in a few words: a request's act, or the kind of
    /// another.
    static func title(kindId: String, actionId: String) -> String {
        let words = kindId == SdkSidecarApprovalKindRequest ? act(actionId) : kind(kindId)
        return words ?? sidecarText("bot_run_approval_title")
    }

    /// The name of an act this build has no words for, nil for one it has.
    static func unnamedAct(kindId: String, actionId: String) -> String? {
        guard kindId == SdkSidecarApprovalKindRequest, !actionId.isEmpty, act(actionId) == nil else { return nil }
        return actionId
    }

    private static func kind(_ id: String) -> String? {
        switch id {
        case SdkSidecarApprovalKindAdmission: return sidecarText("settings_approval_admission")
        case SdkSidecarApprovalKindAdmissionAlarm: return sidecarText("approval_kind_admission_alarm")
        case SdkSidecarApprovalKindRecoveryWindow: return sidecarText("approval_kind_recovery_window")
        case SdkSidecarApprovalKindRecoveryRebind: return sidecarText("approval_kind_recovery_rebind")
        case SdkSidecarApprovalKindRecoveryUnseen: return sidecarText("approval_kind_recovery_unseen")
        case SdkSidecarApprovalKindAccessRequest: return sidecarText("approval_act_access_request")
        case SdkSidecarApprovalKindRevocationProposal: return sidecarText("approval_kind_revocation_proposal")
        case SdkSidecarApprovalKindAdmissionsNearCap: return sidecarText("approval_kind_admissions_near_cap")
        default: return nil
        }
    }

    /// Each act by record.proto's name for it, nil for one this build doesn't
    /// know.
    static func act(_ id: String) -> String? {
        switch id {
        case "publish": return sidecarText("approval_act_publish")
        case "listen": return sidecarText("approval_act_listen")
        case "forward": return sidecarText("approval_act_forward")
        case "expose": return sidecarText("approval_act_expose")
        case "egress_change": return sidecarText("approval_act_egress_change")
        case "invite": return sidecarText("approval_act_invite")
        case "share": return sidecarText("approval_act_share")
        case "alias_create": return sidecarText("approval_act_alias_create")
        case "alias_delete": return sidecarText("approval_act_alias_delete")
        case "agent_config_write": return sidecarText("approval_act_agent_config_write")
        case "agent_config_delete": return sidecarText("approval_act_agent_config_delete")
        case "dns_set": return sidecarText("approval_act_dns_set")
        case "dns_delete": return sidecarText("approval_act_dns_delete")
        case "mail_send": return sidecarText("approval_act_mail_send")
        case "access_request": return sidecarText("approval_act_access_request")
        case "payment": return sidecarText("approval_act_payment")
        case "restore": return sidecarText("approval_act_restore")
        case "mail_tls_unauthenticated": return sidecarText("approval_act_mail_tls_unauthenticated")
        case "enclave_create": return sidecarText("approval_act_enclave_create")
        case "enclave_egress_direct": return sidecarText("approval_act_enclave_egress_direct")
        case "compute_budget_raise": return sidecarText("approval_act_compute_budget_raise")
        case "enclave_delete": return sidecarText("approval_act_enclave_delete")
        case "fetch_unlisted_url": return sidecarText("approval_act_fetch_unlisted_url")
        case "tainted_send": return sidecarText("approval_act_tainted_send")
        case "calendar_write": return sidecarText("approval_act_calendar_write")
        case "service_write": return sidecarText("approval_act_service_write")
        case "support_send": return sidecarText("approval_act_support_send")
        case "program_share": return sidecarText("approval_act_program_share")
        case "program_schedule": return sidecarText("approval_act_program_schedule")
        case "mail_unsubscribe": return sidecarText("approval_act_mail_unsubscribe")
        case "delivery_review": return sidecarText("approval_act_delivery_review")
        case "threads_finish": return sidecarText("approval_act_threads_finish")
        default: return nil
        }
    }

    /// The label of a line. One this build doesn't know keeps its id.
    static func label(_ id: String) -> String {
        switch id {
        case SdkSidecarApprovalFieldName: return String(localized: "Name")
        case SdkSidecarApprovalFieldLink: return sidecarText("settings_calendar_link")
        case SdkSidecarApprovalFieldHost: return sidecarText("bot_agent_host")
        case SdkSidecarApprovalFieldAccount: return String(localized: "Account")
        case SdkSidecarApprovalFieldAudience: return sidecarText("settings_calendar_audience")
        case SdkSidecarApprovalFieldEventId: return sidecarText("settings_calendar_event_id")
        case SdkSidecarApprovalFieldOccurrence: return sidecarText("settings_calendar_occurrence")
        case SdkSidecarApprovalFieldRevision: return sidecarText("settings_calendar_revision")
        case SdkSidecarApprovalFieldTitle: return sidecarText("settings_calendar_title")
        case SdkSidecarApprovalFieldStart: return sidecarText("settings_calendar_start")
        case SdkSidecarApprovalFieldEnd: return sidecarText("settings_calendar_end")
        case SdkSidecarApprovalFieldZone: return sidecarText("settings_calendar_zone")
        case SdkSidecarApprovalFieldAllDay: return sidecarText("settings_calendar_all_day")
        case SdkSidecarApprovalFieldRecurrence: return sidecarText("settings_calendar_recurrence")
        case SdkSidecarApprovalFieldLocation: return sidecarText("settings_calendar_location")
        case SdkSidecarApprovalFieldReminders: return sidecarText("reengage_reminders_channel_name")
        case SdkSidecarApprovalFieldAttendees: return sidecarText("settings_calendar_attendees")
        case SdkSidecarApprovalFieldDescription: return sidecarText("settings_calendar_description")
        case SdkSidecarApprovalFieldMails: return sidecarText("settings_calendar_mails")
        case SdkSidecarApprovalFieldSource: return sidecarText("settings_calendar_claimed_source")
        case SdkSidecarApprovalFieldSender: return sidecarText("settings_calendar_sender")
        case SdkSidecarApprovalFieldSubject: return sidecarText("burner_subject")
        case SdkSidecarApprovalFieldSnippet: return sidecarText("settings_calendar_snippet")
        case SdkSidecarApprovalFieldTarget: return sidecarText("approval_field_target")
        case SdkSidecarApprovalFieldAccess: return sidecarText("approval_field_access")
        case SdkSidecarApprovalFieldPorts: return sidecarText("approval_field_ports")
        case SdkSidecarApprovalFieldReason: return sidecarText("approval_field_reason")
        case SdkSidecarApprovalFieldFor: return sidecarText("approval_field_for")
        case SdkSidecarApprovalFieldFiledBy: return sidecarText("approval_field_filed_by")
        case SdkSidecarApprovalFieldUntil: return sidecarText("approval_field_until")
        case SdkSidecarApprovalFieldProposal: return sidecarText("settings_approval_proposal")
        case SdkSidecarApprovalFieldTainted: return sidecarText("approval_field_tainted")
        default: return id
        }
    }

    /// A line's value as a person reads it: a yes or no, a time, or its own
    /// words.
    static func value(_ id: String, _ text: String) -> String {
        switch id {
        case SdkSidecarApprovalFieldAllDay, SdkSidecarApprovalFieldTainted:
            return text == "true" ? sidecarText("yes") : sidecarText("no")
        case SdkSidecarApprovalFieldUntil:
            return Int64(text).flatMap(sidecarDate(millis:)).map { sidecarWhen($0) } ?? text
        default:
            return text.isEmpty ? String(localized: "None") : text
        }
    }

    /// A line, and under a change what it replaces.
    static func fact(_ field: PendingApproval.Field) -> KitFact {
        var value = value(field.id, field.text)
        if field.isChange {
            value += "\n" + sidecarText("settings_calendar_before") + ": " + Self.value(field.id, field.before)
        }
        return KitFact(
            label: label(field.id),
            value: value,
            tone: field.id == SdkSidecarApprovalFieldTainted ? .caution : nil
        )
    }

    /// What it warns of, each once. An event's own stand with the event, and
    /// `ofEvents` has them too.
    static func warnings(_ approval: PendingApproval, ofEvents: Bool) -> [String] {
        let isTainted = approval.fields.contains { $0.id == SdkSidecarApprovalFieldTainted && $0.text == "true" }
        let all = (isTainted ? [sidecarText("private_outside")] : []) + approval.flags
            + (ofEvents ? approval.events.flatMap(\.flags) : [])
        return all.reduce(into: []) { said, warning in
            if !warning.isEmpty, !said.contains(warning) {
                said.append(warning)
            }
        }
    }

    static func operation(_ id: String) -> String {
        switch id {
        case "add": return sidecarText("approval_event_add")
        case "change": return sidecarText("approval_event_change")
        case "remove": return sidecarText("approval_event_remove")
        default: return id
        }
    }

    /// What came of the last decision, or why the item that was open is no
    /// longer shown; nil for nothing to say.
    static func outcome(id: String, text: String, closedId: String = "") -> String? {
        switch id {
        case SdkSidecarApprovalsOutcomeNone:
            return closedId == SdkSidecarApprovalsClosedChanged ? sidecarText("settings_approvals_changed") : nil
        case SdkSidecarApprovalsOutcomeDone: return sidecarText("settings_approvals_recorded")
        case SdkSidecarApprovalsOutcomeCosign: return sidecarText("approval_outcome_cosign")
        case SdkSidecarApprovalsOutcomeChanged: return sidecarText("settings_approvals_changed")
        case SdkSidecarApprovalsOutcomePresence: return sidecarText("settings_approvals_presence")
        case SdkSidecarApprovalsOutcomeNotHere: return sidecarText("approval_outcome_not_here")
        case SdkSidecarApprovalsOutcomeUnknown: return sidecarText("approval_outcome_unknown")
        default: return text.isEmpty ? sidecarText("approval_outcome_refused") : text
        }
    }
}
