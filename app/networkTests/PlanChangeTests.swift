//
//  PlanChangeTests.swift
//  networkTests
//
//  The change of a monthly card plan to yearly (the direct download's
//  ChangeToYearlySheet, see PlanChange): what it says about the money in each
//  of the sdk's phases, when it can pay, and how it closes. The amounts are
//  the server's, and after a failure it says whether money moved. The sdk's
//  own tests hold the flow.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct PlanChangeTests {

    private static let locale = Locale(identifier: "en_US")
    private static let utc = TimeZone(secondsFromGMT: 0)!
    /// 2027-12-22T12:00:00Z
    private static let yearEndMillis: Int64 = 1_829_476_800_000

    private static func english(_ words: String) -> String {
        Bundle.main.localizedString(forKey: words, value: nil, table: nil)
    }

    private static func ready(_ phase: String = SdkPlanChangePhaseReady) -> PlanChangeState {
        PlanChangeState(
            phase: phase,
            amountDue: PlanChangeAmount(amountMicros: 36_670_000, currency: "USD"),
            credit: PlanChangeAmount(amountMicros: 3_330_000, currency: "USD"),
            endTimeMillis: yearEndMillis,
            renewPrice: PlanChangeAmount(amountMicros: 40_000_000, currency: "USD")
        )
    }

    private static func lines(_ state: PlanChangeState) -> [String] {
        PlanChangeText.lines(state, locale: locale, timeZone: utc)
    }

    // MARK: the money

    @Test func itSaysWhatIsPaidTodayAndWhenItRenews() {
        #expect(Self.lines(Self.ready()) == [
            String(format: Self.english("To pay today: %@"), "$36.67"),
            String(format: Self.english("We took off %@ for the unused days of your month."), "$3.33"),
            String(format: Self.english("Your year ends on %@, then renews at %@ a year."), "Dec 22, 2027", "$40.00"),
        ])
        #expect(PlanChangeText.pay(Self.ready(), locale: Self.locale) == String(format: Self.english("Pay %@"), "$36.67"))
    }

    /// Nothing is said that the server did not send.
    @Test func aMissingAmountHasNoLine() {
        var state = Self.ready()
        state.credit = nil
        #expect(Self.lines(state).count == 2)
        state.renewPrice = nil
        #expect(Self.lines(state) == [String(format: Self.english("To pay today: %@"), "$36.67")])

        let loading = PlanChangeState(phase: SdkPlanChangePhaseLoading)
        #expect(Self.lines(loading).isEmpty)
        #expect(PlanChangeText.pay(loading) == nil)
        #expect(loading.isLoading)
    }

    @Test func theSdksStateIsTakenAsItIs() {
        let sdkState = SdkPlanChangeState()
        sdkState.phase = SdkPlanChangePhaseConfirm
        let due = SdkSubscriptionPrice()
        due.amountMicros = 36_670_000
        due.currency = "USD"
        sdkState.amountDue = due
        sdkState.endTimeMillis = Self.yearEndMillis
        sdkState.confirmUrl = "https://bank.example/confirm"
        sdkState.messageKey = SdkPaymentFailedMessageNotCharged
        let state = PlanChangeState(sdkState)
        #expect(state.phase == SdkPlanChangePhaseConfirm)
        #expect(state.amountDue == PlanChangeAmount(amountMicros: 36_670_000, currency: "USD"))
        #expect(state.credit == nil)
        #expect(state.renewPrice == nil)
        #expect(state.endTimeMillis == Self.yearEndMillis)
        #expect(state.confirmLink == URL(string: "https://bank.example/confirm"))
        #expect(state.messageKey == SdkPaymentFailedMessageNotCharged)
        #expect(PlanChangeState(nil).isLoading)
    }

    // MARK: a failure

    @Test func aFailureSaysWhetherMoneyMoved() {
        var state = Self.ready()
        #expect(PlanChangeText.message(state) == nil)
        state.messageKey = SdkPaymentFailedMessageNotCharged
        #expect(PlanChangeText.message(state) == Self.english("Your payment didn't go through, and nothing was charged. Try again, or pay another way."))
        state.messageKey = SdkPaymentFailedMessageOutcomeUnknown
        #expect(PlanChangeText.message(state) == Self.english("We couldn't tell whether your payment went through. Check your plan in a few minutes before you pay again."))
        state.messageKey = SdkPaymentFailedMessageNotStarted
        #expect(PlanChangeText.message(state) == Self.english("We couldn't confirm checkout started. Nothing was charged, so you can try again."))
    }

    // MARK: the bank, the button and the end

    @Test func theBanksPageIsAskedForOnlyWhileItWaits() {
        var state = Self.ready(SdkPlanChangePhaseConfirm)
        state.confirmUrl = "https://bank.example/confirm"
        #expect(state.confirmLink == URL(string: "https://bank.example/confirm"))
        #expect(PlanChangeText.message(state) == Self.english("Your bank wants to confirm this payment. Finish it in the browser, then come back here."))
        state.phase = SdkPlanChangePhaseReady
        #expect(state.confirmLink == nil)
        #expect(PlanChangeText.message(state) == nil)
    }

    @Test func theButtonPaysOnlyWhatIsShown() {
        let canPay = [SdkPlanChangePhaseReady, SdkPlanChangePhaseConfirm]
        for phase in [
            SdkPlanChangePhaseNone, SdkPlanChangePhaseLoading, SdkPlanChangePhaseLoadFailed,
            SdkPlanChangePhaseReady, SdkPlanChangePhasePaying, SdkPlanChangePhaseConfirm,
            SdkPlanChangePhaseChanged, SdkPlanChangePhasePastDue, SdkPlanChangePhaseUnavailable,
        ] {
            #expect(PlanChangeState(phase: phase).canPay == canPay.contains(phase), "\(phase)")
        }
    }

    @Test func itClosesByItselfAtTheEnd() {
        #expect(PlanChangeState(phase: SdkPlanChangePhaseChanged).exit == .changed)
        #expect(PlanChangeState(phase: SdkPlanChangePhasePastDue).exit == .closed)
        #expect(PlanChangeState(phase: SdkPlanChangePhaseUnavailable).exit == .plans)
        for phase in [SdkPlanChangePhaseLoading, SdkPlanChangePhaseLoadFailed, SdkPlanChangePhaseReady, SdkPlanChangePhasePaying, SdkPlanChangePhaseConfirm] {
            #expect(PlanChangeState(phase: phase).exit == nil, "\(phase)")
        }
    }

    /// With no device to read with it says so, and offers Try again.
    @MainActor
    @Test func noDeviceIsAFailedReadWithNothingCharged() {
        let store = PlanChangeStore(device: nil)
        #expect(store.state.phase == SdkPlanChangePhaseLoadFailed)
        #expect(PlanChangeText.message(store.state) == Self.english("We couldn't confirm checkout started. Nothing was charged, so you can try again."))
        store.pay()
        store.open()
        #expect(store.state == .noDevice)
    }

    // MARK: the copy

    @Test func theCopyIsTranslatedIntoEveryLanguage() throws {
        try CatalogCopy.expectTranslated([
            "Change to yearly",
            "To pay today: %@",
            "We took off %@ for the unused days of your month.",
            "Your year ends on %@, then renews at %@ a year.",
            "Pay %@",
            "Your bank wants to confirm this payment. Finish it in the browser, then come back here.",
        ])
    }
}
