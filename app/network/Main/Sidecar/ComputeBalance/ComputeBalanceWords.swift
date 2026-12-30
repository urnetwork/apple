//
//  ComputeBalanceWords.swift
//  URnetwork
//
//  What the compute balance's page says (DESIGN-UI T7).
//

import Foundation
import URnetworkSdk

enum ComputeBalanceWords {
    /// The network's state, nil for one that needs no words.
    static func state(_ stateId: String) -> String? {
        switch stateId {
        case "low": return sidecarText("compute_state_low")
        case "grace": return sidecarText("compute_state_grace")
        case "suspended": return sidecarText("compute_state_suspended")
        case "closed": return sidecarText("compute_state_closed")
        default: return nil
        }
    }

    static func service(_ serviceId: String) -> String {
        switch serviceId {
        case SdkSidecarComputeServiceInference: return sidecarText("compute_service_inference")
        case SdkSidecarComputeServiceEnclaves: return sidecarText("compute_service_enclaves")
        case SdkSidecarComputeServiceSearch: return sidecarText("compute_service_web_search")
        case SdkSidecarComputeServiceAdjustments: return sidecarText("compute_service_adjustments")
        default: return sidecarText("compute_service_other")
        }
    }

    /// Why a code wasn't redeemed.
    /// Why the yes to the web search's terms wasn't taken.
    static func searchNotAccepted(_ errorId: String) -> String {
        errorId == SdkSidecarComputeErrorTermsChanged
            ? sidecarText("compute_search_terms_changed") : sidecarText("compute_search_accept_failed")
    }

    static func redeemError(_ errorId: String) -> String {
        switch errorId {
        case SdkSidecarComputeRedeemUnknown, SdkSidecarComputeRedeemEmpty:
            return sidecarText("compute_redeem_code_unknown")
        case SdkSidecarComputeRedeemEnded: return sidecarText("compute_redeem_code_ended")
        case SdkSidecarComputeRedeemUsed: return sidecarText("compute_redeem_code_redeemed")
        case SdkSidecarComputeRedeemRecently: return sidecarText("compute_redeem_redeemed_recently")
        case SdkSidecarComputeRedeemPaidNeeded: return sidecarText("compute_redeem_paid_lot_required")
        case SdkSidecarComputeErrorDailyLimit: return sidecarText("compute_redeem_daily_limit")
        case SdkSidecarComputeErrorBalanceCap: return sidecarText("compute_redeem_balance_cap")
        case SdkSidecarComputeErrorBusy: return sidecarText("compute_redeem_rate_limited")
        default: return sidecarText("compute_redeem_failed")
        }
    }

    /// The payment's button and the sheet that it opens.
    static func pay(_ payActId: String) -> (label: String, sheetId: String) {
        switch payActId {
        case SdkSidecarComputePayCredits:
            return (sidecarText("compute_add_credit"), SdkSidecarComputeSheetCredits)
        case SdkSidecarComputePayChange:
            return (sidecarText("compute_tier_plans"), SdkSidecarComputeSheetNone)
        case SdkSidecarComputePayRequest:
            return (sidecarText("compute_tier_ask"), SdkSidecarComputeSheetNone)
        default:
            return (sidecarText("compute_tier_plans"), SdkSidecarComputeSheetPlans)
        }
    }

    // MARK: the parts

    /// Under the balance: when the credits end, and what of it is
    /// promotional, a part of it and never an amount beside it.
    static func balance(_ screen: ComputeBalanceScreen) -> String? {
        ModelWords.lines(
            [],
            screen.creditExpireMillis == 0
                ? nil : KitRules.facts([String(localized: "Expires"), date(screen.creditExpireMillis)]),
            screen.promoNanoUsd == 0
                ? nil : sidecarText("compute_promo_part", KitMoney.text(nanoUsd: screen.promoNanoUsd, form: .balance))
        )
    }

    static func plan(_ screen: ComputeBalanceScreen) -> String? {
        KitRules.facts([
            screen.planCredits == 0 ? nil : sidecarText("compute_tier_monthly", screen.planCredits.formatted()),
            ComputePlanWords.monthEnd(screen.planRenewMillis, isLast: screen.isPlanEnding),
        ])
    }

