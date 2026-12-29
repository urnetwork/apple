//
//  StripeBillingClient.swift
//  URnetwork
//
//  The server calls the Stripe purchase and manage flows make, over the
//  SDK's gomobile callbacks, behind a protocol so StripeSubscriptionStore's
//  flow is unit tested with a fake.
//

import Foundation
import URnetworkSdk

struct StripePaymentSheetResponse: Equatable {
    var setupIntentClientSecret: String = ""
    var paymentIntentClientSecret: String = ""
    var publishableKey: String = ""
    var trialDays: Int = 0
    /// The subscription the sheet pays (sub_...), which reports the payment.
    var subscriptionId: String = ""
    var errorMessage: String? = nil
    /// Which secret the pay page confirms (SdkStripeIntentTypeSetup or
    /// SdkStripeIntentTypePayment); "" from an older server.
    var intentType: String = ""
    /// The plan the server prepared; "" from an older server.
    var plan: String = ""
    /// The first charge in USD (the welcome offer applied when it is) and the
    /// regular price of a period: what the pay page says above its form.
    var amountFirstPeriodUsd: Double = 0
    var regularPeriodUsd: Double = 0
    /// The trial's end, when the card is first charged (RFC 3339); "" without a trial.
    var trialEndAt: String = ""
}

struct StripeCheckoutSessionResponse: Equatable {
    var clientSecret: String = ""
    var checkoutUrl: String = ""
    /// The checkout session (cs_...), which reports the payment.
    var sessionId: String = ""
    var errorMessage: String? = nil
}

/// The id a card purchase started with, which reports it once paid
/// (Api.ReportStripePurchase takes exactly one).
enum StripePurchaseId: Hashable {
    /// A checkout session (cs_...), embedded or hosted.
    case session(String)
    /// The pay sheet's subscription (sub_...).
    case subscription(String)

    /// The Stripe id itself: the purchase attempt's store reference.
    var storeId: String {
        switch self {
        case .session(let id), .subscription(let id):
            return id
        }
    }
}

/// Why the server will not credit a card payment it was told about: one of
/// its PurchaseErrorCode* values (SdkPurchaseErrorCodeIncorrectCvc, a yearly
/// trial's card that failed its CVC check) and its English words, which go
/// under the screen's own line for any other code
/// (CheckoutRefusal.reportMessage).
struct StripePurchaseRefusal: Equatable {
    var code: String
    var message: String
    /// The line's key for a free trial that didn't start because its card or its
    /// account already had one (SdkStripeTrialRefusalKey); "" for any other refusal.
    var trialKey: String = ""
    /// Whether to subscribe now instead, when the server asks it (TrialQuestion).
    var trialQuestion: SdkStripeTrialQuestion? = nil
}

/// The server's answer to a card payment report.
struct StripePurchaseReport: Equatable {
    /// One of SdkPurchaseReportStatus*.
    var status: String
    /// Why the server refused the payment, when it names a reason (the
    /// status is then invalid). Final: every later report of the same
    /// payment answers the same.
    var refusal: StripePurchaseRefusal? = nil
    /// The Stripe id the payment's purchase attempt ends with
    /// (SdkPurchaseReportStoreId): the invoice the answer names, which the
    /// server's ledgers key the credit on, else the id the payment was
    /// reported by. Empty when the answer was built without one.
    var storeId: String = ""
}

enum StripeBillingError: LocalizedError, Equatable {
    /// The server answered with an error message.
    case server(String)
    /// The server refused a payment sheet or checkout session: its code (one
    /// of the server's PurchaseErrorCode* values, empty from an older server)
    /// and its English message. The purchase words it with CheckoutRefusal.
    case refusal(code: String, message: String)
    /// The free trial was started too often (SdkStripeRefusedStartLineTrial): when it
    /// can be started again.
    case trialLimit(retryAt: Date)
    /// Too many card purchases were started, with a free trial or without one
    /// (SdkStripeRefusedStartLineGeneral): when to try again.
    case purchaseLimit(retryAt: Date)
    /// The server refused the purchase because the network is a legacy guest
    /// with no sign-in method (`guest_sign_in_required`): it adds one first
    /// (GuestPurchaseGate), and no other checkout can sell it a plan.
    case guestSignInRequired
    /// No usable answer (no api yet, or a session without the shape asked for).
    case unavailable
    /// The call itself failed: the sdk's kind of the call's error, read as
    /// the callback handed it over, never its text (owner decision 5). A call
    /// refused before it was sent (not_sent) needs the network credential,
    /// which the sdk dropped when the server rejected it at a renewal: every
    /// retry is refused the same way until the person signs in again, and
    /// the screen says so (failureText), as the Windows and Linux apps do.
    case noAnswer(ApiFailure)

