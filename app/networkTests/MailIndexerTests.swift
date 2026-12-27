//
//  MailIndexerTests.swift
//  networkTests
//
//  The computer in a cloud that receives the network's mail: what every member
//  is told, the person's own switch, and why one isn't started.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct MailIndexerTests {
    private let at = Date(timeIntervalSince1970: 1_800_000_000)

    /// Mail is off for the whole network: only who can turn it on gets a button.
    @Test func mailThatIsOffSaysWhoCanTurnItOn() {
        func off(ask: String, wasOn: Bool) -> (text: String, turnOn: String?) {
            var screen = IndexerScreen()
            screen.isMailOff = true
            screen.mailOffAsk = ask
            screen.isMailTurnedOff = wasOn
            return IndexerWords.mailOff(screen)
        }
        #expect(off(ask: SdkSidecarBurnerAskSetUp, wasOn: true).turnOn == sidecarText("burner_mail_turn_on_again"))
        #expect(off(ask: SdkSidecarBurnerAskSetUp, wasOn: false).turnOn == sidecarText("burner_records_enable"))
        #expect(off(ask: SdkSidecarBurnerAskAdmin, wasOn: false).turnOn == nil)
        #expect(off(ask: SdkSidecarBurnerAskAdmin, wasOn: true).text.contains(sidecarText("burner_mail_turned_off_ask")))
        // the role isn't known: neither is said
        #expect(off(ask: "", wasOn: false).text == sidecarText("burner_mail_off"))
    }

    private func notice(_ change: (inout IndexerNotice) -> Void = { _ in }) -> IndexerNotice {
        var notice = IndexerNotice(key: "1", readersId: SdkSidecarMailReadersCathedral, setUpBy: "Ada", setUpAt: at)
        change(&notice)
        return notice
    }

    // MARK: the notice

    @Test func whoCanReadTheMailIsSaidWheneverItIsKnown() {
        #expect(IndexerNoticeWords.readers(SdkSidecarMailReadersCathedral) == sidecarText("burner_indexer_readers_cathedral"))
        #expect(IndexerReadersWarning(readersId: SdkSidecarMailReadersCathedral)?.text
            == sidecarText("burner_indexer_readers_cathedral"))
        #expect(IndexerReadersWarning(readersId: "") == nil)
    }

    @Test func itSaysWhoSetItUpAsFarAsThatIsKnown() {
        let date = CategoryWords.date(at)
        #expect(IndexerNoticeWords.setUp(notice { $0.isMine = true }) == sidecarText("burner_indexer_set_up_by_me", date))
        #expect(IndexerNoticeWords.setUp(notice()) == sidecarText("burner_indexer_set_up_by", sidecarName("Ada"), date))
        #expect(IndexerNoticeWords.setUp(notice { $0.setUpBy = "" }) == sidecarText("burner_indexer_set_up_on", date))
    }

    /// Once it should receive and doesn't, nothing is claimed either way.
    @Test func itSaysThatItReceivesOnlyWhereThatIsKnown() {
        let later = at.addingTimeInterval(86_400)
        let waits = notice { $0.receivesFrom = later }
        #expect(IndexerNoticeWords.receives(waits, now: at)
            == sidecarText("burner_indexer_receives_from", later.formatted(date: .abbreviated, time: .shortened)))
        #expect(IndexerNoticeWords.receives(waits, now: later.addingTimeInterval(1)) == nil)
        var receives = waits
        receives.isReceiving = true
        #expect(IndexerNoticeWords.receives(receives, now: at) == sidecarText("burner_indexer_receives_now"))
    }

    @Test func savedMailIsNamedUntilThePersonLetItIn() {
        let saved = sidecarText("burner_indexer_saved_mail")
        #expect(IndexerNoticeWords.lines(notice(), isShared: false, now: at).contains(saved))
        #expect(!IndexerNoticeWords.lines(notice(), isShared: true, now: at).contains(saved))
    }

    @Test func aNewStartNamesItsDeviceAndWhatToDo() {
        #expect(IndexerNoticeWords.restarted(notice()).isEmpty)
        let unknown = sidecarText("burner_indexer_restarted_unknown")
        #expect(IndexerNoticeWords.restarted(notice { $0.wasRestarted = true })
            == [sidecarText("burner_indexer_restarted_unnamed"), unknown])
        #expect(IndexerNoticeWords.restarted(notice { $0.wasRestarted = true; $0.startedByDevice = "Mac" })
            == [sidecarText("burner_indexer_restarted", sidecarName("Mac")), unknown])
    }

    @Test func anAnswerIsNeverMadeUp() {
        #expect(IndexerNoticeWords.answered(notice()) == sidecarText("burner_indexer_not_answered"))
        #expect(IndexerNoticeWords.answered(notice { $0.answeredAt = at })
            == sidecarText("burner_indexer_answered", burnerAgo(at)))
    }

    /// Nobody proved anything of that computer, so no text may sound like it.
    @Test func nothingCallsItSecureOrVerified() {
        let texts = IndexerNoticeWords.lines(notice { $0.isReceiving = true }, isShared: false, now: at)
            + IndexerNoticeWords.restarted(notice { $0.wasRestarted = true })
            + [
                IndexerNoticeWords.answered(notice()), IndexerNoticeWords.readers(SdkSidecarMailReadersCathedral) ?? "",
                sidecarText("burner_indexer_notice"),
            ]
        for text in texts {
            for claim in ["genuine", "checked", "verified", "secure"] {
                #expect(!text.lowercased().contains(claim), "\(text)")
            }
        }
    }

    // MARK: what is asked before a change

    private func review(
        _ kind: String, isOn: Bool, keeperId: String = "", readersId: String = ""
    ) -> IndexerScreen.Review {
        .init(
            number: 1, kind: kind, name: "", provider: "", readersId: readersId, label: "", shape: "", isOn: isOn, keeperId: keeperId,
            terms: "in English", commitmentNanoUsd: 0, canConfirm: true, errorId: "", task: BurnerTask()
        )
    }

    /// Also where the notice couldn't be read: the review says it itself.
    @Test func lettingItIntoSavedMailSaysWhoCanReadIt() {
        let screen = IndexerScreen()
        #expect(screen.notice == nil)
        let on = review(SdkSidecarMailIndexerMailbox, isOn: true, readersId: SdkSidecarMailReadersCathedral)
        #expect(IndexerReviewWords(on, in: screen).readersId == SdkSidecarMailReadersCathedral)
        #expect(IndexerReviewWords(review(SdkSidecarMailIndexerMailbox, isOn: true), in: screen).readersId == nil)
        let off = IndexerReviewWords(review(SdkSidecarMailIndexerMailbox, isOn: false), in: screen)
        #expect(off.readersId == nil)
        #expect(off.title == sidecarText("burner_indexer_mail_stop"))
    }

    @Test func onlyLettingItInWaitsForWhoCanReadIt() {
        var screen = IndexerScreen()
        screen.canChange = true
        #expect(!screen.canShareMail)
        #expect(screen.canStopMail)
        screen.canChange = false
        #expect(!screen.canStopMail)
        screen.canShareMail = true
        #expect(screen.canStopMail)
    }

    @Test func aKeepersTermsAreInThePersonsLanguage() {
        var screen = IndexerScreen()
        screen.searchers = [
            .init(id: "7", name: "Mac", state: "", isOwn: true, memberId: "", member: "", isAllowed: true, task: BurnerTask()),
        ]
        #expect(IndexerReviewWords(review(SdkSidecarMailIndexerKeeper, isOn: true, keeperId: "7"), in: screen).line
            == sidecarText("burner_indexer_keeper_terms", sidecarName("Mac")))
    }

    // MARK: where none is

    @Test func aNetworkWithItsOwnStorageIsToldWhoCanSetOneUp() {
        var screen = IndexerScreen()
        screen.ask = SdkSidecarBurnerAskAdmin
        #expect(IndexerWords.asked(screen) == sidecarText("burner_indexer_ask"))
        // an Admin can't set up this one
        screen.computerAsk = SdkSidecarBurnerAskOwner
        #expect(IndexerWords.asked(screen) == sidecarText("burner_indexer_own_computer_owner"))
        screen.computerAsk = SdkSidecarBurnerAskSetUp
        #expect(IndexerWords.asked(screen) == nil)
    }

    // MARK: why none is started

    private func said(_ change: (inout ComputePlansScreen.Launch) -> Void) -> ComputePlansScreen {
        var launch = ComputePlansScreen.Launch()
        change(&launch)
        var screen = ComputePlansScreen()
        screen.launch = launch
        return screen
    }

    @Test func aRefusedStartSaysWhatHelps() throws {
        let credit = said { $0.errorId = SdkSidecarComputeErrorCreditFirst }
        #expect(ComputePlanWords.said(credit).why == sidecarText("compute_launch_credit_first"))
        #expect(try ComputePlanWords.remedy(#require(credit.launch))?.sheetId == SdkSidecarComputeSheetCredits)
        let full = said { $0.errorId = SdkSidecarComputeErrorDeviceLimit; $0.deviceLimit = 6 }
        #expect(ComputePlanWords.said(full).why == sidecarText("compute_launch_device_limit", 6.formatted()))
        #expect(try ComputePlanWords.remedy(#require(full.launch))?.sheetId == SdkSidecarComputeSheetPlans)
        // how many isn't known
        #expect(ComputePlanWords.said(said { $0.errorId = SdkSidecarComputeErrorDeviceLimit }).why
            == sidecarText("compute_launch_failed"))
        #expect(ComputePlanWords.remedy(ComputePlansScreen.Launch()) == nil)
    }
}
