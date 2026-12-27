//
//  MailSpamWords.swift
//  URnetwork
//
//  What Spam in Mail tools says of each choice.
//

import Foundation
import URnetworkSdk

enum MailSpamWords {
    static func name(_ choice: MailSpamScreen.Choice) -> String {
        switch choice.kindId {
        case SdkSidecarMailSpamKindFilter: return sidecarText("burner_spam_model_filter")
        case SdkSidecarMailSpamKindDevice: return sidecarText("burner_spam_model_device")
        default: return sidecarName(choice.modelName)
        }
    }

    /// Who can read the mail that it gets, nil for the filter alone.
    static func line(_ choice: MailSpamScreen.Choice) -> String? {
        switch choice.kindId {
        case SdkSidecarMailSpamKindFilter: return nil
        case SdkSidecarMailSpamKindDevice: return sidecarText("burner_spam_model_device_line")
        case SdkSidecarMailSpamKindSealed: return sidecarText("burner_spam_model_sealed_line")
        case SdkSidecarMailSpamKindKey:
            return sidecarText("burner_spam_model_key_line", sidecarName(choice.providerName))
        // one that this app doesn't know is told of as somebody's who reads
        default: return sidecarText("burner_spam_model_provider_line", sidecarName(choice.providerName))
        }
    }

    /// Under its name: this device's model by name, who can read the mail, and
    /// why it doesn't answer here or wasn't chosen.
    static func supporting(_ choice: MailSpamScreen.Choice, refusedId: String) -> String? {
        let isDevice = choice.kindId == SdkSidecarMailSpamKindDevice
        var lines = [
            KitRules.facts([
                isDevice && !choice.modelName.isEmpty ? sidecarName(choice.modelName) : nil, line(choice),
            ]),
            why(choice.notHereId),
        ]
        if refusedId != choice.notHereId {
            lines.append(why(refusedId))
        }
        let said = lines.compactMap { $0 }
        return said.isEmpty ? nil : said.joined(separator: "\n")
    }

    static func why(_ id: String) -> String? {
        switch id {
        case "": return nil
        case SdkSidecarMailSpamNoModel: return sidecarText("burner_spam_why_no_model")
        case SdkSidecarMailSpamModelNotReady: return sidecarText("burner_spam_why_model_not_ready")
        case SdkSidecarMailSpamModelUnread: return sidecarText("burner_rule_model_unread")
        case SdkSidecarMailSpamDisclosure: return sidecarText("burner_spam_why_disclosure")
        case SdkSidecarMailSpamNoBalance: return sidecarText("burner_spam_why_no_balance")
        case SdkSidecarMailSpamNotAllowed: return sidecarText("burner_spam_why_not_allowed")
        case SdkSidecarMailSpamNotReached: return sidecarText("burner_spam_why_not_reached")
        case SdkSidecarMailSpamDayLimit: return sidecarText("burner_spam_why_day_limit")
        default: return sidecarText("burner_spam_failed")
        }
    }

    /// Whether somebody else gets the mail, which is asked before.
    static func asksFirst(_ choice: MailSpamScreen.Choice) -> Bool {
        ![SdkSidecarMailSpamKindFilter, SdkSidecarMailSpamKindDevice].contains(choice.kindId)
    }

    static func ask(_ choice: MailSpamScreen.Choice) -> String {
        [line(choice), sidecarText("burner_spam_model_ask_line")].compactMap { $0 }.joined(separator: "\n\n")
    }

    static func chosen(_ name: String) -> String {
        name.isEmpty ? sidecarText("burner_spam_model_filter") : sidecarName(name)
    }

    static func error(_ id: String) -> String? {
        switch id {
        case "": return nil
        case SdkSidecarMailSpamErrorOffline: return sidecarText("burner_spam_offline")
        default: return sidecarText("burner_spam_failed")
        }
    }
}
