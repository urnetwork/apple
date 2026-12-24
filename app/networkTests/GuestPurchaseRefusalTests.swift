//
//  GuestPurchaseRefusalTests.swift
//  networkTests
//
//  The server refuses a Stripe payment sheet or checkout session for a legacy
//  guest network with error.code guest_sign_in_required (server
//  refuseGuestPurchase). That refusal opens the add-sign-in sheet
//  (GuestPurchaseGate) instead of an error: a refreshed guest reads as an
//  account until the balance reports it, so the app could get this far.
//
//  Every other refusal keeps its code and message, and the purchase words
//  the code the way ur.io's payment screens do (CheckoutRefusal, as
//  paymentFailure.js): a code with a line reads that translated line alone,
//  invalid_request and start_failed the screen's own line, and any other
//  code, or none, the screen's own line with the server's words under it.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

@MainActor
struct GuestPurchaseRefusalTests {

    private static let message = "Add a sign-in to your account before buying a plan."

    @Test func theGuestCodeIsTheSignInRefusal() {
        #expect(SdkPurchaseErrorCodeGuestSignInRequired == "guest_sign_in_required")
        #expect(StripeBillingError.refused(code: "guest_sign_in_required", message: Self.message) == .guestSignInRequired)
    }

    @Test func otherRefusalsKeepTheirCodeAndMessage() {
        // an older server sends no code; codes compare exactly
        #expect(StripeBillingError.refused(code: "", message: "Unknown plan.") == .refusal(code: "", message: "Unknown plan."))
        #expect(StripeBillingError.refused(code: "GUEST_SIGN_IN_REQUIRED", message: Self.message) == .refusal(code: "GUEST_SIGN_IN_REQUIRED", message: Self.message))
        #expect(StripeBillingError.refused(code: "already_subscribed", message: "Already subscribed.") == .refusal(code: "already_subscribed", message: "Already subscribed."))
    }

    // MARK: the words for a refusal's code

    private static let screenLine = "The screen's own line."
    private static let words = "The server's own words."

    /// The codes with a line of their own, and the line's source (its English).
    private static let lines = [
        ("already_subscribed", "You already have Pro, so nothing was charged. Manage your subscription from your account."),
        ("plan_unavailable", "This plan is not available right now. Try again later."),
        ("checkout_unavailable", "Checkout isn't available right now. Please try again later."),
        // the localizations store's checkout_error_incorrect_cvc
        ("incorrect_cvc", "Your card's security code (CVC) didn't match. Check the card details and try again."),
        // the localizations store's checkout_error_card_declined
        ("card_declined", "Your card was declined when we checked it with your bank, so the free trial didn't start. Try another card."),
    ]

