//
//  TeamRuleEditorWords.swift
//  URnetwork
//
//  What a rule's fields are in the person's language (DESIGN-UI TM7). A name
//  that a newer policy has stays as the policy writes it.
//

import Foundation
import URnetworkSdk

enum TeamRuleEditorWords {
    // MARK: who and what

    static func title(_ part: TeamRulePart) -> String {
        switch part.kindId {
        case SdkSidecarTeamRulePartPerson: return sidecarAddress(part.name)
        case SdkSidecarTeamRulePartAll: return sidecarText("team_scope_all")
        case SdkSidecarTeamRulePartEveryone: return everyone(part.name) ?? sidecarAddress(part.id)
        case SdkSidecarTeamAccessGroup, SdkSidecarTeamAccessTag, SdkSidecarTeamRulePartNetwork:
            return sidecarName(part.name)
        case SdkSidecarTeamAccessDevice:
            // the policy may name one that is gone, by its id
            return part.name.isEmpty ? sidecarAddress(part.id) : sidecarName(part.name)
        default: return sidecarAddress(part.id)
        }
    }

    /// The groups that every Team has, by DESIGN §8.4's names.
    private static func everyone(_ name: String) -> String? {
        let words = [
            "member": "team_rule_everyone", "admin": "team_rule_admins", "auditor": "team_rule_auditors",
            "self": "team_rule_own", "dst-owner": "team_rule_owner", "sponsor": "team_rule_sponsor",
            "tagged": "team_rule_tagged", "untagged": "team_rule_untagged", "ephemeral": "team_rule_temporary",
            "internet": "team_rule_internet", "public": "team_rule_public", "sidecar": "team_rule_let_in",
            "network": "team_rule_network",
        ]
        return words[name].map { sidecarText($0) }
    }

    /// What kind it is, whose, and that it isn't there any more. A group and a
    /// tag may have one name.
    static func facts(_ part: TeamRulePart) -> String? {
        let kind: String?
        switch part.kindId {
        case SdkSidecarTeamAccessGroup: kind = sidecarText("approval_field_group")
        case SdkSidecarTeamAccessTag: kind = sidecarText("team_role_tag")
        case SdkSidecarTeamAccessDevice: kind = part.email.isEmpty ? nil : sidecarAddress(part.email)
        default: kind = nil
        }
        let gone = part.kindId == SdkSidecarTeamRulePartPerson
            ? sidecarText("team_rule_person_gone") : sidecarText("team_role_gone")
        return KitRules.facts([kind, part.isGone ? gone : nil])
    }

    static func line(_ parts: [TeamRulePart]) -> String? {
        parts.isEmpty ? nil : parts.map(title).joined(separator: ", ")
    }

    static func way(_ id: String) -> String {
        ways.contains(id) ? sidecarText("team_rule_way_\(id)") : sidecarAddress(id)
    }

    static let ways: Set<String> = [
        "dial", "listen", "route", "publish", "read", "write", "admin", "deposit", "send", "infer", "create", "buy",
        "query", "ssh", "attach",
    ]

    // MARK: the fields

    static func title(_ field: TeamRuleField) -> String {
        switch field {
        case .from: return sidecarText("approval_field_from")
        case .to: return sidecarText("approval_field_reaches")
        case .allow: return sidecarText("approval_field_allows")
        case .ports: return sidecarText("approval_field_ports")
        case .via: return sidecarText("team_rules_via")
        case .approvers: return sidecarText("team_rules_approvers")
        case .approvals: return sidecarText("team_rules_approvals_needed")
        case .most: return sidecarText("team_rules_at_most")
        case .until: return String(localized: "Expires")
        }
    }

