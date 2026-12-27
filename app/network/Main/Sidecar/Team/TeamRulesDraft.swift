//
//  TeamRulesDraft.swift
//  URnetwork
//
//  What a person changed in the Team's access rules and hasn't saved
//  (DESIGN-UI TM6 and TM7; the sdk's sidecar_team_rules_draft.go and
//  sidecar_team_rules_editor.go), as the page of the rules and the page of a
//  group share it. The sdk has the draft; nothing of it is signed or sent
//  before it was shown as a change.
//

import Foundation
import URnetworkSdk

/// One draft of the whole policy, so both pages show the same.
struct TeamRulesDraft: Equatable {
    /// 0 for no draft
    var editCount: Int64 = 0
    /// of them those that somebody else's change stands against
    var conflictCount: Int64 = 0
    /// why it can't be reviewed now, "" where it can
    var reviewReasonId = ""
}

/// The times that the draft was thrown away on a page, each counted once the
/// sdk has none any more. A draft that ends in another way, such as by typing the
/// saved name again, is none of them.
struct TeamDraftDiscards {
    private(set) var count = 0
    private var isBegun = false

    mutating func begin() { isBegun = true }

    mutating func see(_ draft: TeamRulesDraft) {
        if isBegun, draft.editCount == 0 {
            isBegun = false
            count += 1
        }
    }
}

/// One entry of a rule's field, or one to choose for it.
struct TeamRulePart: Identifiable, Equatable {
    /// as the policy writes it, which the sdk's calls take
    let id: String
    /// an SdkSidecarTeamRulePart*, or SdkSidecarTeamAccessGroup,
    /// SdkSidecarTeamAccessTag or SdkSidecarTeamAccessDevice
    let kindId: String
    let name: String
    /// a device's: whose it is
    let email: String
    /// a person who left the Team, or what isn't there
    let isGone: Bool

    init(id: String, kindId: String, name: String, email: String = "", isGone: Bool = false) {
        self.id = id
        self.kindId = kindId
        self.name = name
        self.email = email
        self.isGone = isGone
    }

    init(_ part: SdkSidecarTeamRulePart) {
        self.init(id: part.text, kindId: part.kindId, name: part.name, email: part.email, isGone: part.gone)
    }

    static func all(_ list: SdkSidecarTeamRulePartList?) -> [TeamRulePart] {
        sidecarValues(list?.len(), { list?.get($0) }, TeamRulePart.init)
    }
}

/// Something that the policy doesn't take.
struct TeamRuleProblem: Equatable {
    /// the rule it is about, "" for the one that is open, or for none
    let ruleId: String
    /// an SdkSidecarTeamRuleField*, "" for the whole rule
    let fieldId: String
    let reasonId: String
    /// what is refused, as it was written
    let value: String

    init(ruleId: String, fieldId: String, reasonId: String, value: String) {
        self.ruleId = ruleId
        self.fieldId = fieldId
        self.reasonId = reasonId
        self.value = value
    }

    init(_ problem: SdkSidecarTeamRuleProblem) {
        self.init(
            ruleId: problem.rowKey, fieldId: problem.fieldId, reasonId: problem.reasonId, value: problem.value
        )
    }
}

/// The rule that is open to be made or changed.
struct TeamRuleEditor {
    /// One thing that a rule can allow.
    struct Way: Identifiable, Equatable {
        /// DESIGN §8.4's name for it
        let id: String
        let isOn: Bool
    }

    let id: Int64
    /// the rule it changes, "" for a new one
    let ruleId: String
    /// SdkSidecarTeamAccessRuleGrant or SdkSidecarTeamAccessRuleRequest
    let kindId: String
    let name: String
    let note: String
    let from: [TeamRulePart]
    let to: [TeamRulePart]
    let ways: [Way]
    /// none for every port
    let ports: [TeamRulePart]
    let via: [TeamRulePart]
    let until: Date?
    let approvers: [TeamRulePart]
    let approverCount: Int64
    /// SdkSidecarTeamRuleNoEnd for no end
    let mostMillis: Int64
    /// the times to choose from, shortest first, `mostMillis` among them
    let mostChoices: [Int64]
    /// what the policy says of it beside these, which stays
    let comment: String
    let keptKeys: [String]
    /// what can be chosen for one of the fields, "" for none
    let choiceFieldId: String
    let choiceQuery: String
    let choices: [TeamRulePart]
    let hasMoreChoices: Bool
    let problem: TeamRuleProblem?
    /// somebody else changed the rule in the policy while it was open
    let isChangedMeanwhile: Bool
    /// it differs from the draft's, which a new one always does
    let isChanged: Bool
    let canKeep: Bool

