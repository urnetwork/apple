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

    private func move(
        gains: [String] = [], loses: [String] = [], email: String = "ada@example.com", devices: [String] = [],
        addressId: String = ""
    ) -> TeamOwnRoleScreen.Move {
        .init(
            memberId: "0190-member", email: email, isMe: false, roleId: SdkSidecarTeamRoleMember, devices: devices,
            addressId: addressId, gains: gains, loses: loses
        )
    }

    private func rightsChange(
        _ people: [TeamOwnRoleScreen.Move], before: [String] = [], after: [String] = [], needsOwner: Bool = false
    ) -> TeamOwnRoleScreen.RightsChange {
        .init(
            id: 1, stateId: SdkSidecarTeamStepConfirm, before: before, after: after, people: people,
            signaturesNeeded: 1, needsOwner: needsOwner, replacesWaiting: false, endsAt: nil, signatureId: "",
            errorId: "", presenceId: ""
        )
    }

    private func canSign(_ people: [TeamOwnRoleScreen.Move]) -> Bool { TeamOwnRoleWords.canSign(rightsChange(people)) }
    private func isTold(_ people: [TeamOwnRoleScreen.Move]) -> Bool { TeamOwnRoleWords.isTold(rightsChange(people)) }

    /// An address that the server doesn't confirm could be a colleague's, set by
    /// somebody who edits the rules. It gets nothing, and can lose what it has.
    @Test func anUnconfirmedAddressIsGivenNothing() {
        let unconfirmed = SdkSidecarTeamAddressUnconfirmed
        #expect(canSign([move(gains: [SdkSidecarTeamRightRead])]))
        #expect(!canSign([move(gains: [SdkSidecarTeamRightRead], addressId: unconfirmed)]))
        #expect(canSign([move(loses: [SdkSidecarTeamRightRead], addressId: unconfirmed)]))
        // one of them is enough, and a reason of a newer sdk is too
        #expect(!canSign([
            move(gains: [SdkSidecarTeamRightRead]), move(gains: [SdkSidecarTeamRightRead], addressId: "new"),
        ]))
        let waits = waiting(
            SdkSidecarTeamChangeRoleRights, rights: [move(gains: [SdkSidecarTeamRightKeys], addressId: unconfirmed)]
        )
        #expect(!TeamRulesWords.canSign(waits) && TeamRulesWords.reason(waits) != nil)
    }

    /// Whom it is about is said by more than the address.
    @Test func aPersonsLinesNameTheirRoleAndDevices() {
        let lines = TeamOwnRoleWords.lines(move(gains: [SdkSidecarTeamRightRead], devices: ["Ada's laptop"]))
        #expect(lines.contains("Ada's laptop") && lines.contains(TeamWords.role(SdkSidecarTeamRoleMember)))
        #expect(TeamOwnRoleWords.asked([move(devices: ["a"])]) != TeamOwnRoleWords.asked([move(devices: ["b"])]))
    }

    /// Nobody signs for a person or a right that the page can't name.
    @Test func onlyWhatThePageNamesCanBeSigned() {
        #expect(isTold([move(gains: [SdkSidecarTeamRightRead])]))
        #expect(isTold([move(loses: Self.rights)]))
        #expect(!isTold([]))
        #expect(!isTold([move()]))
        #expect(!isTold([move(gains: [SdkSidecarTeamRightRead, "of a newer sdk"])]))
        #expect(!isTold([
            move(gains: [SdkSidecarTeamRightRead]), move(loses: ["of a newer sdk"]),
        ]))
    }

    private func waiting(
        _ changeId: String, rights: [TeamOwnRoleScreen.Move] = [], after: [String] = []
    ) -> TeamRulesScreen.Waiting {
        .init(
            id: "c", changeId: changeId, subject: nil, roleId: "", tags: [], isCompromised: false, roles: [],
            rightsBefore: [], rightsAfter: after, rights: rights, roleName: "Support", needed: nil,
            signers: [], signedCount: 1, neededCount: 2, needsOwner: false,
            endsAt: nil, waitsForTime: false, reasonId: ""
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

    /// Only an Owner gives the right to pay.
    @Test func rightsThatAnOwnerHasToSignSaySo() {
        let pays = [move(gains: [SdkSidecarTeamRightBilling])]
        let owner = rightsChange(pays, needsOwner: true)
        #expect(TeamOwnRoleWords.notes(rightsChange(pays)).isEmpty)
        #expect(TeamOwnRoleWords.notes(owner) == [sidecarText("team_sign_owner_needed")])
        #expect(TeamOwnRoleWords.asked(owner) != TeamOwnRoleWords.asked(rightsChange(pays)))
    }

    /// A role that nobody has changes without people, and says what it may do
    /// before and after.
    @Test func theRightsOfARoleThatNobodyHasCanBeSigned() {
        let read = SdkSidecarTeamRightRead
        let change = rightsChange([], before: [], after: [read])
        #expect(TeamOwnRoleWords.canSign(change))
        #expect(TeamOwnRoleWords.facts(before: [], after: [read]).count == 2)
        #expect(TeamOwnRoleWords.facts(before: [read], after: [read]).isEmpty)
        // nothing changes, or something that this app can't name does
        #expect(!TeamOwnRoleWords.isTold(rightsChange([], before: [read], after: [read])))
        #expect(!TeamOwnRoleWords.isTold(rightsChange([], before: [read], after: [read, "of a newer sdk"])))
        #expect(TeamOwnRoleWords.asked(change) != TeamOwnRoleWords.asked(rightsChange([], before: [read], after: [])))
        // the second admin reads the same
        #expect(TeamRulesWords.reason(waiting(SdkSidecarTeamChangeRoleRights, after: [read])) == nil)
        #expect(!TeamRulesWords.isTold(waiting(SdkSidecarTeamChangeRoles, after: [read])))
    }

    @Test func aPersonsLinesSayWhatTheyGetAndLose() {
        let both = TeamOwnRoleWords.lines(move(gains: [SdkSidecarTeamRightRead], loses: [SdkSidecarTeamRightKeys]))
        #expect(both.split(separator: "\n").count == 3)
        // without an address the id says who it is
        #expect(TeamOwnRoleWords.lines(move(gains: [SdkSidecarTeamRightRead], email: "")).contains("0190"))
    }

    // MARK: who has them

    private func holder(
        inRole: Bool = true, on: Bool = false, chosen: Bool = false, accessOnly: Bool = false, reason: String = "",
        addressId: String = ""
    ) -> TeamOwnRoleScreen.Holder {
        .init(
            id: "0190-member", version: 1, email: "ada@example.com", isMe: false, isInRole: inRole, isOn: on,
            isChosen: chosen, hasAccessOnly: accessOnly, reasonId: reason, addressId: addressId
        )
    }

    @Test func aRowSaysWhichHalfAPersonHas() {
        #expect(TeamOwnRoleWords.facts(holder(on: true, chosen: true)) == nil)
        let access = TeamOwnRoleWords.facts(holder(accessOnly: true))
        let left = TeamOwnRoleWords.facts(holder(inRole: false, on: true, chosen: true))
        #expect(access != nil && left != nil && access != left)
        #expect(TeamOwnRoleWords.facts(holder(reason: SdkSidecarTeamRightNoDevice)) != nil)
    }

    /// Somebody whose address isn't confirmed can only lose the rights.
    @Test func anUnconfirmedHolderCanOnlyBeTakenOut() {
        let unconfirmed = SdkSidecarTeamAddressUnconfirmed
        #expect(!holder(addressId: unconfirmed).canChange)
        #expect(holder(on: true, chosen: true, addressId: unconfirmed).canChange)
        #expect(holder().canChange && !holder(reason: SdkSidecarTeamRightNoDevice).canChange)
        #expect(TeamOwnRoleWords.facts(holder(addressId: unconfirmed)) != nil)
    }

    @Test func aSearchFindsByAddressAndByTheStartOfTheId() {
        #expect(TeamOwnRoleWords.isFound(holder(), by: ""))
        #expect(TeamOwnRoleWords.isFound(holder(), by: " ADA "))
        #expect(TeamOwnRoleWords.isFound(holder(), by: "0190"))
        #expect(!TeamOwnRoleWords.isFound(holder(), by: "member"))
    }

    /// Leaving asks for whatever was chosen, also where it is no change that
    /// can be signed yet.
    @Test func thePageKnowsWhetherSomethingWasChosen() {
        var screen = TeamOwnRoleScreen()
        screen.rights = [.init(id: SdkSidecarTeamRightRead, isOn: true, isChosen: true, reasonId: "")]
        #expect(!screen.hasChosenRights)
        screen.rights = [.init(id: SdkSidecarTeamRightRead, isOn: false, isChosen: true, reasonId: "")]
        #expect(screen.hasChosenRights && !screen.canReviewRights)
        screen.rights = []
        let rows = [holder(on: true, chosen: false)]
        let isApplied = screen.holders.apply(
            reset: true, edits: [.init(start: 0, removed: 0, added: 1)], count: 1, edges: .init(totalCount: 1)
        ) { rows[$0] }
        #expect(isApplied && screen.hasChosenRights)
    }

    private func turnOn(
        _ stateId: String = SdkSidecarTeamStepConfirm, count: Int64 = 0, hasMore: Bool = false
    ) -> TeamOwnRoleScreen.TurnOn {
        .init(
            id: 1, stateId: stateId, devices: [], deviceCount: count, hasMoreDevices: hasMore, errorId: "",
            presenceId: ""
        )
    }

    /// The sheet is open while it looks which devices pause. Nothing of that
    /// counts as read, also where none does.
    @Test func nothingIsAgreedToBeforeTheDevicesAreKnown() {
        #expect(TeamOwnRoleWords.asked(turnOn(SdkSidecarTeamStepChecking)) == nil)
        #expect(TeamOwnRoleWords.asked(turnOn(SdkSidecarTeamStepFailed)) == nil)
        let one = TeamOwnRoleWords.asked(turnOn())
        #expect(one != nil && TeamOwnRoleWords.asked(turnOn(SdkSidecarTeamStepSending)) == one)
        #expect(TeamOwnRoleWords.asked(turnOn(count: 2)) != one)
        #expect(TeamOwnRoleWords.asked(turnOn(count: 2)) != TeamOwnRoleWords.asked(turnOn(count: 2, hasMore: true)))
    }

    /// Devices that nobody lists are said, and never as an exact number.
    @Test func howManyMoreDevicesPauseIsSaid() {
        #expect(TeamOwnRoleWords.more(turnOn(count: 0, hasMore: false)) == nil)
        let exact = TeamOwnRoleWords.more(turnOn(count: 7, hasMore: false))
        #expect(exact?.contains("7") == true && exact?.contains("7+") == false)
        #expect(TeamOwnRoleWords.more(turnOn(count: 7, hasMore: true))?.contains("7+") == true)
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

    /// The field has the saved name again once the draft is gone, and at no
    /// other time: what is being typed is never overwritten.
    @Test func theNameComesBackOnlyAfterDiscard() {
        var discards = TeamDraftDiscards()
        discards.see(.init(editCount: 1))
        discards.see(.init(editCount: 0))
        #expect(discards.count == 0)
        discards.see(.init(editCount: 2))
        discards.begin()
        // read before the sdk threw it away
        discards.see(.init(editCount: 2))
        #expect(discards.count == 0)
        discards.see(.init(editCount: 0))
        #expect(discards.count == 1)
        discards.see(.init(editCount: 1))
        discards.see(.init(editCount: 0))
        #expect(discards.count == 1)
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
