//
//  StripeSubscriptionStore.swift
//  URnetwork
//
//  The direct-download build's SubscriptionStore: Pro billed through Stripe,
//  mirroring the Windows and Linux apps (BalanceSheets.cpp / UpgradeSheet.cpp).
//
//  Prices come from GET /subscription/stripe/prices. A purchase tries, in
//  order, and falls through only while nothing has rendered yet (so no
//  payment can be lost by switching):
//    1. the inline pay sheet: POST /subscription/stripe/payment-sheet, then
//       ur.io/app/pay-sheet in the web view, at the SDK's url for the answer
//       (StripeCheckoutLinks.paySheetURL), so the page says above the form
//       what the card is charged and, for the trial, on which date; it posts
//       {type:"ur-pay",status} to the `urpay` handler and/or navigates to
//       urnetwork://pay/done;
//    2. an embedded checkout session (ui_mode embedded, redirect_on_completion
//       never) on ur.io/checkout, which navigates to
//       urnetwork://checkout?status=complete|errorCode= (complete from
//       Stripe's onComplete, in place);
//    3. the hosted checkout URL in the default browser.
//  Paid in any of them, the store reports the payment to the server by the id
//  its stage started with (the pay sheet's subscription id, the checkout
//  session id) through the sdk's ReportStripePurchase, so the plan does not
//  wait for Stripe's webhook, and the caller's onSuccess starts the same
//  confirmation poll StoreKit uses. The hosted page is reported as the
//  browser opens it, since its return may never reach the app: the sdk asks
//  again while the server answers pending.
//  The report can refuse the payment: a yearly trial whose card failed its
//  CVC check gets no Pro, and the server detaches the card. The confirming
//  screen, or the give-up after the poll's two minutes (the hosted page's
//  refusal can take five, the sdk's wait between asks), gives way to the
//  plans with the refusal and Try again, a new payment form; the poll ends
//  (purchaseRefusal, which MainView acts on).
//  A yearly trial whose card or account already had one gives way to the
//  question whether to subscribe now (TrialQuestion). A yes that is paid is
//  confirmed as any other purchase.
//  Manage/cancel is the Stripe customer portal, opened in the browser.
//

import Combine
import Foundation
import SwiftUI
import URnetworkSdk
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// A card payment the server refused after checkout, which the store last
/// handed to the confirmation poll (StripeSubscriptionStore.purchaseRefusal).
struct StripePurchaseRefusalNotice: Equatable {
    /// Counts the refusals, so a second one with the same words still changes it.
    let sequence: Int
    /// The refusal's words for the app's overlay; nil while another purchase
    /// is open, which they would read as about.
    let message: String?
}

/// A checkout page open in the sheet's web view.
struct StripeCheckoutRequest: Equatable, Identifiable {
    enum Stage: Equatable {
        case paySheet
        case embedded
    }

    let id: Int
    let stage: Stage
    let url: URL
}

@MainActor
final class StripeSubscriptionStore: ObservableObject, SubscriptionStore {

    var storeName: String { SdkEventStoreStripe }
    let distribution: BillingDistribution = .direct

    @Published private(set) var prices: StripePlanPrices?
    @Published private(set) var plansLoadFailed: Bool = false

    @Published private(set) var isPurchasing: Bool = false
    @Published private(set) var purchaseSuccess: Bool = false
    /// The account already was Pro when the purchase started: Pro says nothing
    /// about this payment, only its report's credit does.
    @Published private(set) var purchaseAwaitsCredit: Bool = false
    /// Stripe has no Ask to Buy; a purchase is never pending.
    let purchasePending: Bool = false
    @Published private(set) var purchaseError: String?
    /// The plan a refused card can be tried again with, a new payment form
    /// (Try again), while purchaseError shows the refusal: a payment report's
    /// refusal, or a payment sheet or checkout session refused for the card
    /// (CheckoutRefusal.isCardRefusal). Nil with any other error.
    @Published private(set) var purchaseRetryPlan: PaymentOption?
    @Published private(set) var purchaseRetrySkipsTrial: Bool = false
    /// Raised when the server refuses the card payment the store last handed
    /// to the confirmation poll: no Pro is coming, so MainView ends the poll,
    /// and says so on the app's overlay in case the sheet was closed.
    @Published private(set) var purchaseRefusal: StripePurchaseRefusalNotice?
    @Published private(set) var purchaseConfirmingTitle: String?
    @Published private(set) var purchaseConfirmingMessage: String?
    /// The checkout page to show, while one is open.
    @Published private(set) var checkout: StripeCheckoutRequest?
    /// The question after a free trial that didn't start, while it is open. It
    /// shows where the checkout page was (checkoutView).
    @Published private(set) var trialQuestion: TrialQuestionState?
    private var trialQuestionAsked: TrialQuestionAsking?
    /// The question before a year paid without its refused free trial, while it is
    /// open, in the same place, and what runs after the purchase of a yes.
    @Published private(set) var payNowQuestion: PayNowQuestion?
    private var payNowOnSuccess: (() -> Void)?
    /// The last hosted checkout URL handed to the browser (for the "opened in browser" state).
    private(set) var openedInBrowser: URL?
    /// Bumped when the server refused a purchase because the network is a
    /// legacy guest (`guest_sign_in_required`): MainView marks the network a
    /// guest, so the purchase's GuestPurchaseGate opens the add-sign-in sheet.
    @Published private(set) var guestSignInRequiredSequence: Int = 0

