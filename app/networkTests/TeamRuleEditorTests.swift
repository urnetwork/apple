//
//  TeamRuleEditorTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Editing the Team's access rules and a group's people, where the sdk leaves it
/// to the app (DESIGN-UI TM6 and TM7).
struct TeamRuleEditorTests {

    // MARK: rules taken over after a long time offline

    private func taken(
        before: Date? = nil, isCompared: Bool = true, gains: [TeamRulesScreen.Effect] = [], stepId: String = ""
    ) -> TeamRulesScreen.Taken {
        .init(
            key: "7", moreCount: 0, beforeAt: before, takenAt: nil, signer: nil, isCompared: isCompared,
            gains: gains, moreGainCount: 0, stepId: stepId
        )
    }

    @Test func theCardSaysWhatItCanTellOfTheRulesItTookOver() {
        let unknown = TeamRulesTakenWords.lines(taken(isCompared: false))
        #expect(unknown.first == sidecarText("team_rules_taken_body_unknown"))
        #expect(unknown.last == sidecarText("team_rules_taken_unknown"))
        #expect(TeamRulesTakenWords.lines(taken()).last == sidecarText("team_rules_taken_same"))
        let at = Date(timeIntervalSince1970: 1_000_000)
        #expect(TeamRulesTakenWords.lines(taken(before: at)).first != unknown.first)
        #expect(TeamRulesTakenWords.failed(taken()) == nil)
        #expect(TeamRulesTakenWords.failed(taken(stepId: SdkSidecarTeamRulesTakenFailed))
            == sidecarText("team_rules_taken_failed"))
    }

    // MARK: the fields

    @Test func eachKindOfRuleHasItsOwnFields() {
        let access = TeamRuleField.shown(isRequest: false)
        let request = TeamRuleField.shown(isRequest: true)
        #expect(access == [.from, .to, .allow, .ports, .via, .until])
        #expect(request == [.from, .to, .allow, .ports, .approvers, .approvals, .most, .until])
        #expect(Set(TeamRuleField.allCases.map(\.fieldId)).count == TeamRuleField.allCases.count)
    }

    /// What a newer policy has stays as it is written, and is never left out.
    @Test func whatHasNoWordStaysAsThePolicyWritesIt() {
        #expect(TeamRuleEditorWords.way("teleport").contains("teleport"))
        let part = TeamRulePart(
            id: "autogroup:moon", kindId: SdkSidecarTeamRulePartEveryone, name: "moon"
        )
        #expect(TeamRuleEditorWords.title(part).contains("autogroup:moon"))
        for way in TeamRuleEditorWords.ways {
            #expect(TeamRuleEditorWords.way(way) != "team_rule_way_\(way)", "\(way)")
        }
    }

    @Test func everyProblemHasAReason() {
        for id in ["of a newer sdk", "", SdkSidecarTeamRuleProblemEmpty, SdkSidecarTeamRuleProblemLimit] {
            let words = TeamRuleEditorWords.problem(.init(ruleId: "", fieldId: "", reasonId: id, value: ""))
            #expect(!words.isEmpty && !words.contains("newer sdk"), "\(id)")
        }
    }

    /// Going back from a new rule asks only once something is in it.
    @Test func anUntouchedNewRuleIsLeftWithoutAQuestion() {
        func editor(_ rowKey: String, changed: Bool, name: String = "") -> TeamRuleEditor {
            let editor = SdkSidecarTeamRuleEditor()
            editor.rowKey = rowKey
            editor.changed = changed
            editor.name = name
            return TeamRuleEditor(editor)
        }
        #expect(!editor("", changed: true).isWorthAsking)
        #expect(editor("", changed: true, name: "Support").isWorthAsking)
        #expect(!editor("rule", changed: false, name: "Support").isWorthAsking)
        #expect(editor("rule", changed: true).isWorthAsking)
    }

    // MARK: the marks

    private func rule(_ markId: String, wanted wantedId: String = "", canMove: Bool = false) -> TeamRule {
        let row = SdkSidecarTeamAccessRuleRow()
        row.kindId = SdkSidecarTeamAccessRuleGrant
        row.number = 1
        row.markId = markId
        row.wantedId = wantedId
        row.canMove = canMove
        row.canMoveUp = true
        return TeamRule(row)
    }

    @Test func aRuleThatIsNotSavedSaysSoFirst() {
        #expect(TeamRuleEditorWords.mark("") == nil)
        let line = rule(SdkSidecarTeamRulesMarkRemoved).lines(withFrom: true)
        #expect(line.hasPrefix(sidecarText("team_rule_removed")))
        #expect(!rule("").lines(withFrom: true).hasPrefix(sidecarText("team_rule_removed")))
    }

    /// The person's version and what became of the other admin's differ.
    @Test func aConflictSaysWhatThePersonWanted() {
        let changed = TeamRulesWords.unsaved(
            rule(SdkSidecarTeamRulesMarkConflict, wanted: SdkSidecarTeamRulesMarkChanged)
        )
        let removed = TeamRulesWords.unsaved(
            rule(SdkSidecarTeamRulesMarkConflict, wanted: SdkSidecarTeamRulesMarkRemoved)
        )
        #expect(changed != removed)
        #expect(changed != TeamRulesWords.unsaved(rule(SdkSidecarTeamRulesMarkChanged)))
    }

    /// Where a search or a role leaves rules out, no place means anything.
    @Test func aRuleMovesOnlyWhereItCan() {
        #expect(!rule("").canMoveUp)
        #expect(rule("", canMove: true).canMoveUp)
        #expect(!rule("", canMove: true).canMoveDown)
    }

    // MARK: the draft

    @Test func theDraftSaysWhyItCannotBeReviewed() {
        #expect(TeamRulesDraftWords.notes(TeamRulesDraft(editCount: 2)).count == 1)
        let offline = TeamRulesDraft(editCount: 2, reviewReasonId: SdkSidecarTeamNotOffline)
        #expect(TeamRulesDraftWords.notes(offline).count == 2)
        // how many conflicts there are is the reason
        let conflict = TeamRulesDraft(editCount: 2, conflictCount: 1, reviewReasonId: "conflict")
        #expect(TeamRulesDraftWords.notes(conflict).count == 2)
    }

    // MARK: the review

    private func change(
        _ changeId: String = SdkSidecarTeamRulesEdits, state stateId: String = SdkSidecarTeamRulesStepConfirm
    ) -> TeamRulesScreen.Change {
        .init(id: 1, changeId: changeId, stateId: stateId, added: [], removed: [], leftOut: [], errorId: "")
    }

    /// Nobody saves what this app can't say.
    @Test func whatHasNoWordCannotBeSaved() {
        #expect(TeamRulesReviewWords.isTold(change()))
        #expect(!TeamRulesReviewWords.isTold(change("of a newer sdk")))
        var warned = change()
        warned.warnings = [.init(id: "of a newer sdk", isHard: false, subjects: [], subjectCount: 0, parts: [])]
        #expect(!TeamRulesReviewWords.isTold(warned))
        // and it is on the page all the same
        #expect(!TeamRulesReviewWords.warning(warned.warnings[0]).isEmpty)
        var marked = change()
        marked.items = [.init(markId: "of a newer sdk", before: "", after: "", group: "", email: "")]
        #expect(!TeamRulesReviewWords.isTold(marked))
        var gained = change()
        gained.gains = [
            .init(kindId: "of a newer sdk", who: [], whoCount: 0, to: [], toCount: 0, what: nil, ways: [], ports: []),
        ]
        #expect(!TeamRulesReviewWords.isTold(gained))
    }

    /// What somebody else changed comes in force with the save, so it is named,
    /// and another change of theirs is asked about again.
    @Test func whatOthersChangedIsNamedBeforeTheSave() {
        var pending = change()
        pending.pending = [.init(recordId: SdkSidecarTeamRecordPolicy, signer: nil)]
        #expect(TeamRulesReviewWords.isTold(pending))
        #expect(TeamRulesReviewWords.asked(pending) != TeamRulesReviewWords.asked(change()))
        // dropped is not the same as put in force
        let dropped = TeamRulesScreen.Change(
            id: 1, changeId: SdkSidecarTeamRulesEdits, stateId: SdkSidecarTeamRulesStepConfirm, added: [], removed: [],
            leftOut: pending.pending, errorId: ""
        )
        #expect(TeamRulesReviewWords.asked(pending) != TeamRulesReviewWords.asked(dropped))
        let names = [
            SdkSidecarTeamRecordServices, SdkSidecarTeamRecordVersions, SdkSidecarTeamRecordPolicy,
            SdkSidecarTeamRecordBridge, "of a newer sdk",
        ].map { TeamRulesWords.record(.init(recordId: $0, signer: nil)).label }
        #expect(Set(names).count == names.count)
        #expect(names.last == sidecarText("team_rules_left_other"))
    }

    /// The yes to a warning is given on the page, and doesn't start it anew.
    @Test func whatSaveAgreesToIsReadAgainOnlyWhereItChanged() {
        let one = change()
        var understood = one
        understood.isUnderstood = true
        #expect(TeamRulesReviewWords.asked(understood) == TeamRulesReviewWords.asked(one))
        var other = one
        other.items = [
            .init(markId: SdkSidecarTeamRulesMarkRemoved, before: "{}", after: "", group: "", email: ""),
        ]
        #expect(TeamRulesReviewWords.asked(other) != TeamRulesReviewWords.asked(one))
        // whoever leaves the group that a role follows loses the role
        var follows = other
        follows.items[0].followsGroup = "support-team"
        #expect(TeamRulesReviewWords.asked(follows) != TeamRulesReviewWords.asked(other))
    }

    /// Whose repos move and which cloud computers nobody gets into is part of
    /// what Save agrees to.
    @Test func whatAChangeMovesIsReadBeforeTheSave() {
        let one = change()
        var moved = one
        moved.repos = [.init(id: "repo", addedCount: 2, removedCount: 0)]
        #expect(TeamRulesReviewWords.asked(moved) != TeamRulesReviewWords.asked(one))
        let words = TeamRulesReviewWords.repo(moved.repos[0])
        #expect(words.contains(sidecarText("team_rules_repo_gains", 2.formatted())))
        #expect(!words.contains(sidecarText("team_rules_repo_loses", 0.formatted())))
        var closed = one
        closed.closedEnclaves = [.init(id: "tag:enclave", kindId: SdkSidecarTeamAccessTag, name: "enclave")]
        #expect(TeamRulesReviewWords.asked(closed) != TeamRulesReviewWords.asked(one))
    }

    @Test func onlyAReviewThatIsOverHasAnOutcome() {
        for id in [
            SdkSidecarTeamRulesStepReading, SdkSidecarTeamRulesStepConfirm, SdkSidecarTeamRulesStepBlocked,
            SdkSidecarTeamRulesStepSaving,
        ] {
            #expect(TeamRulesReviewWords.outcome(change(state: id)) == nil, "\(id)")
        }
        let saved = TeamRulesReviewWords.outcome(change(state: SdkSidecarTeamRulesStepDone))
        for id in [
            SdkSidecarTeamRulesStepChanged, SdkSidecarTeamRulesStepSame, SdkSidecarTeamRulesStepFailed,
            "of a newer sdk",
        ] {
            let words = TeamRulesReviewWords.outcome(change(state: id))
            #expect(words != nil && words != saved, "\(id)")
        }
    }

    /// A list that is cut says how many it leaves out.
    @Test func namesThatAreCutSayHowManyMore() {
        let one = TeamRulesScreen.Subject(
            memberId: "m", email: "ada@example.com", isMe: false, deviceId: "", deviceName: "", isRecovery: false
        )
        #expect(!TeamRulesReviewWords.names([one], of: 1).contains("12"))
        #expect(TeamRulesReviewWords.names([one], of: 13).contains("12"))
    }

    /// The controller's own pages are no key of the list's.
    @Test func theEditorAndTheReviewAreNoDetailOfTheList() {
        #expect(TeamRulesDetail(TeamRulesDetail.review) == nil)
        #expect(TeamRulesDetail(TeamRulesDetail.newRule(3)) == nil)
    }
}
