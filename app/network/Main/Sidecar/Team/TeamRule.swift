//
//  TeamRule.swift
//  URnetwork
//
//  One rule of the Team's policy (DESIGN §8.4), as a role's page and the page
//  of all rules draw it. What the policy writes stays as it is written: its
//  selectors, its action names and its ports.
//

import Foundation
import URnetworkSdk

struct TeamRule: SidecarRow {
    let id: String
    let version: Int64
    /// SdkSidecarTeamAccessRuleGrant or SdkSidecarTeamAccessRuleRequest
    let kindId: String
    /// its place among the policy's rules of its kind, from 1
    let number: Int64
    /// written by a person, "" for none
    let name: String
    let note: String
    let from: [String]
    let to: [String]
    let allow: [String]
    /// none for every port
    let ports: [String]
    /// what stands between the two
    let via: [String]
    let until: Date?
    let isExpired: Bool
    /// of a rule that gives access once somebody approved a request: who may,
    /// how many of them it takes, and for how long at most
    let approvers: [String]
    let approverCount: Int64
    let most: TimeInterval
    /// what the person's draft does with it, an SdkSidecarTeamRulesMark*, "" for
    /// nothing. A changed one is as it will be
    let markId: String
    /// of a conflict: what the person wanted, SdkSidecarTeamRulesMarkChanged or
    /// SdkSidecarTeamRulesMarkRemoved
    let wantedId: String
    /// it can stand elsewhere among the rules of its kind
    let canMoveUp: Bool
    let canMoveDown: Bool
    /// what the policy says of it beside all this
    let comment: String
    let keptKeys: [String]

    var isRequest: Bool { kindId == SdkSidecarTeamAccessRuleRequest }

    init(_ row: SdkSidecarTeamAccessRuleRow) {
        id = row.key
        version = row.version
        kindId = row.kindId
        number = row.number
        name = row.name
        note = row.note
        from = row.from.map(sidecarStrings) ?? []
        to = row.to.map(sidecarStrings) ?? []
        allow = row.allow.map(sidecarStrings) ?? []
        ports = row.ports.map(sidecarStrings) ?? []
        via = row.via.map(sidecarStrings) ?? []
        until = sidecarDate(millis: row.expiresMillis)
        isExpired = row.expired
        approvers = row.approvers.map(sidecarStrings) ?? []
        approverCount = row.approverCount
        most = TimeInterval(row.maxDurationMillis) / 1000
        markId = row.markId
        wantedId = row.wantedId
        canMoveUp = row.canMove && row.canMoveUp
        canMoveDown = row.canMove && row.canMoveDown
        comment = row.comment
        keptKeys = row.keptKeys.map(sidecarStrings) ?? []
    }
}

extension TeamRule {
    /// Its number, by which people speak of it, and its name where it has one.
    var title: String {
        KitRules.facts([
            sidecarText("team_role_rule_number", number.formatted()), name.isEmpty ? nil : sidecarName(name),
        ]) ?? ""
    }

    /// In a list, a line each: what isn't saved of it and where it leads, with
    /// what, when it counts, and what its writer noted. `withFrom` where the page isn't of one of those it
    /// is for.
    func lines(withFrom: Bool) -> String {
        let leads = withFrom
            ? sidecarText("team_rules_line", Self.written(from), Self.written(to)) : Self.written(to)
        let with = KitRules.facts([
            Self.written(allow), ports.isEmpty ? nil : sidecarText("team_rules_ports", Self.written(ports)),
        ])
        return ([KitRules.facts([TeamRuleEditorWords.mark(markId), leads]), with].compactMap { $0 } + notes).joined(separator: "\n")
    }

    /// Everything that it says, for its own page.
    var facts: [KitFact] {
        [
            Self.fact("approval_field_from", from),
            Self.fact("approval_field_reaches", to),
            Self.fact("approval_field_allows", allow),
            Self.fact("approval_field_ports", ports),
            Self.fact("team_rules_via", via),
            Self.fact("team_rules_approvers", approvers),
            // one is what a person expects
            1 < approverCount
                ? KitFact(label: sidecarText("team_rules_approvals_needed"), value: approverCount.formatted()) : nil,
            0 < most ? KitFact(label: sidecarText("team_rules_at_most"), value: Self.time(most)) : nil,
        ].compactMap { $0 }
    }

    /// When it counts, and what its writer noted.
    var notes: [String] {
        [
            isRequest ? sidecarText("team_role_rule_request") : nil,
            isExpired
                ? String(localized: "Expired")
                : until.flatMap {
                    KitRules.facts([
                        String(localized: "Expires"), $0.formatted(date: .abbreviated, time: .shortened),
                    ])
                },
            note.isEmpty ? nil : note,
        ].compactMap { $0 }
    }

    private static func fact(_ label: String, _ values: [String]) -> KitFact? {
        values.isEmpty ? nil : KitFact(label: sidecarText(label), value: written(values))
    }

    /// As the policy writes them, read left to right.
    private static func written(_ values: [String]) -> String {
        sidecarAddress(values.joined(separator: ", "))
    }

    static func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes], width: .wide))
    }
}