    /// Stripe has no restore; "restore" re-checks the plan with the server.
    let isRestoringPurchases: Bool = false
    @Published private(set) var restoreResultMessage: String?

    private let client: StripeBillingClient
    /// Opens a URL in the default browser; true when it was handed off.
    private let openExternal: (URL) -> Bool

    private var onPurchaseSuccess: (() -> Void)?
    /// Whether the account is Pro now (MainView: the device manager's).
    var accountIsPro: () -> Bool = { false }
    /// Runs when the server says a payment that awaited its credit has it
    /// (MainView: the confirmation poll ends at the next read).
    var onPurchaseCredited: (() -> Void)?
    /// Bumped per purchase attempt: an answer for an earlier attempt is dropped.
    private var attempt: Int = 0
    private var plan: PaymentOption = .yearly
    /// The purchase leaves the yearly plan's free trial out: every stage asks the
    /// server for that.
    private var skipTrial: Bool = false
    /// The purchase's attempt (ClientEvents.startPurchase): purchase.started,
    /// then exactly one end, with the attempt's purchase id.
    private var purchaseAttempt: SdkPurchaseAttempt?
    /// A confirmed payment whose report went out with the confirmation: the
    /// report's answer ends the attempt (refused, or else completed).
    private var attemptEndsOnReport: StripePurchaseId?
    /// A page that failed to load falls back once per stage.
    private var loadFallbackTried: Bool = false
    private var isLoadingPrices: Bool = false
    /// The attempt's open stage, by the id its server answer named: what a
    /// confirmed return reports when the return names no session.
    private var purchaseId: StripePurchaseId?
    /// Reports the sdk is still asking about, or that the server answered
    /// for good: a second return for one of them reports nothing more.
    private var reportedPurchaseIds: Set<StripePurchaseId> = []

    /// A paid purchase the store handed to the confirmation poll: its id,
    /// its plan and its attempt.
    private struct ConfirmedPurchase {
        let id: StripePurchaseId
        let plan: PaymentOption
        let skipTrial: Bool
        let attempt: Int
    }
    /// The last one. Its refusal ends the poll and shows in place of the
    /// confirming screen; an earlier one's changes nothing, since a later
    /// payment went to the poll since. A closed sheet keeps it: the poll runs
    /// on after the close, and the refusal shows the next time.
    private var confirmedPurchase: ConfirmedPurchase?
    /// Payments the server refused. Final: a return for one confirms nothing.
    private var refusedPurchaseIds: Set<StripePurchaseId> = []
    private var refusalSequence: Int = 0

    /// The language the pay page is asked to speak (StripeCheckoutLinks.appLanguage
    /// unless one is given; "" leaves it to the page).
    private let paySheetLanguage: String

    init(client: StripeBillingClient, openExternal: ((URL) -> Bool)? = nil, paySheetLanguage: String? = nil) {
        self.client = client
        self.openExternal = openExternal ?? Self.openInDefaultBrowser
        self.paySheetLanguage = paySheetLanguage ?? StripeCheckoutLinks.appLanguage()
    }

    convenience init(api: SdkApi?) {
        self.init(client: SdkStripeBillingClient(api: api))
    }

