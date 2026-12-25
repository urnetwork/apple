//
//  TeamOwnRoleTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// A Team's own roles and the rights they give (DESIGN-UI TM5 and TM6), where
/// the sdk leaves it to the app.
struct TeamOwnRoleTests {

    private static let rights = [
        SdkSidecarTeamRightRead, SdkSidecarTeamRightPolicy, SdkSidecarTeamRightDevices, SdkSidecarTeamRightPeople,
        SdkSidecarTeamRightKeys, SdkSidecarTeamRightBilling,
    ]

    // MARK: the rights

    @Test func everyRightHasItsOwnWords() {
        #expect(Set(Self.rights.compactMap(TeamOwnRoleWords.right)).count == Self.rights.count)
        #expect(TeamOwnRoleWords.right("of a newer sdk") == nil)
        #expect(TeamOwnRoleWords.rights([]) == nil)
        #expect(TeamOwnRoleWords.rights(["of a newer sdk"]) == nil)
    }

    /// A right that can't be changed says why, also for a reason that this app
    /// doesn't know.
    @Test func aRightThatIsOffSaysWhy() {
        #expect(TeamOwnRoleWords.reason("") == nil)
        for id in [
            SdkSidecarTeamRightNotYours, SdkSidecarTeamRightNoAdmin, SdkSidecarTeamRightTooFew,
            SdkSidecarTeamRightNeedsRead, SdkSidecarTeamRightNoPeople, SdkSidecarTeamRightNoDevice,
            SdkSidecarTeamRightOff, "of a newer sdk",
        ] {
            #expect(TeamOwnRoleWords.reason(id)?.isEmpty == false, "\(id)")
        }
    }

    // MARK: what is signed

    private func move(gains: [String] = [], loses: [String] = [], email: String = "ada@example.com")
        -> TeamOwnRoleScreen.Move {
        .init(memberId: "0190-member", email: email, isMe: false, gains: gains, loses: loses)
    }

