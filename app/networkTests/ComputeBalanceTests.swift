//
//  ComputeBalanceTests.swift
//  networkTests
//
//  What the compute balance's page says (DESIGN-UI T7).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct ComputeBalanceTests {
    private func charge(
        modelName: String = "", enclaveName: String = "", overrunNanoUsd: Int64 = 0, askedModel: String = ""
    ) -> ComputeBalanceScreen.Charge {
        .init(
            id: "charge", version: 1, day: "2026-12-01", startMillis: 0, serviceId: SdkSidecarComputeServiceInference,
            nanoUsd: 1, modelName: modelName, agentName: "", memberName: "", enclaveName: enclaveName, providerName: "",
            overrunNanoUsd: overrunNanoUsd, askedModel: askedModel
        )
    }

    /// A plan whose renewal is off ends on its day, and never says that it renews.
    @Test func aCancelledPlanEnds() {
        var screen = ComputeBalanceScreen()
        screen.planRenewMillis = 1_800_000_000_000
        let date = ComputePlanWords.date(screen.planRenewMillis)
        #expect(ComputeBalanceWords.plan(screen) == sidecarText("compute_tier_renews", date))
        screen.isPlanEnding = true
        #expect(ComputeBalanceWords.plan(screen) == sidecarText("site_sub_ends_on", date))
    }

    @Test func promotionalCreditIsAPartOfTheBalance() {
        var screen = ComputeBalanceScreen()
        #expect(ComputeBalanceWords.balance(screen) == nil)
        screen.promoNanoUsd = 2_000_000_000
        #expect(ComputeBalanceWords.balance(screen)
            == sidecarText("compute_promo_part", KitMoney.text(nanoUsd: 2_000_000_000, form: .balance)))
    }

    @Test func theRecentWindowIsNamedByTheDaysItHas() {
        #expect(ComputeBalanceWords.recentWindow(dayCount: 7) == sidecarText("compute_window_week"))
        #expect(ComputeBalanceWords.recentWindow(dayCount: 30) == sidecarText("compute_window_month"))
    }

    @Test func whatIsMissingForAMonthComesBeforeWhatIsLeft() {
        func reserve(need: Int64, stateId: String = "") -> ComputeBalanceScreen.Reserve {
            .init(
                id: "enclave", revision: "1", name: "Build", endMillis: 1_798_000_000_000, leftNanoUsd: 3_000_000_000,
                isRenewed: true, canChange: true, stateId: stateId, needNanoUsd: need
            )
        }
        #expect(ComputeBalanceWords.reserve(reserve(need: 12_000_000_001, stateId: SdkSidecarComputeActionFailed))
            == sidecarText("compute_reserve_needs", KitMoney.text(nanoUsd: 12_000_000_001, form: .exact)))
        #expect(ComputeBalanceWords.reserve(reserve(need: 0, stateId: SdkSidecarComputeActionFailed))
            == sidecarText("compute_reserve_failed"))
        #expect(ComputeBalanceWords.reserve(reserve(need: 0))
            .contains(KitMoney.text(nanoUsd: 3_000_000_000, form: .exact)))
    }

    @Test func aChargeIsNamedByWhatItWasFor() {
        #expect(ComputeBalanceWords.title(charge(modelName: "Opus", enclaveName: "Build")) == "Opus")
        #expect(ComputeBalanceWords.title(charge(enclaveName: "Build")) == "Build")
        #expect(ComputeBalanceWords.title(charge()) == sidecarText("compute_service_inference"))
    }

    @Test func aChargeSaysWhatRanPastItsBudget() throws {
        #expect(ComputeBalanceWords.charge(charge()) == nil)
        let words = try #require(ComputeBalanceWords.charge(charge(overrunNanoUsd: 5_000_000, askedModel: "opus")))
        #expect(words.contains(sidecarText(
            "compute_charge_overrun", KitMoney.text(nanoUsd: 5_000_000, form: .exact)
        )))
        #expect(words.contains(sidecarText("compute_charge_asked", "opus")))
    }

    @Test func thePaymentsButtonOpensItsSheet() {
        #expect(ComputeBalanceWords.pay(SdkSidecarComputePayCredits).sheetId == SdkSidecarComputeSheetCredits)
        // the controller picks the sheet for these
        #expect(ComputeBalanceWords.pay(SdkSidecarComputePayChange).sheetId == SdkSidecarComputeSheetNone)
        #expect(ComputeBalanceWords.pay(SdkSidecarComputePayRequest).label == sidecarText("compute_tier_ask"))
    }

    private func credit(
        _ kindId: String, _ stateId: String, left: Int64 = 0, expireMillis: Int64 = 1_798_000_000_000,
        expired: Int64 = 0, refunded: Int64 = 0
    ) -> ComputeBalanceScreen.Credit {
        .init(
            id: "credit", version: 1, day: "2026-12-01", kindId: kindId, extendedDays: 0, stateId: stateId,
            nanoUsd: 15_000_000_000, leftNanoUsd: left, expireMillis: expireMillis, expiredNanoUsd: expired, refundedNanoUsd: refunded,
            refundById: "", refundUntilMillis: 0
        )
    }

    @Test func aCreditSaysWhereItCameFrom() {
        for (kindId, textId) in [
            SdkSidecarComputeCreditBought: "compute_credit_bought",
            SdkSidecarComputeCreditPlan: "compute_credit_plan",
            SdkSidecarComputeCreditPromotion: "compute_credit_promotion",
            SdkSidecarComputeCreditAdjustment: "compute_credit_adjustment",
            SdkSidecarComputeCreditPaygo: "compute_tier_paygo",
        ] {
            #expect(ComputeBalanceWords.title(credit(kindId, SdkSidecarComputeCreditUsed)) == sidecarText(textId))
        }
        #expect(ComputeBalanceWords.added(credit(SdkSidecarComputeCreditBought, SdkSidecarComputeCreditOpen))
            == "+" + KitMoney.text(nanoUsd: 15_000_000_000, form: .balance))
    }

    /// The days alone: no amount, not even none, and nothing that became of it.
    @Test func daysThatWereAddedHaveNoAmount() {
        let extended = ComputeBalanceScreen.Credit(
            id: "extended", version: 1, day: "2026-12-01", kindId: SdkSidecarComputeCreditExtended, extendedDays: 3,
            stateId: "", nanoUsd: 0, leftNanoUsd: 0, expireMillis: 0, expiredNanoUsd: 0, refundedNanoUsd: 0,
            refundById: "", refundUntilMillis: 0
        )
        #expect(ComputeBalanceWords.title(extended) == sidecarText("compute_credit_extended", 3))
        #expect(ComputeBalanceWords.credit(extended) == nil)
        #expect(ComputeBalanceWords.added(extended) == nil)
        #expect(ComputeRefundWay(extended) == nil)
    }

    @Test func aCreditSaysWhatBecameOfIt() throws {
        let two = KitMoney.text(nanoUsd: 2_000_000_000, form: .balance)
        let three = KitMoney.text(nanoUsd: 3_000_000_000, form: .balance)
        let bought = SdkSidecarComputeCreditBought
        #expect(ComputeBalanceWords.credit(credit(bought, SdkSidecarComputeCreditOpen, left: 2_000_000_000))
            == sidecarText("compute_credit_left", two))
        #expect(ComputeBalanceWords.credit(credit(bought, SdkSidecarComputeCreditUsed))
            == sidecarText("compute_credit_used"))
        #expect(ComputeBalanceWords.credit(credit(bought, SdkSidecarComputeCreditExpired, expired: 3_000_000_000))
            == sidecarText("compute_credit_expired", three))
        #expect(ComputeBalanceWords.credit(credit(bought, SdkSidecarComputeCreditReversed))
            == sidecarText("compute_credit_reversed"))
        let refunded = try #require(ComputeBalanceWords.credit(credit(
            bought, SdkSidecarComputeCreditRefunded, left: 2_000_000_000, refunded: 3_000_000_000
        )))
        #expect(refunded.contains(sidecarText("compute_credit_refunded", three)))
        #expect(refunded.contains(sidecarText("compute_credit_left", two)))
    }

    @Test func onlyAPromotionThatIsLeftSaysWhenItEnds() {
        let expires = String(localized: "Expires")
        func says(_ kindId: String, left: Int64) -> Bool {
            ComputeBalanceWords.credit(credit(
                kindId, left == 0 ? SdkSidecarComputeCreditUsed : SdkSidecarComputeCreditOpen, left: left
            ))?.contains(expires) == true
        }
        #expect(says(SdkSidecarComputeCreditPromotion, left: 1_000_000_000))
        #expect(!says(SdkSidecarComputeCreditPromotion, left: 0))
        // the others end with the balance, whose date is above
        #expect(!says(SdkSidecarComputeCreditBought, left: 1_000_000_000))
    }

    @Test func whoMayNotSeeTheCreditsHasNoRowOfThem() {
        var screen = ComputeBalanceScreen()
        for body in [KitBody.skeleton, .content, .empty, .failed] {
            screen.creditsShown = KitShown(body: body)
            #expect(screen.offersCredits)
        }
        for body in [KitBody.notAllowed, .unavailable] {
            screen.creditsShown = KitShown(body: body)
            #expect(!screen.offersCredits)
        }
    }

    @Test func aCodeThatFailedForAnotherReasonSaysOnlyThat() {
        #expect(ComputeBalanceWords.redeemError("new reason") == sidecarText("compute_redeem_failed"))
        #expect(ComputeBalanceWords.redeemError(SdkSidecarComputeRedeemUsed)
            == sidecarText("compute_redeem_code_redeemed"))
    }
}