    static func openInDefaultBrowser(_ url: URL) -> Bool {
        #if os(macOS)
        return NSWorkspace.shared.open(url)
        #elseif os(iOS)
        UIApplication.shared.open(url)
        return true
        #else
        return false
        #endif
    }

    // MARK: plans

    func presentation(tier: PlanTier?, offer: PlanOffer?, storefrontCountryName: String?) -> PlanPresentation? {
        guard let prices else {
            // list prices from the tier until the server answers, no trial promised
            var presentation = PlanPresentation.resolve(tier: tier, offer: nil, storeMonthly: nil, storeYearly: nil, trialDays: nil, equivalent: nil, storefrontCountryName: storefrontCountryName)
            presentation.skipTrialButton = SkipTrialButton(nil)
            return presentation
        }
        return .stripe(prices: prices, tier: tier, offer: offer, storefrontCountryName: storefrontCountryName)
    }

    /// The prices say the caller may redeem the welcome offer's coupon (the
    /// onboarding offer page and the email link's offer sheet are shown only
    /// then; false until the prices arrive).
    var offerEligible: Bool {
        prices?.offerEligible ?? false
    }

    /// Reads the prices each time a surface that sells opens, not only the
    /// first: the trial they state depends on the account, and it is over once
    /// there is paid time left (the server's yearly_trial_days). The prices
    /// known so far stay until the answer, and when it fails.
    func retryLoadPlansIfNeeded(storefrontCountry: String?) {
        Task {
            await loadPrices(storefrontCountry: storefrontCountry)
        }
    }

    func loadPrices(storefrontCountry: String?) async {
        guard !isLoadingPrices else {
            return
        }
        isLoadingPrices = true
        defer { isLoadingPrices = false }
        do {
            let prices = try await client.prices(storefrontCountry: storefrontCountry)
            self.prices = prices
            self.plansLoadFailed = false
        } catch {
            print("[StripeSubscriptionStore] prices failed: \(error)")
            self.plansLoadFailed = self.prices == nil
        }
    }

    // MARK: purchase

    private var eventProduct: String { StripeCheckoutLinks.itemId(for: plan) }
    private var eventPlan: String { StripeCheckoutLinks.planName(for: plan) }
    private var eventPrice: Double {
        guard let prices else { return -1 }
        return plan == .monthly ? prices.monthlyUsd : prices.yearlyUsd
    }
    private var eventCurrency: String { prices?.currency.uppercased() ?? "" }

    func purchase(plan: PaymentOption, onSuccess: @escaping () -> Void) async {
        await purchase(plan: plan, skipTrial: false, onSuccess: onSuccess)
    }

    func purchaseWithoutTrial(shown: PlanPresentation, onSuccess: @escaping () -> Void) async {
        guard !isPurchasing else {
            return
        }
        if let question = client.payNowQuestion(shown: shown) {
            payNowOnSuccess = onSuccess
            payNowQuestion = question
            return
        }
        await purchase(plan: .yearly, skipTrial: true, onSuccess: onSuccess)
    }

    /// The question's buttons: only `pay` buys, and either closes it. The yes counts for
    /// this one start, and for the price and the offer it named: with others by now
    /// (`shown`) it is asked anew, and with nothing to ask any more (another account, or a
    /// trial that started since) nothing is bought.
    func answerPayNowQuestion(pay: Bool, shown: PlanPresentation?) {
        guard let asked = payNowQuestion else {
            return
        }
        let onSuccess = payNowOnSuccess ?? {}
        endPayNowQuestion()
        guard pay, let now = shown.flatMap({ client.payNowQuestion(shown: $0) }) else {
            return
        }
        guard asked.yesCounts(for: now) else {
            payNowOnSuccess = onSuccess
            payNowQuestion = now
            return
        }
        Task {
            await purchase(plan: .yearly, skipTrial: true, onSuccess: onSuccess)
        }
    }

    private func endPayNowQuestion() {
        payNowOnSuccess = nil
        if payNowQuestion != nil { payNowQuestion = nil }
    }

