//
//  ComputePlanWords.swift
//  URnetwork
//
//  The words of the plan sheets (DESIGN-UI T63 to T67), by the sdk's
//  constants. A payment's first say is whether it took money, then why it
//  stands there. A charge is never told as a read that failed, and a store's
//  sheet that the person closed is never told as a fault.
//

import Foundation
import URnetworkSdk

enum ComputePlanWords {
    /// The operator that has a disclosure of its own.
    private static let cathedral = "cathedral"

    /// What a person pays is shown to the last digit.
    static func money(_ nanoUsd: Int64) -> String {
        KitMoney.text(nanoUsd: nanoUsd, form: .exact)
    }

    /// Whole dollars. A credit is a dollar.
    static func dollars(_ credits: Int64) -> String {
        money(credits * 1_000_000_000)
    }

    static func date(_ millis: Int64) -> String {
        sidecarDate(millis: millis)?.formatted(date: .abbreviated, time: .omitted) ?? ""
    }

    /// What comes at the end of the month paid for, nil where it isn't known.
    static func monthEnd(_ millis: Int64, isLast: Bool) -> String? {
        guard millis != 0 else { return nil }
        return isLast ? sidecarText("site_sub_ends_on", date(millis)) : sidecarText("compute_tier_renews", date(millis))
    }

    static func title(_ screen: ComputePlansScreen) -> String {
        switch screen.sheetId {
        case SdkSidecarComputeSheetPlans:
            return sidecarText("compute_plans_title")
        case SdkSidecarComputeSheetUpgrade:
            return screen.plan(screen.chosenPlanId)?.name ?? sidecarText("compute_plans_title")
        case SdkSidecarComputeSheetCredits:
            return sidecarText("compute_add_credit")
        case SdkSidecarComputeSheetRenewal:
            return screen.currentPlan?.name ?? sidecarText("compute_plans_title")
        case SdkSidecarComputeSheetRequest:
            return sidecarText("compute_tier_ask")
        case SdkSidecarComputeSheetStorage:
            return sidecarText("account_storage")
        default:
            guard let launch = screen.launch else { return sidecarText("compute_plans_title") }
            return launch.isIndexer
                ? sidecarText("cloud_kind_indexer_enclave") : sidecarText("cloud_kind_agents_enclave")
        }
    }

    // MARK: a payment

    struct Said: Equatable {
        /// whether it took money, or what came of it
        var money: String?
        var why: String?
    }

    static func said(_ screen: ComputePlansScreen) -> Said {
        if let launch = screen.launch {
            return Said(
                money: launch.stateId == SdkSidecarComputeLaunchStarted
                    ? sidecarText("compute_launch_started", launch.name) : nil,
                why: failed(launch)
            )
        }
        if screen.requestStateId == SdkSidecarComputeRequestSent {
            return Said(money: sidecarText("compute_request_sent"))
        }
        if screen.requestStateId == SdkSidecarComputeRequestFailed {
            return Said(why: error(screen.requestErrorId) ?? sidecarText("compute_request_failed"))
        }
        let purchase = screen.purchase
        if purchase.stateId == SdkSidecarComputePurchaseDone {
            let money: String
            if let plan = screen.plan(purchase.planId) {
                money = sidecarText("compute_pay_on", plan.name)
            } else if 0 < purchase.credits {
                // only the balance shows that credit came, and another member
                // may have bought it
                money = sidecarText("compute_pay_credit_came")
            } else {
                money = sidecarText("payment_received_title")
            }
            return Said(money: money, why: purchase.isPageOpen ? sidecarText("compute_pay_close_page") : nil)
        }
        var said = said(purchase)
        if 0 < purchase.limitCredits {
            said.why = sidecarText("compute_limit_up_to", dollars(purchase.limitCredits))
        } else if let at = sidecarDate(millis: purchase.limitMillis) {
            said.why = sidecarText("compute_limit_from", at.formatted(date: .abbreviated, time: .shortened))
        } else if let at = sidecarDate(millis: purchase.againMillis) {
            said.why = sidecarText("compute_pay_again_from", at.formatted(date: .omitted, time: .shortened))
        }
        return said
    }

