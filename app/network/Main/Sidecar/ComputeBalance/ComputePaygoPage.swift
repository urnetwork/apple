//
//  ComputePaygoPage.swift
//  URnetwork
//
//  What the page of pay as you go says and offers, and its questions, over the
//  controller's values (DESIGN-UI T7). It is on or off once the controller says
//  so, and what this build may do about it is the controller's to say too.
//

import Foundation
import URnetworkSdk

/// What the page asks the controller for.
protocol ComputePaygoActs: AnyObject {
    func openPaygo()
    func closePaygo()
    /// Asks to turn it on or to change its limits, to turn it off, or with ""
    /// takes the question back.
    func askPaygo(_ kindId: String)
    /// A limit as it was typed.
    func setPaygoLimit(_ limitId: String, _ text: String)
    func sendPaygo(_ revision: String)
    func openPaygoWeb()
    func openBilling()
    func refresh()
}

/// What the page does as it comes, goes and is come back to.
enum ComputePaygoVisit {
    /// Another controller, as after a phone closed the first, hasn't it open.
    static func shown(_ paygo: ComputePlansScreen.Paygo, acts: ComputePaygoActs?) {
        if !paygo.isOpen {
            acts?.openPaygo()
        }
    }

    /// What was done on a page in the browser shows only then.
    static func returned(_ paygo: ComputePlansScreen.Paygo, acts: ComputePaygoActs?) {
        if paygo.isOpen {
            acts?.refresh()
        }
    }

    /// What was sent goes on.
    static func left(acts: ComputePaygoActs?) { acts?.closePaygo() }
}

struct ComputePaygoPage {
    /// how it stands, nil until it was read
    let state: String?
    let isSuspended: Bool
    /// why the setup finished last isn't used
    var refused: String?
    /// what it does, and its limits as they are. A store's build says neither
    var rule: String?
    var limits: [KitFact] = []
    /// why the account's sign-in is asked for first, over whatever is offered
    var signIn: String?
    /// pays the invoice that wasn't
    var pay: KitAction?
    /// turns it on, or changes its limits while it is on
    var setUp: KitAction?
    var turnOff: KitAction?
    /// ur.io's page of it
    var web: KitAction?
    /// why nothing can be changed
    var reason: String?
    /// the invoices, the card and the plans it pays
    var billing: KitAction?
    let isPageOpening: Bool
    /// why the last page didn't open
    var pageFailed: String?

    init(_ paygo: ComputePlansScreen.Paygo, acts: ComputePaygoActs?) {
        state = Self.state(
            paygo.stateId, blockNanoUsd: paygo.blockNanoUsd, addedNanoUsd: paygo.addedNanoUsd,
            capNanoUsd: paygo.capNanoUsd
        )
        isSuspended = paygo.stateId == SdkSidecarComputePaygoSuspended
        isPageOpening = paygo.pageStateId == SdkSidecarComputeActionSending
        guard state != nil else { return }
        // the question over the page says it, as long as it is there
        if Self.refused(paygo.ask.errorId) == nil {
            refused = paygo.setupRefusedId.isEmpty ? nil
                : Self.refused(paygo.setupRefusedId) ?? sidecarText("site_compute_paygo_refused_changed")
        }
        if paygo.showsTerms {
            rule = sidecarText("site_compute_paygo_rule", KitMoney.text(nanoUsd: paygo.blockNanoUsd, form: .balance))
            limits = [
                (SdkSidecarComputePaygoThreshold, paygo.thresholdNanoUsd), (SdkSidecarComputePaygoBillAt, paygo.billAtNanoUsd),
                (SdkSidecarComputePaygoCap, paygo.capNanoUsd),
            ].map { KitFact(label: Self.limit($0.0), value: KitMoney.text(nanoUsd: $0.1, form: .balance)) }
        }
        if paygo.signsInToAccountFirst, paygo.canTurnOn || paygo.canTurnOff || paygo.canOpenBilling {
            signIn = sidecarText("compute_paygo_sign_in")
        }
        if paygo.canTurnOn {
            setUp = KitAction(label: sidecarText("site_compute_paygo_setup"), isEnabled: acts != nil) {
                acts?.askPaygo(SdkSidecarComputePaygoOn)
            }
        }
        if paygo.canTurnOff {
            turnOff = KitAction(label: sidecarText("site_compute_paygo_stop"), isEnabled: acts != nil) {
                acts?.askPaygo(SdkSidecarComputePaygoOff)
            }
        }
        if paygo.webId == SdkSidecarComputeWebCompute {
            web = KitAction(label: sidecarText("compute_paygo_on_web"), isEnabled: acts != nil) { acts?.openPaygoWeb() }
        }
        switch paygo.reasonId {
        case SdkSidecarComputeErrorMayNotBuy: reason = sidecarText("site_compute_paygo_role")
        case SdkSidecarComputeErrorSalesClosed: reason = sidecarText("site_compute_paygo_closed")
        default: break
        }
        if paygo.canOpenBilling {
            billing = KitAction(label: sidecarText("compute_billing_open"), isEnabled: acts != nil) { acts?.openBilling() }
            if isSuspended {
                pay = KitAction(label: sidecarText("compute_paygo_pay"), isEnabled: acts != nil) { acts?.openBilling() }
            }
        }
        if paygo.pageStateId == SdkSidecarComputeActionFailed {
            pageFailed = paygo.pageErrorId == SdkSidecarComputeErrorNoCustomer
                ? sidecarText("compute_billing_none") : sidecarText("compute_manage_failed")
        }
    }

