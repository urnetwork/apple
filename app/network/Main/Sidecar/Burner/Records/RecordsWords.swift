//
//  RecordsWords.swift
//  URnetwork
//
//  How the mail records say what the sdk gives of a domain and its records.
//

import Foundation
import URnetworkSdk

enum RecordsWords {
    /// What a domain needs.
    static func prompt(_ domain: RecordsScreen.Domain) -> String {
        switch domain.promptId {
        case SdkSidecarMailDomainSet:
            return sidecarText("burner_records_ready")
        case SdkSidecarMailDomainFix:
            return sidecarText("burner_records_fix_count", domain.fixCount.formatted())
        case SdkSidecarMailDomainOnDevice:
            return sidecarText(
                "burner_records_device",
                domain.device.isEmpty ? sidecarText("burner_provider_other_device") : domain.device
            )
        case SdkSidecarMailDomainAskAdmin:
            return sidecarText("burner_records_admin")
        case SdkSidecarMailDomainChecking:
            return sidecarText("burner_records_checking")
        case SdkSidecarMailDomainOurs:
            return sidecarText("burner_records_ours")
        case SdkSidecarMailDomainRemove:
            return sidecarText("burner_records_remove")
        default:
            return sidecarText("burner_unavailable")
        }
    }

    static func checked(_ domain: RecordsScreen.Domain) -> String? {
        domain.checkedAt.map { sidecarText("burner_records_checked", burnerMoment($0)) }
    }

    /// What the last act came to, nil for nothing to say.
    static func task(_ task: BurnerTask) -> String? {
        task.words(unknown: sidecarText("burner_group_write_unknown")) { errorId in
            switch errorId {
            case SdkSidecarMailErrorRecordsChanged:
                return sidecarText("burner_records_changed")
            case SdkSidecarMailErrorRecordsRole:
                return sidecarText("burner_records_admin")
            default:
                return sidecarText("burner_unavailable")
            }
        }
    }

    /// A record's short name, and what it does: the words hold both, "DKIM ·
    /// verifies the sender's signature".
    static func purpose(_ purposeId: String) -> (name: String, does: String?) {
        let words = purposeWords(purposeId)
        guard let split = words.range(of: " · ") else { return (words, nil) }
        return (String(words[..<split.lowerBound]), String(words[split.upperBound...]))
    }

    private static func purposeWords(_ purposeId: String) -> String {
        switch purposeId {
        case SdkSidecarMailRecordEncrypted:
            return sidecarText("burner_records_encrypted")
        case SdkSidecarMailRecordSender:
            return sidecarText("burner_records_sender")
        case SdkSidecarMailRecordSigning:
            return sidecarText("burner_records_signing")
        case SdkSidecarMailRecordPolicy:
            return sidecarText("burner_records_policy")
        case SdkSidecarMailRecordSecure:
            return sidecarText("burner_records_secure")
        case SdkSidecarMailRecordReports:
            return sidecarText("burner_records_tls")
        default:
            return sidecarText("burner_records_delivery")
        }
    }

    /// How a record stands.
    static func state(_ stateId: String) -> String {
        switch stateId {
        case SdkSidecarMailRecordSet:
            return sidecarText("burner_cleanup_verified")
        case SdkSidecarMailRecordMissing:
            return sidecarText("burner_records_missing")
        case SdkSidecarMailRecordUnexpected:
            return sidecarText("burner_records_wrong")
        case SdkSidecarMailRecordChecking:
            return sidecarText("burner_records_history_pending")
        case SdkSidecarMailRecordNote:
            return sidecarText("burner_records_note")
        case SdkSidecarMailRecordUnreachable:
            return sidecarText("burner_records_history_unreachable")
        default:
            return sidecarText("burner_check_failed")
        }
    }

    static func event(_ event: RecordsScreen.Event) -> String {
        switch event.actionId {
        case SdkSidecarMailRecordEventFixed:
            return sidecarText("burner_records_fixed")
        case SdkSidecarMailRecordEventManaged:
            return sidecarText("burner_records_managed", event.stage)
        case SdkSidecarMailRecordEventStopped:
            return sidecarText("burner_records_stopped")
        case SdkSidecarMailRecordEventReplaced:
            return sidecarText("burner_records_replaced")
        case SdkSidecarMailRecordEventHeld:
            return sidecarText("burner_records_hold", event.stage)
        case SdkSidecarMailRecordEventWeakened:
            return sidecarText("burner_records_history_weakened")
        case SdkSidecarMailRecordEventUnsigned:
            return sidecarText("burner_records_history_bogus")
        default:
            return state(event.actionId)
        }
    }

    /// Why a managed policy goes no further now, nil where it does.
    static func hold(_ policy: RecordsScreen.Policy) -> String? {
        switch policy.holdId {
        case SdkSidecarMailPolicyHoldNone:
            return nil
        case SdkSidecarMailPolicyHoldUnsigned:
            return sidecarText(
                "burner_records_unsigned",
                policy.holdCount.formatted(),
                burnerAddress(policy.holdNetwork)
            )
        case SdkSidecarMailPolicyHoldReplaced:
            return sidecarText("burner_records_replaced")
        case SdkSidecarMailPolicyHoldChecking:
            return sidecarText("burner_records_checking")
        default:
            return sidecarText("burner_records_reports")
        }
    }
}
