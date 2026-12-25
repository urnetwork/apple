import Foundation
import Testing
@testable import URnetwork

/// The onboarding plan step's and the welcome-offer surfaces' decisions:
/// which purchase a plan tap starts, and when an offer surface is shown on
/// each build (StoreKit on the App Store, Stripe on the direct download).
struct OnboardingBillingTests {

    private static let offer = PlanOffer(percentOff: 25, monthsFree: 3, expiresAt: Date(timeIntervalSince1970: 1_800_000_000), appleOfferCode: "WELCOME")

    // MARK: plan selection

    @Test func theWelcomeOfferAppliesToTheYearlyPlan() {
        #expect(OnboardingPurchase.forSelection(.yearly, offer: Self.offer) == .redeemOffer(Self.offer))
    }

    @Test func theMonthlyPlanIsAPlainPurchaseEvenWithAnOffer() {
        #expect(OnboardingPurchase.forSelection(.monthly, offer: Self.offer) == .purchase(.monthly))
    }

    @Test func withoutAnOfferEveryPlanIsAPlainPurchase() {
        #expect(OnboardingPurchase.forSelection(.yearly, offer: nil) == .purchase(.yearly))
        #expect(OnboardingPurchase.forSelection(.monthly, offer: nil) == .purchase(.monthly))
    }

    // MARK: whether an issued offer is shown at all

    @Test func theAppStoreRedeemsTheOfferOnlyWithItsOfferCode() {
        #expect(WelcomeOfferSurface.redeemable(Self.offer, distribution: .appStore))
        // no code: the purchase would be the plain yearly plan at the full
        // price, under the first-year discount the offer surfaces show
        var withoutCode = Self.offer
        withoutCode.appleOfferCode = ""
        #expect(!WelcomeOfferSurface.redeemable(withoutCode, distribution: .appStore))
        withoutCode.appleOfferCode = "  \n"
        #expect(!WelcomeOfferSurface.redeemable(withoutCode, distribution: .appStore))
    }

    @Test func theDirectDownloadLeavesTheOfferToTheStripePrices() {
        var withoutCode = Self.offer
        withoutCode.appleOfferCode = ""
        // the Stripe coupon redeems it; stripeOfferEligible gates the surfaces
        #expect(WelcomeOfferSurface.redeemable(withoutCode, distribution: .direct))
        #expect(WelcomeOfferSurface.redeemable(Self.offer, distribution: .direct))
    }

    // MARK: the offer and the trial eligibility

    @Test func theAppStoreShowsTheOfferOnlyToAUserWhoMayGetTheTrial() {
        // the offer code is for new subscribers and stacks on the trial
        #expect(WelcomeOfferSurface.shownOffer(Self.offer, distribution: .appStore, yearlyTrialPromised: true) == Self.offer)
        // a user who already had a trial (or before StoreKit answers): the
        // code would fail in Apple's sheet, so the plain price instead
        #expect(WelcomeOfferSurface.shownOffer(Self.offer, distribution: .appStore, yearlyTrialPromised: false) == nil)
        #expect(WelcomeOfferSurface.shownOffer(nil, distribution: .appStore, yearlyTrialPromised: true) == nil)
    }

    @Test func anAppStoreUserWithoutTheTrialBuysThePlainYearlyPlan() {
        let shown = WelcomeOfferSurface.shownOffer(Self.offer, distribution: .appStore, yearlyTrialPromised: false)
        #expect(OnboardingPurchase.forSelection(.yearly, offer: shown) == .purchase(.yearly))
    }

    @Test func theDirectDownloadOfferDoesNotDependOnStoreKit() {
        // the Stripe prices say whether the coupon is redeemable; there is no StoreKit trial
        #expect(WelcomeOfferSurface.shownOffer(Self.offer, distribution: .direct, yearlyTrialPromised: false) == Self.offer)
    }

    // MARK: the onboarding offer page

    @Test func theAppStoreOfferPageFollowsTheHoldoutOnly() {
        // the page falls back to the plain yearly trial when no offer was issued
        #expect(WelcomeOfferSurface.pageEnabled(distribution: .appStore, offerScreenEnabled: true, offerIssued: false, stripeOfferEligible: false))
        #expect(WelcomeOfferSurface.pageEnabled(distribution: .appStore, offerScreenEnabled: true, offerIssued: true, stripeOfferEligible: false))
        #expect(!WelcomeOfferSurface.pageEnabled(distribution: .appStore, offerScreenEnabled: false, offerIssued: true, stripeOfferEligible: true))
    }

    @Test func theDirectDownloadOfferPageNeedsARedeemableStripeOffer() {
        #expect(WelcomeOfferSurface.pageEnabled(distribution: .direct, offerScreenEnabled: true, offerIssued: true, stripeOfferEligible: true))
        // no trial to fall back to: no issued offer, no page
        #expect(!WelcomeOfferSurface.pageEnabled(distribution: .direct, offerScreenEnabled: true, offerIssued: false, stripeOfferEligible: true))
        // the prices have not said the coupon is redeemable (or have not arrived)
        #expect(!WelcomeOfferSurface.pageEnabled(distribution: .direct, offerScreenEnabled: true, offerIssued: true, stripeOfferEligible: false))
        // the holdout still applies
        #expect(!WelcomeOfferSurface.pageEnabled(distribution: .direct, offerScreenEnabled: false, offerIssued: true, stripeOfferEligible: true))
    }