    /// Why nothing was started, and nothing paid; nil for no reason.
    private static func failed(_ launch: ComputePlansScreen.Launch) -> String? {
        switch launch.errorId {
        case "": return nil
        case SdkSidecarComputeErrorCreditFirst: return sidecarText("compute_launch_credit_first")
        case SdkSidecarComputeErrorDeviceLimit where 0 < launch.deviceLimit:
            return sidecarText("compute_launch_device_limit", launch.deviceLimit.formatted())
        default: return error(launch.errorId) ?? sidecarText("compute_launch_failed")
        }
    }

    /// What helps against that, and the sheet that has it; nil where nothing here
    /// does.
    static func remedy(_ launch: ComputePlansScreen.Launch) -> (label: String, sheetId: String)? {
        switch launch.errorId {
        case SdkSidecarComputeErrorCreditFirst:
            return (sidecarText("compute_add_credit"), SdkSidecarComputeSheetCredits)
        case SdkSidecarComputeErrorDeviceLimit:
            return (sidecarText("compute_tier_plans"), SdkSidecarComputeSheetPlans)
        default:
            return nil
        }
    }

    /// The way back to the choices from a page or an invoice that waits, nil where
    /// there is none to leave.
    static func otherChoice(_ purchase: ComputePlansScreen.Purchase) -> String? {
        guard !purchase.otherChoiceId.isEmpty else { return nil }
        return 0 < purchase.credits ? sidecarText("compute_pay_other_credit") : sidecarText("compute_pay_other_plan")
    }

    /// Of one that isn't done. `error` has the words of what is bought beside
    /// the ones here.
    static func said(
        _ purchase: ComputePlansScreen.Purchase, error: (String) -> String? = ComputePlanWords.error
    ) -> Said {
        switch purchase.stateId {
        case SdkSidecarComputePurchaseSignIn:
            return Said(why: sidecarText("compute_pay_guest"))
        case SdkSidecarComputePurchaseAccountSignIn:
            // no money moved, so nothing is said of any
            let again = purchase.errorId == SdkSidecarComputeErrorSignInAgain
                ? String(localized: "Sign in again, then try once more.") : nil
            return Said(why: [again, sidecarText("compute_buy_sign_in")].compactMap { $0 }.joined(separator: " "))
        case SdkSidecarComputePurchaseBrowser:
            return Said(why: error(purchase.errorId) ?? sidecarText("compute_pay_in_browser"))
        case SdkSidecarComputePurchaseStorePending:
            return Said(why: sidecarText("compute_pay_waiting_store"))
        case SdkSidecarComputePurchaseCrediting:
            switch purchase.errorId {
            case SdkSidecarComputeErrorPaidOtherNetwork:
                return Said(money: sidecarText("compute_pay_paid_other_network"))
            case SdkSidecarComputeErrorPaidNotAccepted:
                return Said(money: sidecarText("compute_pay_paid_not_accepted"))
            default:
                return Said(money: sidecarText("compute_pay_adding"))
            }
        case SdkSidecarComputePurchaseNotPaid:
            return Said(money: sidecarText("compute_pay_not_charged"))
        case SdkSidecarComputePurchaseFailed:
            switch purchase.moneyMovedId {
            case SdkSidecarComputeMoneyYes:
                return Said(money: purchase.errorId == SdkSidecarComputeErrorPaidOtherNetwork
                    ? sidecarText("compute_pay_paid_other_network") : sidecarText("compute_pay_paid_not_accepted"))
            case SdkSidecarComputeMoneyUnknown:
                // once it is long enough ago to pay again, still nobody can tell
                return Said(money: purchase.canPayAgain
                    ? sidecarText("compute_pay_unknown_still") : sidecarText("compute_pay_unknown"))
            default:
                let why = error(purchase.errorId) ?? sidecarText("compute_pay_failed")
                // nobody can buy one yet, so there was no payment to speak of
                guard purchase.errorId != SdkSidecarComputeErrorPlansClosed else { return Said(why: why) }
                return Said(money: sidecarText("compute_pay_not_charged"), why: why)
            }
        default:
            return Said()
        }
    }