    var isNew: Bool { ruleId.isEmpty }
    var isRequest: Bool { kindId == SdkSidecarTeamAccessRuleRequest }

    /// Something that the person wrote or chose would be lost by going back: of
    /// a new rule only once there is something in it.
    var isWorthAsking: Bool {
        guard isNew else { return isChanged }
        return !name.isEmpty || !note.isEmpty || until != nil || ways.contains(where: \.isOn)
            || !(from + to + ports + via + approvers).isEmpty
    }

    init(_ editor: SdkSidecarTeamRuleEditor) {
        id = editor.id_
        ruleId = editor.rowKey
        kindId = editor.kindId
        name = editor.name
        note = editor.note
        from = TeamRulePart.all(editor.from)
        to = TeamRulePart.all(editor.to)
        ways = sidecarValues(editor.ways?.len(), { editor.ways?.get($0) }) { .init(id: $0.wayId, isOn: $0.on) }
        ports = TeamRulePart.all(editor.ports)
        via = TeamRulePart.all(editor.via)
        until = sidecarDate(millis: editor.expiresMillis)
        approvers = TeamRulePart.all(editor.approvers)
        approverCount = editor.approverCount
        mostMillis = editor.maxDurationMillis
        mostChoices = sidecarNumbers(editor.maxDurationChoices)
        comment = editor.comment
        keptKeys = editor.keptKeys.map(sidecarStrings) ?? []
        choiceFieldId = editor.choiceFieldId
        choiceQuery = editor.choiceQuery
        choices = TeamRulePart.all(editor.choices)
        hasMoreChoices = editor.moreChoices
        problem = editor.problem.map(TeamRuleProblem.init)
        isChangedMeanwhile = editor.changedMeanwhile
        isChanged = editor.changed
        canKeep = editor.canKeep
    }

    /// The entries of one of the fields that hold some.
    func parts(_ field: TeamRuleField) -> [TeamRulePart] {
        switch field {
        case .from: return from
        case .to: return to
        case .ports: return ports
        case .via: return via
        case .approvers: return approvers
        case .allow, .approvals, .most, .until: return []
        }
    }
}

/// What a rule says that opens a sheet of its own, in the page's order.
enum TeamRuleField: String, Identifiable, CaseIterable {
    case from
    case to
    case allow
    case ports
    case via
    case approvers
    case approvals
    case most
    case until

    var id: String { rawValue }

    /// The sdk's name for it.
    var fieldId: String {
        switch self {
        case .from: return SdkSidecarTeamRuleFieldFrom
        case .to: return SdkSidecarTeamRuleFieldTo
        case .allow: return SdkSidecarTeamRuleFieldAllow
        case .ports: return SdkSidecarTeamRuleFieldPorts
        case .via: return SdkSidecarTeamRuleFieldVia
        case .approvers: return SdkSidecarTeamRuleFieldApprovers
        case .approvals: return SdkSidecarTeamRuleFieldCount
        case .most: return SdkSidecarTeamRuleFieldMaxDuration
        case .until: return SdkSidecarTeamRuleFieldExpires
        }
    }

    /// Who approves is said of a rule by which people ask, and what stands
    /// between of one that gives access at once.
    static func shown(isRequest: Bool) -> [TeamRuleField] {
        allCases.filter { field in
            switch field {
            case .approvers, .approvals, .most: return isRequest
            case .via: return !isRequest
            case .from, .to, .allow, .ports, .until: return true
            }
        }
    }
}

/// The calls that both pages have for the one draft.
extension TeamRulesDraft {
    init(_ state: SdkSidecarTeamRulesDraftState?) {
        self.init(
            editCount: state?.editCount ?? 0, conflictCount: state?.conflictCount ?? 0,
            reviewReasonId: state?.reviewReasonId ?? ""
        )
    }
}

protocol TeamRulesDrafting {
    func discardDraft()
    /// Works out what saving the draft does, and shows it.
    func review()
    func confirm(_ change: TeamRulesScreen.Change)
    func close(_ change: TeamRulesScreen.Change)
    /// The person's yes to a warning that needs one of its own.
    func understand(_ change: TeamRulesScreen.Change, isUnderstood: Bool)
    /// Takes a test out of the policy that it would fail. The change is worked
    /// out again.
    func removeTest(_ id: String, from change: TeamRulesScreen.Change)
    /// Takes people out of the rules who left the Team, in the same way.
    func dropDeparted(from change: TeamRulesScreen.Change)
}
