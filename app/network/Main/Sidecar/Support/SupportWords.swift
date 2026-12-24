//
//  SupportWords.swift
//  URnetwork
//
//  What the ids of the Support tab say.
//

import Foundation
import URnetworkSdk

enum SupportWords {

    /// An item's number as support writes it.
    static func number(_ entry: String) -> String { "#\(entry)" }

    /// An item's status, nil for one this build has no words for.
    static func status(_ id: String, fixedVersion: String = "") -> String? {
        switch id {
        case SdkSidecarSupportStatusReceived: return sidecarText("support_status_received")
        case SdkSidecarSupportStatusInProgress: return sidecarText("support_status_in_progress")
        case SdkSidecarSupportStatusFixed: return sidecarText("support_status_fixed")
        case SdkSidecarSupportStatusFixedIn: return sidecarText("support_status_fixed_in", fixedVersion)
        case SdkSidecarSupportStatusFixedNext: return sidecarText("support_status_fixed_next")
        case SdkSidecarSupportStatusNotPlanned: return sidecarText("support_status_not_planned")
        case SdkSidecarSupportStatusClosed: return sidecarText("support_status_closed")
        default: return nil
        }
    }

    static func tone(_ statusId: String) -> KitTone {
        switch statusId {
        case SdkSidecarSupportStatusFixed, SdkSidecarSupportStatusFixedIn, SdkSidecarSupportStatusFixedNext: return .good
        case SdkSidecarSupportStatusReceived, SdkSidecarSupportStatusInProgress: return .info
        default: return .neutral
        }
    }

    /// Where a message that is still here stands.
    static func outbox(_ id: String) -> (text: String, tone: KitTone) {
        switch id {
        case SdkSidecarSupportOutboxNotSent: return (sidecarText("support_status_not_sent"), .danger)
        case SdkSidecarSupportOutboxApproval: return (String(localized: "Waiting for approval"), .caution)
        default: return (sidecarText("support_status_sending"), .neutral)
        }
    }

    /// How a message that isn't the person's own came, nil for theirs.
    static func sender(_ id: String) -> String? {
        switch id {
        case SdkSidecarSupportSenderSupport: return sidecarText("support_urnetwork")
        case SdkSidecarSupportSenderAgent: return sidecarText("support_sent_by_agent")
        case SdkSidecarSupportSenderAgentApproved: return sidecarText("support_sent_by_agent_approved")
        case SdkSidecarSupportSenderAutomatic: return sidecarText("support_sent_automatically")
        default: return nil
        }
    }

    /// Why support takes no messages, nil where nobody closed it: it isn't
    /// open yet.
    static func closed(_ reasonId: String) -> String? {
        switch reasonId {
        case SdkSidecarSupportClosedByNetwork: return sidecarText("support_refused_off")
        case SdkSidecarSupportClosedPaused: return sidecarText("support_refused_paused")
        default: return nil
        }
    }

    /// What just went wrong, nil for nothing: the line, and what else is known
    /// of it.
    static func failure(_ screen: SupportScreen) -> (line: String, more: String?)? {
        let line: String
        if let refusal = refusal(screen.refusalId) {
            line = refusal
        } else {
            switch screen.failedActId {
            case SdkSidecarSupportActDelete: line = sidecarText("support_delete_failed", screen.failedId)
            case SdkSidecarSupportActResend: line = sidecarText("support_refused")
            case SdkSidecarSupportActDiscard: line = sidecarText("support_discard_failed")
            default: return nil
            }
        }
        if let retryAt = screen.retryAt {
            return (line, sidecarText("support_retry_at", retryAt.formatted(date: .omitted, time: .shortened)))
        }
        return (line, screen.refusalDetail.isEmpty ? nil : screen.refusalDetail)
    }

    /// What became of the form's last message, or why none can go now; nil for
    /// nothing to say.
    static func form(_ screen: SupportFormScreen) -> String? {
        switch screen.errorId {
        case SdkSidecarSupportFormErrorUnknown:
            return String(localized: "We couldn't confirm your feedback was sent. It may have arrived, so check before sending it again.")
        case _ where screen.isOffline:
            return sidecarText("support_form_offline")
        case SdkSidecarSupportFormErrorNone:
            return screen.stateId == SdkSidecarSupportFormSent ? String(localized: "Sent! Thanks for your feedback.") : nil
        default:
            return sidecarText("feedback_send_failed")
        }
    }

    /// Why the message wasn't sent. The core's own line stands under the one
    /// for a refusal this build doesn't know.
    private static func refusal(_ id: String) -> String? {
        switch id {
        case SdkSidecarSupportRefusedNone: return nil
        case SdkSidecarSupportRefusedOff: return sidecarText("support_refused_off")
        case SdkSidecarSupportRefusedPaused: return sidecarText("support_refused_paused")
        case SdkSidecarSupportRefusedRate: return sidecarText("support_refused_rate")
        case SdkSidecarSupportRefusedQueueFull: return sidecarText("support_refused_queue")
        case SdkSidecarSupportRefusedTooLong: return sidecarText("support_refused_long")
        case SdkSidecarSupportRefusedHiddenText: return sidecarText("support_refused_hidden")
        case SdkSidecarSupportRefusedFile: return sidecarText("support_image_refused")
        case SdkSidecarSupportRefusedNotFound: return sidecarText("support_refused_not_found")
        case SdkSidecarSupportRefusedNoHost, SdkSidecarSupportRefusedRelease: return sidecarText("support_not_open")
        // it may have gone, so the person looks before sending again
        case SdkSidecarSupportRefusedUnknown: return sidecarText("support_unreadable")
        default: return sidecarText("support_refused")
        }
    }
}
