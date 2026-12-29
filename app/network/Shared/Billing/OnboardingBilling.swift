//
//  OnboardingBilling.swift
//  URnetwork
//
//  The onboarding plan step's and the welcome-offer surfaces' decisions, pure
//  so they are tested: which purchase a tap on a plan starts, and whether a
//  welcome-offer surface (the onboarding offer page, the email link's offer
//  sheet) can be shown on this build. The App Store build redeems the offer
//  only through the App Store offer code the server assigned, so an offer
//  without one is not shown there, and the offer page falls back to the plain
//  yearly trial; the direct-download build sells through Stripe, where the offer is
//  the server's welcome-offer coupon (GET /subscription/stripe/prices says
//  whether the caller may redeem it) and no trial is promised, so an offer
//  surface without a redeemable offer has nothing to show.
//

import Foundation

/// What a tap on a plan starts.
enum OnboardingPurchase: Equatable {
    /// The welcome offer on the yearly plan, through the store's offer path.
    case redeemOffer(PlanOffer)
    /// A plain purchase of the plan.
    case purchase(PaymentOption)
    /// The yearly plan charged now, without its free trial (SkipTrialButton).
    case withoutTrial

    /// The active welcome offer applies to the yearly plan only; the rest is a
    /// plain purchase.
    static func forSelection(_ plan: PaymentOption, offer: PlanOffer?) -> OnboardingPurchase {
        if plan == .yearly, let offer {
            return .redeemOffer(offer)
        }
        return .purchase(plan)
    }
}

enum WelcomeOfferSurface {

    /// Whether this build can sell an issued offer at the price its surfaces
    /// show. The App Store build redeems it only with the one-time (or
    /// custom) App Store offer code the server assigned: without a code the
    /// purchase is the plain yearly plan at the full price, so showing the
    /// first-year discount over it would advertise a price the store does not
    /// charge. The direct-download build redeems the server's Stripe coupon,
    /// which the Stripe prices confirm separately (`stripeOfferEligible`).
    static func redeemable(_ offer: PlanOffer, distribution: BillingDistribution) -> Bool {
        switch distribution {
        case .appStore:
            return !offer.appleOfferCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .direct:
            return true
        }
    }

    /**
     * The welcome offer this user may be shown, or nil for the plain plan. On
     * the App Store the offer code is for new subscribers only and stacks on
     * the yearly plan's introductory free trial, so it is shown only while
     * StoreKit says this user may get that trial (`yearlyTrialPromised`, which
     * AppStoreSubscriptionManager.yearlyTrialDays reads from
     * isEligibleForIntroOffer). A user who already had a trial was shown the
     * first-year price and a trial, and the code then failed in Apple's sheet;
     * before StoreKit answers nothing is promised either. Such a user sees the
     * plain price, and a tap buys the plain plan (OnboardingPurchase.forSelection
     * reads the shown offer). The direct-download build's coupon has no such
     * rule: the Stripe prices say whether it is redeemable.
     */
    static func shownOffer(_ offer: PlanOffer?, distribution: BillingDistribution, yearlyTrialPromised: Bool) -> PlanOffer? {
        switch distribution {
        case .appStore:
            return yearlyTrialPromised ? offer : nil
        case .direct:
            return offer
        }
    }

    /// Whether the onboarding flow has the offer page. On the App Store build
    /// that is everyone outside the in-app holdout: the page restates the
    /// offer issued on page 1 and falls back to the plain yearly trial, without
    /// the offer's headline, when none could be issued or it is not
    /// redeemable (no offer code). The direct-download build has no trial to fall
    /// back to, so the page needs the issued offer and the Stripe prices
    /// saying the coupon is redeemable.
    static func pageEnabled(
        distribution: BillingDistribution,
        offerScreenEnabled: Bool,
        offerIssued: Bool,
        stripeOfferEligible: Bool
    ) -> Bool {
        switch distribution {
        case .appStore:
            return offerScreenEnabled
        case .direct:
            return offerScreenEnabled && offerIssued && stripeOfferEligible
        }
    }

    /// Whether an onboarding email's offer link opens the offer on its own
    /// (otherwise the regular upgrade sheet): the issued offer, and on the
    /// direct-download build the Stripe prices saying it is redeemable.
    static func sheetEnabled(
        distribution: BillingDistribution,
        offerIssued: Bool,
        stripeOfferEligible: Bool
    ) -> Bool {
        switch distribution {
        case .appStore:
            return offerIssued
        case .direct:
            return offerIssued && stripeOfferEligible
        }
    }

    /// Whether a tap on a surface's yearly plan gets the welcome offer, so the
    /// surface may show the offer's price. On the App Store only the offer
    /// code's redeem sheet applies it (`redeemsOffer`: the surface has that
    /// path); a plain purchase buys the product at its own price. The
    /// direct-download build's server applies the Stripe coupon to the yearly
    /// purchase itself whenever the prices said it is redeemable.
    static func purchaseGetsOffer(distribution: BillingDistribution, redeemsOffer: Bool) -> Bool {
        switch distribution {
        case .appStore:
            return redeemsOffer
        case .direct:
            return true
        }
    }

    /**
     * Whether an upgrade sheet (Get Pro from Connect and Account) takes the
     * store's welcome-offer path, UpgradeSubscriptionSheet.redeemOffer, as the
     * onboarding surfaces do. On the App Store only the offer code's redeem
     * sheet applies the offer, and without the path the sheet dropped an
     * active offer: a user holding one who tapped Get Pro bought at the full
     * price. The direct-download build's yearly purchase gets the Stripe
     * coupon by itself (purchaseGetsOffer), so its sheets keep the plain
     * purchase they always made.
     */
    static func sheetRedeemsOffer(distribution: BillingDistribution) -> Bool {
        switch distribution {
        case .appStore:
            return true
        case .direct:
            return false
        }
    }

    /**
     * What an upgrade sheet shows: the presentation as computed, without the
     * welcome offer when a tap on the yearly plan would not get it. The upgrade
     * sheets from Connect and Account showed "$29.99 for your first year" but
     * bought the yearly product outright at $39.99, because only the onboarding
     * surfaces passed the offer code's redeem path (they pass it now:
     * sheetRedeemsOffer). Without the offer the yearly card, the button and the
     * terms come from the product the tap buys (the StoreKit price in the
     * storefront's currency and format), and the trial line still follows
     * StoreKit's eligibility.
     */
    static func sheetPresentation(
        _ presentation: PlanPresentation,
        distribution: BillingDistribution,
        redeemsOffer: Bool
    ) -> PlanPresentation {
        guard presentation.offer != nil,
              !purchaseGetsOffer(distribution: distribution, redeemsOffer: redeemsOffer) else {
            return presentation
        }
        var plain = presentation
        plain.offer = nil
        return plain
    }
}