    /// What the field says now; nil for one that is still empty.
    static func value(_ field: TeamRuleField, of rule: TeamRuleEditor) -> String? {
        switch field {
        case .from, .to, .via, .approvers: return line(rule.parts(field))
        case .ports: return line(rule.ports) ?? sidecarText("team_rule_every_port")
        case .allow:
            let on = rule.ways.filter(\.isOn)
            return on.isEmpty ? nil : on.map { way($0.id) }.joined(separator: ", ")
        case .approvals: return rule.approverCount.formatted()
        case .most: return most(rule.mostMillis)
        case .until:
            return rule.until?.formatted(date: .abbreviated, time: .shortened) ?? String(localized: "Never")
        }
    }

    static func most(_ millis: Int64) -> String {
        millis == SdkSidecarTeamRuleNoEnd ? sidecarText("approval_word_no_end")
            : TeamRule.time(TimeInterval(millis) / 1000)
    }

    /// The times to choose from, with the rule's own among them where the
    /// policy says another.
    static func mosts(with millis: Int64) -> [Int64] {
        let hour: Int64 = 60 * 60 * 1000
        let offered = [hour, 4 * hour, 8 * hour, 24 * hour, 7 * 24 * hour, 30 * 24 * hour, SdkSidecarTeamRuleNoEnd]
        return offered.contains(millis) || millis <= 0 ? offered : (offered + [millis]).sorted()
    }

    // MARK: what the policy doesn't take

    static func problem(_ problem: TeamRuleProblem) -> String {
        let value = sidecarAddress(problem.value)
        switch problem.reasonId {
        case SdkSidecarTeamRuleProblemText: return sidecarText("team_rule_bad_text", value)
        case SdkSidecarTeamRuleProblemPlace: return sidecarText("team_rule_bad_place", value)
        case SdkSidecarTeamRuleProblemEmpty: return sidecarText("team_rule_bad_empty")
        case SdkSidecarTeamRuleProblemRule: return sidecarText("team_rule_bad_rule")
        case SdkSidecarTeamRuleProblemPerson: return sidecarText("team_rule_bad_person", value)
        case SdkSidecarTeamRuleProblemGroup: return sidecarText("team_rule_bad_group", value)
        case SdkSidecarTeamRuleProblemTag: return sidecarText("team_rule_bad_tag", value)
        case SdkSidecarTeamRuleProblemNetwork: return sidecarText("team_rule_bad_network", value)
        case SdkSidecarTeamRuleProblemRepo: return sidecarText("team_rule_bad_repo", value)
        case SdkSidecarTeamRuleProblemPorts: return sidecarText("team_rule_bad_ports")
        case SdkSidecarTeamRuleProblemVia: return sidecarText("team_rule_bad_via")
        case SdkSidecarTeamRuleProblemApprovers: return sidecarText("team_rule_bad_approvers")
        case SdkSidecarTeamRuleProblemTooLong: return sidecarText("team_rule_bad_too_long")
        case SdkSidecarTeamRuleProblemLimit: return sidecarText("team_rule_bad_limit")
        case SdkSidecarTeamRuleProblemDirectory: return sidecarText("team_rule_bad_directory")
        case SdkSidecarTeamRuleProblemRole: return sidecarText("team_rule_bad_role")
        case SdkSidecarTeamErrorAddressUnconfirmed: return sidecarText("team_address_unconfirmed")
        default: return sidecarText("team_rule_bad_other")
        }
    }

    // MARK: the marks of what isn't saved

    static func mark(_ markId: String) -> String? {
        switch markId {
        case SdkSidecarTeamRulesMarkAdded: return sidecarText("team_rule_added")
        case SdkSidecarTeamRulesMarkChanged: return sidecarText("team_rule_changed")
        case SdkSidecarTeamRulesMarkRemoved: return sidecarText("team_rule_removed")
        case SdkSidecarTeamRulesMarkMoved: return sidecarText("team_rule_moved")
        case SdkSidecarTeamRulesMarkConflict: return sidecarText("team_rule_conflict")
        default: return nil
        }
    }

    /// The policy's own names, such as hosts and ssh.
    static func kept(_ keys: [String], in textId: String) -> String? {
        keys.isEmpty ? nil : sidecarText(textId, sidecarAddress(keys.joined(separator: ", ")))
    }
}