    private func purchase(plan: PaymentOption, skipTrial: Bool, onSuccess: @escaping () -> Void) async {
        guard !isPurchasing else {
            return
        }
        endTrialQuestion()
        endPayNowQuestion()
        attempt += 1
        let attempt = self.attempt
        self.plan = plan
        self.skipTrial = skipTrial
        isPurchasing = true
        purchaseSuccess = false
        purchaseAwaitsCredit = accountIsPro()
        purchaseError = nil
        purchaseRetryPlan = nil
        purchaseConfirmingTitle = nil
        purchaseConfirmingMessage = nil
        restoreResultMessage = nil
        checkout = nil
        openedInBrowser = nil
        purchaseId = nil
        attemptEndsOnReport = nil
        loadFallbackTried = false
        onPurchaseSuccess = onSuccess
        purchaseAttempt = ClientEvents.shared.startPurchase(store: storeName, product: eventProduct, plan: eventPlan, trial: false, price: eventPrice, currency: eventCurrency)

        // 1. the inline pay sheet
        do {
            let sheet = try await client.paymentSheet(plan: eventPlan, skipTrial: skipTrial, storefrontCountry: nil)
            guard attempt == self.attempt else { return }
            if let url = StripeCheckoutLinks.paySheetURL(sheet: sheet, plan: eventPlan, language: paySheetLanguage) {
                // what the server prepared is what the page charges: the trial
                // and the first period's price go on the attempt's end
                if 0 < sheet.amountFirstPeriodUsd {
                    purchaseAttempt?.setTerms(0 < sheet.trialDays, price: sheet.amountFirstPeriodUsd, currency: "USD")
                }
                purchaseId = sheet.subscriptionId.isEmpty ? nil : .subscription(sheet.subscriptionId)
                checkout = StripeCheckoutRequest(id: attempt, stage: .paySheet, url: url)
                return
            }
        } catch StripeBillingError.guestSignInRequired {
            guard attempt == self.attempt else { return }
            refuseForGuest()
            return
        } catch StripeBillingError.refusal(let code, let message) where CheckoutRefusal.isCardRefusal(code) {
            // the card itself was refused: no later stage takes it either
            guard attempt == self.attempt else { return }
            refuse(code: code, message: message)
            return
        } catch let error as StripeBillingError where error.isStartLimit {
            // no purchase like this one can start now: every later stage is refused as well
            guard attempt == self.attempt else { return }
            fail(message: error.errorDescription, errorClass: "transport")
            return
        } catch {
            guard attempt == self.attempt else { return }
            print("[StripeSubscriptionStore] payment sheet failed: \(error)")
        }
        // nothing rendered yet: the embedded checkout session saves the purchase
        await openEmbeddedCheckout(attempt: attempt)
    }

    /// The welcome offer is the yearly plan: the server applies the welcome
    /// coupon to the pay sheet's subscription (and to a checkout session)
    /// whenever the caller's offer is redeemable, which is what the prices
    /// said when the surface showed the offer. There is no code to enter.
    func redeemOffer(_ offer: PlanOffer, onSuccess: @escaping () -> Void) async {
        await purchase(plan: .yearly, onSuccess: onSuccess)
    }

    /// 2. the embedded checkout page; any failure retries once as hosted.
    private func openEmbeddedCheckout(attempt: Int) async {
        do {
            let session = try await client.checkoutSession(itemId: eventProduct, uiMode: SdkStripeUiModeEmbedded, redirectOnCompletion: SdkStripeRedirectOnCompletionNever, skipTrial: skipTrial, storefrontCountry: nil)
            guard attempt == self.attempt else { return }
            if let url = StripeCheckoutLinks.embeddedCheckoutURL(clientSecret: session.clientSecret) {
                loadFallbackTried = false
                purchaseId = session.sessionId.isEmpty ? nil : .session(session.sessionId)
                checkout = StripeCheckoutRequest(id: attempt, stage: .embedded, url: url)
                return
            }
        } catch StripeBillingError.guestSignInRequired {
            guard attempt == self.attempt else { return }
            refuseForGuest()
            return
        } catch StripeBillingError.refusal(let code, let message) where CheckoutRefusal.isCardRefusal(code) {
            // the card itself was refused: the hosted page would not take it either
            guard attempt == self.attempt else { return }
            refuse(code: code, message: message)
            return
        } catch let error as StripeBillingError where error.isStartLimit {
            guard attempt == self.attempt else { return }
            fail(message: error.errorDescription, errorClass: "transport")
            return
        } catch {
            guard attempt == self.attempt else { return }
            print("[StripeSubscriptionStore] embedded checkout failed: \(error)")
        }
        await openHostedCheckout(attempt: attempt)
    }

