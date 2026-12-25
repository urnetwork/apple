//
//  LastingApprovalsTests.swift
//  networkTests
//
//  What the page of lasting approvals says of each kind and each outcome, and
//  what is asked before one is taken back (owner decision 1277).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

@MainActor
struct LastingApprovalsTests {
    private let kinds = [
        SdkSidecarStandingKindProgramShare, SdkSidecarStandingKindProgramSchedule, SdkSidecarStandingKindRepository,
        SdkSidecarStandingKindAlwaysFinish, SdkSidecarStandingKindListen, SdkSidecarStandingKindPublish,
        SdkSidecarStandingKindForward, SdkSidecarStandingKindRoute, SdkSidecarStandingKindDevice,
        SdkSidecarStandingKindNetwork, SdkSidecarStandingKindAccess,
    ]

    private let outcomes = [
        SdkSidecarStandingOutcomeElsewhere, SdkSidecarStandingOutcomeDevice, SdkSidecarStandingOutcomeUnread,
        SdkSidecarStandingOutcomeOffline, SdkSidecarStandingOutcomeNotConfirmed, SdkSidecarStandingOutcomeNoKey,
        SdkSidecarStandingOutcomeUnsure, SdkSidecarStandingOutcomeStillThere, "of a newer sdk", "",
    ]

    @Test func eachKindHasWordsOfItsOwn() {
        #expect(Set(kinds) == Set(LastingApprovalsWords.kindWordsIds.keys))
        #expect(Set(kinds.map { LastingApprovalsWords.title(.init(id: "a", kindId: $0)) }).count == kinds.count)
        // a template is named by the act it repeats
        let template = LastingApprovalsScreen.Approval(id: "a", kindId: SdkSidecarStandingKindTemplate, actionId: "mail_send")
        #expect(LastingApprovalsWords.title(template) == sidecarText("approval_act_mail_send"))
    }

    @Test func onlyWhatWasTakenBackSaysSo() {
        let done = [
            SdkSidecarStandingOutcomeDone, SdkSidecarStandingOutcomeDoneUntold, SdkSidecarStandingOutcomeGone,
        ].map(LastingApprovalsWords.outcomeWordsId)
        #expect(Set(done).count == done.count)
        for id in outcomes {
            #expect(!done.contains(LastingApprovalsWords.outcomeWordsId(id)), "\(id)")
        }
        #expect(
            LastingApprovalsWords.outcomeWordsId(SdkSidecarStandingOutcomeUnsure)
                != LastingApprovalsWords.outcomeWordsId(SdkSidecarStandingOutcomeStillThere)
        )
    }

    @Test func theQuestionNamesWhatIsTakenBackAndWhoLosesIt() {
        let access = LastingApprovalsScreen.Approval(
            id: "a", kindId: SdkSidecarStandingKindDevice, deviceName: "Laptop", targetDeviceName: "Studio Mac"
        )
        #expect(LastingApprovalsWords.what(access).contains("Studio Mac"))
        #expect(LastingApprovalsWords.consequence(access).contains("Laptop"))
        let share = LastingApprovalsScreen.Approval(
            id: "b", kindId: SdkSidecarStandingKindProgramShare, name: "Report", hostName: "report.example"
        )
        #expect(LastingApprovalsWords.what(share).contains("Report"))
        #expect(LastingApprovalsWords.consequence(share).contains("report.example"))
        // one whose names nobody can read is asked about without a gap in the words
        for kind in kinds + [SdkSidecarStandingKindTemplate, "of a newer sdk"] {
            let words = LastingApprovalsWords.consequence(.init(id: "c", kindId: kind))
            #expect(!words.isEmpty && !words.contains("\u{2068}\u{2069}"), "\(kind)")
        }
    }

    @Test func aBlockNamesTheComputerThatEndsIt() {
        let elsewhere = LastingApprovalsScreen.Approval(
            id: "a", kindId: SdkSidecarStandingKindAlwaysFinish, blockedId: SdkSidecarStandingBlockedElsewhere,
            endsOnName: "Studio Mac"
        )
        #expect(LastingApprovalsWords.blocked(elsewhere).contains("Studio Mac"))
        #expect(
            LastingApprovalsWords.outcome(SdkSidecarStandingOutcomeElsewhere, of: elsewhere)
                == LastingApprovalsWords.blocked(elsewhere)
        )
        let blocks = [
            SdkSidecarStandingBlockedAdmin, SdkSidecarStandingBlockedApprover, SdkSidecarStandingBlockedDevice,
        ].map { LastingApprovalsWords.blocked(.init(id: "a", kindId: SdkSidecarStandingKindListen, blockedId: $0)) }
        #expect(Set(blocks).count == blocks.count)
        // without the approval the words don't promise a computer
        #expect(
            LastingApprovalsWords.outcome(SdkSidecarStandingOutcomeElsewhere, of: nil)
                == sidecarText("approvals_lasting_still")
        )
    }

    @Test func whereItWasApprovedNamesTheComputer() {
        let at = Date(timeIntervalSince1970: 1_772_444_460)
        for isOwnKey in [false, true] {
            let words = LastingApprovalsWords.approved(
                .init(id: "a", kindId: SdkSidecarStandingKindListen, approvedOnName: "Studio Mac", approvedAt: at, isOwnKey: isOwnKey)
            )
            #expect(words.contains("Studio Mac") && !words.contains("%"), "\(words)")
        }
        // with no name on record the date stands alone
        let unnamed = LastingApprovalsWords.approved(
            .init(id: "a", kindId: SdkSidecarStandingKindListen, approvedAt: at, isOwnKey: true)
        )
        #expect(!unnamed.isEmpty && !unnamed.contains("%") && !unnamed.contains("\u{2068}\u{2069}"), "\(unnamed)")
    }

    @Test func settingsHasItsRow() {
        #expect(SidecarSettingsRow(rawValue: "lasting_approvals")?.destination == .page(.sidecar(.approvals(.lasting))))
    }
}
