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
    static let sendingForSession = SdkSidecarDecisionMailSession
    static let denying = SdkSidecarDecisionDeny
    static let revoking = SdkSidecarDecisionRevoke

    /// What revoking the device of a request does, for the question before it.
    static func revokeEffect(_ approval: PendingApproval) -> String {
        [sidecarText("other_device_lost_effect"), OtherDevicesWords.signOut(approval.signOutHintId)]
            .compactMap { $0 }.joined(separator: "\n\n")
    }

    /// A line that says nothing to a person but which item it is.
    static func isForSupport(_ line: ApprovalLine) -> Bool {
        line.id == SdkSidecarApprovalFieldProposal
    }

    /// What an item of the list is about, on one line. It is somebody's own
    /// words: cut, and kept from turning what stands beside it.
    static func subject(_ subject: String) -> String? {
        guard !subject.isEmpty else { return nil }
        let line = subject.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let most = 60
        return sidecarName(line.count <= most ? line : line.prefix(most - 1) + "…")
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

    static func title(of event: PendingApproval.Event) -> String {
        event.title.isEmpty ? String(localized: "None") : event.title
    }

    /// What this device knows of a request beside what it holds.
    static func about(_ approval: PendingApproval) -> [KitFact] {
        var facts: [KitFact] = []
        // a teammate's device stands with what they ask for
        if !approval.deviceName.isEmpty,
           !(approval.access?.isNamed == true && approval.access?.deviceName == approval.deviceName),
           approval.session?.deviceName != approval.deviceName {
            facts.append(KitFact(label: String(localized: "Device"), value: approval.deviceName))
        }
        if let at = approval.at {
            facts.append(KitFact(label: sidecarText("approval_field_raised"), value: sidecarWhen(at)))
        }
        if approval.isTemplate || 1 < approval.useCount {
            facts.append(KitFact(label: sidecarText("settings_approval_uses"), value: approval.useCount.formatted()))
        }
        if approval.asksPresence {
            facts.append(KitFact(
                label: sidecarText("approval_field_confirm"), value: sidecarText("other_device_presence_required")
            ))
        }
        return facts
    }

    /// The lines of its card, without those that stand elsewhere on the page.
    static func lines(_ approval: PendingApproval) -> [ApprovalLine] {
        let lines = approval.lines.filter { !isForSupport($0) }
        if let session = approval.session {
            return ApprovalSessionWords.lines(session, lines)
        }
        return approval.access.map { ApprovalAccessWords.lines($0, lines) } ?? lines
    }

    /// A device that waits to be let in, whose request has a page of its own.
    static func isRefusedOnItsPage(_ approval: PendingApproval) -> Bool {
        approval.kindId == SdkSidecarApprovalKindAdmission && !approval.approvalId.isEmpty && !approval.deviceId.isEmpty
    }

    /// What a device that asks to be let in says of itself.
    static func claimed(_ claimed: PendingApproval.Claimed) -> [KitFact] {
        var facts: [KitFact] = []
        if !claimed.deviceName.isEmpty {
            facts.append(KitFact(
                label: sidecarText("approval_field_record_name"), value: sidecarName(claimed.deviceName)
            ))
        }
        if claimed.isMine || !claimed.memberEmail.isEmpty {
            facts.append(KitFact(
                label: sidecarText("approval_claims_whose"),
                value: claimed.isMine ? sidecarText("approval_claims_yours") : sidecarAddress(claimed.memberEmail)
            ))
        }
        return facts
    }

    private static func kind(_ id: String) -> String? {
        switch id {
        case SdkSidecarApprovalKindAdmission: return sidecarText("settings_approval_admission")
        case SdkSidecarApprovalKindAdmissionAlarm: return sidecarText("approval_kind_admission_alarm")
        case SdkSidecarApprovalKindRecoveryWindow: return sidecarText("approval_kind_recovery_window")
        case SdkSidecarApprovalKindRecoveryRebind: return sidecarText("approval_kind_recovery_rebind")
        case SdkSidecarApprovalKindRecoveryUnseen: return sidecarText("approval_kind_recovery_unseen")
        case SdkSidecarApprovalKindAccessRequest: return sidecarText("approval_act_access_request")
        case SdkSidecarApprovalKindAgentRequest: return sidecarText("approval_act_agent_request")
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
        case "agent_request": return sidecarText("approval_act_agent_request")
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
        case "git_repository_use": return sidecarText("approval_act_git_repository_use")
        case "git_push": return sidecarText("approval_act_git_push")
        case "assistant_use": return sidecarText("approval_act_assistant_use")
        case "given_folder_change": return sidecarText("approval_act_given_folder_change")
        default: return nil
        }
    }

    /// The label of a line. One this build doesn't know goes by its English
    /// name, else by its id.
    static func label(_ id: String, name: String = "") -> String {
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
        case SdkSidecarApprovalFieldAddress: return sidecarText("burner_address_label")
        default: return ApprovalNoteWords.words("approval_field_" + id) ?? (name.isEmpty ? id : name)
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

    /// A line, its values one under the other, and under a change what it
    /// replaces.
    static func fact(_ line: ApprovalLine) -> KitFact {
        let values = line.values.compactMap(ApprovalNoteWords.value)
        var value = values.isEmpty || values.count < line.values.count
            ? value(line.id, line.text)
            : values.joined(separator: "\n")
        if line.isChange {
            value += "\n" + sidecarText("settings_calendar_before") + ": " + Self.value(line.id, line.before)
        }
        let label = label(line.id, name: line.name)
        return KitFact(
            label: 0 < line.entryNumber ? "\(label) \(line.entryNumber.formatted())" : label,
            value: value,
            tone: line.id == SdkSidecarApprovalFieldTainted ? .caution : nil
        )
    }

    /// What somebody else wrote stands apart from the page's own words, and so
    /// does what is too long to stand beside its label.
    static func isBoxed(_ line: ApprovalLine) -> Bool {
        let longest = 120
        return line.isOutside || line.values.contains {
            $0.isContent && ($0.text.contains("\n") || longest < $0.text.count)
        }
    }

    /// An access request that a run made after it read content from outside.
    static func isTainted(_ approval: PendingApproval) -> Bool {
        approval.lines.contains { $0.id == SdkSidecarApprovalFieldTainted && $0.text == "true" }
    }

    /// All that it warns of, each once, those of its events too.
    static func warnings(_ approval: PendingApproval) -> [String] {
        let notes = approval.warnings + approval.events.flatMap(\.warnings)
        let all = (isTainted(approval) ? [sidecarText("private_outside")] : []) + notes.map(ApprovalNoteWords.sentence)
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

    /// The removal that shows which files an alarm's answer would lose, and
    /// asks again; nil for every other outcome.
    static func removal(outcomeId: String, alarmId: String, deviceKey: String) -> OtherDevicesView.Alarm? {
        guard outcomeId == SdkSidecarApprovalsOutcomeLosesFiles, !alarmId.isEmpty, !deviceKey.isEmpty else { return nil }
        return .init(id: alarmId, deviceKey: deviceKey)
    }

    /// What came of the last decision, or why the item that was open is no
    /// longer shown; nil for nothing to say.
    static func outcome(
        id: String, text: String, closedId: String = "", reasonId: String = "", presenceId: String = "",
        unlockId: String = ""
    ) -> String? {
        switch id {
        case SdkSidecarApprovalsOutcomeNone:
            return closedId == SdkSidecarApprovalsClosedChanged ? sidecarText("settings_approvals_changed") : nil
        case SdkSidecarApprovalsOutcomeDone: return sidecarText("settings_approvals_recorded")
        case SdkSidecarApprovalsOutcomeCosign: return sidecarText("approval_outcome_cosign")
        case SdkSidecarApprovalsOutcomeChanged: return sidecarText("settings_approvals_changed")
        case SdkSidecarApprovalsOutcomePresence:
            return PresenceWords.text(presenceId) ?? sidecarText("settings_approvals_presence")
        case SdkSidecarApprovalsOutcomeUnlock: return UnlockWords.outcome(unlockId)
        case SdkSidecarApprovalsOutcomeNotHere: return sidecarText("approval_outcome_not_here")
        case SdkSidecarApprovalsOutcomeEnded: return sidecarText("approval_outcome_ended")
        // the removal's own page says it
        case SdkSidecarApprovalsOutcomeLosesFiles: return nil
        case SdkSidecarApprovalsOutcomeUnsent: return sidecarText("bot_run_approval_unsent")
        case SdkSidecarApprovalsOutcomeFiles: return sidecarText("approval_files_first")
        case SdkSidecarApprovalsOutcomeUnknown: return sidecarText("approval_outcome_unknown")
        default:
            return StorageWords.notReady(reasonId, deviceName: "")
                ?? (text.isEmpty ? sidecarText("approval_outcome_refused") : text)
        }
    }
}