    static func state(
        _ stateId: String, blockNanoUsd: Int64, addedNanoUsd: Int64, capNanoUsd: Int64
    ) -> String? {
        switch stateId {
        case SdkSidecarComputePaygoOn where blockNanoUsd == 0:
            // a store's build isn't told what a block costs
            return sidecarText(
                "site_compute_paygo_usage", KitMoney.text(nanoUsd: addedNanoUsd, form: .balance),
                KitMoney.text(nanoUsd: capNanoUsd, form: .balance)
            )
        case SdkSidecarComputePaygoOn:
            return sidecarText(
                "compute_paygo_state", KitMoney.text(nanoUsd: blockNanoUsd, form: .balance),
                KitMoney.text(nanoUsd: addedNanoUsd, form: .balance), KitMoney.text(nanoUsd: capNanoUsd, form: .balance)
            )
        case SdkSidecarComputePaygoSuspended: return sidecarText("site_compute_paygo_failed")
        case SdkSidecarComputePaygoOff: return String(localized: "Off")
        default: return nil
        }
    }

    /// Why a finished setup isn't used, nil for what is no such reason.
    static func refused(_ errorId: String) -> String? {
        switch errorId {
        case SdkSidecarComputePaygoSetupCard: return sidecarText("site_compute_paygo_refused_card")
        case SdkSidecarComputePaygoSetupChanged: return sidecarText("site_compute_paygo_refused_changed")
        default: return nil
        }
    }

    static func limit(_ limitId: String) -> String {
        switch limitId {
        case SdkSidecarComputePaygoThreshold: return sidecarText("site_compute_paygo_threshold")
        case SdkSidecarComputePaygoBillAt: return sidecarText("site_compute_paygo_bill")
        default: return sidecarText("site_compute_paygo_cap")
        }
    }
}

/// The question to turn it on, with its limits, or off, as it is drawn in each
/// of its states.
struct ComputePaygoQuestion {
    struct Field: Identifiable {
        /// an SdkSidecarComputePaygo*
        let id: String
        let label: String
        /// the limit as the controller has it: typed last, at first as it is
        let text: String
        /// why it isn't taken
        let note: String?

        /// What the person typed stays, whatever the controller has read by then.
        func text(typed: [String: String]) -> String { typed[id] ?? text }
    }

    let title: String
    /// what came of it, over the rest
    var notice: String?
    let isFailed: Bool
    /// what turning it off means
    var text: String?
    var fields: [Field] = []
    /// what the limits are multiples of
    var blocks: String?
    let isSending: Bool
    let send: KitAction
    let close: KitAction

