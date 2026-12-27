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
        id: "p", email: "ada@example.com", group: "Engineering", role: nil, isChosen: true, reasonId: ""
    )

    private func change(
        _ actId: String, isManaging: Bool = false, lackCount: Int64 = 0, besideCount: Int64 = 0,
        people: [TeamGroupRolesScreen.Person] = [], neededCount: Int64 = 1
    ) -> TeamGroupRolesScreen.Change {
        .init(
            id: 1, actId: actId, stateId: SdkSidecarTeamStepConfirm, group: "Engineering", role: nil,
            isManaging: isManaging, lackCount: lackCount, besideCount: besideCount, people: people,
            neededCount: neededCount, isWaiting: false, canSend: true, refusal: nil
        )
    }

    @Test func eachActIsAQuestionOfItsOwn() {
        let ids = [
            SdkSidecarTeamGroupFollow, SdkSidecarTeamGroupUnfollow, SdkSidecarTeamGroupGive, SdkSidecarTeamGroupTake,
        ]
        #expect(Set(ids.map { TeamGroupRolesWords.title(change($0)) }).count == ids.count)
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
