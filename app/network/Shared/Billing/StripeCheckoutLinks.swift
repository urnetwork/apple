//
//  StripeCheckoutLinks.swift
//  URnetwork
//
//  The ur.io pages the direct-download build's Stripe purchase runs through,
//  and the urnetwork:// URLs they hand control back with. Pure functions, so
//  the query encoding, the return parsing and the web view's navigation
//  decisions are unit tested. Mirrors linux/app/src/UpgradeSheet.cpp and
//  windows/app/src/App/BalanceSheets.cpp.
//
//  The pay page (mmm/ur.io /app/pay-sheet) mounts Stripe's Payment Element
//  for the payment sheet's client secret, confirms the intent, and hands
//  control back by navigating to the return url (success) or posting
//  {type: "ur-pay", status} to the `urpay` script message handler. Above the
//  form it says what the card is charged and, for the trial, on which date,
//  from what its url carries; the url is the SDK's (SdkBuildPaySheetUrl,
//  which windows and linux open too), built from the payment sheet's answer.
//
//  The bridge page (mmm/ur.io /checkout) mounts Stripe's Embedded Checkout
//  for the session's client_secret — the card form stays in Stripe's iframe,
//  no card data ever touches the app — and hands control back by navigating
//  to the redirect_link:
//    done:  urnetwork://checkout?status=complete&session_id=cs_...
//    error: urnetwork://checkout?errorCode=<code>&errorMessage=...
//  The error's code is one of the SDK's CheckoutBridgeError* (-1 from pages
//  before the codes): the app shows its own words for a code it knows and
//  the page's English text for any other.
//  The session is redirect_on_completion "never", and the url says so, so the
//  done hand-back comes from Stripe's onComplete on the page, in place, not
//  from a redirect through the server's return_url (the SDK's
//  BuildInlineCheckoutBridgeUrl builds the same url for windows and linux).
//

import Foundation
import URnetworkSdk

/// A urnetwork:// URL the Stripe purchase pages hand control back with.
enum BillingDeepLink: Equatable {
    /// The pay sheet confirmed the intent (`urnetwork://pay/done`).
    case payDone
    /// The pay sheet failed (`urnetwork://pay/error?errorMessage=`, synthesized from its message).
    case payError(message: String?)
    /// Embedded or hosted checkout completed (`urnetwork://checkout?status=complete&session_id=`).
    case checkoutComplete(sessionId: String?)
    /// Embedded checkout failed (`urnetwork://checkout?errorCode=&errorMessage=`).
    case checkoutFailed(code: String?, message: String?)

    init?(url: URL) {
        guard let link = StripeCheckoutLinks.parseReturn(url) else {
            return nil
        }
        self = link
    }

    /// The purchase went through on Stripe's side: the store reports it to
    /// the server, and the caller starts the confirmation poll.
    var isConfirmed: Bool {
        switch self {
        case .payDone, .checkoutComplete:
            return true
        case .payError, .checkoutFailed:
            return false
        }
    }

    /// What the sheet says about the failure: this app's words for a code of
    /// the embedded checkout it knows, else whether money moved (owner
    /// 2026-12-22) with the page's own text under it. The checkout page fails
    /// only before its form is up: nothing was charged. The pay page's form
    /// was up, and a return that names no failure could not be read: the app
    /// cannot know.
    var errorMessage: String? {
        switch self {
        case .payDone, .checkoutComplete:
            return nil
        case .payError(let message):
            return CheckoutRefusal.lineWithWords(CheckoutRefusal.outcomeUnknownLine, message ?? "")
        case .checkoutFailed(let code, let message):
            if let line = StripeCheckoutLinks.checkoutErrorText(code: code) {
                return line
            }
            let named = !(code ?? "").isEmpty || !(message ?? "").isEmpty
            return CheckoutRefusal.lineWithWords(
                named ? CheckoutRefusal.notChargedLine : CheckoutRefusal.outcomeUnknownLine,
                message ?? ""
            )
        }
    }
}

/// What the pay page said through the `urpay` message handler.
enum StripePaySheetOutcome: Equatable {
    case succeeded
    case cancelled
    case failed(message: String?)
}