    var errorDescription: String? {
        switch self {
        case .server(let message), .refusal(_, let message):
            return message
        case .trialLimit(let retryAt):
            return CheckoutRefusal.trialLimitLine(retryAt: retryAt)
        case .purchaseLimit(let retryAt):
            return CheckoutRefusal.purchaseLimitLine(retryAt: retryAt)
        case .guestSignInRequired, .unavailable:
            return String(localized: "Something went wrong. Please try again later.")
        case .noAnswer(let failure):
            return failure.text(failed: String(localized: "Something went wrong. Please try again later."))
        }
    }

    /// The error a refused payment sheet or checkout session throws: the
    /// guest refusal the app acts on, a limit by the sdk's
    /// reading of the refusal (`start`), else the server's code and message.
    static func refused(code: String, message: String, start: SdkStripeRefusedStart? = nil) -> StripeBillingError {
        if code == SdkPurchaseErrorCodeGuestSignInRequired {
            return .guestSignInRequired
        }
        if let start {
            let retryAt = Date(timeIntervalSince1970: TimeInterval(start.retryTimeUnixMillis) / 1000)
            if start.line == SdkStripeRefusedStartLineTrial {
                return .trialLimit(retryAt: retryAt)
            }
            if start.line == SdkStripeRefusedStartLineGeneral {
                return .purchaseLimit(retryAt: retryAt)
            }
        }
        return .refusal(code: code, message: message)
    }

    /// A limit that names when to try again: it ends the purchase at any stage.
    var isStartLimit: Bool {
        switch self {
        case .trialLimit, .purchaseLimit: return true
        default: return false
        }
    }

    /// The error a call that ended without a result throws: the sdk's kind
    /// of its error (noAnswer), or unavailable when it handed over none.
    static func failed(_ err: Error?) -> StripeBillingError {
        ApiFailure.of(err).map { StripeBillingError.noAnswer($0) } ?? .unavailable
    }

    /// A screen's line for a call that failed with `error`: busy, or sign in
    /// again for a call refused before it was sent, by the sdk's kind of a
    /// call that got no answer (ApiFailure.text), else `failed`, the screen's
    /// own line.
    static func failureText(_ error: Error, failed: String) -> String {
        if case .noAnswer(let failure)? = error as? StripeBillingError {
            return failure.text(failed: failed)
        }
        return failed
    }
}

protocol StripeBillingClient {
    func prices(storefrontCountry: String?) async throws -> StripePlanPrices
    /// `skipTrial`, here and below: the yearly plan is charged now, without its
    /// free trial.
    func paymentSheet(plan: String, skipTrial: Bool, storefrontCountry: String?) async throws -> StripePaymentSheetResponse
    /// `redirectOnCompletion` is "never" (SdkStripeRedirectOnCompletionNever) for
    /// an embedded session that hands back from Stripe's onComplete, empty to
    /// leave it unset.
    func checkoutSession(itemId: String, uiMode: String, redirectOnCompletion: String, skipTrial: Bool, storefrontCountry: String?) async throws -> StripeCheckoutSessionResponse
    func customerPortalURL() async throws -> URL
    /// What to ask before the year is paid without the free trial, at the prices the
    /// page shows, once the server refused to start that trial; nil to start at once.
    func payNowQuestion(shown: PlanPresentation) -> PayNowQuestion?
    /// Tells the server a card payment finished, so it credits the plan
    /// without waiting for Stripe's webhook. Returns at once: the sdk asks
    /// again while the server answers pending (about 21 minutes), then calls
    /// `done` once, on any thread, with the last answer, nil when no attempt
    /// was answered. A refused payment answers with its refusal, at the
    /// first report that draws it.
    func reportStripePurchase(_ purchaseId: StripePurchaseId, done: @escaping (StripePurchaseReport?) -> Void)
    /// Asks a refused trial's question; nil for one this version can't ask.
    @MainActor func ask(_ question: SdkStripeTrialQuestion) -> TrialQuestionAsking?
}

