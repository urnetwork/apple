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
        SdkSidecarStandingKindNetwork, SdkSidecarStandingKindAccess, SdkSidecarStandingKindExpose,
        SdkSidecarStandingKindEgress, SdkSidecarStandingKindGroupAddress, SdkSidecarStandingKindSpendingLimit,
        SdkSidecarStandingKindMailServer, SdkSidecarStandingKindAssistant,
    ]

    private let outcomes = [
        SdkSidecarStandingOutcomeElsewhere, SdkSidecarStandingOutcomeDevice, SdkSidecarStandingOutcomeUnread,
        SdkSidecarStandingOutcomeOffline, SdkSidecarStandingOutcomeNotConfirmed, SdkSidecarStandingOutcomeNoKey,
        SdkSidecarStandingOutcomeUnsure, SdkSidecarStandingOutcomeStillThere, SdkSidecarStandingOutcomeAsks,
        "of a newer sdk", "",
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

    /// It ends with one more yes, and until then it is never said to have
    /// ended.
    @Test func oneThatAsksOnceMoreSaysWhereThatWaits() {
        #expect(LastingApprovalsWords.outcome(SdkSidecarStandingOutcomeAsks, of: nil) == sidecarText("approvals_lasting_asks"))
        for (kind, key) in [
            (SdkSidecarStandingKindEgress, "approvals_lasting_ask_egress"),
            (SdkSidecarStandingKindGroupAddress, "approvals_lasting_ask_address"),
            (SdkSidecarStandingKindExpose, "approvals_lasting_ask_expose"),
            (SdkSidecarStandingKindSpendingLimit, "approvals_lasting_ask_limit"),
            (SdkSidecarStandingKindMailServer, "approvals_lasting_ask_mail_server"),
        ] {
            #expect(LastingApprovalsWords.consequence(.init(id: "a", kindId: kind, deviceName: "Laptop")) == sidecarText(key))
        }
    }

    @Test func aLimitSaysWhoseItIsAndForHowLong() {
        let limit = LastingApprovalsScreen.Approval(
            id: "a", kindId: SdkSidecarStandingKindSpendingLimit, name: "$20", forAgentName: "Researcher",
            periodId: SdkSidecarStandingPeriodDay
        )
        #expect(LastingApprovalsWords.setting(limit)
            == KitRules.facts([sidecarText("approval_word_per_day"), sidecarName("Researcher")]))
        #expect(LastingApprovalsWords.what(limit).contains("Researcher"))
        let egress = LastingApprovalsScreen.Approval(
            id: "b", kindId: SdkSidecarStandingKindEgress, egressModeId: SdkSidecarStandingEgressNone
        )
        #expect(LastingApprovalsWords.setting(egress) == sidecarText("approval_word_internet_none"))
        #expect(LastingApprovalsWords.setting(.init(id: "c", kindId: SdkSidecarStandingKindEgress, egressModeId: "newer")) == nil)
        #expect(LastingApprovalsWords.setting(.init(id: "d", kindId: SdkSidecarStandingKindDevice, periodId: "day")) == nil)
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

/// Assistants from outside URnetwork (C15): what a row, a question and a
/// notice say of one.
@MainActor
struct AssistantsWordsTests {
    private let assistant = LastingApprovalsScreen.Approval(
        id: "a", kindId: SdkSidecarStandingKindAssistant, name: "Claude", deviceName: "Laptop",
        assistant: .init(readsFiles: true, readsNetwork: true, site: "claude.example")
    )

    @Test func whatItMayDoIsSaidWhole() {
        let facts = AssistantsWords.access(assistant)
        #expect(facts.map(\.value) == [
            sidecarAddress("claude.example"),
            sidecarText("approval_word_assistant_files") + "\n" + sidecarText("approval_word_assistant_network"),
            sidecarText("approval_word_assistant_reads_only"),
        ])
        var writes = assistant
        writes.assistant?.mayChange = true
        #expect(AssistantsWords.access(writes).last?.value == sidecarText("approval_word_assistant_also_changes"))
        #expect(AssistantsWords.access(.init(id: "b", kindId: SdkSidecarStandingKindDevice)).isEmpty)
    }

    @Test func aReasonOfANewerSdkIsTheDevices() {
        let known = [
            SdkSidecarAssistantsRefusedPhone, SdkSidecarAssistantsRefusedPage, SdkSidecarAssistantsRefusedEnclave,
            SdkSidecarAssistantsRefusedNetwork, SdkSidecarAssistantsRefusedApp, SdkSidecarAssistantsRefusedDevice,
            SdkSidecarAssistantsRefusedNoInternet, SdkSidecarAssistantsRefusedUnreachable,
        ].map(AssistantsWords.refusal)
        #expect(Set(known).count == known.count)
        #expect(AssistantsWords.refusal("of a newer sdk") == sidecarText("assistants_refused_device"))
    }

    @Test func eachQuestionHasItsOwnWords() {
        let off = AssistantsScreen.Review(
            id: "r", actId: SdkSidecarAssistantsActTurnOff, assistantCount: 0, assistant: nil
        )
        #expect(
            AssistantsWords.question(off)?.body
                == sidecarText(AssistantsWords.isInApp ? "assistants_turn_off_none_app" : "assistants_turn_off_none")
        )
        let remove = AssistantsScreen.Review(
            id: "r", actId: SdkSidecarAssistantsActRemove, assistantCount: 0, assistant: assistant
        )
        #expect(AssistantsWords.question(remove)?.title.contains("Claude") == true)
        #expect(AssistantsWords.question(remove)?.title == LastingApprovalsWords.ask(assistant))
        #expect(AssistantsWords.question(remove)?.body == LastingApprovalsWords.consequence(assistant))
        #expect(AssistantsWords.question(.init(id: "r", actId: "newer", assistantCount: 1, assistant: nil)) == nil)
    }

    /// A cloud computer is asked about by its name, and what others can read on it
    /// stands before the yes.
    @Test func aCloudComputerIsAskedAboutByItsName() {
        let cloud = AssistantsScreen.Cloud(id: "k", name: "workshop", status: .init(), actId: "")
        var review = AssistantsScreen.Review(
            id: "r", actId: SdkSidecarAssistantsActTurnOn, assistantCount: 0, assistant: nil, cloud: cloud
        )
        #expect(AssistantsWords.question(review)?.title.contains("workshop") == true)
        #expect(AssistantsWords.question(review)?.body == sidecarText("assistants_cloud_turn_on_body"))
        review.warningId = SdkSidecarAssistantsWarningCathedral
        #expect(AssistantsWords.question(review)?.body.contains(sidecarText("assistants_cloud_cathedral")) == true)
        // no yes past a warning that this version can't say
        review.warningId = "of a newer sdk"
        #expect(AssistantsWords.question(review) == nil)
        let asked = AssistantsWords.notice(
            .init(id: SdkSidecarAssistantsNoticeAsked, outcomeId: "", assistant: nil, cloud: cloud)
        )
        #expect(asked.contains("workshop") && asked.contains(sidecarText("assistants_cloud_asked")))
        #expect(
            AssistantsWords.here(.init(stateId: SdkSidecarAssistantsAsked)) == sidecarText("assistants_cloud_asked")
        )
    }

    /// Only what is gone is said to be removed.
    @Test func aRemovalSaysWhatCameOfIt() {
        func said(_ outcomeId: String) -> String {
            AssistantsWords.notice(
                .init(id: SdkSidecarAssistantsNoticeRemove, outcomeId: outcomeId, assistant: assistant)
            )
        }
        let removed = sidecarText("assistants_removed")
        #expect(said(SdkSidecarStandingOutcomeDone).hasSuffix(removed))
        #expect(said(SdkSidecarStandingOutcomeGone).hasSuffix(removed))
        #expect(!said(SdkSidecarStandingOutcomeOffline).contains(removed))
        #expect(!said("of a newer sdk").contains(removed))
    }

    @Test func settingsHasItsRow() {
        #expect(SidecarSettingsRow(rawValue: "assistants")?.destination == .page(.sidecar(.agents(.assistants))))
    }
}

/// Direct connections (DESIGN-UI BR1): what stands under the switch.
@MainActor
struct DirectLinksWordsTests {
    @Test func whoCanChangeItStandsBelowUntilAnError() {
        #expect(DirectLinksWords.note(.init()) == nil)
        #expect(DirectLinksWords.note(.init(isFixed: true))?.text == sidecarText("direct_links_admin"))
        #expect(DirectLinksWords.note(.init(isFixed: true))?.tone == nil)
        let offline = DirectLinksWords.note(.init(isFixed: true, errorId: SdkSidecarDirectLinksErrorOffline))
        #expect(offline?.text == sidecarText("direct_links_error_offline") && offline?.tone == .danger)
        #expect(DirectLinksWords.note(.init(errorId: "newer"))?.text == sidecarText("direct_links_error_failed"))
    }
}
