import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The words of the question after a free trial that didn't start: why, what a
/// yes charges, and whether money moved.
struct TrialQuestionTests {

    private static let year = PlanChangeAmount(amountMicros: 40_000_000, currency: "USD")
    private static let us = Locale(identifier: "en_US")

    private static let asking = TrialQuestionState(
        phase: SdkTrialQuestionPhaseAsking,
        titleKey: "trial_used_title",
        textKey: "trial_used_card_body",
        termsKey: "plan_terms_yearly_billed_today",
        amountDue: year,
        renewPrice: year
    )

    @Test func theQuestionSaysWhyTheTrialDidNotStart() {
        var state = Self.asking
        #expect(TrialQuestionText.title(state) == "Free trial already used")
        #expect(TrialQuestionText.text(state) == "This card already had a free trial, so we didn't start a new one. Nothing was charged. Do you want to subscribe now?")
        state.textKey = "trial_used_account_body"
        #expect(TrialQuestionText.text(state) == "This account already had a free trial, so we didn't start a new one. Nothing was charged. Do you want to subscribe now?")
        state.titleKey = "trial_needs_card_title"
        state.textKey = "trial_needs_card_body"
        #expect(TrialQuestionText.title(state) == "Free trials need a card")
        #expect(TrialQuestionText.text(state) == "This isn't a card, so we didn't start a free trial. Nothing was charged. Do you want to subscribe now?")
    }

    @Test func theButtonAndTheTermsNameTheServersAmounts() {
        #expect(TrialQuestionText.pay(Self.asking, locale: Self.us) == "Pay $40.00")
        #expect(TrialQuestionText.terms(Self.asking, locale: Self.us) == "$40.00 billed today, then every year. Cancel anytime.")
        // the welcome offer: today's amount, then the year's
        var offer = Self.asking
        offer.termsKey = "plan_terms_first_year_billed_today"
        offer.amountDue = PlanChangeAmount(amountMicros: 30_000_000, currency: "USD")
        #expect(TrialQuestionText.pay(offer, locale: Self.us) == "Pay $30.00")
        #expect(TrialQuestionText.terms(offer, locale: Self.us) == "$30.00 billed today for your first year, then $40.00/year. Cancel anytime.")
    }

    @Test func aFailureSaysWhetherMoneyMoved() {
        var state = Self.asking
        state.textKey = SdkPaymentFailedMessageNotCharged
        #expect(TrialQuestionText.text(state) == CheckoutRefusal.notChargedLine)
        state.textKey = SdkPaymentFailedMessageOutcomeUnknown
        #expect(TrialQuestionText.text(state) == CheckoutRefusal.outcomeUnknownLine)
    }

    /// The button between the two others: only while the question is asked.
    @Test func theOtherWayIsNamedWhileTheQuestionIsAsked() {
        var state = Self.asking
        #expect(TrialQuestionText.otherWay(state) == nil)
        for (key, label) in ["trial_start_with_card": "Start the free trial with a card", "crypto_invoice_pay_another_way": "Pay another way"] {
            state.otherWayKey = key
            state.phase = SdkTrialQuestionPhaseAsking
            #expect(TrialQuestionText.otherWay(state) == label)
            for phase in [SdkTrialQuestionPhaseAnswering, SdkTrialQuestionPhaseConfirm, SdkTrialQuestionPhaseClosed] {
                state.phase = phase
                #expect(TrialQuestionText.otherWay(state) == nil, "\(phase)")
            }
        }
    }

    @Test func theButtonsAreTranslatedIntoEveryLanguage() throws {
        try CatalogCopy.expectTranslated([
            "Skip the trial and pay now",
            "Start the free trial with a card",
            "Pay another way",
            "The free trial needs a card. One free trial per account and per card.",
        ])
    }

    @Test func theButtonsRestWhileAnAnswerIsOnItsWay() {
        var state = Self.asking
        #expect(!state.isAnswering)
        state.phase = SdkTrialQuestionPhaseAnswering
        #expect(state.isAnswering)
    }
}
