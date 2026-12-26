//
//  TeamProviderChangeTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The changes of a Team's connected provider, the people who are outside since
/// one was removed, an Owner's repair, and the networks that are closed.
struct TeamProviderChangeTests {

    private func change(
        _ actId: String, _ stateId: String = SdkSidecarTeamStepConfirm,
        _ set: (inout TeamProviderChange) -> Void = { _ in }
    ) -> TeamProviderChange {
        var change = TeamProviderChange(id: 1, actId: actId, stateId: stateId, issuer: "https://id.harbor.example")
        set(&change)
        return change
    }

    private let acts = [
        SdkSidecarTeamSignInRenew, SdkSidecarTeamSignInRemove, SdkSidecarTeamSignInRequire,
        SdkSidecarTeamSignInNotRequire, SdkSidecarTeamSignInReadmit,
    ]

    @Test func everyActSaysWhatItDoesBeforeItIsAgreedTo() {
        for actId in acts {
            let asked = change(actId)
            #expect(!asked.title.isEmpty, "\(actId)")
            #expect(!asked.effects.isEmpty, "\(actId)")
            #expect(asked.act != nil, "\(actId)")
            #expect(asked.done == nil, "\(actId)")
        }
        #expect(Set(acts.map { change($0).effects }).count == acts.count)
        // one that a later sdk has is never sent from here
        #expect(change("moon").act == nil)
        #expect(change(SdkSidecarTeamSignInRemove) { $0.endsRequired = true }.effects.count == 2)
    }

    @Test func aRefusalOfAProviderIsSaidInItsOwnWords() {
        func words(_ id: String) -> String? {
            change(SdkSidecarTeamSignInRequire, SdkSidecarTeamStepFailed) {
                $0.refusal = TeamRefusal(id: id, message: "")
            }.refusalWords
        }
        #expect(words(SdkSidecarTeamErrorOwnSignInFirst) == sidecarText("team_provider_error_own_sign_in"))
        #expect(words(SdkSidecarTeamErrorProviderGone) == sidecarText("team_provider_error_gone"))
        #expect(words(SdkSidecarTeamErrorNoProvider) == sidecarText("team_provider_error_gone"))
        #expect(words(SdkTeamRepairErrorUsed) == sidecarText("team_repair_used"))
        #expect(words("") == nil)
    }

    /// The server says for how many days, and only where it matters.
    @Test func theDaysStandInTheNoteOnlyWhereTheyAreTold() {
        var screen = TeamSignInScreen()
        #expect(TeamSignInPage.note(screen) == sidecarText("team_provider_note"))
        screen.accessDays = 7
        let note = TeamSignInPage.note(screen)
        #expect(note.contains(sidecarText("team_provider_days", Int64(7))))
        #expect(note.contains("7"))
    }

    @Test func allLetsInOnlyThoseWithASwitch() {
        func person(_ id: String, _ reasonId: String = "") -> TeamLatePerson {
            .init(id: id, email: id + "@harbor.example", roleId: SdkSidecarTeamRoleMember, endedAt: nil, reasonId: reasonId)
        }
        var screen = TeamSignInScreen()
        screen.late = [person("ada"), person("bob", SdkSidecarTeamNotRole), person("cy")]
        #expect(TeamSignInPage.canLetIn(screen) == 2)
        #expect(TeamSignInPage.lateNote(screen) == nil)
        screen.hasMoreLate = true
        #expect(TeamSignInPage.lateNote(screen) == sidecarText("team_late_more"))
        screen.lateReasonId = SdkSidecarTeamNotRole
        #expect(TeamSignInPage.canLetIn(screen) == 0)
        #expect(TeamSignInPage.lateNote(screen)?.contains(sidecarText("team_late_more")) == true)
    }

    @Test func theRepairSaysWhyItIsThereAndHowItEnded() {
        var screen = TeamRepairScreen(version: 1, stateId: SdkTeamRepairReady, networkName: "Harbor")
        #expect(screen.title.contains("Harbor"))
        #expect(screen.intro.contains("Harbor"))
        #expect(screen.next == nil)
        #expect(!screen.isOver)
        screen.reasonId = SdkTeamRepairErrorOtherOwner
        #expect(screen.reason == sidecarText("team_repair_other_owner"))
        screen.nextId = SdkTeamRepairNextTeam
        #expect(screen.next == sidecarText("team_repair_next_team"))
        screen.stateId = SdkTeamRepairEnded
        #expect(screen.isOver)
        #expect(screen.intro == sidecarText("team_repair_expired"))
        screen.errorId = SdkTeamRepairErrorRefused
        #expect(screen.intro == sidecarText("team_repair_refused"))
    }

    @Test func aClosedNetworkSaysWhyAndAnUnknownReasonIsNotGuessed() {
        let reasons = [SdkSidecarTeamClosedAwaitsAdmin, SdkSidecarTeamClosedAwaitsSeat, SdkSidecarTeamClosedSignInDue]
        #expect(Set(reasons.compactMap(TeamNetworksWords.closed)).count == reasons.count)
        #expect(TeamNetworksWords.closed("moon") == nil)
        #expect(TeamNetworksWords.closed("") == nil)
    }

    @Test func aTeamWithItsOwnProviderIsNoServerError() {
        var screen = TeamScreen()
        #expect(TeamNetworksWords.refusal(screen) == nil)
        screen.switching = .init(
            networkId: "n", isSending: false, byJwt: nil,
            refusal: TeamRefusal(id: SdkSidecarTeamErrorOwnProvider, message: "the server's words")
        )
        let words = TeamNetworksWords.refusal(screen)
        #expect(words?.isEmpty == false)
        #expect(words?.contains("the server's words") == false)
    }
}
