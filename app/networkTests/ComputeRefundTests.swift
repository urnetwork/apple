//
//  ComputeRefundTests.swift
//  networkTests
//
//  Giving a credit back (DESIGN-UI T7): which row opens what, and the question
//  in each of its states. The controller is a fake: no card and no store.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct ComputeRefundTests {
    private final class Acts: ComputeRefundActs {
        var made: [String] = []

        func openRefund(_ creditId: String) { made.append("open " + creditId) }
        func sendRefund(_ revision: String) { made.append("send " + revision) }
        func closeRefund() { made.append("close") }
    }

    private let ten = KitMoney.text(nanoUsd: 10_000_000_000, form: .balance)

    private func credit(_ refundById: String, untilMillis: Int64 = 0) -> ComputeBalanceScreen.Credit {
        .init(
            id: "lot", version: 1, day: "2026-12-01", kindId: SdkSidecarComputeCreditBought, extendedDays: 0,
            stateId: SdkSidecarComputeCreditOpen, nanoUsd: 15_000_000_000, leftNanoUsd: 12_000_000_000,
            expireMillis: 0, expiredNanoUsd: 0, refundedNanoUsd: 0, refundById: refundById,
            refundUntilMillis: untilMillis
        )
    }

    private func refund(
        _ stateId: String = "", errorId: String = "", revision: String = "now", stays: Int64 = 0, after: Int64? = nil
    ) -> ComputeBalanceScreen.Refund {
        .init(
            id: "lot", revision: revision, nanoUsd: 10_000_000_000, staysNanoUsd: stays, afterNanoUsd: after,
            stateId: stateId, errorId: errorId
        )
    }

    // MARK: the row

    @Test func aCreditThatNobodyGivesBackOpensNothing() {
        #expect(ComputeRefundWay(credit("")) == nil)
        // a way that this version doesn't know
        #expect(ComputeRefundWay(credit("wire")) == nil)
        #expect(ComputeBalanceWords.credit(credit(""))
            == sidecarText("compute_credit_left", KitMoney.text(nanoUsd: 12_000_000_000, form: .balance)))
    }

    @Test func aCreditOfACardSaysUntilWhenAndOpensTheQuestion() throws {
        let until: Int64 = 1_798_000_000_000
        let bought = credit(SdkSidecarComputeRefundByCard, untilMillis: until)
        #expect(ComputeBalanceWords.credit(bought)?
            .contains(sidecarText("compute_refund_until", ComputeBalanceWords.date(until))) == true)
        let acts = Acts()
        var stores: [ComputeRefundStore] = []
        try #require(ComputeRefundWay(bought)).opening(bought, acts: acts) { stores.append($0) }()
        #expect(acts.made == ["open lot"])
        #expect(stores.isEmpty)
    }

    @Test func aCreditOfAStoreOpensTheStoresPageAndNeverTheQuestion() throws {
        for (refundById, store, page) in [
            (SdkSidecarComputeRefundByAppStore, ComputeRefundStore.appStore, SdkSidecarComputeRefundAppStoreUrl),
            (SdkSidecarComputeRefundByGooglePlay, .googlePlay, SdkSidecarComputeRefundGooglePlayUrl),
        ] {
            let bought = credit(refundById)
            // no more in the row than before
            #expect(ComputeBalanceWords.credit(bought) == ComputeBalanceWords.credit(credit("")))
            let acts = Acts()
            var stores: [ComputeRefundStore] = []
            try #require(ComputeRefundWay(bought)).opening(bought, acts: acts) { stores.append($0) }()
            #expect(stores == [store])

            var closed = 0
            var opened: [String] = []
            ComputeRefundStoreSheet.action(
                store, onClose: { closed += 1 }, open: { opened.append($0.absoluteString) }
            ).run()
            #expect(opened == [page])
            #expect(closed == 1)
            #expect(acts.made.isEmpty)
        }
    }

    // MARK: the question

    @Test func theQuestionSaysWhatGoesBackWhatStaysAndWhatIsLeft() {
        let card = sidecarText("compute_refund_card", ten)
        let page = ComputeRefundPage(refund(), acts: Acts())
        #expect(page.texts == [card])
        #expect(page.notice == nil)
        #expect(page.said == nil)
        #expect(page.send?.label == sidecarText("compute_refund_act", ten))
        #expect(page.close.label == String(localized: "Cancel"))
        #expect(!page.isSending)

        // nothing left is said too, and not where it isn't known
        #expect(ComputeRefundPage(refund(stays: 2_000_000_000, after: 0), acts: nil).texts == [
            card,
            sidecarText("compute_refund_stays", KitMoney.text(nanoUsd: 2_000_000_000, form: .balance)),
            sidecarText("compute_refund_after", KitMoney.text(nanoUsd: 0, form: .balance)),
        ])
    }

    @Test func itSendsTheRevisionOnTheScreen() {
        for stateId in ["", SdkSidecarComputeActionUnknown, SdkSidecarComputeActionFailed] {
            let acts = Acts()
            ComputeRefundPage(refund(stateId, revision: "first"), acts: acts).send?.run()
            ComputeRefundPage(refund(stateId, revision: "second"), acts: acts).send?.run()
            #expect(acts.made == ["send first", "send second"])
        }
    }

    @Test func closingWhileItSendsOnlyPutsTheQuestionAway() {
        let acts = Acts()
        let page = ComputeRefundPage(refund(SdkSidecarComputeActionSending), acts: acts)
        #expect(page.isSending)
        #expect(page.texts == ComputeRefundPage(refund(), acts: acts).texts)
        #expect(page.send?.label == sidecarText("compute_refund_act", ten))
        #expect(page.close.label == String(localized: "Cancel"))
        page.close.run()
        #expect(acts.made == ["close"])
    }

    @Test func aRefundThatIsDoneSaysThatAlone() {
        let acts = Acts()
        // whatever revision comes with it, there is nothing more to send
        for revision in ["", "now"] {
            let page = ComputeRefundPage(refund(SdkSidecarComputeActionDone, revision: revision), acts: acts)
            #expect(page.texts == [sidecarText("compute_refund_done", ten)])
            #expect(page.said == page.texts.first)
            #expect(page.notice == nil)
            #expect(page.send == nil)
            #expect(page.close.label == String(localized: "Done"))
        }
    }

    @Test func aLostAnswerIsNeitherDoneNorFailed() {
        let unknown = sidecarText("compute_refund_unknown")
        let page = ComputeRefundPage(refund(SdkSidecarComputeActionUnknown, errorId: "unanswered"), acts: Acts())
        #expect(page.notice == unknown)
        #expect(page.said == unknown)
        #expect(!page.isFailed)
        #expect(page.texts == [sidecarText("compute_refund_card", ten)])
        #expect(page.send?.label == String(localized: "Try again"))
        #expect(page.close.label == String(localized: "Cancel"))

        // nothing can be sent: no amount and no button for it
        let still = ComputeRefundPage(refund(SdkSidecarComputeActionUnknown, revision: ""), acts: Acts())
        #expect(still.notice == unknown)
        #expect(still.texts.isEmpty)
        #expect(still.send == nil)
        #expect(still.close.label == String(localized: "Cancel"))
    }

    @Test func aRefusalSaysWhyAndAsksAgainWithTheAmountOfNow() {
        for (errorId, textId) in [
            (SdkSidecarComputeErrorOfferChanged, "compute_refund_changed"),
            (SdkSidecarComputeErrorNotRefundable, "compute_refund_none"),
            (SdkSidecarComputeErrorMayNotRefund, "compute_refund_not_allowed"),
            ("another", "compute_refund_failed"),
        ] {
            let page = ComputeRefundPage(refund(SdkSidecarComputeActionFailed, errorId: errorId), acts: Acts())
            #expect(page.notice == sidecarText(textId))
            #expect(page.isFailed)
            #expect(page.texts == [sidecarText("compute_refund_card", ten)])
            #expect(page.send?.label == sidecarText("compute_refund_act", ten))
            #expect(page.close.label == String(localized: "Cancel"))
        }
        let over = ComputeRefundPage(
            refund(SdkSidecarComputeActionFailed, errorId: SdkSidecarComputeErrorNotRefundable, revision: ""),
            acts: Acts()
        )
        #expect(over.texts.isEmpty)
        #expect(over.send == nil)
        #expect(over.close.label == String(localized: "Done"))
    }
}
