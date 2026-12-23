//
//  PlanPresentation.swift
//  URnetwork
//
//  What every plan surface shows, computed once from the server's price tier,
//  the welcome offer when one is active, and the StoreKit products when they
//  have loaded. The presentation is a pure value so the strings can be tested
//  without the store: the yearly plan leads with the amount billed, a
//  subordinate per-month equivalent (ceiling-rounded, never on the regional
//  tier), and the trial; the monthly plan says it is billed monthly; the
//  offer replaces the yearly headline with the first-year amount and adds the
//  renewal line. No card shows a saving or a badge: the owner removed the
//  yearly card's "Save 33%" and its "Best value" fallback from every plan
//  surface (plan_save_percent and best_value are no longer looked up).
//

import Foundation

/// A price the store answered with, or a list price standing in for it.
struct PlanPrice: Equatable {
    var amount: Decimal
    /// The ISO 4217 code the amount is in.
    var currencyCode: String = "USD"
    /// How this price formats an amount in its currency ("$29.99").
    var format: (Decimal) -> String

    var display: String { format(amount) }

    static func == (lhs: PlanPrice, rhs: PlanPrice) -> Bool {
        lhs.amount == rhs.amount && lhs.display == rhs.display
    }

    /// A USD list price shown at the store's price point: whole dollars land one
    /// cent under ($40 → $39.99, $0.50 → $0.49), which is what the storefront charges.
    static func usdListPrice(_ usd: Double) -> PlanPrice {
        let point = Self.storePoint(usd)
        return PlanPrice(amount: point, format: Self.formatUsd)
    }

    static func storePoint(_ usd: Double) -> Decimal {
        let cents = Int((usd * 100).rounded())
        let pointCents = cents % 100 == 0 || cents % 10 == 0 ? cents - 1 : cents
        return Decimal(max(pointCents, 1)) / 100
    }

    static func formatUsd(_ amount: Decimal) -> String {
        let value = NSDecimalNumber(decimal: amount).doubleValue
        return String(format: "$%.2f", value)
    }
}

/// The server's price tier as the presentation needs it.
struct PlanTier: Equatable {
    var name: String
    var yearlyUsd: Double
    var monthlyUsd: Double
    var isRegional: Bool

    static let standard = PlanTier(name: "standard", yearlyUsd: 40, monthlyUsd: 5, isRegional: false)
}

/// The welcome offer as the presentation needs it (only while active).
struct PlanOffer: Equatable {
    var percentOff: Int
    var monthsFree: Int
    var expiresAt: Date
    var appleOfferCode: String
}

/// A subscription's introductory offer as the trial decision needs it (StoreKit-free, so it can be tested).
struct PlanIntroOffer: Equatable {
    enum Unit: Equatable {
        case day
        case week
        case month
        case year
    }

    /// The offer is a free trial (not pay-as-you-go or pay-up-front).
    var isFreeTrial: Bool
    var periodValue: Int
    var periodUnit: Unit

    /// The offer's period in days.
    var days: Int {
        switch periodUnit {
        case .day:
            return periodValue
        case .week:
            return periodValue * 7
        case .month:
            return periodValue * 30
        case .year:
            return periodValue * 365
        }
    }
}

/**
 * The free trial the yearly plan may promise, in days, or nil when it may not
 * promise one. A trial is shown only when the product really has a free-trial
 * introductory offer AND StoreKit says this user is eligible for it; while
 * eligibility is unknown (the store has not answered) nothing is promised. A
 * user who already used a trial in the subscription group is charged at once,
 * so telling them otherwise is a false promise.
 */
func planFreeTrialDays(introOffer: PlanIntroOffer?, isEligible: Bool?) -> Int? {
    guard let introOffer, introOffer.isFreeTrial, isEligible == true else {
        return nil
    }
    let days = introOffer.days
    return 0 < days ? days : nil
}

