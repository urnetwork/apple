//
//  RuleWords.swift
//  URnetwork
//
//  How Rules, the message and Blocked senders say what a rule is and did.
//

import Foundation
import URnetworkSdk

enum RuleWords {
    /// A rule's name; nil for one that this app doesn't know, and for "".
    static func name(_ ruleId: String) -> String? {
        ruleId == SdkSidecarMailRuleUnopenedLists ? sidecarText("burner_rule_unopened_lists") : nil
    }

    /// "Rule: Leave lists I don't open"
    static func by(_ ruleId: String) -> String? {
        name(ruleId).map { sidecarText("burner_rule_by", $0) }
    }

    /// Why a rule doesn't run on this device, nil where it does, and where the
    /// way to a model says it. One that is on runs on the person's other
    /// devices.
    static func notHere(_ rule: RulesScreen.Rule) -> String? {
        guard !rule.notHereId.isEmpty else { return nil }
        if rule.isOn {
            return sidecarText("burner_rule_no_model_on")
        }
        switch rule.notHereId {
        case SdkSidecarMailRuleModelUnread: return sidecarText("burner_rule_model_unread")
        case SdkSidecarMailRuleModelNotReady: return nil
        default: return sidecarText("burner_rule_no_model")
        }
    }

    /// What it did today and when it last looked, nil for one that is off.
    static func today(_ rule: RulesScreen.Rule) -> String? {
        guard rule.isOn else { return nil }
        return KitRules.facts([
            rule.todayCount == 0 ? nil : sidecarText("burner_rule_today", rule.todayCount),
            rule.lastRunAt.map { sidecarText("burner_rule_last_run", sidecarWhen($0)) },
        ])
    }

    static func error(_ errorId: String) -> String {
        errorId == SdkSidecarMailRuleErrorChanged ? sidecarText("burner_rule_changed") : sidecarText("burner_rule_failed")
    }

    /// Its address where the name is the title, and how much it sent.
    static func sender(_ sender: RulesScreen.Sender) -> String {
        [
            sender.name.isEmpty || sender.address.isEmpty ? nil : burnerAddress(sender.address),
            sidecarText(
                "burner_rule_sender_line", sender.messageCount,
                sender.lastAt.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? ""
            ),
        ].compactMap { $0 }.joined(separator: "\n")
    }
}
