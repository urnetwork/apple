//
//  TeamSuspensionTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// A removal that waits, ending a person's access without it, and how the
/// Team's admins stand (owner decision 1446).
struct TeamSuspensionTests {

    private func person(suspended: Bool, pending: Bool = false) -> TeamPeopleScreen.Person {
        .init(
            id: "m1", version: 1, email: "kim@example.test", roleId: SdkSidecarTeamRoleAdmin, isRoleSigned: true,
            isPending: pending, isWaitingForSeat: false, isMe: false, isSuspended: suspended
        )
    }

    private func removal(_ errorId: String, canSuspend: Bool) -> TeamPeopleScreen.Removal {
        .init(
            id: 7, memberId: "m1", email: "kim@example.test", stateId: SdkSidecarTeamStepFailed, signaturesNeeded: 0,
            needsOwner: false, deviceCount: 0, agentCount: 0, projectCount: 0, signatureId: "",
            doesKeyStillAdmit: false, refusal: TeamRefusal(id: errorId, message: "the server's"),
            canSuspend: canSuspend, unsignedMemberIds: ["m2"]
        )
    }

    private func suspension(_ stateId: String, suspends: Bool) -> TeamPeopleScreen.Suspension {
        .init(memberId: "m1", suspends: suspends, stateId: stateId, refusal: nil)
    }

    @Test func aRemovalThatWaitsSaysWhy() {
        let words = [
            SdkSidecarTeamErrorAdminsUnsigned, SdkSidecarTeamErrorTooFewAdmins, SdkSidecarTeamErrorLogUnread,
        ].map(TeamWords.removalWaits)
        #expect(words == [
            sidecarText("team_remove_waits_unsigned"), sidecarText("team_remove_waits_too_few"),
            sidecarText("team_remove_waits_log"),
        ])
        #expect(TeamWords.removalWaits(SdkSidecarTeamErrorChanged) == nil)
        #expect(TeamWords.removalWaits("of a newer sdk") == nil)
    }

    /// Ending the access closes the removal, and one sheet goes on with it.
    @Test func theSheetGoesFromTheRemovalToTheEndOfTheAccess() {
        var screen = TeamPeopleScreen()
        #expect(screen.ending == nil)
        screen.removal = removal(SdkSidecarTeamErrorAdminsUnsigned, canSuspend: true)
        let asked = screen.ending?.id
        #expect(asked != nil)
        screen.removal = nil
        screen.suspension = suspension(SdkSidecarTeamStepSending, suspends: true)
        let sending = screen.ending?.id
        #expect(sending != nil && sending != asked)
        screen.suspension = suspension(SdkSidecarTeamStepDone, suspends: true)
        #expect(screen.ending?.id == sending)
        #expect(screen.restoring("m1") == nil)
    }

    /// Giving it back is said on that person's page alone.
    @Test func accessThatComesBackHasNoSheet() {
        var screen = TeamPeopleScreen()
        screen.suspension = suspension(SdkSidecarTeamStepSending, suspends: false)
        #expect(screen.ending == nil)
        #expect(screen.restoring("m1")?.isSending == true)
        #expect(screen.restoring("m2") == nil)
    }

    @Test func aSuspendedPersonIsNeverSaidToWaitForAnApproval() {
        #expect(person(suspended: true, pending: true).waits == sidecarText("team_suspended"))
        #expect(person(suspended: false, pending: true).waits == sidecarText("team_people_pending"))
        #expect(person(suspended: false).waits == nil)
    }

    @Test func aRemovalToSignSaysWhatHangsOnIt() {
        let owed = sidecarText("team_removal_owed")
        #expect(TeamWords.removalOwed("") == owed)
        #expect(TeamWords.removalOwed(SdkSidecarTeamAdminsShort) == owed)
        let last = TeamWords.removalOwed(SdkSidecarTeamAdminsOneLeft)
        #expect(last.hasPrefix(owed) && last.contains(sidecarText("team_admins_one_left")))
    }
}