/// The per-month equivalent of the yearly price, as the SDK computes it.
struct PlanEquivalent: Equatable {
    var monthlyEquivalent: Decimal
    var showEquivalent: Bool
    /// The SDK's saving against twelve monthly payments. No surface shows it:
    /// the "Save 33%" badge is gone from every plan card (owner).
    var savingPercent: Int
}

/// "Skip the trial and pay now" (owner 2026-12-23): the second button of a page
/// that starts the yearly plan's free trial by card. Whether it stands there, for
/// what is chosen on the page, is the sdk's rule (SkipTrialButton.init(_:)). The
/// App Store sells its own trial, and has no such button.
struct SkipTrialButton: Equatable {

    enum Presence: Equatable {
        case none
        /// Its room stays empty, so nothing on the page moves when it comes.
        case room
        case shown
    }

    var yearlyByCard: Presence = .none
    var monthlyByCard: Presence = .none
    var withCoin: Presence = .none

    func presence(_ plan: PaymentOption, card: Bool) -> Presence {
        guard card else {
            return withCoin
        }
        return plan == .yearly ? yearlyByCard : monthlyByCard
    }
}

struct PlanPresentation: Equatable {

    var yearly: PlanPrice
    var monthly: PlanPrice
    /// The yearly plan's free trial in days; nil when no trial may be promised (see planFreeTrialDays).
    var trialDays: Int?
    var tier: PlanTier
    var offer: PlanOffer?
    var equivalent: PlanEquivalent?
    /// The storefront country's name for the regional tier's billing line, when known.
    var storefrontCountryName: String?
    /// The line about the free trial under the yearly terms, the sdk's key
    /// (SdkStripeTrialNoteKey); "" for no line, as with the App Store, whose
    /// trials follow its own rule.
    var trialNoteKey: String = ""
    var skipTrialButton = SkipTrialButton()

    /// The presentation for a surface: list prices from the tier until the store
    /// answers; each loaded product refines its own row.
    static func resolve(
        tier: PlanTier?,
        offer: PlanOffer?,
        storeMonthly: PlanPrice?,
        storeYearly: PlanPrice?,
        trialDays: Int?,
        equivalent: PlanEquivalent?,
        storefrontCountryName: String? = nil
    ) -> PlanPresentation {
        let tier = tier ?? .standard
        return PlanPresentation(
            yearly: storeYearly ?? .usdListPrice(tier.yearlyUsd),
            monthly: storeMonthly ?? .usdListPrice(tier.monthlyUsd),
            trialDays: trialDays,
            tier: tier,
            offer: offer,
            equivalent: equivalent,
            storefrontCountryName: storefrontCountryName
        )
    }

    var hasOffer: Bool { offer != nil }

    /// The offer's first-year amount in the yearly price's currency, at the store point.
    var firstYearPrice: PlanPrice? {
        guard let offer else { return nil }
        let discounted = yearly.amount * Decimal(100 - offer.percentOff) / 100
        var rounded = Decimal()
        var source = discounted
        NSDecimalRound(&rounded, &source, 2, .down)
        return PlanPrice(amount: rounded, currencyCode: yearly.currencyCode, format: yearly.format)
    }

    // MARK: yearly card

    /// "$39.99/year", or with the offer "$29.99 for your first year".
    var yearlyTitle: String {
        if let firstYearPrice {
            return String(format: String(localized: "%@ for your first year"), firstYearPrice.display)
        }
        return String(format: String(localized: "%@/year"), yearly.display)
    }

    /// The lines under the yearly title, in order.
    var yearlyLines: [String] {
        yearlyLines(oneTime: false)
    }

