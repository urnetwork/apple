//
//  AutoApprovalsWords.swift
//  URnetwork
//
//  The words of Settings > Automatic approvals: each of the sdk's ids to its
//  sentence, and nothing decided here.
//

import Foundation
import URnetworkSdk

enum AutoApprovalsWords {
    /// "Opened an address on example.com", or what the check left to the person.
    static func title(_ row: AutoApprovalsScreen.Row) -> String {
        let isAsked = row.outcomeId == SdkSidecarAutoApprovalAsked
        let place = sidecarName(row.placeText)
        switch row.kindId {
        case SdkSidecarAutoApprovalKindSupport:
            return sidecarText(isAsked ? "auto_approvals_asked_support" : "auto_approvals_did_support")
        case SdkSidecarAutoApprovalKindAddress where !row.placeText.isEmpty:
            return sidecarText(isAsked ? "auto_approvals_asked_address" : "auto_approvals_did_address", place)
        case SdkSidecarAutoApprovalKindEnclave where !row.placeText.isEmpty:
            return sidecarText(isAsked ? "auto_approvals_asked_enclave" : "auto_approvals_did_enclave", place)
        case SdkSidecarAutoApprovalKindCalendar where !row.placeText.isEmpty:
            return sidecarText(isAsked ? "auto_approvals_asked_calendar" : "auto_approvals_did_calendar", place)
        case SdkSidecarAutoApprovalKindService where !row.placeText.isEmpty:
            return sidecarText(isAsked ? "auto_approvals_asked_service" : "auto_approvals_did_service", place)
        default:
            return sidecarText(isAsked ? "auto_approvals_asked_other" : "auto_approvals_did_other")
        }
    }

    /// The line under it: when, on which device, and why the check asked.
    static func line(_ row: AutoApprovalsScreen.Row) -> String? {
        KitRules.facts([
            row.at.map { sidecarWhen($0) },
            row.deviceName,
            row.reasons.first.map(ApprovalNoteWords.sentence),
        ])
    }

    static func facts(_ row: AutoApprovalsScreen.Row) -> [KitFact] {
        [
            row.at.map {
                KitFact(label: sidecarText("calendar_events_when"), value: $0.formatted(date: .abbreviated, time: .shortened))
            },
            row.deviceName.isEmpty
                ? nil : KitFact(label: sidecarText("approval_field_device"), value: sidecarName(row.deviceName)),
            row.modelText.isEmpty
                ? nil : KitFact(label: sidecarText("approval_field_model"), value: sidecarName(row.modelText)),
        ].compactMap { $0 }
    }

    /// Today's two counts, the ones that aren't known left out.
    static func today(_ screen: AutoApprovalsScreen) -> [String] {
        [
            screen.todayCount.map { sidecarText("auto_approvals_today_approved", Int($0)) },
            screen.todayAskedCount.map { sidecarText("auto_approvals_today_asked", Int($0)) },
        ].compactMap { $0 }
    }

    /// Where the check on this device stands. Nil while the page loads.
    static func check(_ check: AutoApprovalsScreen.Check) -> String? {
        let size = sidecarSize(check.byteCount)
        switch check.stateId {
        case SdkSidecarSafetyCheckReady: return sidecarText("auto_approvals_check_ready")
        case SdkSidecarSafetyCheckNeeded: return sidecarText("auto_approvals_check_needed", size)
        case SdkSidecarSafetyCheckGetting:
            return sidecarText("auto_approvals_check_getting", sidecarSize(check.doneByteCount), size)
        case SdkSidecarSafetyCheckFailed: return sidecarText("auto_approvals_check_failed")
        case SdkSidecarSafetyCheckNone: return sidecarText("auto_approvals_check_none")
        default: return nil
        }
    }

    /// Why it isn't here. Nil for no reason, and for one of another kind of
    /// device: a browser's.
    static func reason(_ reasonId: String) -> String? {
        switch reasonId {
        case SdkSidecarSafetyCheckReasonMemory: return sidecarText("auto_approvals_check_reason_memory")
        case SdkSidecarSafetyCheckReasonDevice: return sidecarText("auto_approvals_check_reason_device")
        case SdkSidecarSafetyCheckReasonNoApprovals: return sidecarText("auto_approvals_check_reason_no_approvals")
        case SdkSidecarSafetyCheckReasonOff: return sidecarText("auto_approvals_check_reason_off")
        case SdkSidecarSafetyCheckReasonOffline: return sidecarText("auto_approvals_check_reason_offline")
        case SdkSidecarSafetyCheckReasonSpace: return sidecarText("auto_approvals_check_reason_space")
        case SdkSidecarSafetyCheckReasonChanged: return sidecarText("auto_approvals_check_reason_changed")
        case SdkSidecarSafetyCheckReasonAbsent: return sidecarText("auto_approvals_check_reason_absent")
        case SdkSidecarSafetyCheckReasonEngine: return sidecarText("auto_approvals_check_reason_engine")
        default: return nil
        }
    }

    static func model(_ check: AutoApprovalsScreen.Check) -> String? {
        guard check.stateId == SdkSidecarSafetyCheckReady, !check.modelName.isEmpty else { return nil }
        return sidecarText(
            "auto_approvals_check_model",
            sidecarName(check.modelName), sidecarName(check.publisherName), check.licenseName
        )
    }

    static func notice(_ noticeId: String) -> String? {
        switch noticeId {
        case SdkSidecarAutoApprovalsNoticeChanged: return sidecarText("settings_auto_approval_review_changed")
        case SdkSidecarAutoApprovalsNoticeCheck: return sidecarText("settings_auto_approval_check_result")
        case SdkSidecarAutoApprovalsNoticeMarkFailed: return sidecarText("auto_approvals_mark_failed")
        // a mark that is saved stands on its row
        default: return nil
        }
    }
}
