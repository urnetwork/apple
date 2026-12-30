//
//  PrivacyListTests.swift
//  networkTests
//
//  The long lists of Settings > Privacy (DESIGN-UI T40, T41): which row an act
//  names once a search narrows a list, its groups, and what a list without rows
//  says.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct PrivacyListTests {
    private func entry(_ id: String, isQuestion: Bool = false, isKept: Bool = false) -> PrivacyScreen.Entry {
        .init(
            id: id, index: 0, isQuestion: isQuestion, kind: "", tail: "", maskedContext: "", place: "", run: "",
            decidedBy: "", decidedAt: nil, foundAt: nil, isKept: isKept, canKeep: isQuestion,
            canRedact: isQuestion || isKept, canRedactAll: false, isRedactAdvised: false, leavesCommits: false, copies: []
        )
    }

    private func saved(_ id: String, _ destination: String) -> PrivacyScreen.Saved {
        .init(id: id, index: 0, label: id, destination: destination, savedAt: nil, usedAt: nil, canErase: true)
    }

    /// The third of all is the first that a search leaves, and is still the
    /// third to an act.
    @Test func aRowKeepsItsPlaceAmongAllWhileASearchNarrowsTheList() {
        let list = SdkSidecarPrivacyRowList()
        for (key, index) in [("c", 2), ("f", 5)] {
            let row = SdkSidecarPrivacyRow()
            row.key = key
            row.index = index
            list.add(row)
        }
        let rows = PrivacyController.rows(list)
        #expect(rows.map(\.row.key) == ["c", "f"])
        #expect(rows.map(\.index) == [2, 5])
        #expect(PrivacyController.rows(nil).isEmpty)
    }

    /// What waits for the person comes first, and each entry is in one group.
    @Test func whatWasFoundIsGroupedByItsDecision() {
        let groups = PrivacyWords.groups([
            entry("asked", isQuestion: true), entry("redacted"), entry("kept", isKept: true), entry("redacted too"),
        ])
        #expect(groups.map(\.id) == [
            SdkSidecarPrivacySectionQuestions, SdkSidecarPrivacySectionDecided, SdkSidecarPrivacySectionKept,
        ])
        #expect(groups.map { $0.rows.map(\.id) } == [["asked"], ["redacted", "redacted too"], ["kept"]])
        #expect(groups.map(\.isUrgent) == [true, false, false])
    }

    @Test func savedSecretsAreGroupedByWhereTheyAreUsed() {
        let groups = PrivacyWords.groups([
            saved("one", "https://b.example"), saved("two", "https://a.example"), saved("three", "https://b.example"),
        ])
        #expect(groups.map(\.id) == ["https://b.example", "https://a.example"])
        #expect(groups.map { $0.rows.map(\.id) } == [["one", "three"], ["two"]])
    }

    /// With the last row of a kind its count goes, which is what a press on
    /// takes the filter away again.
    @Test func aFilterGoesWithTheLastRowOfItsKind() {
        var screen = PrivacyScreen()
        screen.questionCount = 1
        screen.decidedCount = 120
        #expect(screen.entryCount == 121)
        #expect(PrivacyWords.section(SdkSidecarPrivacySectionQuestions, of: screen) == SdkSidecarPrivacySectionQuestions)
        screen.questionCount = 0
        #expect(PrivacyWords.section(SdkSidecarPrivacySectionQuestions, of: screen).isEmpty)
        #expect(PrivacyWords.section("", of: screen).isEmpty)
        #expect(PrivacyWords.section("a newer one", of: screen).isEmpty)
    }

    @Test func aSearchThatFindsNothingIsNoEmptyList() {
        #expect(PrivacyWords.nothing(isSaved: false, total: 0) == sidecarText("private_none"))
        #expect(PrivacyWords.nothing(isSaved: true, total: 0) == sidecarText("private_saved_none"))
        for isSaved in [false, true] {
            #expect(PrivacyWords.nothing(isSaved: isSaved, total: 120) == sidecarText("bot_agents_no_match"))
        }
    }

    // MARK: what a redaction doesn't reach (T39)

    @Test func whatARedactionDidNotReachIsSaid() {
        #expect(PrivacyWords.reach(.init()).isEmpty)
        let copy = PrivacyScreen.Copy(provider: "A provider", model: "", label: "", at: nil, isExposed: true)
        let words = PrivacyWords.reach(.init(isUnreached: true, copies: [copy], exportCount: 2))
        #expect(words.contains(sidecarText("private_unreached")))
        #expect(words.contains(sidecarText("private_exports_hold", 2)))
        #expect(words.contains { $0.contains(sidecarText("private_sent")) })
        #expect(!words.contains(sidecarText("private_never_left")))
        #expect(PrivacyWords.reach(.init(hasNeverLeft: true)) == [sidecarText("private_never_left")])
    }

    /// While a notice is on its way nobody is said to have been told.
    @Test func theTeamIsToldOnceEveryNoticeWentOut() {
        var screen = PrivacyScreen()
        #expect(PrivacyWords.team(screen).isEmpty)
        screen.teamNoticeCount = 3
        #expect(PrivacyWords.team(screen) == [sidecarText("private_team_told", 3)])
        screen.isTeamDeliveryPending = true
        #expect(PrivacyWords.team(screen) == [sidecarText("private_team_pending")])
        screen.teamFlagCount = 1
        #expect(PrivacyWords.team(screen).last == sidecarText("private_team_flagged", 1))
    }

    // MARK: the entries of the Team's record that are flagged to the person

    /// Only an Owner or an Admin is given the way to erase an entry, by the log
    /// that it is in. Its author reads who can.
    @Test func onlyWhoMayEraseAFlaggedEntryIsGivenTheWay() {
        let list = SdkSidecarPrivacyTeamFlagList()
        for (id, canErase) in [("b", true), ("c", false)] {
            let flag = SdkSidecarPrivacyTeamFlag()
            let fields = SdkStringList()
            fields?.add("ContextBody.project")
            flag.entryId = id
            flag.logId = "log of \(id)"
            flag.fields = fields
            flag.canErase = canErase
            list.add(flag)
        }
        let flags = PrivacyScreen.teamFlags(list)
        #expect(flags.map(\.entryId) == ["b", "c"] && flags.map(\.canErase) == [true, false])
        #expect(flags.map(\.logId) == ["log of b", "log of c"])
        #expect(PrivacyTeamFlagWords.title(flags[1]).contains("c"))
        #expect(PrivacyTeamFlagWords.fields(flags[0])?.contains("ContextBody.project") == true)
        #expect(PrivacyScreen.teamFlags(nil).isEmpty)
    }

    /// How many aren't listed is said under those that are.
    @Test func whatFollowsIsSaidUnderTheFlaggedEntries() {
        var screen = PrivacyScreen()
        screen.teamFlagMoreCount = 3
        #expect(PrivacyTeamFlagWords.more(screen) == nil)
        screen.teamFlags = [.init(entryId: "b", logId: "a", fields: [], canErase: false)]
        #expect(PrivacyTeamFlagWords.more(screen) == sidecarText("private_flags_more", 3))
        #expect(PrivacyTeamFlagWords.fields(screen.teamFlags[0]) == nil)
        screen.teamFlagMoreCount = 0
        #expect(PrivacyTeamFlagWords.more(screen) == nil)
    }

    // MARK: saving a secret

    @Test func eachRefusalOfASaveHasItsWords() {
        #expect(PrivacyWords.saveFailed("") == nil)
        #expect(PrivacyWords.saveFailed(SdkSidecarSecretSaveErrorUnsure) == sidecarText("private_save_unsure"))
        #expect(PrivacyWords.saveFailed("of a newer sdk") == sidecarText("private_save_failed"))
        #expect(PrivacyWords.name(error: "", count: 64) == nil)
        #expect(PrivacyWords.name(error: SdkSidecarSecretSaveNameTaken, count: 64)
            == sidecarText("private_save_name_taken"))
    }
}
