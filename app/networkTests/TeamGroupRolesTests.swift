//
//  TeamGroupRolesTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Groups at the identity provider and the roles that follow them.
struct TeamGroupRolesTests {
    private static let person = TeamGroupRolesScreen.Person(
        id: "p", email: "ada@example.com", group: "Engineering", role: nil, isChosen: true, reasonId: "", canTake: true
    )

    private func change(
        _ actId: String, isManaging: Bool = false, lackCount: Int64 = 0, besideCount: Int64 = 0,
        people: [TeamGroupRolesScreen.Person] = [], neededCount: Int64 = 1
    ) -> TeamGroupRolesScreen.Change {
        .init(
            id: 1, actId: actId, stateId: SdkSidecarTeamStepConfirm, group: "Engineering", role: nil,
            isManaging: isManaging, lackCount: lackCount, besideCount: besideCount, people: people,
            neededCount: neededCount, isWaiting: false, canSend: true
        )
    }

    @Test func eachActIsAQuestionOfItsOwn() {
        let ids = [
            SdkSidecarTeamGroupFollow, SdkSidecarTeamGroupUnfollow, SdkSidecarTeamGroupGive, SdkSidecarTeamGroupTake,
        ]
        #expect(Set(ids.map { TeamGroupRolesWords.title(change($0)) }).count == ids.count)
    }

    /// The core's own words for a refusal are for its log. The server's are told.
    @Test func aRefusalSaysWhatHelps() {
        var refused = change(SdkSidecarTeamGroupFollow)
        #expect(TeamGroupRolesWords.refusal(refused) == nil)
        refused.errorId = SdkSidecarTeamGroupErrorPolicy
        #expect(TeamGroupRolesWords.refusal(refused) == sidecarText("team_groups_error_policy"))
        refused.errorId = SdkSidecarTeamErrorPresence
        #expect(TeamGroupRolesWords.refusal(refused) == sidecarText("approval_key_failed"))
        refused.errorId = SdkSidecarTeamErrorRole
        #expect(TeamGroupRolesWords.refusal(refused) == sidecarText("team_reason_role"))
    }

    /// Another warning is another question: a yes to the first doesn't count.
    @Test func anotherWarningIsAnotherQuestion() {
        let plain = change(SdkSidecarTeamGroupFollow)
        var warned = plain
        warned.warnings = [.init(id: SdkSidecarTeamRulesWarnYou, isHard: true, subjects: [], subjectCount: 0, parts: [])]
        #expect(plain.asked != warned.asked)
    }

    /// What a yes brings with it is said, and only where it holds.
    @Test func aRoleThatManagesSaysMore() {
        let plain = TeamGroupRolesWords.effects(change(SdkSidecarTeamGroupFollow))
        let manages = TeamGroupRolesWords.effects(change(
            SdkSidecarTeamGroupFollow, isManaging: true, lackCount: 2, besideCount: 3, neededCount: 2
        ))
        #expect(plain.count == 1)
        #expect(manages.count == 5)
    }

    @Test func eachReasonHasItsWords() {
        let ids = [
            SdkSidecarTeamGroupNoDevice, SdkSidecarTeamGroupWaits, SdkSidecarTeamGroupSignatures,
            SdkSidecarTeamGroupOwner, SdkSidecarTeamGroupOtherRole,
        ]
        #expect(Set(ids.compactMap(TeamGroupRolesWords.reason)).count == ids.count)
        #expect(TeamGroupRolesWords.reason("") == nil)
    }

    /// A group that the provider dropped and one whose role isn't signed both say
    /// so without a tap.
    @Test func whatStandsAgainstAGroupIsShown() {
        func group(isGone: Bool, isUnsigned: Bool) -> TeamGroupRolesScreen.Group {
            .init(
                id: "g", version: 1, name: "Engineering", personCount: 3, outsideCount: 0, role: nil, isGone: isGone,
                isUnsigned: isUnsigned
            )
        }
        #expect(TeamGroupRolesWords.cautions(group(isGone: false, isUnsigned: false)).isEmpty)
        #expect(TeamGroupRolesWords.cautions(group(isGone: true, isUnsigned: true)).count == 2)
    }

    /// Other people in it are another question, so an old press doesn't count
    /// for it.
    @Test func otherPeopleAreAnotherQuestion() {
        let none = change(SdkSidecarTeamGroupGive)
        let one = change(SdkSidecarTeamGroupGive, people: [Self.person])
        #expect(none.asked != one.asked)
        #expect(one.asked == change(SdkSidecarTeamGroupGive, people: [Self.person]).asked)
    }

    @Test func aPersonSaysTheirGroup() throws {
        #expect(try #require(TeamGroupRolesWords.facts(Self.person)).contains("Engineering"))
    }
}