    /// Why a payment, a request or a launch didn't go on, nil for one without
    /// words of its own.
    static func error(_ errorId: String) -> String? {
        switch errorId {
        case SdkSidecarComputeErrorOfferChanged: return sidecarText("compute_pay_offer_changed")
        case SdkSidecarComputeErrorOffline: return sidecarText("compute_pay_offline")
        case SdkSidecarComputeErrorNotKept: return sidecarText("compute_pay_not_kept")
        // on another device's or member's page; none was sold here
        case SdkSidecarComputeErrorPlanPaid: return sidecarText("compute_pay_plan_paid")
        case SdkSidecarComputeErrorBusy: return sidecarText("compute_redeem_rate_limited")
        case SdkSidecarComputeErrorMayNotBuy: return sidecarText("compute_may_not_buy")
        case SdkSidecarComputeErrorSalesClosed: return sidecarText("compute_sales_closed")
        case SdkSidecarComputeErrorPlansClosed: return sidecarText("compute_plans_closed")
        case SdkSidecarComputeErrorOwnStorage: return sidecarText("plan_own_storage")
        case SdkSidecarComputeErrorOtherStore: return sidecarText("compute_plan_change_there")
        case SdkSidecarComputeErrorCurrentPlan: return sidecarText("compute_plan_yours_already")
        case SdkSidecarComputeErrorBalanceCap: return sidecarText("compute_redeem_balance_cap")
        case SdkSidecarComputeErrorDailyLimit: return sidecarText("compute_pay_daily_limit")
        case SdkSidecarComputeErrorGuest: return sidecarText("compute_pay_guest")
        case SdkSidecarComputeErrorGuestUnknown: return sidecarText("compute_pay_guest_unknown")
        case SdkSidecarComputeErrorNoBrowser: return sidecarText("compute_pay_no_browser")
        case SdkSidecarComputeErrorStore: return sidecarText("compute_pay_store_failed")
        case SdkSidecarComputeErrorStoreMissing: return sidecarText("compute_pay_store_missing")
        case SdkSidecarComputeErrorStorePending: return sidecarText("compute_pay_store_busy")
        case SdkSidecarComputeErrorStoreOtherNetwork: return sidecarText("compute_pay_store_other_network")
        case SdkSidecarComputeErrorStoreOtherAccount: return sidecarText("compute_pay_store_other_account")
        case SdkSidecarComputeErrorStoreTwoPlans: return sidecarText("compute_pay_store_two")
        case SdkSidecarComputeErrorTermsChanged: return sidecarText("compute_launch_changed")
        case SdkSidecarComputeErrorHold: return sidecarText("compute_hold_refused")
        default: return nil
        }
    }

    // MARK: the button

    /// Its act, with the price it charges.
    static func button(_ button: ComputePlansScreen.Button, sheetId: String) -> String {
        let price = !button.storePrice.isEmpty ? button.storePrice : button.nanoUsd == 0 ? "" : money(button.nanoUsd)
        let words = act(button.actId, sheetId: sheetId)
        guard !price.isEmpty else { return words }
        switch button.actId {
        case SdkSidecarComputeActStart:
            return sidecarText("compute_launch_start_reserve", price)
        case SdkSidecarComputeActPlan:
            return KitRules.facts([words, sidecarText("compute_per_month", price)]) ?? words
        case SdkSidecarComputeActCredits:
            return KitRules.facts([words, price]) ?? words
        default:
            return words
        }
    }

    private static func act(_ actId: String, sheetId: String) -> String {
        switch actId {
        case SdkSidecarComputeActPlan where sheetId == SdkSidecarComputeSheetUpgrade: return sidecarText("upgrade_now")
        case SdkSidecarComputeActQuote: return quote
        case SdkSidecarComputeActRequest: return sidecarText("compute_request_send")
        case SdkSidecarComputeActSignIn: return String(localized: "Add sign-in method")
        case SdkSidecarComputeActAccountSignIn: return String(localized: "Sign in")
        case SdkSidecarComputeActPage: return sidecarText("compute_pay_open_page")
        case SdkSidecarComputeActRetry: return String(localized: "Retry")
        case SdkSidecarComputeActStart: return sidecarText("compute_launch_start")
        default: return String(localized: "Continue")
        }
    }

    // the App Store builds have no words of a coin
    private static var quote: String {
        #if DIRECT_DOWNLOAD
        return String(localized: "Refresh quote")
        #else
        return String(localized: "Retry")
        #endif
    }

