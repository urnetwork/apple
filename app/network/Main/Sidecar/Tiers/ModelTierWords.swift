//
//  ModelTierWords.swift
//  URnetwork
//
//  The three privacy tiers in words: the pill that every model and provider
//  has, and what the page of the tiers says round the signed text.
//

import Foundation
import URnetworkSdk

enum ModelTierWords {
    /// The pill of an SdkSidecarModelTier*. Nil where the core says none: then
    /// there is none, and nothing here works one out.
    static func pill(_ tierId: String) -> KitPill? {
        switch tierId {
        case SdkSidecarModelTierEnterprise: return KitPill(words: sidecarText("model_tier_enterprise"), tone: .good)
        case SdkSidecarModelTierLight: return KitPill(words: sidecarText("model_tier_light"), tone: .plain)
        case SdkSidecarModelTierNotPrivate: return KitPill(words: sidecarText("model_tier_not_private"), tone: .quiet)
        default: return nil
        }
    }

    /// "2 tiers are off", nil while all are on.
    static func offCount(_ count: Int) -> String? {
        0 < count ? sidecarText("model_tiers_off_count", count) : nil
    }

    /// A company as its tier names it: alone, or by what of the person's it
    /// is.
    static func company(name: String, kindId: String) -> String {
        switch kindId {
        case SdkSidecarModelTierCompanyPlan: return sidecarText("model_tiers_company_plan", sidecarName(name))
        case SdkSidecarModelTierCompanyHarness: return sidecarText("model_tiers_company_harness", sidecarName(name))
        case SdkSidecarModelTierCompanySearch: return sidecarText("model_tiers_company_search", sidecarName(name))
        case SdkSidecarModelTierCompanyOwnCloud: return sidecarText("model_tiers_company_own_cloud", sidecarName(name))
        case SdkSidecarModelTierCompanyOwnDevice: return sidecarText("model_tiers_company_own_device")
        case SdkSidecarModelTierCompanyKey: return sidecarText("model_tiers_company_key")
        default: return name
        }
    }

    /// Why a company of a tier that is on isn't used, nil for one that is.
    static func off(_ company: ModelTiersScreen.Company) -> String? {
        company.offId == SdkSidecarModelTierCompanyOffRegion
            ? sidecarText("model_tiers_company_region", sidecarName(company.name)) : nil
    }

    /// Why a tier's switch can't be moved, nil while it can.
    static func lock(_ tier: ModelTiersScreen.Tier) -> String? {
        switch tier.lockId {
        case "": return nil
        case SdkSidecarModelTierLockLast: return sidecarText("model_tiers_last")
        default:
            return tier.lockedBy.isEmpty
                ? sidecarText("model_tiers_admin_off_unnamed") : sidecarText("model_tiers_admin_off", sidecarName(tier.lockedBy))
        }
    }
}