    // MARK: the email link's offer sheet

    @Test func theAppStoreOfferSheetNeedsTheIssuedOffer() {
        #expect(WelcomeOfferSurface.sheetEnabled(distribution: .appStore, offerIssued: true, stripeOfferEligible: false))
        #expect(!WelcomeOfferSurface.sheetEnabled(distribution: .appStore, offerIssued: false, stripeOfferEligible: true))
    }

    @Test func theDirectDownloadOfferSheetNeedsTheIssuedOfferAndTheStripeCoupon() {
        #expect(WelcomeOfferSurface.sheetEnabled(distribution: .direct, offerIssued: true, stripeOfferEligible: true))
        #expect(!WelcomeOfferSurface.sheetEnabled(distribution: .direct, offerIssued: true, stripeOfferEligible: false))
        #expect(!WelcomeOfferSurface.sheetEnabled(distribution: .direct, offerIssued: false, stripeOfferEligible: true))
    }

    // MARK: the upgrade sheets (Connect, Account)

    /// The welcome offer over StoreKit's yearly price, with an eligible trial.
    private static func offerPresentation() -> PlanPresentation {
        PlanPresentation.resolve(
            tier: .standard,
            offer: Self.offer,
            storeMonthly: nil,
            storeYearly: PlanPrice(amount: Decimal(string: "39.99")!, currencyCode: "USD", format: PlanPrice.formatUsd),
            trialDays: 14,
            equivalent: PlanEquivalent(monthlyEquivalent: Decimal(string: "3.34")!, showEquivalent: true, savingPercent: 33)
        )
    }

    @Test func anAppStoreSheetWithoutTheRedeemPathShowsTheProductItBuys() {
        // the Connect and Account sheets buy the yearly product outright: they
        // showed "$29.99 for your first year" and charged $39.99
        let shown = WelcomeOfferSurface.sheetPresentation(Self.offerPresentation(), distribution: .appStore, redeemsOffer: false)
        #expect(shown.offer == nil)
        #expect(shown.yearlyTitle == "$39.99/year")
        #expect(shown.yearlyLines == ["≈ $3.34/month · billed once a year", "Includes 14 day free trial"])
        #expect(shown.ctaTitle(for: .yearly) == "Start free trial")
        #expect(shown.termsLine(for: .yearly) == "14 days free, then $39.99/year. Cancel anytime.")
        #expect(shown.availableUntilLine() == nil)
    }

    @Test func anAppStoreSheetWithoutTheRedeemPathPrintsTheStorefrontPrice() {
        // a euro storefront: StoreKit's own yearly price, not a first year computed from it
        let euro: (Decimal) -> String = { "€\($0)" }
        let presentation = PlanPresentation.resolve(
            tier: .standard,
            offer: Self.offer,
            storeMonthly: nil,
            storeYearly: PlanPrice(amount: Decimal(string: "44.99")!, currencyCode: "EUR", format: euro),
            trialDays: nil,
            equivalent: nil
        )
        let shown = WelcomeOfferSurface.sheetPresentation(presentation, distribution: .appStore, redeemsOffer: false)
        #expect(shown.firstYearPrice == nil)
        #expect(shown.yearlyTitle == "€44.99/year")
        #expect(shown.termsLine(for: .yearly) == "€44.99 billed today, then every year. Cancel anytime.")
    }

    @Test func anAppStoreSheetWithTheRedeemPathKeepsTheOffer() {
        let presentation = Self.offerPresentation()
        #expect(WelcomeOfferSurface.purchaseGetsOffer(distribution: .appStore, redeemsOffer: true))
        #expect(WelcomeOfferSurface.sheetPresentation(presentation, distribution: .appStore, redeemsOffer: true) == presentation)
    }

    @Test func theDirectDownloadSheetKeepsTheStripeOffer() {
        // the server applies the coupon to the Stripe yearly purchase itself
        let presentation = Self.offerPresentation()
        #expect(WelcomeOfferSurface.purchaseGetsOffer(distribution: .direct, redeemsOffer: false))
        #expect(WelcomeOfferSurface.sheetPresentation(presentation, distribution: .direct, redeemsOffer: false) == presentation)
    }

    @Test func theAppStoreSheetsTakeTheOfferPathSoAnActiveOfferIsKept() {
        // Get Pro from Connect and Account dropped an active offer on the App
        // Store: they now pass the offer code's redeem path, as onboarding does
        #expect(WelcomeOfferSurface.sheetRedeemsOffer(distribution: .appStore))
        let presentation = Self.offerPresentation()
        let shown = WelcomeOfferSurface.sheetPresentation(
            presentation,
            distribution: .appStore,
            redeemsOffer: WelcomeOfferSurface.sheetRedeemsOffer(distribution: .appStore)
        )
        #expect(shown == presentation)
        #expect(shown.yearlyTitle == "$29.99 for your first year")
        #expect(shown.ctaTitle(for: .yearly) == "Start free trial with 25% off your first year")
    }

    @Test func theDirectDownloadSheetsKeepTheirPlainPurchase() {
        // the Stripe yearly purchase carries the coupon by itself; the sheets'
        // purchase path is unchanged there
        #expect(!WelcomeOfferSurface.sheetRedeemsOffer(distribution: .direct))
    }
}
