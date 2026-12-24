//
//  TrialQuestion.swift
//  URnetwork
//
//  The question after a free trial that didn't start (owner, 2026-12-22: one
//  free trial per card and per account, then "ask the user if they want to
//  start a sub now"), as plain values with their words, and the sdk's
//  controller of it. The sdk decides all of it (TrialQuestionViewController):
//  what was shown is what a yes charges, and after a failure it says whether
//  money moved.
//
//  Only the direct-download build asks it (StripeSubscriptionStore). The App
//  Store decides its own trials.
//

import Foundation
import URnetworkSdk

/// What the view shows (the sdk's TrialQuestionState). The keys are the
/// localizations store's, "" for no text.
struct TrialQuestionState: Equatable {
    /// SdkTrialQuestionPhase*
    var phase: String
    var titleKey: String = ""
    /// The question, what happened to the last try, or how it ended.
    var textKey: String = ""
    var termsKey: String = ""
    /// What a yes charges now.
    var amountDue: PlanChangeAmount? = nil
    /// What each later year costs.
    var renewPrice: PlanChangeAmount? = nil
    /// The page of the bank's confirmation.
    var confirmUrl: String = ""
    /// The button for a new purchase by card instead.
    var otherWayKey: String = ""
    /// That purchase is charged at once, without the trial.
    var skipTrial: Bool = false
}

extension TrialQuestionState {

    init(_ state: SdkTrialQuestionState?) {
        self.init(
            phase: state?.phase ?? SdkTrialQuestionPhaseNone,
            titleKey: state?.titleKey ?? "",
            textKey: state?.textKey ?? "",
            termsKey: state?.termsKey ?? "",
            amountDue: PlanChangeAmount(state?.amountDue),
            renewPrice: PlanChangeAmount(state?.renewPrice),
            confirmUrl: state?.confirmUrl ?? "",
            otherWayKey: state?.otherWayKey ?? "",
            skipTrial: state?.skipTrial ?? false
        )
    }

    /// An answer is on its way: neither button works.
    var isAnswering: Bool {
        phase == SdkTrialQuestionPhaseAnswering
    }

    /// There is no plan: the view says so and closes.
    var isClosed: Bool {
        phase == SdkTrialQuestionPhaseClosed
    }

    /// The bank's page, while it asks for a confirmation.
    var confirmLink: URL? {
        phase == SdkTrialQuestionPhaseConfirm ? URL(string: confirmUrl) : nil
    }
}

/// The words of the question.
enum TrialQuestionText {

    /// The question's title; nil once it is over.
    static func title(_ state: TrialQuestionState) -> String? {
        switch state.titleKey {
        case "trial_used_title":
            return String(localized: "Free trial already used")
        case "trial_needs_card_title":
            return String(localized: "Free trials need a card")
        default:
            return nil
        }
    }

    /// What is asked, what happened to the last try, or what the bank asks for.
    /// A key this version has no words for never leaves the money unmentioned.
    static func text(_ state: TrialQuestionState) -> String {
        if state.phase == SdkTrialQuestionPhaseConfirm {
            return String(localized: "Your bank wants to confirm this payment. Finish it in the browser, then come back here.")
        }
        switch state.textKey {
        case "trial_used_card_body":
            return String(localized: "This card already had a free trial, so we didn't start a new one. Nothing was charged. Do you want to subscribe now?")
        case "trial_used_account_body":
            return String(localized: "This account already had a free trial, so we didn't start a new one. Nothing was charged. Do you want to subscribe now?")
        case "trial_needs_card_body":
            return String(localized: "This isn't a card, so we didn't start a free trial. Nothing was charged. Do you want to subscribe now?")
        case "trial_question_not_now_notice":
            return String(localized: "Nothing was charged. You're on the free plan.")
        case SdkPaymentFailedMessageNotCharged:
            return CheckoutRefusal.notChargedLine
        default:
            return CheckoutRefusal.outcomeUnknownLine
        }
    }

