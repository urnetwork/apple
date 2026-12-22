import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The ur.io pay/checkout URLs and their urnetwork:// returns (direct-download macOS build).
struct StripeCheckoutLinksTests {

    // MARK: URLs

    @Test func thePaySheetURLCarriesTheSecretTheKeyThePlanAndTheReturn() {
        let sheet = StripePaymentSheetResponse(setupIntentClientSecret: "seti_1_secret_abc", publishableKey: "pk_test_9")
        let url = StripeCheckoutLinks.paySheetURL(sheet: sheet, plan: "yearly", language: "")
        #expect(url?.absoluteString
            == "https://ur.io/app/pay-sheet?cs=seti_1_secret_abc&pk=pk_test_9&plan=yearly&return=urnetwork%3A%2F%2Fpay%2Fdone")
    }

    @Test func thePaySheetURLCarriesTheTrialsFirstChargeItsDateAndTheLanguage() {
        // the server's answer for the yearly trial: the page says above the
        // form what the card is charged and when (it said nothing before)
        let sheet = StripePaymentSheetResponse(
            setupIntentClientSecret: "seti_1_secret_abc",
            publishableKey: "pk_test_9",
            trialDays: 14,
            intentType: SdkStripeIntentTypeSetup,
            plan: "yearly",
            amountFirstPeriodUsd: 29.99,
            regularPeriodUsd: 39.99,
            trialEndAt: "2026-12-14T03:12:45Z"
        )
        let url = StripeCheckoutLinks.paySheetURL(sheet: sheet, plan: "yearly", language: "pt-BR")
        #expect(url?.absoluteString
            == "https://ur.io/app/pay-sheet?cs=seti_1_secret_abc&pk=pk_test_9&plan=yearly&amount=29.99&regular=39.99"
            + "&trial_end=2026-12-14T03%3A12%3A45Z&return=urnetwork%3A%2F%2Fpay%2Fdone&lang=pt")
    }

    @Test func thePaySheetURLCarriesTheMonthlyChargeAndNoDate() {
        let sheet = StripePaymentSheetResponse(
            paymentIntentClientSecret: "pi_2_secret_def",
            publishableKey: "pk_test_9",
            intentType: SdkStripeIntentTypePayment,
            plan: "monthly",
            amountFirstPeriodUsd: 5,
            regularPeriodUsd: 5
        )
        let url = StripeCheckoutLinks.paySheetURL(sheet: sheet, plan: "monthly", language: "de")
        #expect(url.map(StripeCheckoutLinks.queryParameters)
            == ["cs": "pi_2_secret_def", "pk": "pk_test_9", "plan": "monthly", "amount": "5", "regular": "5",
                "return": "urnetwork://pay/done", "lang": "de"])
    }

    @Test func theEmbeddedCheckoutURLCarriesTheSecretTheRedirectAndTheOnCompleteHandBack() {
        let url = StripeCheckoutLinks.embeddedCheckoutURL(clientSecret: "cs_test_a1_secret_z9")
        // redirect_on_completion=never: the bridge hands back from Stripe's onComplete
        #expect(url?.absoluteString
            == "https://ur.io/checkout?client_secret=cs_test_a1_secret_z9&redirect_link=urnetwork%3A%2F%2Fcheckout&redirect_on_completion=never")
    }

    @Test func queryValuesArePercentEncodedBeyondTheUnreservedSet() {
        #expect(StripeCheckoutLinks.escape("a b&c=d/e?f#g+h%i") == "a%20b%26c%3Dd%2Fe%3Ff%23g%2Bh%25i")
        #expect(StripeCheckoutLinks.escape("AZaz09-_.~") == "AZaz09-_.~")
        #expect(StripeCheckoutLinks.escape("é") == "%C3%A9")
        // an encoded secret round-trips through the page's URLSearchParams
        let sheet = StripePaymentSheetResponse(paymentIntentClientSecret: "s&x=1", publishableKey: "pk")
        let url = StripeCheckoutLinks.paySheetURL(sheet: sheet, plan: "monthly", language: "")!
        #expect(StripeCheckoutLinks.queryParameters(url) == ["cs": "s&x=1", "pk": "pk", "plan": "monthly", "return": "urnetwork://pay/done"])
    }

    @Test func aMissingSecretOrKeyBuildsNoURL() {
        let noSecret = StripePaymentSheetResponse(publishableKey: "pk")
        let noKey = StripePaymentSheetResponse(setupIntentClientSecret: "cs")
        #expect(StripeCheckoutLinks.paySheetURL(sheet: noSecret, plan: "yearly", language: "") == nil)
        #expect(StripeCheckoutLinks.paySheetURL(sheet: noKey, plan: "yearly", language: "") == nil)
        #expect(StripeCheckoutLinks.embeddedCheckoutURL(clientSecret: "") == nil)
    }

    @Test func thePlanMapsToTheServersItemAndName() {
        #expect(StripeCheckoutLinks.itemId(for: .yearly) == "pro_yearly")
        #expect(StripeCheckoutLinks.itemId(for: .monthly) == "pro_monthly")
        #expect(StripeCheckoutLinks.planName(for: .yearly) == "yearly")
        #expect(StripeCheckoutLinks.planName(for: .monthly) == "monthly")
    }

    @Test func theSetupIntentWinsOverThePaymentIntent() {
        // an older server names no intent type: the SetupIntent first, as always
        let both = StripePaymentSheetResponse(setupIntentClientSecret: "seti", paymentIntentClientSecret: "pi", publishableKey: "pk")
        let payment = StripePaymentSheetResponse(paymentIntentClientSecret: "pi", publishableKey: "pk")
        #expect(StripeCheckoutLinks.paySheetURL(sheet: both, plan: "yearly", language: "").map(StripeCheckoutLinks.queryParameters)?["cs"] == "seti")
        #expect(StripeCheckoutLinks.paySheetURL(sheet: payment, plan: "monthly", language: "").map(StripeCheckoutLinks.queryParameters)?["cs"] == "pi")
    }

    // MARK: returns

    @Test func onlyTheURnetworkSchemeIsAReturn() {
        #expect(StripeCheckoutLinks.isReturnURL(URL(string: "urnetwork://pay/done")!))
        #expect(StripeCheckoutLinks.isReturnURL(URL(string: "URNETWORK://checkout?status=complete")!))
        #expect(!StripeCheckoutLinks.isReturnURL(URL(string: "https://ur.io/checkout?status=complete")!))
        #expect(!StripeCheckoutLinks.isReturnURL(URL(string: "urnetworkx://pay/done")!))
        #expect(!StripeCheckoutLinks.isReturnURL(URL(string: "javascript:alert(1)")!))
    }

    @Test func thePayReturnsParse() {
        #expect(StripeCheckoutLinks.parseReturn(URL(string: "urnetwork://pay/done")!) == .payDone)
        #expect(StripeCheckoutLinks.parseReturn(URL(string: "urnetwork://pay/done/")!) == .payDone)
        #expect(StripeCheckoutLinks.parseReturn(URL(string: "urnetwork://pay/error?errorMessage=Card%20declined")!)
            == .payError(message: "Card declined"))
        #expect(StripeCheckoutLinks.parseReturn(URL(string: "urnetwork://pay/error")!) == .payError(message: nil))
        #expect(StripeCheckoutLinks.parseReturn(URL(string: "urnetwork://pay/elsewhere")!) == nil)
    }

    @Test func theCheckoutReturnsParse() {
        #expect(StripeCheckoutLinks.parseReturn(URL(string: "urnetwork://checkout?status=complete&session_id=cs_test_1")!)
            == .checkoutComplete(sessionId: "cs_test_1"))
        #expect(StripeCheckoutLinks.parseReturn(URL(string: "urnetwork://checkout?status=complete")!)
            == .checkoutComplete(sessionId: nil))
        #expect(StripeCheckoutLinks.parseReturn(URL(string: "urnetwork://checkout?errorCode=-1&errorMessage=Your+card+was+declined.")!)
            == .checkoutFailed(code: "-1", message: "Your card was declined."))
        // status other than complete, or no status at all, is a failure (the page never leaves otherwise)
        #expect(StripeCheckoutLinks.parseReturn(URL(string: "urnetwork://checkout?status=open")!)
            == .checkoutFailed(code: nil, message: nil))
        #expect(StripeCheckoutLinks.parseReturn(URL(string: "urnetwork://checkout")!)
            == .checkoutFailed(code: nil, message: nil))
    }

    @Test func otherURnetworkLinksAreNotBillingReturns() {
        #expect(StripeCheckoutLinks.parseReturn(URL(string: "urnetwork://widgets/connect")!) == nil)
        #expect(StripeCheckoutLinks.parseReturn(URL(string: "urnetwork://onboarding/offer")!) == nil)
        #expect(StripeCheckoutLinks.parseReturn(URL(string: "https://ur.io/checkout?status=complete")!) == nil)
    }

    @Test func aReturnKnowsWhetherItConfirmed() {
        #expect(BillingDeepLink.payDone.isConfirmed)
        #expect(BillingDeepLink.checkoutComplete(sessionId: "cs").isConfirmed)
        #expect(!BillingDeepLink.payError(message: "x").isConfirmed)
        #expect(!BillingDeepLink.checkoutFailed(code: "-1", message: nil).isConfirmed)
        #expect(BillingDeepLink.checkoutFailed(code: "-1", message: "declined").errorMessage
            == "\(CheckoutRefusal.notChargedLine)\ndeclined")
        #expect(BillingDeepLink.payDone.errorMessage == nil)
    }

    // the checkout page hands a failure back with its code (SDK
    // CheckoutBridgeError*) and its English text: a code this app knows reads
    // in its own words, any other says that nothing was charged, with the
    // page's text under it
    @Test func checkoutFailuresReadInTheAppsWordsForTheCodesItKnows() {
        let english = "The page's English text."
        #expect(BillingDeepLink.checkoutFailed(code: SdkCheckoutBridgeErrorUnavailable, message: english).errorMessage
            == String(localized: "Checkout isn't available right now. Please try again later."))
        #expect(BillingDeepLink.checkoutFailed(code: SdkCheckoutBridgeErrorStripeUnavailable, message: english).errorMessage
            == String(localized: "The payment form couldn't load. Check your internet connection, then try again."))
        // the page's other failures, a code this app does not know, a page
        // before the codes, and no code
        let others: [String?] = [SdkCheckoutBridgeErrorInvalidRequest, SdkCheckoutBridgeErrorCheckout, "checkout_paused", "-1", nil]
        for code in others {
            #expect(BillingDeepLink.checkoutFailed(code: code, message: english).errorMessage
                == "\(CheckoutRefusal.notChargedLine)\n\(english)", "\(code ?? "no code")")
        }
        // as the page sends it
        #expect(BillingDeepLink(url: URL(string: "urnetwork://checkout?errorCode=stripe_unavailable&errorMessage=Could+not+load+Stripe.")!)?.errorMessage
            == String(localized: "The payment form couldn't load. Check your internet connection, then try again."))
    }

    // …/apple/app/networkTests/StripeCheckoutLinksTests.swift -> …/apple/app
    private static let appRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    @Test func theCheckoutFailureTextsAreTranslatedInEveryLocale() throws {
        let data = try Data(contentsOf: Self.appRoot.appendingPathComponent("network/Shared/Resources/Localizable.xcstrings"))
        let catalog = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: Any])
        var locales = Set<String>()
        for case let entry as [String: Any] in strings.values {
            if let localizations = entry["localizations"] as? [String: Any] {
                locales.formUnion(localizations.keys)
            }
        }
        #expect(locales.contains("zh-Hans"))
        for key in [
            "Checkout isn't available right now. Please try again later.",
            "The payment form couldn't load. Check your internet connection, then try again.",
        ] {
            let entry = try #require(strings[key] as? [String: Any], "the catalog has no \(key)")
            #expect(entry["extractionState"] as? String != "stale")
            let localizations = try #require(entry["localizations"] as? [String: Any])
            var missing: [String] = []
            for locale in locales.sorted() {
                let unit = (localizations[locale] as? [String: Any])?["stringUnit"] as? [String: Any]
                guard let value = unit?["value"] as? String, !value.isEmpty else {
                    missing.append(locale)
                    continue
                }
                if locale != "en" {
                    #expect(value != key, "\(locale) is English: \(key)")
                }
            }
            #expect(missing.isEmpty, "not translated: \(missing) in \(key)")
        }
    }

    // MARK: the pay page's message

    @Test func thePayMessageReadsAsAnObjectOrAsJSONText() {
        #expect(StripeCheckoutLinks.paySheetOutcome(message: ["type": "ur-pay", "status": "succeeded"]) == .succeeded)
        #expect(StripeCheckoutLinks.paySheetOutcome(message: #"{"type":"ur-pay","status":"complete"}"#) == .succeeded)
        #expect(StripeCheckoutLinks.paySheetOutcome(message: ["type": "ur-pay", "status": "processing"]) == .succeeded)
        #expect(StripeCheckoutLinks.paySheetOutcome(message: ["type": "ur-pay", "status": "ok"]) == .succeeded)
        #expect(StripeCheckoutLinks.paySheetOutcome(message: ["type": "ur-pay", "status": "cancelled"]) == .cancelled)
        #expect(StripeCheckoutLinks.paySheetOutcome(message: ["type": "ur-pay", "status": "canceled"]) == .cancelled)
        #expect(StripeCheckoutLinks.paySheetOutcome(message: ["type": "ur-pay", "status": "failed", "message": "Card declined"])
            == .failed(message: "Card declined"))
        #expect(StripeCheckoutLinks.paySheetOutcome(message: ["type": "ur-pay", "status": "error"]) == .failed(message: nil))
    }

    @Test func otherMessagesAreIgnored() {
        #expect(StripeCheckoutLinks.paySheetOutcome(message: ["type": "stripe", "status": "succeeded"]) == nil)
        #expect(StripeCheckoutLinks.paySheetOutcome(message: ["status": "succeeded"]) == nil)
        #expect(StripeCheckoutLinks.paySheetOutcome(message: "not json") == nil)
        #expect(StripeCheckoutLinks.paySheetOutcome(message: 42) == nil)
    }

    // MARK: navigation

    private static let payPage = "https://ur.io"

    @Test func theWebViewHandsBackReturnsOpensNewWindowsInTheBrowserAndLoadsTheRest() {
        #expect(StripeCheckoutLinks.navigation(for: URL(string: "urnetwork://pay/done")!, targetsNewWindow: false, document: Self.payPage)
            == .handBack(.payDone))
        // a return is never a real navigation, even when it targets a new window
        #expect(StripeCheckoutLinks.navigation(for: URL(string: "urnetwork://checkout?status=complete")!, targetsNewWindow: true, document: Self.payPage)
            == .handBack(.checkoutComplete(sessionId: nil)))
        // an unreadable return still never loads
        #expect(StripeCheckoutLinks.navigation(for: URL(string: "urnetwork://pay/elsewhere")!, targetsNewWindow: false, document: Self.payPage)
            == .handBack(.checkoutFailed(code: nil, message: nil)))
        #expect(StripeCheckoutLinks.navigation(for: URL(string: "https://stripe.com/legal")!, targetsNewWindow: true)
            == .openInBrowser)
        #expect(StripeCheckoutLinks.navigation(for: URL(string: "https://js.stripe.com/v3/")!, targetsNewWindow: false)
            == .load)
    }

    /// A return counts only from the pay pages' own top document: never from
    /// a frame on the page (its document is ""), a bank's page, or any other
    /// page the web view reached (sdk pay_web_view.go).
    @Test func aReturnFromAnyOtherDocumentIsRefused() {
        for document in ["", "https://js.stripe.com", "https://acs.bank.example", "https://ur.io.attacker.example", "http://ur.io", "https://ur.io:8443"] {
            for targetsNewWindow in [false, true] {
                #expect(StripeCheckoutLinks.navigation(for: URL(string: "urnetwork://pay/done")!, targetsNewWindow: targetsNewWindow, document: document)
                    == .refuse, "\(document)")
            }
        }
    }

    /// A link the user follows off the pay pages opens in the browser; a
    /// payment step's own pages keep loading; no other scheme loads.
    @Test func theWebViewLoadsOnlyThePayFlow() {
        #expect(StripeCheckoutLinks.navigation(for: URL(string: "https://attacker.example/")!, targetsNewWindow: false, linkActivated: true, document: Self.payPage)
            == .openInBrowser)
        #expect(StripeCheckoutLinks.navigation(for: URL(string: "https://bank.example/authorize")!, targetsNewWindow: false, linkActivated: false, document: Self.payPage)
            == .load)
        #expect(StripeCheckoutLinks.navigation(for: URL(string: "https://bank.example/approve")!, targetsNewWindow: false, linkActivated: true, document: "https://bank.example")
            == .load)
        // a frame's own link stays in the frame
        #expect(StripeCheckoutLinks.navigation(for: Self.bank, targetsNewWindow: false, linkActivated: true, fromSubframe: true, targetsMainFrame: false)
            == .load)
        for url in ["file:///etc/hosts", "data:text/html,x", "bankid:///?autostarttoken=x", "http://acs.bank.example/otp"] {
            #expect(StripeCheckoutLinks.navigation(for: URL(string: url)!, targetsNewWindow: false, linkActivated: false, document: Self.payPage)
                == .refuse, "\(url)")
        }
        // a window on another app's scheme opens nowhere
        #expect(StripeCheckoutLinks.navigation(for: URL(string: "bankid:///?autostarttoken=x")!, targetsNewWindow: true, linkActivated: false, fromSubframe: true)
            == .refuse)
    }

    /// A `urpay` message counts only from the top document on the pay
    /// pages' origin.
    @Test func thePayMessageCountsOnlyFromThePayPagesTopDocument() {
        #expect(StripeCheckoutLinks.origin(protocol: "https", host: "ur.io", port: 0) == "https://ur.io")
        #expect(StripeCheckoutLinks.origin(protocol: "https", host: "ur.io", port: 8443) == "https://ur.io:8443")
        #expect(StripeCheckoutLinks.origin(protocol: "", host: "", port: 0) == "")
        #expect(StripeCheckoutLinks.payMessageCounts(isMainFrame: true, origin: "https://ur.io"))
        #expect(!StripeCheckoutLinks.payMessageCounts(isMainFrame: false, origin: "https://ur.io"))
        for origin in ["", "https://js.stripe.com", "https://acs.bank.example", "http://ur.io", "https://ur.io:8443", "https://ur.io.attacker.example"] {
            #expect(!StripeCheckoutLinks.payMessageCounts(isMainFrame: true, origin: origin), "\(origin)")
        }
    }

    // MARK: a 3D Secure challenge's window

    private static let challenge = URL(string: "https://hooks.stripe.com/3d_secure_2/challenge")!
    private static let bank = URL(string: "https://acs.bank.example/challenge")!

    /// A window Stripe's frames, or the bank page inside them, open by script
    /// or post a form to (fromSubframe, not a link) opens in the app: in the
    /// browser it could not answer the frame that opened it. On https, or
    /// blank before it is navigated or posted to.
    @Test func aChallengesWindowFromStripesFramesOpensInTheApp() {
        for url in [Self.challenge, Self.bank, URL(string: "about:blank")!] {
            #expect(StripeCheckoutLinks.newWindow(for: url, linkActivated: false, fromSubframe: true) == .challengeWindow, "\(url)")
        }
        // window.open() with no URL
        #expect(StripeCheckoutLinks.newWindow(for: nil, linkActivated: false, fromSubframe: true) == .challengeWindow)
    }

    /// Nothing else gets a window in the app: a link (Stripe's terms and
    /// privacy) and anything the checkout page itself opens go to the browser
    /// as before, a challenge window only ever opens on https or blank, and a
    /// urnetwork:// return never opens anything.
    @Test func noOtherWindowOpensInTheApp() {
        // links, from anywhere
        #expect(StripeCheckoutLinks.newWindow(for: URL(string: "https://stripe.com/legal")!, linkActivated: true, fromSubframe: true) == .browser)
        #expect(StripeCheckoutLinks.newWindow(for: URL(string: "https://ur.io/terms")!, linkActivated: true, fromSubframe: false) == .browser)
        // the page's own windows
        #expect(StripeCheckoutLinks.newWindow(for: Self.challenge, linkActivated: false, fromSubframe: false) == .browser)
        #expect(StripeCheckoutLinks.newWindow(for: nil, linkActivated: false, fromSubframe: false) == .nothing)
        // not https or blank
        #expect(StripeCheckoutLinks.newWindow(for: URL(string: "http://acs.bank.example/challenge")!, linkActivated: false, fromSubframe: true) == .browser)
        #expect(StripeCheckoutLinks.newWindow(for: URL(string: "bankid:///?autostarttoken=x")!, linkActivated: false, fromSubframe: true) == .nothing)
        #expect(StripeCheckoutLinks.newWindow(for: URL(string: "javascript:void(0)")!, linkActivated: false, fromSubframe: true) == .nothing)
        #expect(StripeCheckoutLinks.newWindow(for: URL(string: "about:srcdoc")!, linkActivated: false, fromSubframe: true) == .nothing)
        #expect(StripeCheckoutLinks.newWindow(for: URL(string: "mailto:support@ur.io")!, linkActivated: true, fromSubframe: false) == .browser)
        // returns
        for (linkActivated, fromSubframe) in [(false, true), (true, false), (false, false)] {
            #expect(StripeCheckoutLinks.newWindow(for: URL(string: "urnetwork://pay/done")!, linkActivated: linkActivated, fromSubframe: fromSubframe) == .nothing)
        }
    }

    /// A form posted to a new window (a 3D Secure 1 style challenge) asks the
    /// navigation policy first: it must load, so WebKit goes on to ask for the
    /// window, where the posted form arrives whole. A link there still goes
    /// to the browser.
    @Test func aChallengesNewWindowNavigationGoesOnToItsWindow() {
        #expect(StripeCheckoutLinks.navigation(for: Self.bank, targetsNewWindow: true, linkActivated: false, fromSubframe: true) == .load)
        #expect(StripeCheckoutLinks.navigation(for: Self.bank, targetsNewWindow: true, linkActivated: true, fromSubframe: true) == .openInBrowser)
        #expect(StripeCheckoutLinks.navigation(for: Self.bank, targetsNewWindow: true, linkActivated: false, fromSubframe: false) == .openInBrowser)
        // a navigation in place is untouched
        #expect(StripeCheckoutLinks.navigation(for: Self.bank, targetsNewWindow: false, linkActivated: false, fromSubframe: true) == .load)
    }

    /// Inside a challenge window only https pages and blank or srcdoc frames
    /// load: no return, no plain http, no other scheme (no app launches).
    @Test func aChallengeWindowLoadsOnlyHttpsPages() {
        for url in ["https://hooks.stripe.com/3d_secure_2/challenge", "https://acs.bank.example/otp", "about:blank", "about:srcdoc", "ABOUT:BLANK"] {
            #expect(StripeCheckoutLinks.challengeWindowLoads(URL(string: url)!), "\(url)")
        }
        for url in ["urnetwork://pay/done", "urnetwork://checkout?status=complete", "http://acs.bank.example/otp", "bankid:///?autostarttoken=x", "file:///etc/hosts", "javascript:alert(1)", "data:text/html,x", "about:config"] {
            #expect(!StripeCheckoutLinks.challengeWindowLoads(URL(string: url)!), "\(url)")
        }
    }
}