    /// How pay as you go stands. Nil where there is no row of it: it is off,
    /// and this build has nothing to say of that.
    static func paygo(_ paygo: ComputeBalanceScreen.Paygo, showsOff: Bool) -> String? {
        if paygo.stateId == SdkSidecarComputePaygoOff, !showsOff {
            return nil
        }
        return ComputePaygoPage.state(
            paygo.stateId, blockNanoUsd: paygo.blockNanoUsd, addedNanoUsd: paygo.addedNanoUsd,
            capNanoUsd: paygo.capNanoUsd
        )
    }

    /// What of an enclave's month is left, or why it isn't set aside again.
    static func reserve(_ reserve: ComputeBalanceScreen.Reserve) -> String {
        if 0 < reserve.needNanoUsd {
            return sidecarText("compute_reserve_needs", KitMoney.text(nanoUsd: reserve.needNanoUsd, form: .exact))
        }
        if reserve.stateId == SdkSidecarComputeActionFailed {
            return sidecarText("compute_reserve_failed")
        }
        return sidecarText(
            "compute_tier_reserved", date(reserve.endMillis), KitMoney.text(nanoUsd: reserve.leftNanoUsd, form: .exact)
        )
    }

    /// The recent window's name is the days that the answer has: an older
    /// server has seven.
    static func recentWindow(dayCount: Int) -> String {
        dayCount == 7 ? sidecarText("compute_window_week") : sidecarText("compute_window_month")
    }

    /// What was refunded of the spending, and the days it is of.
    static func spend(_ spend: ComputeBalanceScreen.Spend) -> String? {
        let days: String?
        if spend.isRecent {
            if let first = spend.days.first, let last = spend.days.last {
                days = sidecarText("compute_window_days", ModelWords.day(first.id) ?? "", ModelWords.day(last.id) ?? "")
            } else {
                days = nil
            }
        } else if let first = ModelWords.day(spend.firstChargeDay) {
            days = sidecarText("compute_since", first)
        } else {
            days = sidecarText("compute_no_charges")
        }
        return KitRules.facts([refunded(spend.refundedNanoUsd), days])
    }

    static func service(_ service: ComputeBalanceScreen.Service) -> String? {
        let count: String?
        switch service.id {
        case SdkSidecarComputeServiceInference:
            count = sidecarText("compute_inference_models", service.modelCount)
        case SdkSidecarComputeServiceSearch:
            count = sidecarText("compute_searches", Int(service.searchCount))
        default:
            count = nil
        }
        return KitRules.facts([count, refunded(service.refundedNanoUsd)])
    }

    static func cached(_ row: ComputeBalanceScreen.Spender) -> String? {
        row.cachedShare.map {
            sidecarText(
                "compute_tier_cache",
                $0.formatted(.percent.precision(.fractionLength(0...2))),
                row.cacheWriteTokens.formatted()
            )
        }
    }

    /// On Account's row: the balance, and when the credits end.
    static func row(_ screen: ComputeBalanceScreen) -> String {
        ModelWords.lines(
            [KitMoney.text(nanoUsd: screen.balanceNanoUsd, form: .balance)],
            screen.creditExpireMillis == 0
                ? nil : KitRules.facts([String(localized: "Expires"), date(screen.creditExpireMillis)])
        ) ?? ""
    }

    static func redeemed(_ redeem: ComputeBalanceScreen.Redeem) -> String {
        sidecarText(
            "compute_redeemed", KitMoney.text(nanoUsd: redeem.nanoUsd, form: .balance),
            redeem.expireMillis == 0 ? "—" : date(redeem.expireMillis)
        )
    }

    /// What a charge was for, by the best name there is.
    static func title(_ charge: ComputeBalanceScreen.Charge) -> String {
        [charge.modelName, charge.enclaveName].first { !$0.isEmpty } ?? service(charge.serviceId)
    }

