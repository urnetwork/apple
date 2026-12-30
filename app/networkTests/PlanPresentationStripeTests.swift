import Foundation
import Testing
@testable import URnetwork
import URnetworkSdk

/// The plan cards built from the server's Stripe prices (direct-download macOS build).
struct PlanPresentationStripeTests {

    private static let offer = PlanOffer(percentOff: 25, monthsFree: 3, expiresAt: Date(timeIntervalSince1970: 1_800_000_000), appleOfferCode: "")

    @Test func stripeChargesTheExactAmountNotTheStorePoint() {
        let prices = StripePlanPrices(yearlyUsd: 40, monthlyUsd: 5, currency: "usd", offerEligible: false)
        let presentation = PlanPresentation.stripe(prices: prices, tier: .standard, offer: nil)
        #expect(presentation.yearly.amount == 40)
        #expect(presentation.yearly.currencyCode == "USD")
        #expect(presentation.yearlyTitle == "$40.00/year")
        #expect(presentation.monthlyTitle == "$5.00/month")
        // the SDK's per-month equivalent, as on every platform, and no saving
        #expect(presentation.yearlyLines.first == "≈ $3.34/month · billed once a year")
        #expect(!presentation.yearlyLines.contains { $0.contains("Save") })
    }

    @Test func theYearlyPlanPromisesTheTrialThePricesState() {
        let prices = StripePlanPrices(yearlyUsd: 40, monthlyUsd: 5, currency: "usd", offerEligible: false, yearlyTrialDays: 14)
        let presentation = PlanPresentation.stripe(prices: prices, tier: .standard, offer: nil)
        #expect(presentation.trialDays == 14)
        #expect(presentation.ctaTitle(for: .yearly) == "Start free trial")
        #expect(presentation.termsLine(for: .yearly) == "14 days free, then $40.00/year. Cancel anytime.")
        #expect(presentation.yearlyLines.contains("Includes 14 day free trial"))
    }

    @Test func noFreeTrialIsPromisedWhenThePricesStateNone() {
        let prices = StripePlanPrices(yearlyUsd: 40, monthlyUsd: 5, currency: "usd", offerEligible: false)
        let presentation = PlanPresentation.stripe(prices: prices, tier: .standard, offer: nil)
        #expect(presentation.trialDays == nil)
        #expect(presentation.ctaTitle(for: .yearly) == "Subscribe")
        #expect(presentation.termsLine(for: .yearly) == "$40.00 billed today, then every year. Cancel anytime.")
        #expect(!presentation.yearlyLines.contains { $0.contains("free trial") })
    }

    @Test func theOfferShowsOnlyWhenThePricesSayItIsRedeemable() {
        let eligible = StripePlanPrices(yearlyUsd: 40, monthlyUsd: 5, currency: "usd", offerEligible: true)
        let shown = PlanPresentation.stripe(prices: eligible, tier: .standard, offer: Self.offer)
        #expect(shown.hasOffer)
        #expect(shown.yearlyTitle == "$30.00 for your first year")

        let ineligible = StripePlanPrices(yearlyUsd: 40, monthlyUsd: 5, currency: "usd", offerEligible: false)
        let hidden = PlanPresentation.stripe(prices: ineligible, tier: .standard, offer: Self.offer)
        #expect(!hidden.hasOffer)
        #expect(hidden.yearlyTitle == "$40.00/year")
    }

    @Test func theRegionalTierKeepsItsBillingLine() {
        let prices = StripePlanPrices(yearlyUsd: 20, monthlyUsd: 2.5, currency: "usd", offerEligible: false)
        let tier = PlanTier(name: "regional", yearlyUsd: 20, monthlyUsd: 2.5, isRegional: true)
        let presentation = PlanPresentation.stripe(prices: prices, tier: tier, offer: nil, storefrontCountryName: "Brazil")
        #expect(presentation.yearlyTitle == "$20.00/year")
        #expect(presentation.monthlyTitle == "$2.50/month")
        #expect(presentation.yearlyLines.first == "Billed once a year · price for Brazil")
    }

