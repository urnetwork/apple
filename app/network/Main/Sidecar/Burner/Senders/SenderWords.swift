//
//  SenderWords.swift
//  URnetwork
//
//  How the Block Wizard and Blocked senders say what the sdk gives of a
//  sender.
//

import Foundation
import URnetworkSdk

enum SenderWords {
    /// What a choice does, on the button that makes it.
    static func choice(_ choice: String) -> String {
        switch choice {
        case SdkSidecarMailCleanupKeep:
            return sidecarText("burner_cleanup_keep")
        case SdkSidecarMailCleanupLater:
            return sidecarText("burner_cleanup_later")
        case SdkSidecarMailCleanupUnsubscribe:
            return sidecarText("burner_cleanup_both")
        default:
            return sidecarText("burner_cleanup_block")
        }
    }

    /// What kind of sender it is, by the mail it sent.
    static func kind(_ kind: String) -> String {
        switch kind {
        case "list":
            return sidecarText("burner_cleanup_list")
        case "spam":
            return sidecarText("burner_folder_spam")
        case "person":
            return sidecarText("burner_cleanup_person")
        default:
            return sidecarText("burner_cleanup_bulk")
        }
    }

    /// Why a sender is offered.
    static func reason(_ reasonId: String) -> String {
        switch reasonId {
        case "in_spam":
            return sidecarText("burner_in_spam")
        case "mailing_list":
            return sidecarText("burner_cleanup_list")
        case "sender_checks":
            return sidecarText("burner_spam_sender")
        case "never_opened":
            return sidecarText("burner_cleanup_unopened")
        case "opened_count":
            return sidecarText("burner_cleanup_opened")
        case "personal_address":
            return sidecarText("burner_cleanup_person")
        default:
            return sidecarText("burner_cleanup_bulk")
        }
    }

    /// Why the list is asked to stop, with "", or why it is not.
    static func why(_ whyId: String) -> String {
        switch whyId {
        case "":
            return sidecarText("burner_cleanup_signed")
        case "sender_authentication":
            return sidecarText("burner_spam_sender")
        case "spam":
            return sidecarText("burner_in_spam")
        case "too_few_messages":
            return sidecarText("burner_cleanup_few")
        case "not_a_list":
            return sidecarText("burner_cleanup_person")
        case "website":
            return sidecarText("burner_cleanup_website")
        default:
            return sidecarText("burner_cleanup_unsafe")
        }
    }

    /// What became of a sender that was decided on.
    static func state(_ state: String) -> String {
        switch state {
        case SdkSidecarMailBlockedKept:
            return sidecarText("burner_cleanup_kept")
        case SdkSidecarMailBlockedBlocked:
            return String(localized: "Blocked")
        case SdkSidecarMailBlockedUnblocked:
            return sidecarText("burner_cleanup_unblocked")
        case SdkSidecarMailBlockedUnsubscribed:
            return sidecarText("burner_cleanup_unsubscribed")
        case SdkSidecarMailBlockedUnsubscribeSent:
            return sidecarText("burner_cleanup_sent")
        case SdkSidecarMailBlockedUnsubscribeFailed:
            return sidecarText("burner_cleanup_failed")
        case SdkSidecarMailBlockedPending, SdkSidecarMailBlockedQueued, SdkSidecarMailBlockedApproval:
            return sidecarText("burner_cleanup_wait")
        default:
            return sidecarText("burner_unavailable")
        }
    }

    /// Why the list was not asked to stop, or did not answer.
    static func failure(_ failureId: String) -> String {
        switch failureId {
        case "timeout":
            return sidecarText("burner_cleanup_timeout")
        case "approval":
            return sidecarText("burner_cleanup_approval")
        case "bounce", "delivery":
            return sidecarText("burner_cleanup_delivery")
        case "refused":
            return sidecarText("burner_cleanup_refused")
        default:
            return sidecarText("burner_cleanup_unsafe")
        }
    }

    /// What the last thing asked for came to.
    static func task(_ task: BurnerTask) -> String? {
        task.words(unknown: sidecarText("burner_group_write_unknown")) { _ in sidecarText("burner_unavailable") }
    }
}
