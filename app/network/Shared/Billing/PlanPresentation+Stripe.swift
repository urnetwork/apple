//
//  PlanPresentation+Stripe.swift
//  URnetwork
//
//  The plan presentation the direct-download build renders from the server's
//  Stripe prices (GET /subscription/stripe/prices). Stripe charges the tier's
//  exact amount (no $39.99 store point), the welcome offer applies only when
//  the prices say the caller is eligible for its coupon, and the yearly plan
//  promises the free trial the prices state (the sdk's StripeYearlyTrialDays:
//  the number Checkout and the payment sheet start the subscription with; 0,
//  and so no trial words, while it is not known).
//

import Foundation
import URnetworkSdk

/// The Stripe prices as the presentation needs them (SDK-free, so it can be built in tests).
struct StripePlanPrices: Equatable {
    var yearlyUsd: Double
    var monthlyUsd: Double
    /// The ISO 4217 code the amounts are in ("usd").
    var currency: String
    /// The caller may redeem the welcome offer's coupon (yearly only).
    var offerEligible: Bool
    var publishableKey: String = ""
    /// The free trial the yearly plan starts with, in days, as the sdk reads
    /// the prices (SdkStripeYearlyTrialDays); 0 promises no trial.
    var yearlyTrialDays: Int = 0
    /// The line about the free trial under the yearly terms, as the sdk reads
    /// the prices (SdkStripeTrialNoteKey); "" for no line.
    var trialNoteKey: String = ""
    /// The button that pays the yearly plan at once, as the sdk reads the prices.
    var skipTrialButton = SkipTrialButton()

    init(yearlyUsd: Double, monthlyUsd: Double, currency: String, offerEligible: Bool, publishableKey: String = "", yearlyTrialDays: Int = 0, trialNoteKey: String = "", skipTrialButton: SkipTrialButton = SkipTrialButton()) {
        self.yearlyUsd = yearlyUsd
        self.monthlyUsd = monthlyUsd
        self.currency = currency
        self.offerEligible = offerEligible
        self.publishableKey = publishableKey
        self.yearlyTrialDays = yearlyTrialDays
        self.trialNoteKey = trialNoteKey
        self.skipTrialButton = skipTrialButton
    }

    init(_ result: SdkStripePricesResult) {
        self.init(
            yearlyUsd: result.yearlyUsd,
            monthlyUsd: result.monthlyUsd,
            currency: result.currency,
            offerEligible: result.offerEligible,
            publishableKey: result.publishableKey,
            yearlyTrialDays: SdkStripeYearlyTrialDays(result),
            trialNoteKey: SdkStripeTrialNoteKey(result),
            skipTrialButton: SkipTrialButton(result)
        )
    }
}

extension SkipTrialButton {

    /// The sdk's rule (SdkStripeSkipTrialButton) for these prices, for each choice
    /// a page has; nil while they are on their way.
    init(_ prices: SdkStripePricesResult?) {
        self.init(
            yearlyByCard: Presence(SdkStripeSkipTrialButton(prices, SdkPlanYearly, true)),
            monthlyByCard: Presence(SdkStripeSkipTrialButton(prices, SdkPlanMonthly, true)),
            withCoin: Presence(SdkStripeSkipTrialButton(prices, SdkPlanYearly, false))
        )
    }
}

private extension SkipTrialButton.Presence {
    init(_ answer: String) {
        switch answer {
        case SdkStripeSkipTrialButtonShown:
            self = .shown
        case SdkStripeSkipTrialButtonRoom:
            self = .room
        default:
            self = .none
        }
    }
}

extension PlanPrice {

    /// A Stripe price: the exact amount, in its currency ("$40.00" for usd,
    /// the locale's currency format otherwise).
    static func stripePrice(_ amount: Double, currency: String) -> PlanPrice {
        let code = currency.isEmpty ? "USD" : currency.uppercased()
        let decimal = Decimal(Int((amount * 100).rounded())) / 100
        if code == "USD" {
            return PlanPrice(amount: decimal, currencyCode: code, format: Self.formatUsd)
        }
        return PlanPrice(amount: decimal, currencyCode: code, format: { amount in
            let formatter = NumberFormatter()
            formatter.numberStyle = .currency
            formatter.currencyCode = code
            return formatter.string(from: NSDecimalNumber(decimal: amount)) ?? "\(amount) \(code)"
        })
    }
}

extension PlanPresentation {

    /// The presentation from the server's Stripe prices. `offer` is the balance's
    /// welcome offer; it is shown only while the prices say it is redeemable.
    static func stripe(
        prices: StripePlanPrices,
        tier: PlanTier?,
        offer: PlanOffer?,
        storefrontCountryName: String? = nil
    ) -> PlanPresentation {
        let yearly = PlanPrice.stripePrice(prices.yearlyUsd, currency: prices.currency)
        let monthly = PlanPrice.stripePrice(prices.monthlyUsd, currency: prices.currency)
        var equivalent: PlanEquivalent? = nil
        if let computed = SdkComputePriceEquivalent(prices.yearlyUsd, prices.monthlyUsd, 2) {
            equivalent = PlanEquivalent(
                monthlyEquivalent: Decimal(computed.monthlyEquivalentMinor) / 100,
                showEquivalent: computed.showEquivalent,
                savingPercent: computed.savingPercent
            )
        }
        var presentation = resolve(
            tier: tier,
            offer: prices.offerEligible ? offer : nil,
            storeMonthly: monthly,
            storeYearly: yearly,
            // the server's trial; none promised while the prices state none
            trialDays: 0 < prices.yearlyTrialDays ? prices.yearlyTrialDays : nil,
            equivalent: equivalent,
            storefrontCountryName: storefrontCountryName
        )
        presentation.trialNoteKey = prices.trialNoteKey
        presentation.skipTrialButton = prices.skipTrialButton
        return presentation
    }

    init(
        stripePrices: SdkStripePricesResult,
        tier: PlanTier?,
        offer: PlanOffer?,
        storefrontCountryName: String? = nil
    ) {
        self = .stripe(
            prices: StripePlanPrices(stripePrices),
            tier: tier,
            offer: offer,
            storefrontCountryName: storefrontCountryName
        )
    }
}
