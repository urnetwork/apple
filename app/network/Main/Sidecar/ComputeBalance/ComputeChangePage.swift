//
//  ComputeChangePage.swift
//  URnetwork
//
//  What the page "Change plan" says and offers, and its question, over the
//  controller's values (DESIGN-UI T7). Which plan can start when, at which price
//  and which sentence holds is the controller's.
//

import Foundation
import URnetworkSdk

/// What the page asks the controller for.
protocol ComputeChangeActs: AnyObject {
    func openChange()
    func closeChange()
    /// Asks for a plan from the next renewal, or with "" takes the question back.
    func askChange(_ planId: String)
    func sendChange(_ revision: String)
    /// Opens the sheet that buys a plan from today.
    func openPlan(_ planId: String)
    func manageRenewal(_ marketId: String)
    func refresh()
}

/// What the page does as it comes and goes.
enum ComputeChangeVisit {
    /// Another controller, as after a phone closed the first, hasn't it open.
    static func shown(_ change: ComputePlansScreen.Change, acts: ComputeChangeActs?) {
        if !change.isOpen {
            acts?.openChange()
        }
    }

    /// What was sent goes on.
    static func left(acts: ComputeChangeActs?) { acts?.closeChange() }
}

struct ComputeChangePage {
    struct Row: Identifiable {
        let id: String
        let name: String
        /// its price and its credits
        let line: String
        /// that it is in force, or starts at the renewal
        var mark: String?
        /// starts it today, and what that charges at most
        var now: KitAction?
        var nowNote: String?
        /// starts it at the renewal, or takes such a change back
        var atRenewal: KitAction?
        /// why neither can be
        var reason: String?
    }

    /// the plan in force and what follows it, nil until it was read
    let state: String?
    /// where it is changed, where that isn't here, and the way there
    var place: String?
    var manage: KitAction?
    /// why the account's sign-in is asked for first
    var signIn: String?
    let rows: [Row]

    init(_ change: ComputePlansScreen.Change, acts: ComputeChangeActs?) {
        state = Self.state(change)
        place = Self.place(change.whereId)
        if !change.manageMarketId.isEmpty {
            manage = KitAction(label: String(localized: "Manage subscription"), isEnabled: acts != nil) {
                acts?.manageRenewal(change.manageMarketId)
            }
        }
        if change.signsInToAccountFirst {
            signIn = sidecarText("compute_paygo_sign_in")
        }
        rows = change.rows.map { row in
            Row(
                id: row.plan.id, name: row.plan.name,
                line: KitRules.facts([
                    sidecarText("compute_per_month", Self.price(row.plan)),
                    sidecarText("compute_tier_monthly", row.plan.credits.formatted()),
                ]) ?? "",
                mark: row.isCurrent ? sidecarText("compute_plan_yours")
                    : row.isNext ? sidecarText("compute_change_next") : nil,
                now: !row.canStartNow ? nil : KitAction(
                    label: sidecarText("compute_change_now"), isEnabled: acts != nil
                ) { acts?.openPlan(row.plan.id) },
                nowNote: row.canStartNow && 0 < row.nowNanoUsd
                    ? sidecarText("compute_change_now_price", ComputePlanWords.money(row.nowNanoUsd)) : nil,
                atRenewal: Self.atRenewal(row.atRenewalId).map { label in
                    KitAction(label: label, isEnabled: acts != nil) { acts?.askChange(row.plan.id) }
                },
                reason: Self.reason(row.reasonId)
            )
        }
    }

    /// The App Store's own price, or ours.
    static func price(_ plan: ComputePlansScreen.ChangePlan) -> String {
        plan.storePrice.isEmpty ? ComputePlanWords.money(plan.monthNanoUsd) : plan.storePrice
    }

    private static func state(_ change: ComputePlansScreen.Change) -> String? {
        guard let plan = change.plan else { return nil }
        let end = ComputePlanWords.date(change.endMillis)
        switch change.stateId {
        case SdkSidecarComputeChangeRenews: return sidecarText("compute_change_renews", plan.name, end, price(plan))
        case SdkSidecarComputeChangeWaits:
            return change.next.map {
                sidecarText(
                    "compute_change_waits", plan.name, ComputePlanWords.date(change.nextMillis), $0.name, price($0)
                )
            }
        case SdkSidecarComputeChangeEnds: return sidecarText("compute_change_ends", plan.name, end)
        default: return nil
        }
    }

    private static func place(_ whereId: String) -> String? {
        switch whereId {
        case SdkSidecarComputeChangeInAppStore: return sidecarText("compute_change_in_app_store")
        case SdkSidecarComputeChangeInPlay: return sidecarText("compute_change_in_google_play")
        case SdkSidecarComputeChangeInPlayPage: return sidecarText("compute_change_in_google_play_page")
        case SdkSidecarComputeChangeElsewhere: return sidecarText("compute_plan_change_there")
        default: return nil
        }
    }

