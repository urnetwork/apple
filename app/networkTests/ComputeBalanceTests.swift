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

    @Test func aCodeThatFailedForAnotherReasonSaysOnlyThat() {
        #expect(ComputeBalanceWords.redeemError("new reason") == sidecarText("compute_redeem_failed"))
        #expect(ComputeBalanceWords.redeemError(SdkSidecarComputeRedeemUsed)
            == sidecarText("compute_redeem_code_redeemed"))
    }
}