    /// What is paid today and what each later year costs; nil without the amounts.
    static func terms(_ state: TrialQuestionState, locale: Locale = .current) -> String? {
        guard let amountDue = state.amountDue, let renewPrice = state.renewPrice else {
            return nil
        }
        switch state.termsKey {
        case "plan_terms_first_year_billed_today":
            return String(
                format: String(localized: "%@ billed today for your first year, then %@/year. Cancel anytime."),
                price(amountDue, locale), price(renewPrice, locale)
            )
        case "plan_terms_yearly_billed_today":
            return String(format: String(localized: "%@ billed today, then every year. Cancel anytime."), price(renewPrice, locale))
        default:
            return nil
        }
    }

    /// The button that subscribes, with the amount it charges.
    static func pay(_ state: TrialQuestionState, locale: Locale = .current) -> String? {
        guard let amountDue = state.amountDue else {
            return nil
        }
        let amount = price(amountDue, locale)
        return String(localized: "Pay \(amount)")
    }

    /// The button for a new purchase by card: the free trial with a card, for a way
    /// to pay that was none, and another way once the saved one couldn't be charged.
    /// Nil for no button, and while an answer is on its way.
    static func otherWay(_ state: TrialQuestionState) -> String? {
        guard state.phase == SdkTrialQuestionPhaseAsking else {
            return nil
        }
        switch state.otherWayKey {
        case "trial_start_with_card":
            return String(localized: "Start the free trial with a card")
        case "crypto_invoice_pay_another_way":
            return String(localized: "Pay another way")
        default:
            return nil
        }
    }

    private static func price(_ amount: PlanChangeAmount, _ locale: Locale) -> String {
        SubscriptionStateText.price(amountMicros: amount.amountMicros, currency: amount.currency, locale: locale)
    }
}

/// The controller of an open question, as the store drives it.
@MainActor
protocol TrialQuestionAsking: AnyObject {
    var state: TrialQuestionState { get }
    /// Runs on the main actor when `state` changed.
    var onChange: (() -> Void)? { get set }
    /// Charges the amount shown, once however often it is tapped.
    func subscribe()
    /// Leaves the account on the free plan.
    func notNow()
    /// Leaves the question for a new purchase by card (SdkTrialQuestionPhaseCheckout).
    func takeOtherWay()
    func close()
}

/// The sdk's TrialQuestionViewController. An answer that was sent stays sent when
/// this closes. Its listener fires on a Go thread, and changes are hopped to the
/// main actor in order.
@MainActor
final class TrialQuestionController: TrialQuestionAsking {

    private(set) var state: TrialQuestionState
    var onChange: (() -> Void)?

    private let controller: SdkTrialQuestionViewController
    private var listenerSub: SdkSubProtocol?

    /// Nil for a question this version can't ask.
    init?(api: SdkApi, question: SdkStripeTrialQuestion) {
        guard let controller = SdkNewTrialQuestionViewController(api) else {
            return nil
        }
        let report = SdkVerifyStorePurchaseResult()
        report.trialQuestion = question
        guard controller.open(report) else {
            controller.close()
            return nil
        }
        self.controller = controller
        state = TrialQuestionState(controller.getState())
        listenerSub = controller.add(TrialQuestionListener { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.changed()
                }
            }
        })
    }

    private func changed() {
        let next = TrialQuestionState(controller.getState())
        guard next != state else {
            return
        }
        state = next
        onChange?()
    }

    func subscribe() {
        controller.subscribe()
    }

    func notNow() {
        controller.notNow()
    }

    func takeOtherWay() {
        controller.takeOtherWay()
    }

    func close() {
        listenerSub?.close()
        listenerSub = nil
        controller.close()
    }

    deinit {
        listenerSub?.close()
        controller.close()
    }
}

private final class TrialQuestionListener: NSObject, SdkTrialQuestionListenerProtocol {
    private let callback: () -> Void

    init(_ callback: @escaping () -> Void) {
        self.callback = callback
    }

    func trialQuestionChanged() {
        callback()
    }
}