    /// Nil for no such change.
    static func atRenewal(_ kindId: String) -> String? {
        switch kindId {
        case SdkSidecarComputeChangeToOther: return sidecarText("compute_change_at_renewal")
        case SdkSidecarComputeChangeKeep: return sidecarText("compute_change_keep_plan")
        case SdkSidecarComputeChangeRenew: return sidecarText("compute_change_renew_plan")
        default: return nil
        }
    }

    /// The mark says the plan in force already, and the page where it is changed.
    private static func reason(_ reasonId: String) -> String? {
        switch reasonId {
        case SdkSidecarComputeReasonCurrentPlan, SdkSidecarComputeReasonNotSoldHere: return nil
        default: return ComputePlanWords.reason(reasonId)
        }
    }
}

/// The question to change the plan from its renewal, as it is drawn in each of
/// its states.
struct ComputeChangeQuestion {
    let title: String
    /// why it wasn't sent, over the rest
    var failed: String?
    /// what holds from when, at which price
    let line: String
    /// under the line, why nobody can tell yet
    var note: String?
    let isSending: Bool
    /// nil once there is nothing left to send
    var send: KitAction?
    let close: KitAction

    /// Nil for no question.
    init?(_ ask: ComputePlansScreen.ChangeAsk, acts: ComputeChangeActs?) {
        guard let label = ComputeChangePage.atRenewal(ask.kindId) else { return nil }
        title = ask.kindId == SdkSidecarComputeChangeToOther ? sidecarText("compute_change_title") : label
        line = Self.line(ask) ?? ""
        isSending = ask.stateId == SdkSidecarComputeActionSending
        let isOver = [SdkSidecarComputeActionDone, SdkSidecarComputeActionUnknown].contains(ask.stateId)
        switch ask.stateId {
        case SdkSidecarComputeActionFailed: failed = Self.error(ask.errorId) ?? sidecarText("compute_pay_failed")
        case SdkSidecarComputeActionUnknown: note = Self.error(ask.errorId)
        default: break
        }
        if !isOver {
            // the one on the screen: the controller refuses an older one
            send = KitAction(label: label, isEnabled: acts != nil && !ask.revision.isEmpty && !line.isEmpty) {
                acts?.sendChange(ask.revision)
            }
        }
        // the controller keeps the question until its answer comes
        close = KitAction(
            label: isOver ? String(localized: "Close") : String(localized: "Cancel"), isEnabled: !isSending
        ) { acts?.askChange("") }
    }

    private static func line(_ ask: ComputePlansScreen.ChangeAsk) -> String? {
        let from = ask.from?.name ?? ""
        let to = ask.to?.name ?? ""
        let leaves = ask.leaves?.name ?? ""
        let price = ask.to.map(ComputeChangePage.price) ?? ""
        let date = ComputePlanWords.date(ask.startMillis)
        switch ask.lineId {
        case SdkSidecarComputeChangeLineChange: return sidecarText("compute_change_line_change", from, date, to, price)
        case SdkSidecarComputeChangeLineChangeInstead:
            return sidecarText("compute_change_line_change_instead", from, date, to, price, leaves)
        case SdkSidecarComputeChangeLineKeep: return sidecarText("compute_change_line_keep", from, price, date, leaves)
        case SdkSidecarComputeChangeLineRenew: return sidecarText("compute_change_line_renew", from, date, price)
        case SdkSidecarComputeChangeLineChanged: return sidecarText("compute_change_line_changed", to, date)
        case SdkSidecarComputeChangeLineChangedLater: return sidecarText("compute_change_line_changed_later", to, date)
        case SdkSidecarComputeChangeLineKept: return sidecarText("compute_change_line_kept", to, date)
        case SdkSidecarComputeChangeLineKeptLater: return sidecarText("compute_change_line_kept_later", to, date)
        case SdkSidecarComputeChangeLineStoreHasIt: return sidecarText("compute_change_line_store_has_it")
        case SdkSidecarComputeChangeLineStoreAsksOthers: return sidecarText("compute_change_line_store_asks_others")
        default: return nil
        }
    }

    private static func error(_ errorId: String) -> String? {
        switch errorId {
        case SdkSidecarComputeErrorPlanPayer: return sidecarText("compute_change_payer")
        case SdkSidecarComputeErrorSignInAgain: return String(localized: "Sign in again, then try once more.")
        default: return ComputePlanWords.error(errorId)
        }
    }
}
