//
//  BuyProOffer.swift
//  URnetwork
//
//  The Account screen's button that sells Pro, beside the plan (owner,
//  2026-12-22: a user is never kept from paying). The sdk decides all of it
//  (SubscriptionStateTracker.GetBuyProOffer): whether there is a button, its
//  words, the line under it and what it opens. Someone without Pro, or whose
//  plan is not known yet, gets Get Pro; someone with Pro can buy one more
//  year, or change a monthly plan to yearly. The connect screen and the data
//  notices offer nothing to people with Pro.
//

import Foundation
import URnetworkSdk

/// The button that sells Pro beside the plan (the sdk's BuyProOffer).
struct BuyProOffer: Equatable {
    /// What it does (SdkBuyProKind*).
    var kind: String
    /// Its words' key (SdkBuyProLabel*).
    var labelKey: String
    /// The key of the line under it (SdkBuyProNote*); "" for none.
    var noteKey: String
    /// Only a coin can pay for it.
    var cryptoOnly: Bool
}

extension BuyProOffer {

    /// The sdk's value; nil for no button.
    init?(_ offer: SdkBuyProOffer?) {
        guard let offer else {
            return nil
        }
        self.init(
            kind: offer.kind,
            labelKey: offer.labelKey,
            noteKey: offer.noteKey,
            cryptoOnly: offer.cryptoOnly
        )
    }

    /// The button before the sdk's state is there to ask: the sdk's own rule
    /// with nothing read yet, so that the way to buy is there from the start.
    static func unread(shownPlan: String) -> BuyProOffer? {
        BuyProOffer(SdkBuyProOfferFor(
            shownPlan,
            nil,
            nil,
            BillingDistribution.current.sellsCrypto,
            Int64(Date().timeIntervalSince1970 * 1000)
        ))
    }

    /// What a tap opens.
    enum Destination: Equatable {
        /// the plans
        case plans
        /// the plans with a coin chosen, for a year only a coin can pay
        case plansWithCoin
        /// the change of a monthly card plan to yearly (ChangeToYearlySheet)
        case changeToYearly
    }

    /// Where a tap goes in this build. The App Store builds always open the
    /// plans: the App Store changes its own monthly plan to yearly there, and
    /// says itself what it charges.
    func destination(_ distribution: BillingDistribution = .current) -> Destination {
        guard distribution == .direct else {
            return .plans
        }
        if kind == SdkBuyProKindChangeToYearly {
            return .changeToYearly
        }
        return cryptoOnly ? .plansWithCoin : .plans
    }
}