    /// Nil for no question, and for one that is done: the page says how it
    /// stands.
    init?(_ paygo: ComputePlansScreen.Paygo, acts: ComputePaygoActs?) {
        let ask = paygo.ask
        guard !ask.kindId.isEmpty, ask.stateId != SdkSidecarComputeActionDone else { return nil }
        let isOn = ask.kindId == SdkSidecarComputePaygoOn
        let isUnknown = ask.stateId == SdkSidecarComputeActionUnknown
        isSending = ask.stateId == SdkSidecarComputeActionSending
        isFailed = ask.stateId == SdkSidecarComputeActionFailed
        if isOn {
            title = sidecarText("compute_tier_paygo")
            fields = [SdkSidecarComputePaygoThreshold, SdkSidecarComputePaygoBillAt, SdkSidecarComputePaygoCap].map {
                Field(
                    id: $0, label: ComputePaygoPage.limit($0), text: ask.texts[$0] ?? "",
                    note: $0 == ask.limitId ? Self.refused(ask) : nil
                )
            }
            blocks = sidecarText(
                "site_compute_paygo_blocks", KitMoney.text(nanoUsd: paygo.blockNanoUsd, form: .balance)
            )
        } else {
            title = sidecarText("site_compute_paygo_stop")
            text = sidecarText("site_compute_paygo_owed")
        }
        if isFailed {
            notice = Self.failed(ask.errorId, isOn: isOn)
        } else if isUnknown {
            notice = sidecarText("compute_paygo_off_unknown")
        } else if ask.stateId == SdkSidecarComputeActionOpened {
            notice = sidecarText("compute_paygo_opened")
        }
        let label = isOn ? sidecarText("site_compute_paygo_setup")
            : isUnknown ? String(localized: "Try again") : sidecarText("turn_off")
        // the one on the screen: the controller refuses an older one
        send = KitAction(
            label: label, isDanger: !isOn, isEnabled: acts != nil && !ask.revision.isEmpty
        ) { acts?.sendPaygo(ask.revision) }
        // the controller keeps the question until its answer comes
        close = KitAction(label: String(localized: "Cancel"), isEnabled: !isSending) { acts?.askPaygo("") }
    }

    /// Why a limit isn't taken.
    private static func refused(_ ask: ComputePlansScreen.PaygoAsk) -> String? {
        let amount = KitMoney.text(nanoUsd: ask.limitNanoUsd, form: .balance)
        switch ask.limitReasonId {
        case SdkSidecarComputePaygoLimitAmount: return sidecarText("compute_paygo_limit_amount")
        case SdkSidecarComputePaygoLimitMax: return sidecarText("compute_paygo_limit_max", amount)
        case SdkSidecarComputePaygoLimitStep: return sidecarText("site_compute_paygo_blocks", amount)
        case SdkSidecarComputePaygoLimitAdded: return sidecarText("compute_paygo_limit_added", amount)
        case SdkSidecarComputePaygoLimitFirst: return sidecarText("site_compute_paygo_first", amount)
        default: return nil
        }
    }

    private static func failed(_ errorId: String, isOn: Bool) -> String {
        switch errorId {
        case SdkSidecarComputeErrorOfferChanged: return sidecarText("compute_paygo_changed")
        case SdkSidecarComputeErrorMayNotBuy: return sidecarText("site_compute_paygo_role")
        case SdkSidecarComputeErrorSalesClosed: return sidecarText("site_compute_paygo_closed")
        case SdkSidecarComputeErrorInvoiceUnpaid: return sidecarText("site_compute_paygo_failed")
        case SdkSidecarComputeErrorGuest: return sidecarText("compute_pay_guest")
        case SdkSidecarComputeErrorSignInAgain: return String(localized: "Sign in again, then try once more.")
        case SdkSidecarComputeErrorOffline: return sidecarText("compute_pay_offline")
        case SdkSidecarComputeErrorBusy: return sidecarText("compute_redeem_rate_limited")
        case SdkSidecarComputeErrorNoBrowser: return sidecarText("compute_manage_failed")
        default:
            return ComputePaygoPage.refused(errorId)
                ?? (isOn ? sidecarText("compute_paygo_page_failed") : sidecarText("compute_paygo_off_failed"))
        }
    }
}
