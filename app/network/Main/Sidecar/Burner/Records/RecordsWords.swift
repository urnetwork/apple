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

    /// Whether the network's mail is on.
    static func mail(_ screen: RecordsScreen?) -> String {
        switch screen?.mailState {
        case SdkSidecarNetworkMailOn:
            return sidecarText("burner_records_on")
        case SdkSidecarNetworkMailOff:
            return sidecarText(screen?.isTurnedOff == true ? "burner_mail_turned_off" : "burner_mail_off")
        case SdkSidecarNetworkMailUnknown:
            return sidecarText("burner_unavailable")
        default:
            return sidecarText("burner_records_checking")
        }
    }

    /// What stands under it: who turns it on again, or which device began to.
    static func mailMore(_ screen: RecordsScreen) -> String? {
        let isTurningOn = screen.isRunning(SdkSidecarMailRecordsActTurnOn)
            || screen.isRunning(SdkSidecarMailRecordsActStartAgain)
        if let unfinished = screen.unfinished {
            let isElsewhere = !unfinished.canStartAgain && !isTurningOn
            return [
                Self.unfinished(unfinished),
                isElsewhere ? sidecarText("burner_records_unfinished_elsewhere") : nil,
            ].compactMap { $0 }.joined(separator: "\n")
        }
        return turnedOffMore(screen.isTurnedOff, canTurnOn: screen.canTurnOn || isTurningOn)
    }

    /// Who can turn mail on again, for the person who can't.
    static func turnedOffMore(_ isTurnedOff: Bool, canTurnOn: Bool) -> String? {
        isTurnedOff && !canTurnOn ? sidecarText("burner_mail_turned_off_ask") : nil
    }

    static func unfinished(_ unfinished: RecordsScreen.Unfinished) -> String {
        unfinished.device.isEmpty
            ? sidecarText("burner_records_unfinished_unnamed")
            : sidecarText("burner_records_unfinished", sidecarName(unfinished.device))
    }

    /// From when mail comes in, as its senders try again until then.
    static func starts(_ date: Date) -> String {
        sidecarText("burner_mail_starts_at", date.formatted(date: .omitted, time: .shortened))
    }

    /// Mail on this device alone. Whether another device receives is never a
    /// guess: where it isn't known, only what is here is said.
    static func here(_ screen: RecordsScreen) -> String? {
        if screen.hereState == SdkSidecarMailHereOn {
            if let startsAt = screen.startsAt { return starts(startsAt) }
            #if os(iOS)
            return sidecarText("burner_mail_pauses_locked")
            #else
            return nil
            #endif
        }
        switch screen.others {
        case SdkSidecarMailOthersNone:
            return sidecarText("burner_mail_off_here_nobody_receives")
        case SdkSidecarMailOthersReceive:
            return sidecarText("burner_mail_off_here_other_receives")
        default:
            return sidecarText("burner_mail_off_here")
        }
    }

    /// What turning it off on this device does, "" where that isn't known.
    static func turnOffHereNote(_ others: String) -> String {
        switch others {
        case SdkSidecarMailOthersNone:
            return sidecarText("burner_mail_turn_off_here_nobody_receives")
        case SdkSidecarMailOthersReceive:
            return sidecarText("burner_mail_turn_off_here_other_receives")
        default:
            return ""
        }
    }

    /// What turning it off for the whole network does, what becomes of messages
    /// that wait, and what is left to do at the DNS host of the network's own
    /// domains.
    static func turnOffNote(_ ownDomains: [String]) -> String {
        [
            sidecarText("burner_mail_turn_off_network_note"),
            // everybody's, whatever is in this person's own Outbox
            sidecarText("burner_mail_turn_off_network_waiting"),
            named(ownDomains).map { sidecarText("burner_mail_turn_off_network_domains", $0) },
        ].compactMap { $0 }.joined(separator: "\n\n")
    }

    static func turnOnAgainNote(_ ownDomains: [String]) -> String {
        [
            sidecarText("burner_mail_turn_on_again_note"),
            named(ownDomains).map { sidecarText("burner_mail_turn_on_again_domains", $0) },
        ].compactMap { $0 }.joined(separator: "\n\n")
    }

    // all of them, however many: each has a record that the person takes out
    private static func named(_ ownDomains: [String]) -> String? {
        ownDomains.isEmpty ? nil : ownDomains.map(burnerAddress).formatted(.list(type: .and))
    }

    /// What the last act came to, nil for nothing to say. `others` is whether
    /// another device receives, an SdkSidecarMailOthers* value.
    static func task(_ task: BurnerTask, others: String = "") -> String? {
        task.words(unknown: sidecarText("burner_group_write_unknown")) { errorId in
            switch errorId {
            case SdkSidecarMailErrorReceiveHere where others == SdkSidecarMailOthersReceive:
                // the other device is there after all, and nothing was changed
                return sidecarText("burner_mail_off_here_other_receives")
            case SdkSidecarMailErrorRecordsChanged:
                return sidecarText("burner_records_changed")
            case SdkSidecarMailErrorRecordsRole:
                return sidecarText("burner_records_admin")
            case SdkSidecarMailErrorBegunElsewhere:
                return sidecarText("burner_records_unfinished_unnamed")
            case turnedOffCode:
                return sidecarText("burner_mail_turned_off")
            case SdkSidecarTeamErrorSignInAgain:
                return String(localized: "Sign in again, then try once more.")
            default:
                return sidecarText("burner_unavailable")
            }
        }
    }

    /// The core's own code, which the sdk hands on: mail was turned off for the
    /// whole network, so no device turns it on by itself.
    static let turnedOffCode = "MAIL_TURNED_OFF"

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
