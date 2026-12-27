//
//  TeamInvitesTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/**
 * Open invitations (decision 1452): who was invited, as what and by whom, and
 * what is said of one that wasn't taken back.
 */
struct TeamInvitesTests {

    private func invite(
        role: String = SdkSidecarTeamRoleMember, isMine: Bool = false, inviter: String = ""
    ) -> TeamInvitesScreen.Invite {
        .init(id: "i1", email: "kim@example.test", roleId: role, isMine: isMine, inviterEmail: inviter, expiresAt: nil)
    }

    @Test func anInviterIsNamedOnlyWhereTheyAreKnown() {
        let role = TeamWords.role(SdkSidecarTeamRoleMember)
        #expect(TeamInvitesWords.facts(of: invite()) == role)
        #expect(TeamInvitesWords.facts(of: invite(isMine: true))?.contains(sidecarText("team_people_you")) == true)
        let named = TeamInvitesWords.facts(of: invite(inviter: "lee@example.test")) ?? ""
        #expect(named.contains(sidecarText("team_invite_by", sidecarAddress("lee@example.test"))))
    }

    @Test func aRoleThatIsntKnownIsSaidToBeSo() {
        #expect(TeamInvitesWords.facts(of: invite(role: "")) == sidecarText("team_people_role_unavailable"))
    }

    @Test func oneThatWasntTakenBackSaysWhy() {
        func words(_ id: String, _ message: String = "") -> String {
            TeamInvitesWords.refusal(TeamRefusal(id: id, message: message))
        }
        #expect(words(SdkSidecarTeamErrorInviteAccepted) == sidecarText("team_invite_take_back_accepted"))
        #expect(words(SdkSidecarTeamErrorInviteNotOpen) == sidecarText("team_invite_take_back_ended"))
        #expect(words("other", "the server's words") == "the server's words")
    }

    /// The question closes by itself once the invitation is gone.
    @Test func aQuestionThatIsDoneIsClosed() {
        var screen = TeamInvitesScreen()
        func set(_ state: String) {
            screen.takeBack = .init(id: 1, email: "kim@example.test", stateId: state, refusal: nil)
        }
        for state in [SdkSidecarTeamStepConfirm, SdkSidecarTeamStepSending, SdkSidecarTeamStepFailed] {
            set(state)
            #expect(screen.asked != nil)
        }
        set(SdkSidecarTeamStepDone)
        #expect(screen.asked == nil)
    }
}
