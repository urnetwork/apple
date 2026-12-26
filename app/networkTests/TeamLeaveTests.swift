//
//  TeamLeaveTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/// What the question says before a person leaves the Team, and why they can't
/// (owner decision 1431).
struct TeamLeaveTests {

    private func screen(
        _ stateId: String = SdkSidecarTeamStepConfirm, _ change: (inout TeamLeaveScreen) -> Void = { _ in }
    ) -> TeamLeaveScreen {
        var screen = TeamLeaveScreen(version: 1, id: 1, stateId: stateId, networkId: "n", networkName: "Harbor")
        change(&screen)
        return screen
    }

    @Test func theQuestionNamesTheTeam() {
        #expect(TeamLeaveWords.title(screen()).contains("Harbor"))
        #expect(TeamLeaveWords.title(TeamLeaveScreen()) == sidecarText("team_leave_action"))
    }

    @Test func itSaysWhatEndsAndWhatStays() {
        let everybody = TeamLeaveWords.effects(screen())
        #expect(everybody == [
            sidecarText("team_leave_access"), sidecarText("team_leave_keeps"),
            sidecarText("team_leave_keys_change"), sidecarText("team_leave_return"),
        ])
        let signer = TeamLeaveWords.effects(screen { $0.isSigner = true; $0.waitingCount = 3 })
        #expect(signer.count == 6)
        #expect(signer.contains(sidecarText("team_leave_signs")))
        #expect(signer.last?.contains("3") == true)
    }

    /// Each refusal says what to do about it, and that nothing happened.
    @Test func aRefusalSaysWhy() {
        let ids = [
            SdkSidecarTeamErrorLastOwner, SdkSidecarTeamErrorAdminsUnsigned, SdkSidecarTeamErrorTooFewAdmins,
            SdkSidecarTeamErrorChanged, SdkSidecarTeamErrorOffline, SdkSidecarTeamErrorSignInAgain, "new_error",
        ]
        let words = ids.compactMap { id in TeamLeaveWords.error(screen(SdkSidecarTeamStepFailed) { $0.errorId = id }) }
        #expect(Set(words).count == ids.count)
        #expect(TeamLeaveWords.error(screen()) == nil)
        #expect(TeamLeaveWords.error(screen(SdkSidecarTeamStepFailed)) == sidecarText("team_leave_error_failed"))
    }

    /// Where the answer was lost, nobody says that the person is still in it.
    @Test func aLostAnswerIsNoRefusal() {
        #expect(TeamLeaveWords.error(screen(SdkSidecarTeamStepUnknown)) == sidecarText("team_leave_error_unknown"))
        #expect(!screen(SdkSidecarTeamStepUnknown).isSending)
        #expect(screen(SdkSidecarTeamStepSending).isSending)
        #expect(screen(SdkSidecarTeamStepDone).isSending)
    }
}