    /// Why the button is off, nil for a reason that the sheet says already.
    static func reason(_ reasonId: String) -> String? {
        switch reasonId {
        case SdkSidecarComputeReasonMayNotBuy: return sidecarText("compute_may_not_buy")
        case SdkSidecarComputeReasonSalesClosed, SdkSidecarComputeReasonNoCredits:
            return sidecarText("compute_sales_closed")
        case SdkSidecarComputeReasonPlansClosed: return sidecarText("compute_plans_closed")
        case SdkSidecarComputeReasonOwnStorage: return sidecarText("plan_own_storage")
        case SdkSidecarComputeReasonCurrentPlan: return sidecarText("compute_plan_yours_already")
        case SdkSidecarComputeReasonSmallerPlan: return sidecarText("compute_plan_larger_only")
        case SdkSidecarComputeReasonBetaBuild: return sidecarText("compute_plan_test_build")
        case SdkSidecarComputeReasonNotSoldHere, SdkSidecarComputeReasonNoPlan:
            return sidecarText("compute_plan_not_here")
        case SdkSidecarComputeReasonStoreMissing: return sidecarText("compute_pay_store_missing")
        case SdkSidecarComputeReasonNameNeeded: return sidecarText("compute_launch_name_needed")
        case SdkSidecarComputeReasonChooseSeller: return sidecarText("compute_launch_seller")
        case SdkSidecarComputeReasonNoSellers: return sidecarText("compute_launch_no_sellers")
        case SdkSidecarComputeReasonNoRoom: return sidecarText("compute_launch_no_room")
        default: return nil
        }
    }

    /// What a plan bought here does to the one another store bills, said
    /// before it is paid for.
    static func takesOver(_ plan: ComputePlansScreen.OtherPlan) -> String {
        let end = date(plan.endMillis)
        if plan.renewalId == SdkSidecarComputeRenewalOn {
            return sidecarText("compute_takes_over_app_store", plan.name, end)
        }
        if plan.renewalId != SdkSidecarComputeRenewalOff {
            if plan.marketId == "google_play" {
                return sidecarText("compute_takes_over_google_play", plan.name, end)
            }
            if plan.marketId == "stripe" {
                return sidecarText("compute_takes_over_stripe", plan.name, end)
            }
        }
        return sidecarText("compute_takes_over_ended", plan.name, end)
    }

    // MARK: plans

    /// Only Community is free, and a price that the service did not say is not
    /// 0.
    static func price(_ plan: ComputePlansScreen.Plan) -> String {
        switch plan.priceStateId {
        case SdkSidecarComputePriceFree: return String(localized: "Free")
        case SdkSidecarComputePriceMissing: return sidecarText("compute_plan_no_price")
        default:
            return sidecarText(
                "compute_per_month", plan.storePrice.isEmpty ? money(plan.monthNanoUsd) : plan.storePrice
            )
        }
    }

    static func monthly(_ plan: ComputePlansScreen.Plan) -> String {
        sidecarText("compute_tier_monthly", plan.credits.formatted())
    }

    /// The storage with URnetwork that it includes, nil for none. Pro's counts
    /// only once the person moved theirs there, and a Team's is for each seat.
    static func storage(_ plan: ComputePlansScreen.Plan) -> String? {
        guard 0 < plan.storageByteCount else { return nil }
        let size = sidecarSize(plan.storageByteCount)
        switch plan.id {
        case "network_pro": return sidecarText("plan_storage_pro", size)
        case "team": return sidecarText("plan_storage_seat", size)
        default: return plan.isCompute ? sidecarText("plan_storage_included", size) : nil
        }
    }

    /// Where a plan is changed or ended, nil for a market without words.
    static func market(_ marketId: String) -> String? {
        switch marketId {
        case "app_store": return sidecarText("compute_monthly_app_store")
        case "google_play": return sidecarText("compute_monthly_google_play")
        case "stripe": return sidecarText("compute_monthly_stripe")
        case SdkSidecarComputeMarketElsewhere: return sidecarText("compute_plan_change_there")
        default: return nil
        }
    }

    /// Whether a page opens for it here. A store's build has none for a plan that
    /// no store bills.
    static func opens(_ marketId: String) -> Bool { marketId != SdkSidecarComputeMarketElsewhere }