/// The client over the SDK api. A nil api (no network space yet) fails every call.
final class SdkStripeBillingClient: StripeBillingClient {

    private let api: SdkApi?

    init(api: SdkApi?) {
        self.api = api
    }

    func prices(storefrontCountry: String?) async throws -> StripePlanPrices {
        guard let api else { throw StripeBillingError.unavailable }
        let result: SdkStripePricesResult = try await withCheckedThrowingContinuation { continuation in
            api.stripePrices(storefrontCountry ?? "", callback: StripePricesCallback { result, err in
                if let result, err == nil {
                    continuation.resume(returning: result)
                } else {
                    continuation.resume(throwing: StripeBillingError.unavailable)
                }
            })
        }
        if let error = result.error {
            throw StripeBillingError.server(error.message)
        }
        return StripePlanPrices(result)
    }

    func payNowQuestion(shown: PlanPresentation) -> PayNowQuestion? {
        let price = (shown.firstYearPrice ?? shown.yearly).amount
        guard let question = api?.stripePayNowQuestion(
            NSDecimalNumber(decimal: price).doubleValue,
            renewalUsd: NSDecimalNumber(decimal: shown.yearly.amount).doubleValue
        ) else {
            return nil
        }
        return PayNowQuestion(
            shown: shown,
            firstYear: question.firstYear,
            retryAt: question.retryTimeUnixMillis == 0 ? nil : Date(timeIntervalSince1970: TimeInterval(question.retryTimeUnixMillis) / 1000)
        )
    }

    func paymentSheet(plan: String, skipTrial: Bool, storefrontCountry: String?) async throws -> StripePaymentSheetResponse {
        guard let api else { throw StripeBillingError.unavailable }
        let args = SdkStripePaymentSheetArgs()
        args.plan = plan
        args.skipTrial = skipTrial
        args.storefrontCountry = storefrontCountry ?? ""
        let result: SdkStripePaymentSheetResult = try await withCheckedThrowingContinuation { continuation in
            api.stripePaymentSheet(args, callback: StripePaymentSheetCallback { result, err in
                if let result, err == nil {
                    continuation.resume(returning: result)
                } else {
                    continuation.resume(throwing: StripeBillingError.failed(err))
                }
            })
        }
        if let error = result.error {
            throw StripeBillingError.refused(
                code: error.code,
                message: error.message,
                start: SdkStripePaymentSheetRefusedStart(error, plan == SdkPlanYearly && !skipTrial)
            )
        }
        return StripePaymentSheetResponse(
            setupIntentClientSecret: result.setupIntentClientSecret,
            paymentIntentClientSecret: result.paymentIntentClientSecret,
            publishableKey: result.publishableKey,
            trialDays: result.trialDays,
            subscriptionId: result.subscriptionId,
            intentType: result.intentType,
            plan: result.plan,
            amountFirstPeriodUsd: result.amountFirstPeriodUsd,
            regularPeriodUsd: result.regularPeriodUsd,
            trialEndAt: result.trialEndAt
        )
    }

    func checkoutSession(itemId: String, uiMode: String, redirectOnCompletion: String, skipTrial: Bool, storefrontCountry: String?) async throws -> StripeCheckoutSessionResponse {
        guard let api else { throw StripeBillingError.unavailable }
        let args = SdkStripeCreateCheckoutSessionArgs()
        args.itemId = itemId
        args.uiMode = uiMode
        args.redirectOnCompletion = redirectOnCompletion
        args.skipTrial = skipTrial
        args.storefrontCountry = storefrontCountry ?? ""
        let result: SdkStripeCreateCheckoutSessionResult = try await withCheckedThrowingContinuation { continuation in
            api.createStripeCheckoutSession(args, callback: StripeCheckoutSessionCallback { result, err in
                if let result, err == nil {
                    continuation.resume(returning: result)
                } else {
                    continuation.resume(throwing: StripeBillingError.failed(err))
                }
            })
        }
        if let error = result.error {
            throw StripeBillingError.refused(
                code: error.code,
                message: error.message,
                start: SdkStripeCheckoutRefusedStart(error, itemId == SdkStripeItemProYearly && !skipTrial)
            )
        }
        return StripeCheckoutSessionResponse(clientSecret: result.clientSecret, checkoutUrl: result.checkoutUrl, sessionId: result.sessionId)
    }