    /// The lines under the yearly title. `oneTime`: the year is bought once
    /// (a coin on the direct-download build, crypto-pay CONTRACT §6.1), with
    /// no trial and no renewal, so the renewal line ("then $39.99/year") and
    /// the trial line are left out; the title keeps the price paid.
    func yearlyLines(oneTime: Bool) -> [String] {
        var lines: [String] = []
        if hasOffer {
            if !oneTime {
                lines.append(String(format: String(localized: "then %@/year"), yearly.display))
            }
        } else if let equivalent, equivalent.showEquivalent, !tier.isRegional {
            lines.append(String(
                format: String(localized: "≈ %@/month · billed once a year"),
                yearly.format(equivalent.monthlyEquivalent)
            ))
        } else if tier.isRegional, let storefrontCountryName {
            lines.append(String(format: String(localized: "Billed once a year · price for %@"), storefrontCountryName))
        }
        if let trialDays, !oneTime {
            lines.append(String(format: String(localized: "Includes %lld day free trial"), trialDays))
        }
        return lines
    }

    // MARK: monthly card

    var monthlyTitle: String {
        String(format: String(localized: "%@/month"), monthly.display)
    }

    var monthlyLines: [String] {
        [String(localized: "Billed monthly · cancel anytime")]
    }

    // MARK: button and terms

    /// The welcome offer's headline, "25% off your first year": the offer itself
    /// (it read "3 months of Pro, free", which sounds like a longer trial).
    static func percentOffHeadline(_ percentOff: Int) -> String {
        String(format: String(localized: "%lld%% off your first year"), percentOff)
    }

    func ctaTitle(for option: PaymentOption) -> String {
        switch option {
        case .monthly:
            return String(localized: "Subscribe")
        case .yearly:
            // no trial may be promised (not eligible, or StoreKit has not said):
            // the plain button, with or without the offer. The offer used to be
            // checked first, so a user who already had a trial was promised one
            guard trialDays != nil else {
                return String(localized: "Subscribe")
            }
            if let offer {
                // the offer is 25% off the first year, stated as such (not "3 months free")
                return String(format: String(localized: "Start free trial with %lld%% off your first year"), offer.percentOff)
            }
            return String(localized: "Start free trial")
        }
    }

    /// The terms line under the button for the yearly plan; nil for monthly, whose card says it all.
    func termsLine(for option: PaymentOption) -> String? {
        guard option == .yearly else { return nil }
        guard let trialDays else {
            // no trial promised: the offer's own terms apply, or the plain charge is today
            return billedTodayLine
        }
        if let firstYearPrice {
            // an interpolated count selects the catalog's plural form ("1 day", "14 days")
            let firstYear = firstYearPrice.display
            let regular = yearly.display
            return String(localized: "\(trialDays) days free, then \(firstYear) for your first year, then \(regular)/year. Cancel anytime.")
        }
        let regular = yearly.display
        return String(localized: "\(trialDays) days free, then \(regular)/year. Cancel anytime.")
    }

    /// The terms of a yearly plan that is charged today, without a trial.
    var billedTodayLine: String {
        if let firstYearPrice {
            return String(
                format: String(localized: "%@ billed today for your first year, then %@/year. Cancel anytime."),
                firstYearPrice.display, yearly.display
            )
        }
        return String(format: String(localized: "%@ billed today, then every year. Cancel anytime."), yearly.display)
    }

    /// The line under the yearly terms: one free trial per account and per card, or
    /// that the account already had its one (owner 2026-12-22). Nil for none.
    func trialNote(for option: PaymentOption) -> String? {
        guard option == .yearly else { return nil }
        switch trialNoteKey {
        case "trial_rule_note":
            return String(localized: "The free trial needs a card. One free trial per account and per card.")
        case "trial_used_account_note":
            return String(localized: "This account already had its free trial.")
        default:
            return nil
        }
    }

    /// "Available until Friday, 12 September 2026 at 09:14" in the user's locale.
    func availableUntilLine(now: Date = Date()) -> String? {
        guard let offer else { return nil }
        let formatter = DateFormatter()
        formatter.dateStyle = .full
        formatter.timeStyle = .short
        return String(format: String(localized: "Available until %@"), formatter.string(from: offer.expiresAt))
    }
}
