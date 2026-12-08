//
//  ReferralTerms.swift
//  URnetwork
//
//  The referral program's numbers, from the sdk's referral snapshot
//  (ReferralCodeViewController). The server's pro.yml is the single source
//  of truth and GET /account/referral-code carries them (max_referrals,
//  bonus_per_referral_bytes, referred_bonus_bytes, bonus_period_seconds); the
//  sdk turns them into GiB/day and carries its display defaults while the
//  server reports none (no pro.yml), so every app and the site print the
//  same cap and bonus.
//

import Foundation
import URnetworkSdk

struct ReferralTerms: Equatable {

    let maxReferrals: Int
    let bonusGiBPerDay: Int
    let referredBonusGiBPerDay: Int

    static let `default` = ReferralTerms(
        maxReferrals: referralMaxReferrals,
        bonusGiBPerDay: referralBonusGiBPerDay,
        referredBonusGiBPerDay: referralBonusGiBPerDay
    )
}

extension ReferralTerms {

    /// The terms of the sdk's snapshot.
    init(_ snapshot: SdkReferralSnapshot) {
        self.init(
            maxReferrals: Int(snapshot.maxReferrals),
            bonusGiBPerDay: Int(snapshot.bonusGibPerDay),
            referredBonusGiBPerDay: Int(snapshot.referredBonusGibPerDay)
        )
    }
}

/// The usage bar's referral row: "Total referrals: N" and "+N GiB/Day". Both
/// figures come from the sdk's referral snapshot.
enum ReferralBonusLine: Equatable {
    /// The read has not answered yet.
    case loading
    /// The read failed with no count to show: no figures.
    case unavailable
    /// The count the server returned and the GiB/day it earns.
    case earned(totalReferrals: Int, gibPerDay: Int)

    /// The row for the sdk's load state of the count: its figures once read
    /// (a failed later poll keeps them; the sdk decides), never "+0 GiB/Day"
    /// for a count that was not read.
    static func of(load: SectionLoad, totalReferrals: Int, earnedGiBPerDay: Int) -> ReferralBonusLine {
        switch load {
        case .loaded:
            return .earned(totalReferrals: totalReferrals, gibPerDay: earnedGiBPerDay)
        case .loading:
            return .loading
        case .failed:
            return .unavailable
        }
    }
}