    func customerPortalURL() async throws -> URL {
        guard let api else { throw StripeBillingError.unavailable }
        let result: SdkStripeCreateCustomerPortalResult = try await withCheckedThrowingContinuation { continuation in
            api.stripeCreateCustomerPortal(SdkStripeCreateCustomerPortalArgs(), callback: StripeCustomerPortalCallback { result, err in
                if let result, err == nil {
                    continuation.resume(returning: result)
                } else {
                    continuation.resume(throwing: StripeBillingError.failed(err))
                }
            })
        }
        if let error = result.error {
            throw StripeBillingError.server(error.message)
        }
        guard let url = URL(string: result.url), !result.url.isEmpty else {
            throw StripeBillingError.unavailable
        }
        return url
    }

    func reportStripePurchase(_ purchaseId: StripePurchaseId, done: @escaping (StripePurchaseReport?) -> Void) {
        guard let api else {
            done(nil)
            return
        }
        let args = SdkVerifyStripeCheckoutArgs()
        switch purchaseId {
        case .session(let sessionId):
            args.sessionId = sessionId
        case .subscription(let subscriptionId):
            args.subscriptionId = subscriptionId
        }
        api.reportStripePurchase(args, callback: StripePurchaseReportCallback { result, err in
            done(Self.report(result, err: err, reportedId: purchaseId.storeId))
        })
    }

    @MainActor func ask(_ question: SdkStripeTrialQuestion) -> TrialQuestionAsking? {
        guard let api else {
            return nil
        }
        return TrialQuestionController(api: api, question: question)
    }

    /// The answer a report's callback carries: the status, the server's
    /// refusal when it names one (VerifyStorePurchaseResult.Error), and the
    /// store id the payment's attempt ends with (the invoice the answer names,
    /// else `reportedId`); nil with no answer.
    static func report(_ result: SdkVerifyStorePurchaseResult?, err: Error?, reportedId: String = "") -> StripePurchaseReport? {
        guard err == nil, let result else {
            return nil
        }
        return StripePurchaseReport(
            status: result.status,
            refusal: result.error.map {
                StripePurchaseRefusal(code: $0.code, message: $0.message, trialKey: SdkStripeTrialRefusalKey(result), trialQuestion: result.trialQuestion)
            },
            storeId: SdkPurchaseReportStoreId(result, reportedId)
        )
    }
}

// MARK: gomobile callbacks

private final class StripePricesCallback: NSObject, SdkStripePricesCallbackProtocol {
    let handler: (SdkStripePricesResult?, Error?) -> Void
    init(_ handler: @escaping (SdkStripePricesResult?, Error?) -> Void) { self.handler = handler }
    func result(_ result: SdkStripePricesResult?, err: Error?) { handler(result, err) }
}

private final class StripePaymentSheetCallback: NSObject, SdkStripePaymentSheetCallbackProtocol {
    let handler: (SdkStripePaymentSheetResult?, Error?) -> Void
    init(_ handler: @escaping (SdkStripePaymentSheetResult?, Error?) -> Void) { self.handler = handler }
    func result(_ result: SdkStripePaymentSheetResult?, err: Error?) { handler(result, err) }
}

private final class StripeCheckoutSessionCallback: NSObject, SdkStripeCreateCheckoutSessionCallbackProtocol {
    let handler: (SdkStripeCreateCheckoutSessionResult?, Error?) -> Void
    init(_ handler: @escaping (SdkStripeCreateCheckoutSessionResult?, Error?) -> Void) { self.handler = handler }
    func result(_ result: SdkStripeCreateCheckoutSessionResult?, err: Error?) { handler(result, err) }
}

private final class StripeCustomerPortalCallback: NSObject, SdkStripeCreateCustomerPortalCallbackProtocol {
    let handler: (SdkStripeCreateCustomerPortalResult?, Error?) -> Void
    init(_ handler: @escaping (SdkStripeCreateCustomerPortalResult?, Error?) -> Void) { self.handler = handler }
    func result(_ result: SdkStripeCreateCustomerPortalResult?, err: Error?) { handler(result, err) }
}

private final class StripePurchaseReportCallback: NSObject, SdkVerifyStripeCheckoutCallbackProtocol {
    let handler: (SdkVerifyStorePurchaseResult?, Error?) -> Void
    init(_ handler: @escaping (SdkVerifyStorePurchaseResult?, Error?) -> Void) { self.handler = handler }
    func result(_ result: SdkVerifyStorePurchaseResult?, err: Error?) { handler(result, err) }
}