    @Test func aCodeWithALineReadsThatLineAlone() {
        #expect(CheckoutRefusal.message(code: "already_subscribed", words: Self.words, screenLine: Self.screenLine)
            == String(localized: "You already have Pro, so nothing was charged. Manage your subscription from your account."))
        #expect(CheckoutRefusal.message(code: "plan_unavailable", words: Self.words, screenLine: Self.screenLine)
            == String(localized: "This plan is not available right now. Try again later."))
        #expect(CheckoutRefusal.message(code: "checkout_unavailable", words: Self.words, screenLine: Self.screenLine)
            == String(localized: "Checkout isn't available right now. Please try again later."))
        #expect(CheckoutRefusal.message(code: "incorrect_cvc", words: Self.words, screenLine: Self.screenLine)
            == String(localized: "Your card's security code (CVC) didn't match. Check the card details and try again."))
        #expect(CheckoutRefusal.message(code: "card_declined", words: Self.words, screenLine: Self.screenLine)
            == String(localized: "Your card was declined when we checked it with your bank, so the free trial didn't start. Try another card."))
    }

    // MARK: a refused card

    /// The server refuses a yearly trial whose card failed its CVC check with
    /// incorrect_cvc, the sdk's PurchaseErrorCodeIncorrectCvc, and a free
    /// trial whose card its bank declined in the card check with
    /// card_declined, its PurchaseErrorCodeCardDeclined (owner 2026-11-30):
    /// the payment report's error, and a payment sheet or checkout session
    /// refused for the card. Only those codes are a refusal of the card
    /// itself, exactly as the server sends them.
    @Test func incorrectCvcAndCardDeclinedAreTheCardRefusals() {
        #expect(SdkPurchaseErrorCodeIncorrectCvc == "incorrect_cvc")
        #expect(SdkPurchaseErrorCodeCardDeclined == "card_declined")
        #expect(CheckoutRefusal.isCardRefusal("incorrect_cvc"))
        #expect(CheckoutRefusal.isCardRefusal("card_declined"))
        for code in ["", "INCORRECT_CVC", "incorrect_cvc ", "CARD_DECLINED", "card_declined ", "already_subscribed", "start_failed", "guest_sign_in_required"] {
            #expect(!CheckoutRefusal.isCardRefusal(code), "\(code)")
        }
    }

    /// Any answer to the payment report that carries an error is a refusal.
    /// A card refusal reads its own line; any other code, or none, the
    /// screen's own line with the server's words under it, as the Linux app
    /// reads it (a checkout code's line is for a start the server refused,
    /// not for a payment it took).
    @Test func aRefusedReportReadsTheCardLineElseTheScreensLineWithTheServersWords() {
        #expect(CheckoutRefusal.reportMessage(code: "incorrect_cvc", words: Self.words, screenLine: Self.screenLine)
            == String(localized: "Your card's security code (CVC) didn't match. Check the card details and try again."))
        // the trial's card check: its own line, whatever the server's words
        #expect(CheckoutRefusal.reportMessage(code: "card_declined", words: Self.words, screenLine: Self.screenLine)
            == String(localized: "Your card was declined when we checked it with your bank, so the free trial didn't start. Try another card."))
        #expect(CheckoutRefusal.reportMessage(code: "card_declined", words: "", screenLine: Self.screenLine)
            == String(localized: "Your card was declined when we checked it with your bank, so the free trial didn't start. Try another card."))
        for code in ["", "already_subscribed", "start_failed", "INCORRECT_CVC", "CARD_DECLINED"] {
            #expect(CheckoutRefusal.reportMessage(code: code, words: Self.words, screenLine: Self.screenLine)
                == "The screen's own line.\nThe server's own words.", "\(code)")
        }
        // nothing goes under the line when the server said nothing more
        #expect(CheckoutRefusal.reportMessage(code: "do_not_honor", words: "", screenLine: Self.screenLine) == Self.screenLine)
        // a trial that didn't start took no money: never the line that doesn't know
        #expect(CheckoutRefusal.reportMessage(code: "trial_used", words: Self.words, screenLine: Self.screenLine, trialKey: "checkout_error_trial_used_card")
            == "This card already had a free trial, so nothing was charged. Try again to subscribe without the free days.")
        #expect(CheckoutRefusal.reportMessage(code: "trial_used", words: Self.words, screenLine: Self.screenLine, trialKey: "checkout_error_trial_used_account")
            == "This account already had a free trial, so nothing was charged. Try again to subscribe without the free days.")
        #expect(CheckoutRefusal.reportMessage(code: "trial_needs_card", words: Self.words, screenLine: Self.screenLine) == Self.words)
        #expect(CheckoutRefusal.reportMessage(code: "trial_used", words: "", screenLine: Self.screenLine) == CheckoutRefusal.notChargedLine)
        #expect(CheckoutRefusal.reportMessage(code: "", words: Self.screenLine, screenLine: Self.screenLine) == Self.screenLine)
    }

    @Test func invalidRequestAndStartFailedReadTheScreensLineAlone() {
        // a client defect, and a start to try again
        for code in ["invalid_request", "start_failed"] {
            #expect(CheckoutRefusal.message(code: code, words: Self.words, screenLine: Self.screenLine) == Self.screenLine, "\(code)")
        }
    }

    @Test func anyOtherCodeOrNoneReadsTheScreensLineWithTheServersWords() {
        // no code from an older server, codes without a line here, and codes
        // that match one only when case is ignored
        for code in ["", "rate_limited", "item_unavailable", "offer_unavailable", "ALREADY_SUBSCRIBED", "Start_Failed"] {
            #expect(CheckoutRefusal.message(code: code, words: Self.words, screenLine: Self.screenLine)
                == "The screen's own line.\nThe server's own words.", "\(code)")
        }
        // nothing goes under the line when the server said nothing more
        #expect(CheckoutRefusal.message(code: "", words: "", screenLine: Self.screenLine) == Self.screenLine)
        #expect(CheckoutRefusal.message(code: "", words: Self.screenLine, screenLine: Self.screenLine) == Self.screenLine)
    }

    private static func catalogStrings() throws -> [String: Any] {
        let data = try Data(contentsOf: appRoot.appendingPathComponent("network/Shared/Resources/Localizable.xcstrings"))
        let catalog = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return try #require(catalog?["strings"] as? [String: Any])
    }

    private static func value(_ localizations: [String: Any], _ locale: String) -> String? {
        let unit = (localizations[locale] as? [String: Any])?["stringUnit"] as? [String: Any]
        return unit?["value"] as? String
    }

    /// The lines come from the localizations store, translated for every
    /// locale the catalog ships.
    @Test func theLinesAreTranslatedInEveryLocale() throws {
        let strings = try Self.catalogStrings()
        var locales = Set<String>()
        for case let entry as [String: Any] in strings.values {
            if let localizations = entry["localizations"] as? [String: Any] {
                locales.formUnion(localizations.keys)
            }
        }
        #expect(locales.contains("zh-Hans"))

        for (code, source) in Self.lines {
            let entry = try #require(strings[source] as? [String: Any], "the catalog has no line for \(code)")
            #expect(entry["extractionState"] as? String != "stale")
            let localizations = try #require(entry["localizations"] as? [String: Any])
            var missing: [String] = []
            for locale in locales.sorted() {
                guard let value = Self.value(localizations, locale), !value.isEmpty else {
                    missing.append(locale)
                    continue
                }
                if locale != "en" {
                    #expect(value != source, "\(code): \(locale) is English")
                }
            }
            #expect(missing.isEmpty, "\(code) is not translated: \(missing)")
        }
    }

    @Test func theRefusalMarksTheNetworkAGuest() {
        let viewModel = SubscriptionBalanceViewModel(
            urApiService: MockUrApiService(),
            refreshJwt: {},
            balanceController: FakeSubscriptionBalanceController()
        )
        // a refreshed guest: no claim, and the balance has not said so yet.
        // The refusal comes from a Stripe or crypto checkout, which may open
        // before the guest status is known
        let entry = {
            GuestAccount.purchaseEntry(
                isGuest: GuestAccount.isGuest(guestModeClaim: false, serverGuest: viewModel.isGuest),
                guestCanPay: viewModel.guestCanPay
            )
        }
        #expect(entry() == .checkout)

        viewModel.serverRefusedGuestPurchase()

        #expect(viewModel.isGuest)
        #expect(entry() == .addSignInMethod)
    }

    // …/apple/app/networkTests/GuestPurchaseRefusalTests.swift -> …/apple/app
    private static let appRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: appRoot.appendingPathComponent(path), encoding: .utf8)
    }

    /// The refusal reaches the gates: MainView marks the network a guest (the
    /// upgrade sheet and the offer sheet are behind GuestPurchaseGate), and the
    /// intro, which sells a plan without a gate, opens the upgrade sheet.
    @Test func theRefusalReachesTheGates() throws {
        let client = try Self.source("network/Shared/Billing/StripeBillingClient.swift")
        #expect(client.components(separatedBy: "throw StripeBillingError.refused(code: error.code, message: error.message)").count - 1 == 2)

        let main = try Self.source("network/Main/MainView.swift")
        let mainChange = try #require(main.range(of: ".onChange(of: stripeSubscriptionStore.guestSignInRequiredSequence)"))
        #expect(main.range(of: "subscriptionBalanceViewModel.serverRefusedGuestPurchase()", range: mainChange.upperBound..<main.endIndex) != nil)

        let intro = try Self.source("network/Shared/Views/Introduction/IntroductionView.swift")
        let introChange = try #require(intro.range(of: ".onChange(of: stripeSubscriptionStore.guestSignInRequiredSequence)"))
        #expect(intro.range(of: "openGuestConversion()", range: introChange.upperBound..<intro.endIndex) != nil)
    }
}