    /// The row of a plan that is changed or ended at its market: the way there, or
    /// the words alone.
    static func opening(_ marketId: String, _ manage: @escaping () -> Void) -> (end: KitEnd, action: (() -> Void)?) {
        opens(marketId) ? (.go(), manage) : (.none, nil)
    }

    static func proRenewal(_ renewal: ComputePlansScreen.ProRenewal) -> String {
        let date = date(renewal.renewMillis)
        switch renewal.marketId {
        case "app_store": return String(localized: "Your App Store subscription renews on \(date).")
        case "google_play": return String(localized: "Your Google Play subscription renews on \(date).")
        default: return String(localized: "Your UR Pro subscription renews on \(date).")
        }
    }

    /// What a plan or credits are asked for.
    static func purpose(_ actionId: String) -> String {
        switch actionId {
        case "model": return sidecarText("compute_for_models")
        case "storage": return sidecarText("compute_for_storage")
        case "search": return sidecarText("compute_for_web_search")
        default: return sidecarText("compute_for_enclaves")
        }
    }

    static func gigabytes(_ byteCount: Int64) -> String {
        let count = Decimal(byteCount) / 1_000_000_000
        return sidecarText("compute_tier_gigabytes", count.formatted(.number.precision(.fractionLength(0...9))))
    }

    // MARK: an enclave

    static func hour(_ nanoUsd: Int64) -> String {
        sidecarText("compute_tier_per_hour", money(nanoUsd))
    }

    static func seller(_ seller: ComputePlansScreen.Seller) -> String? {
        KitRules.facts([
            seller.isTierOff ? sidecarText("model_tiers_model_off") : nil,
            hour(seller.hourNanoUsd),
            seller.moreNanoUsd == 0 ? nil : sidecarText("compute_tier_more", money(seller.moreNanoUsd)),
            seller.regionClaim.isEmpty ? nil : sidecarText("compute_holder_claim", seller.regionClaim),
            seller.cloud.isEmpty ? holder(seller.provider) : cloud(seller.cloudLineId),
        ])
    }

    /// What whoever holds the machine could do: the words of its disclosure's
    /// kind.
    static func holder(_ provider: String) -> String {
        provider == cathedral ? sidecarText("compute_holder_cathedral") : sidecarText("compute_holder_notice")
    }

    private static func cloud(_ lineId: String) -> String {
        switch lineId {
        case SdkSidecarComputeCloudChecked: return sidecarText("compute_cloud_checked")
        case SdkSidecarComputeCloudPartlyChecked: return sidecarText("compute_cloud_partly_checked")
        default: return sidecarText("cloud_region_holder")
        }
    }

    static func facts(_ terms: ComputePlansScreen.Terms) -> [KitFact] {
        var facts = [
            KitFact(label: sidecarText("compute_launch_name"), value: terms.name),
            KitFact(label: sidecarText("compute_launch_machine"), value: terms.shape),
            KitFact(label: sidecarText("compute_launch_sellers"), value: KitRules.facts([
                terms.providerName, terms.tierId.isEmpty ? terms.label : nil,
                terms.provider == cathedral ? nil : sidecarText("models_holder"),
            ]) ?? "", pill: ModelTierWords.pill(terms.tierId)),
            KitFact(label: sidecarText("compute_launch_price"), value: hour(terms.hourNanoUsd)),
        ]
        if terms.isReserved {
            facts.append(KitFact(label: sidecarText("compute_launch_reserve"), value: money(terms.reserveNanoUsd)))
        }
        return facts
    }

    /// All that starting this enclave agrees to. Nil until the device answered
    /// the terms.
    static func asked(_ launch: ComputePlansScreen.Launch) -> AnyHashable? {
        guard let terms = launch.terms else { return nil }
        return AnyHashable(facts(terms).map(\.value) + [terms.tierId, terms.regionClaim, terms.mailReadersId] + holds(terms))
    }

    /// What the person agrees to beside the numbers, which is no quiet note.
    static func holds(_ terms: ComputePlansScreen.Terms) -> [String] {
        var lines = [holder(terms.provider)]
        if terms.isIndexer, terms.provider != cathedral {
            lines.append(sidecarText("compute_holder_indexer"))
        }
        return lines
    }
}