    /// 3. hosted checkout in the default browser, reported as it opens, then
    /// the confirmation poll so Pro flips the moment the server credits it.
    /// Its refusal is the one the sheet shows (the earlier stages fall
    /// through to the next, except a refusal of the card), in this app's
    /// words for the server's code (CheckoutRefusal).
    private func openHostedCheckout(attempt: Int) async {
        do {
            let session = try await client.checkoutSession(itemId: eventProduct, uiMode: SdkStripeUiModeHosted, redirectOnCompletion: "", skipTrial: skipTrial, storefrontCountry: nil)
            guard attempt == self.attempt else { return }
            guard !session.checkoutUrl.isEmpty, let url = URL(string: session.checkoutUrl), openExternal(url) else {
                fail(message: nil, errorClass: "transport")
                return
            }
            checkout = nil
            openedInBrowser = url
            purchaseId = session.sessionId.isEmpty ? nil : .session(session.sessionId)
            // the browser's return may never reach the app: report now, and
            // the sdk asks again while the checkout is still open
            reportPurchase(purchaseId)
            confirm(purchaseId)
            purchaseConfirmingTitle = String(localized: "Finish in your browser.")
            purchaseConfirmingMessage = String(localized: "Complete your purchase in the browser. Your plan updates here automatically once payment is confirmed.")
            purchaseSuccess = true
            isPurchasing = false
            onPurchaseSuccess?()
        } catch StripeBillingError.guestSignInRequired {
            guard attempt == self.attempt else { return }
            refuseForGuest()
        } catch StripeBillingError.refusal(let code, let message) {
            guard attempt == self.attempt else { return }
            refuse(code: code, message: message)
        } catch let error as StripeBillingError where error.isStartLimit {
            guard attempt == self.attempt else { return }
            fail(message: error.errorDescription, errorClass: "transport")
        } catch {
            // no answer from the server: busy, or sign in again for a session
            // refused before it was sent, by the sdk's kind; else that nothing
            // was charged
            guard attempt == self.attempt else { return }
            fail(message: StripeBillingError.failureText(error, failed: CheckoutRefusal.startUnknownLine), errorClass: "transport")
        }
    }

    // MARK: the checkout page's signals

    /// The pay page posted `{type:"ur-pay", status}` to the `urpay` handler.
    func handlePayMessage(_ body: Any) {
        guard let checkout, checkout.stage == .paySheet,
              let outcome = StripeCheckoutLinks.paySheetOutcome(message: body) else {
            return
        }
        switch outcome {
        case .succeeded:
            handle(.payDone)
        case .cancelled:
            cancelCheckout()
        case .failed(let message):
            handle(.payError(message: message))
        }
    }

    /// The page navigated to a urnetwork:// return (from the web view or the
    /// browser via NetworkApp.onOpenURL). True when it confirmed a purchase:
    /// the store has reported it, and the caller starts the confirmation poll.
    /// A return for a payment the server already refused confirms nothing.
    @discardableResult
    func handle(_ link: BillingDeepLink) -> Bool {
        if link.isConfirmed {
            var paidId = purchaseId
            if case .checkoutComplete(let sessionId?) = link {
                // the return names the session it completed
                paidId = .session(sessionId)
            }
            if let paidId, refusedPurchaseIds.contains(paidId) {
                // the browser handing back a checkout whose card the server
                // turned down: the refusal stays, and no poll waits for a
                // plan that is not coming
                return false
            }
            // paid — in the web view, or in the browser handing control back —
            // report it so the server credits it now rather than when Stripe's
            // webhook lands, and confirm with the poll exactly like hosted
            if isPurchasing || checkout != nil || openedInBrowser != nil {
                if let paidId, !reportedPurchaseIds.contains(paidId) {
                    // the report goes out with the confirmation: its answer
                    // ends the attempt, so a trial the server refuses is failed
                    attemptEndsOnReport = paidId
                } else {
                    // reported before the payment (the browser's checkout), or
                    // nothing to report: the confirmation completes it
                    ClientEvents.shared.endPurchase(purchaseAttempt) { $0.complete(paidId?.storeId ?? "") }
                }
                reportPurchase(paidId)
                confirm(paidId)
                checkout = nil
                openedInBrowser = nil
                isPurchasing = false
                purchaseConfirmingTitle = nil
                purchaseConfirmingMessage = String(localized: "We're confirming your purchase. Your plan will update automatically.")
                purchaseSuccess = true
            } else if let paidId, paidId == purchaseId {
                // the sheet closed while the browser had the payment: reported
                // again if the first report gave up, and its answer counts
                reportPurchase(paidId)
                confirm(paidId)
            }
            onPurchaseSuccess?()
            return true
        }
        // a stale error after close is not an error
        guard isPurchasing || checkout != nil else {
            return false
        }
        fail(message: link.errorMessage, errorClass: checkout?.stage == .paySheet ? "payment_sheet" : "checkout")
        return false
    }