    /// Nobody signs for a person or a right that the page can't name.
    @Test func onlyWhatThePageNamesCanBeSigned() {
        #expect(TeamOwnRoleWords.isTold([move(gains: [SdkSidecarTeamRightRead])]))
        #expect(TeamOwnRoleWords.isTold([move(loses: Self.rights)]))
        #expect(!TeamOwnRoleWords.isTold([]))
        #expect(!TeamOwnRoleWords.isTold([move()]))
        #expect(!TeamOwnRoleWords.isTold([move(gains: [SdkSidecarTeamRightRead, "of a newer sdk"])]))
        #expect(!TeamOwnRoleWords.isTold([
            move(gains: [SdkSidecarTeamRightRead]), move(loses: ["of a newer sdk"]),
        ]))
    }

    private func waiting(_ changeId: String, rights: [TeamOwnRoleScreen.Move] = []) -> TeamRulesScreen.Waiting {
        .init(
            id: "c", changeId: changeId, subject: nil, roleId: "", tags: [], isCompromised: false, roles: [],
            rights: rights, roleName: "Support", needed: nil, signers: [], signedCount: 1, neededCount: 2, endsAt: nil,
            waitsForTime: false, reasonId: ""
        )
    }

    /// The second admin reads the same people and rights as the first, or gets
    /// no Sign.
    @Test func aWaitingChangeOfRightsIsSignedOnlyWithItsPeople() {
        let told = waiting(SdkSidecarTeamChangeRoleRights, rights: [move(gains: [SdkSidecarTeamRightKeys])])
        #expect(TeamRulesWords.isTold(told))
        #expect(TeamRulesWords.reason(told) == nil)
        let bare = waiting(SdkSidecarTeamChangeRoleRights)
        #expect(!TeamRulesWords.isTold(bare))
        #expect(TeamRulesWords.reason(bare) != nil)
        // another kind that has them all the same isn't understood
        #expect(!TeamRulesWords.isTold(waiting(SdkSidecarTeamChangeRoles, rights: told.rights)))
        #expect(TeamRulesWords.isTold(waiting(SdkSidecarTeamChangeRoles)))
        #expect(TeamRulesWords.asked(told) != TeamRulesWords.asked(bare))
    }

    @Test func aPersonsLinesSayWhatTheyGetAndLose() {
        let both = TeamOwnRoleWords.lines(move(gains: [SdkSidecarTeamRightRead], loses: [SdkSidecarTeamRightKeys]))
        #expect(both.split(separator: "\n").count == 2)
        // without an address the id says who it is
        #expect(TeamOwnRoleWords.lines(move(gains: [SdkSidecarTeamRightRead], email: ""))
            .split(separator: "\n").count == 2)
    }

    // MARK: who has them

    private func holder(
        inRole: Bool = true, on: Bool = false, chosen: Bool = false, accessOnly: Bool = false, reason: String = ""
    ) -> TeamOwnRoleScreen.Holder {
        .init(
            id: "0190-member", version: 1, email: "ada@example.com", isMe: false, isInRole: inRole, isOn: on,
            isChosen: chosen, hasAccessOnly: accessOnly, reasonId: reason
        )
    }

    @Test func aRowSaysWhichHalfAPersonHas() {
        #expect(TeamOwnRoleWords.facts(holder(on: true, chosen: true)) == nil)
        let access = TeamOwnRoleWords.facts(holder(accessOnly: true))
        let left = TeamOwnRoleWords.facts(holder(inRole: false, on: true, chosen: true))
        #expect(access != nil && left != nil && access != left)
        #expect(TeamOwnRoleWords.facts(holder(reason: SdkSidecarTeamRightNoDevice)) != nil)
    }

    @Test func aSearchFindsByAddressAndByTheStartOfTheId() {
        #expect(TeamOwnRoleWords.isFound(holder(), by: ""))
        #expect(TeamOwnRoleWords.isFound(holder(), by: " ADA "))
        #expect(TeamOwnRoleWords.isFound(holder(), by: "0190"))
        #expect(!TeamOwnRoleWords.isFound(holder(), by: "member"))
    }

    /// Leaving asks, and Review is on, only while something differs from what
    /// was signed.
    @Test func thePageKnowsWhetherSomethingWasChosen() {
        var screen = TeamOwnRoleScreen()
        screen.rights = [.init(id: SdkSidecarTeamRightRead, isOn: true, isChosen: true, reasonId: "")]
        #expect(!screen.hasChosenRights)
        screen.rights = [.init(id: SdkSidecarTeamRightRead, isOn: false, isChosen: true, reasonId: "")]
        #expect(screen.hasChosenRights)
        screen.rights = []
        let rows = [holder(on: true, chosen: false)]
        let isApplied = screen.holders.apply(
            reset: true, edits: [.init(start: 0, removed: 0, added: 1)], count: 1, edges: .init(totalCount: 1)
        ) { rows[$0] }
        #expect(isApplied && screen.hasChosenRights)
    }

    // MARK: the role

    @Test func theSizesHaveNoneAndTheRolesOwn() {
        let role = TeamOwnRoleScreen.Role(
            id: "r", name: "Support", isForPeople: true, isForDevices: false, rangeSize: 48, rangeSizes: [16, 64],
            isNew: false, nameErrorId: ""
        )
        #expect(TeamOwnRoleWords.sizes(of: role) == [0, 16, 48, 64])
        #expect(TeamOwnRoleWords.addresses(0) != TeamOwnRoleWords.addresses(16))
    }

    @Test func whyARoleIsRefusedIsSaid() {
        #expect(TeamOwnRoleWords.error("") == nil)
        for id in [
            SdkSidecarTeamRoleHasRights, SdkSidecarTeamRoleNameEmpty, SdkSidecarTeamRoleNameTaken,
            SdkSidecarTeamRoleNameTooLong, SdkSidecarTeamRoleNameNotAllowed, "of a newer sdk",
        ] {
            #expect(TeamOwnRoleWords.error(id)?.isEmpty == false, "\(id)")
        }
    }

    private func role(_ kindId: String) -> TeamRolesScreen.Role {
        .init(
            id: "r", version: 1, kindId: kindId, roleId: "", name: "support", isFromDirectory: false,
            personCount: 0, deviceCount: 0, ruleCount: 0, rangeId: "", range: "", rangeSize: 0, rangeTaken: 0,
            markId: ""
        )
    }

    /// The built-in roles have a heading only under the Team's own.
    @Test func theListIsHeadedByKind() {
        let kinds = [
            SdkSidecarTeamAccessOwn, SdkSidecarTeamAccessBuiltIn, SdkSidecarTeamAccessGroup, SdkSidecarTeamAccessTag,
        ].map(role)
        #expect(kinds.allSatisfy(TeamRolesWords.isKnown))
        #expect(!TeamRolesWords.isKnown(role("of a newer sdk")))
        let heads = kinds.map { TeamRolesWords.group($0, hasOwn: true) }
        #expect(Set(heads).count == 3 && !heads.contains(""))
        #expect(TeamRolesWords.group(kinds[1], hasOwn: false).isEmpty)
    }
}
