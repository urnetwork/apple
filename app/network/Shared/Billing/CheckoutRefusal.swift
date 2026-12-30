//
//  CheckoutRefusal.swift
//  URnetwork
//
//  What the direct-download build's purchase says when the server refuses
//  a Pro card purchase: a payment sheet or checkout session it will not
//  start (POST /subscription/stripe/payment-sheet,
//  /stripe/create-checkout-session), or a card payment it will not credit
//  after checkout (the payment report, POST
//  /subscription/verify-stripe-checkout). The server's code reads the way
//  ur.io's payment screens word the same refusals (mmm ur.io/react/src/lib/
//  paymentFailure.js), as the Android, Windows and Linux apps' own checkout
//  screens do:
//  - a code with a line of its own reads that translated line alone;
//  - invalid_request (a client defect) and start_failed (a start to try
//    again) read the screen's own line, with nothing under it;
//  - any other code, or none from an older server, reads the screen's own
//    line with the server's words under it.
//  A refused payment report (any answer that carries an error) reads the
//  card refusal's own line, and any other code the screen's own line with
//  the server's words under it, as the Linux app reads it (reportMessage).
//  Where StripeSubscriptionStore shows one: the hosted session's refusal,
//  the last stage's; the pay sheet's and the embedded session's fall
//  through to the next stage, except a refusal of the card itself
//  (incorrect_cvc, a yearly trial's card that failed its CVC check, and
//  card_declined, a trial's card its bank declined in the card check), which
//  is final at any stage and offers Try again (isCardRefusal).
//  guest_sign_in_required never gets here: it opens the add-sign-in sheet
//  (StripeBillingError.guestSignInRequired). A failure with no answer from
//  the server is not a refusal, and reads startUnknownLine.
//  A free trial that was started too often is refused at every stage, so the first
//  one says when it can start again (trialLimitLine), whatever its code. So does a
//  limit on every card purchase (purchaseLimitLine).
//  Each of these lines says whether money moved (owner 2026-12-22):
//  notChargedLine is the screen's own line for a start, reportMessage's is
//  outcomeUnknownLine.
//  Codes compare exactly, as the server sends them, like the guest code.
//

import Foundation
import URnetworkSdk

enum CheckoutRefusal {

    // the server's PurchaseErrorCode* values a Pro card purchase is refused
    // with, beside guest_sign_in_required
    private static let alreadySubscribed = "already_subscribed"
    private static let planUnavailable = "plan_unavailable"
    private static let checkoutUnavailable = "checkout_unavailable"
    private static let invalidRequest = "invalid_request"
    private static let startFailed = "start_failed"
    // a yearly trial's card that failed its CVC check: no Pro, and the card
    // was detached, so nothing is charged (the sdk names it)
    private static let incorrectCvc = SdkPurchaseErrorCodeIncorrectCvc
    // a free trial's card whose bank declined the card check (a temporary
    // authorization, released at once): the trial did not start, and nothing
    // is charged (owner 2026-11-30; the sdk names it)
    private static let cardDeclined = SdkPurchaseErrorCodeCardDeclined
    // a free trial that didn't start: its card or its account already had one, or
    // the way to pay is no card. Nothing is charged (owner 2026-12-22)
    private static let trialUsed = SdkPurchaseErrorCodeTrialUsed
    private static let trialNeedsCard = SdkPurchaseErrorCodeTrialNeedsCard

    /// The payment certainly failed and nothing was charged.
    static var notChargedLine: String {
        String(localized: "Your payment didn't go through, and nothing was charged. Try again, or pay another way.")
    }

    /// The payment was made or sent, and no answer says how it ended: money
    /// may have moved, so the line asks to look at the plan before paying again.
    static var outcomeUnknownLine: String {
        String(localized: "We couldn't tell whether your payment went through. Check your plan in a few minutes before you pay again.")
    }

    /// A checkout or invoice start without an answer: nothing was shown to
    /// pay, so nothing was charged, and a new start is safe.
    static var startUnknownLine: String {
        String(localized: "We couldn't confirm checkout started. Nothing was charged, so you can try again.")
    }

    /// A free trial that was started too often: when it can be started again.
    /// Nothing was charged, and the account keeps its trial.
    static func trialLimitLine(retryAt: Date) -> String {
        String(
            format: String(localized: "The free trial was started too many times in the last 24 hours. You can start it again after %@. Nothing was charged, and you still have your free trial."),
            retryTime(retryAt)
        )
    }