    /// The checkout page could not load at all (offline web view, TLS failure).
    /// Nothing rendered, so nothing was paid: the pay page falls back to the
    /// embedded checkout page, that to the browser. Once per stage.
    func handleLoadFailed() {
        guard let checkout, !loadFallbackTried else {
            return
        }
        loadFallbackTried = true
        let attempt = self.attempt
        self.checkout = nil
        Task {
            switch checkout.stage {
            case .paySheet:
                await openEmbeddedCheckout(attempt: attempt)
            case .embedded:
                await openHostedCheckout(attempt: attempt)
            }
        }
    }

    /// The web content process died: it cannot take a payment any more, and
    /// one it had sent may have gone through.
    func handleProcessTerminated() {
        guard checkout != nil else {
            return
        }
        fail(message: CheckoutRefusal.outcomeUnknownLine, errorClass: "web_process")
    }

    /// The user closed the checkout page.
    func cancelCheckout() {
        guard checkout != nil || isPurchasing else {
            return
        }
        ClientEvents.shared.endPurchase(purchaseAttempt) { $0.cancel() }
        attempt += 1
        checkout = nil
        isPurchasing = false
    }

    /// Hands a card payment to the sdk, which reports it to the server and
    /// asks again while it is pending (Api.ReportStripePurchase). The
    /// confirmation poll still decides when the plan shows Pro. A report that
    /// ends without a final answer frees its id, so a later return for the
    /// same payment reports it again. A refusal is final (purchaseRefused).
    private func reportPurchase(_ purchaseId: StripePurchaseId?) {
        guard let purchaseId, !reportedPurchaseIds.contains(purchaseId) else {
            return
        }
        reportedPurchaseIds.insert(purchaseId)
        // the attempt this payment belongs to, whatever starts after it
        let attempt = purchaseAttempt
        client.reportStripePurchase(purchaseId) { [weak self] report in
            Task { @MainActor in
                guard let self else {
                    return
                }
                if let refusal = report?.refusal {
                    print("[StripeSubscriptionStore] purchase report: refused (\(refusal.code))")
                    // every later report of it answers the same, so it stays reported
                    self.purchaseRefused(purchaseId, refusal: refusal, attempt: attempt)
                    return
                }
                print("[StripeSubscriptionStore] purchase report: \(report?.status ?? "no answer")")
                let credited = report?.status == SdkPurchaseReportStatusCredited || report?.status == SdkPurchaseReportStatusAlreadyCredited
                if self.attemptEndsOnReport == purchaseId || credited {
                    // not refused: confirmed by the store, or credited already
                    if self.attemptEndsOnReport == purchaseId {
                        self.attemptEndsOnReport = nil
                    }
                    // the invoice the answer names (the server's ledgers key the
                    // credit on it), else the id the payment was reported by
                    let storeId = report.map { $0.storeId.isEmpty ? purchaseId.storeId : $0.storeId } ?? purchaseId.storeId
                    ClientEvents.shared.endPurchase(attempt) { $0.complete(storeId) }
                }
                // the payment the success screen is about, not an earlier one
                if credited, let confirmed = self.confirmedPurchase, confirmed.id == purchaseId, confirmed.attempt == self.attempt, self.purchaseAwaitsCredit {
                    self.purchaseAwaitsCredit = false
                    self.onPurchaseCredited?()
                }
                if !SdkIsPurchaseReportTerminal(report?.status) {
                    self.reportedPurchaseIds.remove(purchaseId)
                }
            }
        }
    }

    /// The paid purchase the confirmation poll now waits on (nil when the
    /// page named none, so no report and no refusal can come for it).
    private func confirm(_ purchaseId: StripePurchaseId?) {
        confirmedPurchase = purchaseId.map { ConfirmedPurchase(id: $0, plan: plan, skipTrial: skipTrial, attempt: attempt) }
    }