/// What the web view does with a navigation the checkout page starts, by the
/// sdk's pay web view rules (SdkPayWebViewNavigationFor, sdk pay_web_view.go).
enum StripeCheckoutNavigation: Equatable {
    /// A urnetwork:// return from the pay pages' own document: never a real
    /// navigation, the page is handing control back.
    case handBack(BillingDeepLink)
    /// A target=_blank link (Stripe's terms/privacy), or a link the user
    /// followed off the pay pages: the default browser.
    case openInBrowser
    /// The pay pages, Stripe, and a payment step's own pages load in the web
    /// view (a new window a 3D Secure challenge asks for goes on to the
    /// window it opens, newWindow).
    case load
    /// Cancelled and opened nowhere: a return from any other document, and
    /// any scheme but https (file, data, javascript, another app's link).
    case refuse
}

/// Where a new window the checkout page asks for opens.
enum StripeCheckoutNewWindow: Equatable {
    /// A small window in the app: one that Stripe's frames, or the bank page
    /// Stripe's challenge frame shows, open by script or post a form to, as a
    /// 3D Secure challenge can. In the default browser it could not answer
    /// the page that opened it, and a posted form would arrive empty.
    case challengeWindow
    /// The default browser: a link (Stripe's terms and privacy), or a window
    /// the checkout page itself opens.
    case browser
    /// Nothing opens: a urnetwork:// return, or a URL no browser takes.
    case nothing
}

enum StripeCheckoutLinks {

    static let paySheetPage = "https://ur.io/app/pay-sheet"
    static let checkoutPage = "https://ur.io/checkout"
    static let payReturn = "urnetwork://pay/done"
    static let checkoutRedirect = "urnetwork://checkout"
    static let returnScheme = "urnetwork"
    /// The script message handler the pay page posts to (`window.webkit.messageHandlers.urpay`).
    static let payMessageHandler = "urpay"
    static let payMessageType = "ur-pay"

    // MARK: URLs

    /// The inline pay sheet for the server's answer, built by the SDK
    /// (SdkBuildPaySheetUrl): `https://ur.io/app/pay-sheet?cs=&pk=&plan=` with
    /// the first charge (`amount`), the regular price (`regular`), a trial's
    /// first charge date (`trial_end`), `return=urnetwork://pay/done` and the
    /// app's language (`lang`), so the page says above the form what the card
    /// is charged and when. Each is left out when the answer does not name
    /// it, and `lang` when `language` is "". nil when the answer has no
    /// secret or no publishable key.
    static func paySheetURL(sheet: StripePaymentSheetResponse, plan: String, language: String) -> URL? {
        let result = SdkStripePaymentSheetResult()
        result.setupIntentClientSecret = sheet.setupIntentClientSecret
        result.paymentIntentClientSecret = sheet.paymentIntentClientSecret
        result.intentType = sheet.intentType
        result.publishableKey = sheet.publishableKey
        result.plan = sheet.plan
        result.amountFirstPeriodUsd = sheet.amountFirstPeriodUsd
        result.regularPeriodUsd = sheet.regularPeriodUsd
        result.trialDays = sheet.trialDays
        result.trialEndAt = sheet.trialEndAt
        let url = SdkBuildPaySheetUrl(result, plan, language)
        guard !url.isEmpty else {
            return nil
        }
        return URL(string: url)
    }

    /// The language the app's strings are in ("de", "pt-BR"), for the pay
    /// page to match; "" when the bundle names none.
    static func appLanguage() -> String {
        Bundle.main.preferredLocalizations.first ?? ""
    }

    /// The embedded checkout bridge for a redirect_on_completion "never" session:
    /// `https://ur.io/checkout?client_secret=&redirect_link=urnetwork://checkout&redirect_on_completion=never`.
    /// Without the flag the page would wait for a return_url redirect that a
    /// "never" session never makes.
    static func embeddedCheckoutURL(clientSecret: String) -> URL? {
        guard !clientSecret.isEmpty else {
            return nil
        }
        let query = [
            ("client_secret", clientSecret),
            ("redirect_link", checkoutRedirect),
            ("redirect_on_completion", SdkStripeRedirectOnCompletionNever),
        ]
        return URL(string: checkoutPage + "?" + encodeQuery(query))
    }

    /// Percent-encodes everything but the unreserved characters, like the
    /// desktop apps (g_uri_escape_string / WinRT Uri::EscapeComponent), so a
    /// secret or a scheme URL survives whatever the page's router does with it.
    static func encodeQuery(_ items: [(String, String)]) -> String {
        items.map { "\(escape($0.0))=\(escape($0.1))" }.joined(separator: "&")
    }