    /// Who a charge is of, and what of it ran past a budget.
    static func charge(_ charge: ComputeBalanceScreen.Charge) -> String? {
        KitRules.facts([
            sidecarDate(millis: charge.startMillis)?.formatted(date: .omitted, time: .shortened),
            charge.agentName.isEmpty ? nil : sidecarName(charge.agentName),
            charge.memberName.isEmpty ? nil : sidecarName(charge.memberName),
            charge.providerName,
            charge.overrunNanoUsd == 0 ? nil : sidecarText(
                "compute_charge_overrun", KitMoney.text(nanoUsd: charge.overrunNanoUsd, form: .exact)
            ),
            charge.askedModel.isEmpty ? nil : sidecarText("compute_charge_asked", charge.askedModel),
        ])
    }

    /// What something added to the balance is.
    static func title(_ credit: ComputeBalanceScreen.Credit) -> String {
        switch credit.kindId {
        case SdkSidecarComputeCreditBought: return sidecarText("compute_credit_bought")
        case SdkSidecarComputeCreditPlan: return sidecarText("compute_credit_plan")
        case SdkSidecarComputeCreditPromotion: return sidecarText("compute_credit_promotion")
        case SdkSidecarComputeCreditAdjustment: return sidecarText("compute_credit_adjustment")
        case SdkSidecarComputeCreditPaygo: return sidecarText("compute_tier_paygo")
        case SdkSidecarComputeCreditExtended: return sidecarText("compute_credit_extended", credit.extendedDays)
        default: return sidecarText("compute_credits")
        }
    }

    /// What became of it, and until when its card can be asked for the rest. A
    /// promotion ends on a day of its own, and everything else with the balance.
    static func credit(_ credit: ComputeBalanceScreen.Credit) -> String? {
        let left = credit.leftNanoUsd <= 0
            ? nil : sidecarText("compute_credit_left", KitMoney.text(nanoUsd: credit.leftNanoUsd, form: .balance))
        let state: String?
        switch credit.stateId {
        case SdkSidecarComputeCreditOpen:
            state = nil
        case SdkSidecarComputeCreditUsed:
            state = sidecarText("compute_credit_used")
        case SdkSidecarComputeCreditExpired:
            state = sidecarText(
                "compute_credit_expired", KitMoney.text(nanoUsd: credit.expiredNanoUsd, form: .balance)
            )
        case SdkSidecarComputeCreditRefunded:
            state = sidecarText(
                "compute_credit_refunded", KitMoney.text(nanoUsd: credit.refundedNanoUsd, form: .balance)
            )
        case SdkSidecarComputeCreditReversed:
            state = sidecarText("compute_credit_reversed")
        default:
            state = nil
        }
        let ends = credit.kindId == SdkSidecarComputeCreditPromotion && left != nil && credit.expireMillis != 0
        return KitRules.facts(
            [state, left] + (ends ? [String(localized: "Expires"), date(credit.expireMillis)] : []) + [
                credit.refundById == SdkSidecarComputeRefundByCard && credit.refundUntilMillis != 0
                    ? sidecarText("compute_refund_until", date(credit.refundUntilMillis)) : nil,
            ]
        )
    }

    /// nil where nothing was added: what there was is only valid for longer
    static func added(_ credit: ComputeBalanceScreen.Credit) -> String? {
        credit.kindId == SdkSidecarComputeCreditExtended
            ? nil : "+" + KitMoney.text(nanoUsd: credit.nanoUsd, form: .balance)
    }

    /// Where the terms of web search stand.
    static func terms(_ terms: ComputeBalanceScreen.Terms) -> String? {
        if !terms.isCurrent {
            return terms.isAccepted ? sidecarText("compute_search_changed") : sidecarText("compute_search_not_accepted")
        }
        return terms.acceptedMillis == 0 ? nil : sidecarText("compute_search_accepted", date(terms.acceptedMillis))
    }

    /// The amounts are exact to this moment.
    static func asOf(_ millis: Int64) -> String {
        sidecarText("compute_balance_as_of", time(millis))
    }

    static func date(_ millis: Int64) -> String {
        sidecarDate(millis: millis)?.formatted(date: .abbreviated, time: .omitted) ?? ""
    }

    static func time(_ millis: Int64) -> String {
        sidecarDate(millis: millis)?.formatted(date: .abbreviated, time: .shortened) ?? ""
    }

    private static func refunded(_ nanoUsd: Int64) -> String? {
        nanoUsd == 0 ? nil : sidecarText("compute_refunded", KitMoney.text(nanoUsd: nanoUsd, form: .balance))
    }
}