    /// The confirmation poll saw the payment's credit in the balance.
    func purchaseCreditSeen() {
        if purchaseSuccess && purchaseAwaitsCredit {
            purchaseAwaitsCredit = false
        }
    }

    /// The server refused a card payment after checkout: a yearly trial whose
    /// card failed its CVC check gets no Pro, and the card is detached, so
    /// nothing is charged. Only the payment the poll waits on counts. The
    /// poll ends (purchaseRefusal), and unless another purchase is open, the
    /// confirming screen gives way to the plans with the refusal and Try
    /// again, from the give-up after the poll's budget too, and after a
    /// close the next time the sheet opens. Try again takes a new payment
    /// form: the server refuses every later report of this one the same way.
    private func purchaseRefused(_ purchaseId: StripePurchaseId, refusal: StripePurchaseRefusal, attempt paymentAttempt: SdkPurchaseAttempt?) {
        refusedPurchaseIds.insert(purchaseId)
        // the payment's attempt fails, unless the store's confirmation already
        // completed it (a refusal after a browser checkout's return)
        if attemptEndsOnReport == purchaseId {
            attemptEndsOnReport = nil
        }
        ClientEvents.shared.endPurchase(paymentAttempt) { $0.fail(refusal.code.isEmpty ? "refused" : refusal.code, storeId: purchaseId.storeId) }
        guard let confirmed = confirmedPurchase, confirmed.id == purchaseId else {
            // an earlier payment's: a later one went to the poll since
            return
        }
        confirmedPurchase = nil
        // the person has paid: a refusal without a line of its own doesn't say
        // whether the money comes back
        let message = CheckoutRefusal.reportMessage(code: refusal.code, words: refusal.message, screenLine: CheckoutRefusal.outcomeUnknownLine, trialKey: refusal.trialKey)
        // a purchase started since is not about this one
        let anotherOpen = isPurchasing || checkout != nil
        if !anotherOpen {
            attempt += 1
            openedInBrowser = nil
            purchaseSuccess = false
            purchaseConfirmingTitle = nil
            purchaseConfirmingMessage = nil
            restoreResultMessage = nil
            if let question = refusal.trialQuestion, let asked = client.ask(question) {
                purchaseError = nil
                purchaseRetryPlan = nil
                openTrialQuestion(asked)
            } else {
                purchaseError = message
                purchaseRetryPlan = confirmed.plan
                purchaseRetrySkipsTrial = confirmed.skipTrial
            }
        }
        refusalSequence += 1
        purchaseRefusal = StripePurchaseRefusalNotice(sequence: refusalSequence, message: anotherOpen ? nil : message)
    }

    // MARK: the question after a trial that didn't start

    private func openTrialQuestion(_ asked: TrialQuestionAsking) {
        endTrialQuestion()
        trialQuestionAsked = asked
        trialQuestion = asked.state
        asked.onChange = { [weak self] in
            self?.trialQuestionChanged()
        }
    }

    /// The question's button. A yes that waits for the bank opens its page again.
    func answerTrialQuestion(subscribe: Bool) {
        if !subscribe {
            trialQuestionAsked?.notNow()
        } else if let confirmLink = trialQuestion?.confirmLink {
            _ = openExternal(confirmLink)
        } else {
            trialQuestionAsked?.subscribe()
        }
    }

    /// The question's other way: a new purchase by card (trialQuestionChanged).
    func takeTrialQuestionOtherWay() {
        trialQuestionAsked?.takeOtherWay()
    }

    /// The question is over, and the plans show again.
    func endTrialQuestion() {
        trialQuestionAsked?.onChange = nil
        trialQuestionAsked?.close()
        trialQuestionAsked = nil
        if trialQuestion != nil { trialQuestion = nil }
    }

    private func trialQuestionChanged() {
        guard let next = trialQuestionAsked?.state else {
            return
        }
        switch next.phase {
        case SdkTrialQuestionPhaseSubscribed:
            // paid for: what a confirmed payment does
            endTrialQuestion()
            purchaseAwaitsCredit = false
            purchaseConfirmingTitle = nil
            purchaseConfirmingMessage = String(localized: "We're confirming your purchase. Your plan will update automatically.")
            purchaseSuccess = true
            onPurchaseSuccess?()
        case SdkTrialQuestionPhaseOtherPlan:
            endTrialQuestion()
            purchaseError = CheckoutRefusal.line(code: SdkPurchaseErrorCodeAlreadySubscribed)
        case SdkTrialQuestionPhaseCheckout:
            // the way to pay is chosen anew: the yearly plan by card, with its trial
            // or, after a payment that couldn't be charged, at once
            endTrialQuestion()
            let onSuccess = onPurchaseSuccess ?? {}
            Task {
                await purchase(plan: .yearly, skipTrial: next.skipTrial, onSuccess: onSuccess)
            }
        default:
            // the bank's page, once; the button opens it again
            if let confirmLink = next.confirmLink, trialQuestion?.confirmLink == nil {
                _ = openExternal(confirmLink)
            }
            trialQuestion = next
        }
    }