    static func escape(_ value: String) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")
        return value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }

    // MARK: plans

    /// The checkout item a plan buys (StripeItemPro* on the server).
    static func itemId(for plan: PaymentOption) -> String {
        plan == .monthly ? SdkStripeItemProMonthly : SdkStripeItemProYearly
    }

    /// The plan as the pay sheet endpoint and the purchase events name it.
    static func planName(for plan: PaymentOption) -> String {
        plan == .monthly ? SdkPlanMonthly : SdkPlanYearly
    }


    // MARK: returns

    /// The URL is one of ours (the `urnetwork` scheme), whatever it says.
    static func isReturnURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == returnScheme
    }

    /// The return a urnetwork:// URL carries, or nil when it is not a billing
    /// return (widget and onboarding links have their own parsers).
    static func parseReturn(_ url: URL) -> BillingDeepLink? {
        guard isReturnURL(url), let host = url.host?.lowercased() else {
            return nil
        }
        let params = queryParameters(url)
        switch host {
        case "pay":
            switch url.path {
            case "/done", "/done/":
                return .payDone
            case "/error", "/error/":
                return .payError(message: nonEmpty(params["errorMessage"]))
            default:
                return nil
            }
        case "checkout":
            if params["status"] == "complete" {
                return .checkoutComplete(sessionId: nonEmpty(params["session_id"]))
            }
            return .checkoutFailed(code: nonEmpty(params["errorCode"]), message: nonEmpty(params["errorMessage"]))
        default:
            return nil
        }
    }

    /// The query's parameters, percent-decoded, `+` read as a space (the
    /// bridge page builds the redirect with URLSearchParams).
    static func queryParameters(_ url: URL) -> [String: String] {
        var out: [String: String] = [:]
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            return out
        }
        for item in items where out[item.name] == nil {
            out[item.name] = item.value?.replacingOccurrences(of: "+", with: " ") ?? ""
        }
        return out
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else {
            return nil
        }
        return value
    }

    /// This app's words for the checkout page's code for a failure (SDK
    /// CheckoutBridgeError*), nil for any other: the page's invalid_request
    /// and checkout_error, whose text says what, and the -1 of pages before
    /// the codes.
    static func checkoutErrorText(code: String?) -> String? {
        guard let code else {
            return nil
        }
        switch code {
        case SdkCheckoutBridgeErrorUnavailable:
            return String(localized: "Checkout isn't available right now. Please try again later.")
        case SdkCheckoutBridgeErrorStripeUnavailable:
            return String(localized: "The payment form couldn't load. Check your internet connection, then try again.")
        default:
            return nil
        }
    }

    // MARK: the pay page's message

    /// The origin a frame's WebKit security origin names, the way the sdk
    /// reads one: `https://ur.io`, with `:port` when it is not the scheme's
    /// own (0); "" for a frame with none (a blank or opaque page).
    static func origin(protocol scheme: String, host: String, port: Int) -> String {
        guard !scheme.isEmpty, !host.isEmpty else {
            return ""
        }
        return port == 0 ? "\(scheme)://\(host)" : "\(scheme)://\(host):\(port)"
    }

    /// A `urpay` message counts only from the checkout page's top document on
    /// the pay pages' origin (SdkIsPayWebViewMessageSource), checked for each
    /// message: the handler is reachable from every frame, so a frame on the
    /// page (Stripe's, a bank's 3D Secure frame) or another page the web view
    /// reached could post to it.
    static func payMessageCounts(isMainFrame: Bool, origin: String) -> Bool {
        isMainFrame && SdkIsPayWebViewMessageSource(origin)
    }

    /// The outcome a `{type: "ur-pay", status}` message carries. The body is the
    /// script message's body: the object itself, or its JSON text (the desktop
    /// bridges stringify it). Anything else, or another message type, is nil.
    static func paySheetOutcome(message body: Any) -> StripePaySheetOutcome? {
        var object: [String: Any]?
        if let dictionary = body as? [String: Any] {
            object = dictionary
        } else if let text = body as? String, let data = text.data(using: .utf8) {
            object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }
        guard let object, object["type"] as? String == payMessageType else {
            return nil
        }
        let status = (object["status"] as? String ?? "").lowercased()
        switch status {
        case "succeeded", "complete", "processing", "ok":
            return .succeeded
        case "cancelled", "canceled":
            return .cancelled
        default:
            return .failed(message: nonEmpty(object["message"] as? String))
        }
    }

    // MARK: navigation

    /// What to do with a navigation the checkout page starts. `targetsNewWindow`
    /// is a navigation with no target frame (target=_blank / window.open);
    /// `linkActivated` and `fromSubframe` say who asked (newWindow);
    /// `targetsMainFrame` is a navigation of the top document. `document` is
    /// the origin of the frame that started it when that is the top
    /// document (origin(protocol:host:port:)), else "". The sdk decides
    /// (SdkPayWebViewNavigationFor): a return hands back only from the pay
    /// pages' own document, the pay pages and Stripe load, a link the user
    /// follows off them opens in the browser, a payment step's redirects and
    /// a frame's own navigations keep loading, and no other scheme loads.
    static func navigation(for url: URL, targetsNewWindow: Bool, linkActivated: Bool = true, fromSubframe: Bool = false, targetsMainFrame: Bool = true, document: String = "") -> StripeCheckoutNavigation {
        if isReturnURL(url) {
            // a return never loads: from the pay pages' document it hands
            // back (one we cannot read too, the scheme is ours), from
            // anywhere else it is refused
            guard SdkPayWebViewNavigationFor(url.absoluteString, document, false) == SdkPayWebViewNavigationHandBack else {
                return .refuse
            }
            return .handBack(parseReturn(url) ?? .checkoutFailed(code: nil, message: nil))
        }
        if targetsNewWindow {
            // a challenge's window goes on to the web view's window request
            // (a form posted to a new window asks here first), which opens it
            switch newWindow(for: url, linkActivated: linkActivated, fromSubframe: fromSubframe) {
            case .challengeWindow:
                return .load
            case .browser:
                return .openInBrowser
            case .nothing:
                return .refuse
            }
        }
        // a link the user followed in, or into, the top document
        switch SdkPayWebViewNavigationFor(url.absoluteString, document, linkActivated && targetsMainFrame) {
        case SdkPayWebViewNavigationLoad:
            return .load
        case SdkPayWebViewNavigationSystemBrowser:
            return .openInBrowser
        default:
            return .refuse
        }
    }

    /// The default browser takes only a web or mail link from the checkout
    /// pages (SdkIsPayWebViewSystemBrowserUri), never another scheme a page
    /// names.
    static func browserTakes(_ url: URL) -> Bool {
        SdkIsPayWebViewSystemBrowserUri(url.absoluteString)
    }

    // MARK: new windows

    /// Where a new window opens. `linkActivated` is a click on a link
    /// (target=_blank), as opposed to a script (window.open) or a form posted
    /// to a new window. `fromSubframe` is a request from a frame inside the
    /// checkout page: on the pay page and the checkout bridge those are only
    /// Stripe's frames (the card form, its 3D Secure challenge) and the bank
    /// pages the challenge frame shows, so no other site gets a window in the
    /// app. A link still opens in the browser, and so does anything the page
    /// itself opens.
    static func newWindow(for url: URL?, linkActivated: Bool, fromSubframe: Bool) -> StripeCheckoutNewWindow {
        if let url, isReturnURL(url) {
            return .nothing
        }
        if fromSubframe && !linkActivated && challengeWindowOpens(url) {
            return .challengeWindow
        }
        guard let scheme = url?.scheme?.lowercased(), ["https", "http", "mailto"].contains(scheme) else {
            return .nothing
        }
        return .browser
    }

    /// What a challenge window may open on: an https page, or the blank page
    /// a script opens before it navigates or posts a form to it.
    static func challengeWindowOpens(_ url: URL?) -> Bool {
        guard let url, !url.absoluteString.isEmpty else {
            // window.open() with no URL: about:blank
            return true
        }
        switch url.scheme?.lowercased() {
        case "https":
            return true
        case "about":
            return url.absoluteString.lowercased() == "about:blank"
        default:
            return false
        }
    }

    /// What loads inside a challenge window: https pages, and blank or srcdoc
    /// frames. Nothing else does: no urnetwork:// return (the checkout page
    /// hands back, not its challenge), no plain http, and no other scheme, so
    /// a page there cannot launch an app.
    static func challengeWindowLoads(_ url: URL) -> Bool {
        switch url.scheme?.lowercased() {
        case "https":
            return true
        case "about":
            return ["about:blank", "about:srcdoc"].contains(url.absoluteString.lowercased())
        default:
            return false
        }
    }
}