    @Test func anEmptyCurrencyReadsAsUSD() {
        let price = PlanPrice.stripePrice(12.5, currency: "")
        #expect(price.currencyCode == "USD")
        #expect(price.display == "$12.50")
    }

    @Test func theSDKResultBuildsTheSamePresentation() {
        let result = SdkStripePricesResult()
        result.yearlyUsd = 40
        result.monthlyUsd = 5
        result.currency = "usd"
        result.offerEligible = true
        result.publishableKey = "pk_test"
        result.yearlyTrialDays = 14
        let fromResult = PlanPresentation(stripePrices: result, tier: .standard, offer: Self.offer)
        let fromValues = PlanPresentation.stripe(
            prices: StripePlanPrices(yearlyUsd: 40, monthlyUsd: 5, currency: "usd", offerEligible: true, publishableKey: "pk_test", yearlyTrialDays: 14, trialNoteKey: "trial_rule_note"),
            tier: .standard,
            offer: Self.offer
        )
        #expect(fromResult == fromValues)
        #expect(StripePlanPrices(result).publishableKey == "pk_test")
        // the sdk reads the trial (SdkStripeYearlyTrialDays)
        #expect(StripePlanPrices(result).yearlyTrialDays == 14)
    }

    /// One free trial per account and per card (owner 2026-12-22): an account that
    /// had its trial pays today, and reads why.
    @Test func thePlansSayTheTrialsRuleOrThatItWasUsed() {
        let result = SdkStripePricesResult()
        result.yearlyUsd = 40
        result.monthlyUsd = 5
        result.currency = "usd"
        result.yearlyTrialDays = 14
        let offered = PlanPresentation(stripePrices: result, tier: .standard, offer: nil)
        #expect(offered.trialNote(for: .yearly) == "The free trial needs a card. One free trial per account and per card.")
        #expect(offered.trialNote(for: .monthly) == nil)

        result.yearlyTrialDays = 0
        result.yearlyTrialUsed = true
        let used = PlanPresentation(stripePrices: result, tier: .standard, offer: nil)
        #expect(used.trialNote(for: .yearly) == "This account already had its free trial.")
        #expect(used.termsLine(for: .yearly) == "$40.00 billed today, then every year. Cancel anytime.")
    }

    /// The year paid at once (owner 2026-12-23): the button beside the trial by card,
    /// as the sdk reads the prices, with the line of what is charged today.
    @Test func theSkipTrialButtonStandsBesideTheTrialByCard() {
        let result = SdkStripePricesResult()
        result.yearlyUsd = 40
        result.monthlyUsd = 5
        result.currency = "usd"
        result.offerEligible = true
        result.yearlyTrialDays = 14
        // a server from before it
        #expect(PlanPresentation(stripePrices: result, tier: .standard, offer: nil).skipTrialButton == SkipTrialButton())

        result.yearlySkipTrial = true
        let offered = PlanPresentation(stripePrices: result, tier: .standard, offer: nil)
        #expect(offered.skipTrialButton.presence(.yearly, card: true) == .shown)
        #expect(offered.skipTrialButton.presence(.monthly, card: true) == .room)
        #expect(offered.skipTrialButton.presence(.yearly, card: false) == .room)
        #expect(offered.billedTodayLine == "$40.00 billed today, then every year. Cancel anytime.")
        let welcome = PlanPresentation(stripePrices: result, tier: .standard, offer: Self.offer)
        #expect(welcome.billedTodayLine == "$30.00 billed today for your first year, then $40.00/year. Cancel anytime.")

        // no trial to skip: the main button pays at once
        result.yearlyTrialDays = 0
        #expect(PlanPresentation(stripePrices: result, tier: .standard, offer: nil).skipTrialButton == SkipTrialButton())
        // the App Store sells its own trial
        let appStore = PlanPresentation.resolve(tier: .standard, offer: nil, storeMonthly: nil, storeYearly: nil, trialDays: 14, equivalent: nil, storefrontCountryName: nil)
        #expect(appStore.skipTrialButton == SkipTrialButton())
    }
}