    /// The server refused the purchase because the network is a legacy guest
    /// (`guest_sign_in_required`). No fallback can sell it a plan and it is
    /// not an error to show: the add-sign-in sheet opens instead
    /// (guestSignInRequiredSequence).
    private func refuseForGuest() {
        ClientEvents.shared.endPurchase(purchaseAttempt) { $0.fail(SdkPurchaseErrorCodeGuestSignInRequired, storeId: "") }
        attempt += 1
        checkout = nil
        isPurchasing = false
        guestSignInRequiredSequence += 1
    }

    /// `message` nil: a failure with no other words, before anything was paid.
    private func fail(message: String?, errorClass: String) {
        ClientEvents.shared.endPurchase(purchaseAttempt) { $0.fail(errorClass, storeId: self.purchaseId?.storeId ?? "") }
        attempt += 1
        checkout = nil
        isPurchasing = false
        purchaseError = (message?.isEmpty == false ? message : nil) ?? CheckoutRefusal.notChargedLine
        purchaseRetryPlan = nil
    }

    /// A refused payment sheet or checkout session, in this app's words for
    /// the server's code (CheckoutRefusal). A refusal of the card itself
    /// offers Try again with the plan, a new payment form.
    private func refuse(code: String, message: String) {
        let cardRefused = CheckoutRefusal.isCardRefusal(code)
        fail(message: CheckoutRefusal.message(code: code, words: message, screenLine: CheckoutRefusal.notChargedLine), errorClass: cardRefused ? code : "transport")
        if cardRefused {
            purchaseRetryPlan = plan
            purchaseRetrySkipsTrial = skipTrial
        }
    }

    func resetPurchaseState() {
        // publish only what actually changes: the sheets that call this also
        // observe these values
        if purchaseSuccess { purchaseSuccess = false }
        if purchaseError != nil { purchaseError = nil }
        if purchaseRetryPlan != nil { purchaseRetryPlan = nil }
        if purchaseConfirmingTitle != nil { purchaseConfirmingTitle = nil }
        if purchaseConfirmingMessage != nil { purchaseConfirmingMessage = nil }
        if restoreResultMessage != nil { restoreResultMessage = nil }
        // also one that is still starting: its page would open in the browser
        // after the sheet is gone
        if checkout != nil || isPurchasing {
            cancelCheckout()
        }
        endPayNowQuestion()
        // a closed sheet is no yes. A yes that is on its way, or waits for the
        // bank, goes on, and the sheet shows it the next time
        if let trialQuestion {
            if trialQuestion.phase == SdkTrialQuestionPhaseAsking {
                trialQuestionAsked?.notNow()
                endTrialQuestion()
            } else if trialQuestion.isClosed {
                endTrialQuestion()
            }
        }
        openedInBrowser = nil
    }

    // MARK: restore

    /// There is nothing to restore from Stripe; the server is the record. The
    /// caller re-runs the confirmation poll on `.restored`.
    func restorePurchases() async -> RestorePurchasesOutcome {
        restoreResultMessage = String(localized: "Checking your plan again.")
        return .restored
    }

    // MARK: manage

    /// The Stripe customer portal (change or cancel the plan), for the browser.
    func customerPortalURL() async throws -> URL {
        try await client.customerPortalURL()
    }

    // MARK: the sheet's checkout view

    var checkoutView: AnyView? {
        #if os(macOS)
        if let trialQuestion {
            return AnyView(TrialQuestionView(state: trialQuestion, store: self))
        }
        if let payNowQuestion {
            return AnyView(PayNowQuestionView(question: payNowQuestion, store: self))
        }
        guard let checkout else {
            return nil
        }
        return AnyView(StripeCheckoutView(request: checkout, store: self))
        #else
        return nil
        #endif
    }
}