    /// Too many card purchases were started, with a free trial or without one: when to
    /// try again. Nothing was charged.
    static func purchaseLimitLine(retryAt: Date) -> String {
        String(
            format: String(localized: "Too many attempts. You can try again after %@. Nothing was charged."),
            retryTime(retryAt)
        )
    }

    /// A time to try again, in the reader's own zone and language.
    static func retryTime(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    /// Whether the server refused the card itself (incorrect_cvc,
    /// card_declined). That is final for the purchase at whatever stage it
    /// comes, and the buyer checks the card, or takes another, and tries
    /// again, with a new payment sheet or checkout session.
    static func isCardRefusal(_ code: String) -> Bool {
        code == incorrectCvc || code == cardDeclined
    }

    /// This app's own line for a refusal's code, nil for a code it has none for.
    static func line(code: String) -> String? {
        switch code {
        case alreadySubscribed:
            return String(localized: "You already have Pro, so nothing was charged. Manage your subscription from your account.")
        case planUnavailable:
            return String(localized: "This plan is not available right now. Try again later.")
        case checkoutUnavailable:
            // the checkout page's own checkout_unavailable reads the same (StripeCheckoutLinks)
            return String(localized: "Checkout isn't available right now. Please try again later.")
        case incorrectCvc:
            return String(localized: "Your card's security code (CVC) didn't match. Check the card details and try again.")
        case cardDeclined:
            return String(localized: "Your card was declined when we checked it with your bank, so the free trial didn't start. Try another card.")
        default:
            return nil
        }
    }

    /// The error text for a refusal with the server's `code` and `words`.
    /// `screenLine` is the screen's own line; the words go under it only when
    /// they say something it does not, as on ur.io.
    static func message(code: String, words: String, screenLine: String) -> String {
        if let line = line(code: code) {
            return line
        }
        switch code {
        case invalidRequest, startFailed:
            return screenLine
        default:
            return lineWithWords(screenLine, words)
        }
    }

    /// A coin payment's start that did not go through, in the surface's own
    /// words: a refusal by its code, as the card checkout's refusals read.
    /// Here, not beside the coin views, because the store's tests read it and
    /// the build they run in leaves those views out. A start whose call failed
    /// carries the sdk's kind of the call's error as its code
    /// (CryptoInvoiceState.errorCode) and the call's own text as its message,
    /// which is never shown (owner decision 5): busy, or sign in again for a
    /// start refused before it was sent, that the invoice may be open where
    /// nobody can tell, else that checkout may not have started and nothing
    /// was charged, as on Windows. No code is an answer that could not be
    /// read: that line too.
    static func refusal(_ refusal: CryptoPurchaseRefusal) -> String {
        if refusal.code.isEmpty {
            return startUnknownLine
        }
        if ApiFailure.isKind(refusal.code) {
            return ApiFailure(kind: refusal.code).text(
                failed: startUnknownLine,
                outcomeUnknown: String(localized: "We couldn't confirm the invoice opened. Start again: if it opened, you'll see it.")
            )
        }
        return message(
            code: refusal.code,
            words: refusal.message,
            screenLine: notChargedLine
        )
    }

    /// The error text for a card payment the server refused after checkout
    /// (an answer to the payment report that carries an error): the card
    /// refusal's own line, and for any other code the screen's own line with
    /// the server's words under it, as the Linux app reads a refused report. A
    /// trial that didn't start took no money, and the server's words say so: they
    /// stand alone where `trialKey` (SdkStripeTrialRefusalKey) has no line.
    static func reportMessage(code: String, words: String, screenLine: String, trialKey: String = "") -> String {
        switch trialKey {
        case "checkout_error_trial_used_card":
            return String(localized: "This card already had a free trial, so nothing was charged. Try again to subscribe without the free days.")
        case "checkout_error_trial_used_account":
            return String(localized: "This account already had a free trial, so nothing was charged. Try again to subscribe without the free days.")
        default:
            break
        }
        if code == trialUsed || code == trialNeedsCard {
            return words.isEmpty ? notChargedLine : words
        }
        if isCardRefusal(code), let line = line(code: code) {
            return line
        }
        return lineWithWords(screenLine, words)
    }

    /// The screen's own line, with the server's words under it when they say
    /// something it does not, as on ur.io.
    static func lineWithWords(_ screenLine: String, _ words: String) -> String {
        if words.isEmpty || words == screenLine {
            return screenLine
        }
        return "\(screenLine)\n\(words)"
    }
}
