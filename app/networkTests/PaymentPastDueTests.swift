//
//  PaymentPastDueTests.swift
//  networkTests
//
//  The payment failed notice for a payment that did not go through (support
//  review 2026-10-26: Stripe failed renewals; owner 2026-11-30: a free
//  trial's failed first charge, Retry payment and Pay with crypto). It shows
//  exactly while the sdk's subscription state carries the balance's
//  payment_past_due, in the words of the sdk's key. "Retry payment" opens the
//  invoice page the server names, and "Update payment method" opens ur.io's
//  Manage Subscription signed in with a one-time code, or without one when no
//  code could be made, never the wire's update_payment_url. Both plan cards
//  show it, and the trial's status line, in every build, and its copy is in
//  the string catalog in every language. An App Store build has none of its
//  actions: it says that the plan is billed somewhere else.
//
//  No network and no device: gomobile values, the sdk's own rule
//  (SubscriptionStateFor), a fake api service, and the Swift sources and the
//  generated string catalog.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Makes `authCode` for every code request, or fails each one when nil.
private final class AuthCodeUrApiService: MockUrApiService {
    let authCode: String?
    private(set) var codeRequestCount = 0

    init(authCode: String?) {
        self.authCode = authCode
    }

    override func createAuthCode() async throws -> SdkAuthCodeCreateResult {
        codeRequestCount += 1
        guard let authCode else {
            throw URLError(.notConnectedToInternet)
        }
        let result = SdkAuthCodeCreateResult()
        result.authCode = authCode
        return result
    }
}

/// The sdk's rule over the last balance, with no details read yet: the
/// tracker's state as the balance alone makes it. Plans no reminder.
@MainActor
private final class BalanceSubscriptionState: SubscriptionStateTracking {
    var onChange: (() -> Void)?
    private let cryptoPaySupported: Bool
    private var balance: SdkSubscriptionBalanceResult?

    init(cryptoPaySupported: Bool) {
        self.cryptoPaySupported = cryptoPaySupported
    }

    var state: SubscriptionState {
        SubscriptionState(SdkSubscriptionStateFor(balance, nil, cryptoPaySupported, Int64(Date().timeIntervalSince1970 * 1000)))
    }

    func updateBalance(_ balance: SdkSubscriptionBalanceResult) {
        self.balance = balance
    }

    func refresh() {}

    func closeOtherPlanNotice() {}

    func buyProOffer(shownPlan: String) -> BuyProOffer? { nil }

    func canBuyPro() -> Bool { true }
    func planNote(yearly: Bool, card: Bool) -> String { "" }

    let asksBeforeSignOut = false

    func putOffGuestSignIn() {}

    func guestSignInCodeUserAuth(_ user: SdkNetworkUser?) -> String { "" }

    func trialReminderPlan(enabled: Bool, scheduledReminderId: String) -> TrialReminderPlan {
        .unchanged
    }
}

@MainActor
struct PaymentPastDueTests {

    private static let manageSubscription = URL(string: "https://ur.io/app/subscription")!
    /// 2026-10-20T18:00:00Z
    private static let failTimeMillis: Int64 = 1_792_519_200_000
    private static let invoicePage = "https://invoice.example/i/test"

    // …/apple/app/networkTests/PaymentPastDueTests.swift -> …/apple/app/network
    private static let network = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("network")

    /// The server's value, as the SDK decodes it. An older server sends no
    /// payment_url and no first_charge.
    private static func sdkPastDue(
        updatePaymentUrl: String = "https://ur.io/app/subscription",
        paymentUrl: String = "",
        firstCharge: Bool = false
    ) -> SdkPaymentPastDue {
        let pastDue = SdkPaymentPastDue()
        pastDue.store = "stripe"
        pastDue.failTime = "2026-10-20T18:00:00Z"
        pastDue.updatePaymentUrl = updatePaymentUrl
        pastDue.paymentUrl = paymentUrl
        pastDue.firstCharge = firstCharge
        return pastDue
    }

    private static func balance(_ pastDue: SdkPaymentPastDue?) -> SdkSubscriptionBalanceResult {
        let result = SdkSubscriptionBalanceResult()
        result.paymentPastDue = pastDue
        return result
    }

    private func makeViewModel(
        _ urApiService: UrApiServiceProtocol = MockUrApiService(),
        cryptoPaySupported: Bool = false
    ) -> SubscriptionBalanceViewModel {
        // the sdk controller's reads go through the api mock; these tests
        // start no confirmation
        SubscriptionBalanceViewModel(
            urApiService: urApiService,
            refreshJwt: {},
            balanceController: FakeSubscriptionBalanceController(urApiService: urApiService),
            subscriptionState: BalanceSubscriptionState(cryptoPaySupported: cryptoPaySupported)
        )
    }

    // MARK: when it shows

    @Test func aBalanceCarryingPaymentPastDueShowsTheNotice() throws {
        let viewModel = makeViewModel()
        #expect(viewModel.paymentPastDue == nil)

        viewModel.applyPlanData(Self.balance(Self.sdkPastDue(paymentUrl: Self.invoicePage)))

        let pastDue = try #require(viewModel.paymentPastDue)
        #expect(pastDue == PaymentPastDue(
            store: "stripe",
            failTimeMillis: Self.failTimeMillis,
            firstCharge: false,
            messageKey: SdkPaymentFailedMessageRenewal,
            retryUrl: URL(string: Self.invoicePage),
            cryptoOffered: false
        ))
        #expect(SubscriptionStateText.paymentFailedMessage(pastDue, distribution: .direct)
            == String(localized: "Your UR Pro payment didn't go through. Update your payment method to keep Pro."))
        // an App Store build says what happened alone
        #expect(SubscriptionStateText.paymentFailedMessage(pastDue, distribution: .appStore) == String(localized: "Your payment didn't go through"))
    }

    @Test func aBalanceWithoutPaymentPastDueHidesTheNotice() {
        // an older server's balance has no such field at all
        let viewModel = makeViewModel()
        viewModel.applyPlanData(SdkSubscriptionBalanceResult())
        #expect(viewModel.paymentPastDue == nil)

        // the payment went through, or the retries ended: the next balance
        // without it hides the notice, with no state left behind
        viewModel.applyPlanData(Self.balance(Self.sdkPastDue()))
        #expect(viewModel.paymentPastDue != nil)
        viewModel.applyPlanData(Self.balance(nil))
        #expect(viewModel.paymentPastDue == nil)
        #expect(PaymentPastDue(nil) == nil)
    }

    @Test func aFreeTrialsFailedFirstChargeReadsTheTrialNotice() throws {
        let viewModel = makeViewModel()
        viewModel.applyPlanData(Self.balance(Self.sdkPastDue(paymentUrl: Self.invoicePage, firstCharge: true)))

        let pastDue = try #require(viewModel.paymentPastDue)
        #expect(pastDue.firstCharge)
        #expect(pastDue.messageKey == SdkPaymentFailedMessageFirstCharge)
        #expect(SubscriptionStateText.paymentFailedMessage(pastDue, distribution: .direct)
            == String(localized: "Your free trial has ended, but the first payment didn't go through. Retry the payment to keep Pro."))
        #expect(SubscriptionStateText.paymentFailedMessage(pastDue, distribution: .appStore) == String(localized: "Your payment didn't go through"))
    }

    @Test func retryPaymentIsTheInvoicePageTheServerNames() throws {
        let viewModel = makeViewModel()
        viewModel.applyPlanData(Self.balance(Self.sdkPastDue(paymentUrl: Self.invoicePage)))
        let named = try #require(viewModel.paymentPastDue)
        #expect(named.retryUrl == URL(string: Self.invoicePage))

        // none on file, or an older server: no retry, and Update payment
        // method is the action
        viewModel.applyPlanData(Self.balance(Self.sdkPastDue()))
        let none = try #require(viewModel.paymentPastDue)
        #expect(none.retryUrl == nil)

        // only an https page opens (the sdk's rule)
        viewModel.applyPlanData(Self.balance(Self.sdkPastDue(paymentUrl: "http://invoice.example/i/test")))
        let plain = try #require(viewModel.paymentPastDue)
        #expect(plain.retryUrl == nil)
    }

    @Test func payWithCryptoIsOfferedOnlyWhereTheBuildSellsCrypto() throws {
        let coin = SdkCryptoPaymentAsset()
        coin.asset = "xmr"
        let withCoin = Self.balance(Self.sdkPastDue())
        withCoin.cryptoAssets = SdkNewCryptoPaymentAssetList()
        withCoin.cryptoAssets?.add(coin)

        // the App Store builds sell no crypto
        #expect(!BillingDistribution.appStore.sellsCrypto)
        let appStore = makeViewModel(cryptoPaySupported: false)
        appStore.applyPlanData(withCoin)
        let appStoreNotice = try #require(appStore.paymentPastDue)
        #expect(!appStoreNotice.cryptoOffered)

        // the direct download does, while the balance lists a coin
        #expect(BillingDistribution.direct.sellsCrypto)
        let direct = makeViewModel(cryptoPaySupported: true)
        direct.applyPlanData(withCoin)
        let directNotice = try #require(direct.paymentPastDue)
        #expect(directNotice.cryptoOffered)
        direct.applyPlanData(Self.balance(Self.sdkPastDue()))
        let noCoin = try #require(direct.paymentPastDue)
        #expect(!noCoin.cryptoOffered)
    }

    // MARK: the link

    @Test func updatePaymentMethodOpensManageSubscriptionSignedInWithACode() async throws {
        // the server's codes are base64url with "=" padding
        let urApiService = AuthCodeUrApiService(authCode: "AbC-dEf_123=")
        let url = await makeViewModel(urApiService).updatePaymentMethodURL()

        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.scheme == "https")
        #expect(components.host == "ur.io")
        #expect(components.path == "/app/subscription")
        #expect(components.queryItems == [URLQueryItem(name: "auth_code", value: "AbC-dEf_123=")])
        #expect(components.fragment == nil)
        // one code per tap
        #expect(urApiService.codeRequestCount == 1)
    }

    @Test func theCodeIsPercentEncodedAsOneQueryValue() async throws {
        // "&", "=", "#" and "+" stay inside the one parameter
        let code = "a&next=https://example.com/x#y+z"
        let url = await makeViewModel(AuthCodeUrApiService(authCode: code)).updatePaymentMethodURL()

        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.host == "ur.io")
        #expect(components.path == "/app/subscription")
        #expect(components.queryItems == [URLQueryItem(name: "auth_code", value: code)])
        #expect(components.fragment == nil)
        #expect(components.percentEncodedQuery == "auth_code=a%26next%3Dhttps://example.com/x%23y%2Bz")
    }

    @Test func withoutACodeUpdatePaymentMethodOpensManageSubscriptionToSignIn() async {
        // the code could not be made (offline, a server error): the web asks
        // the user to sign in
        let failing = AuthCodeUrApiService(authCode: nil)
        let url = await makeViewModel(failing).updatePaymentMethodURL()
        #expect(url == Self.manageSubscription)
        #expect(url.query == nil)
        #expect(failing.codeRequestCount == 1)

        // a blank code is no code
        let blank = await makeViewModel(AuthCodeUrApiService(authCode: " \n")).updatePaymentMethodURL()
        #expect(blank == Self.manageSubscription)
    }

    @Test func theLinkNeverComesFromTheWire() async {
        // a balance whose update_payment_url points somewhere else
        let elsewhere = "https://attacker.example/collect?next=1"

        let signedIn = makeViewModel(AuthCodeUrApiService(authCode: "code-1"))
        signedIn.applyPlanData(Self.balance(Self.sdkPastDue(updatePaymentUrl: elsewhere)))
        #expect(signedIn.paymentPastDue != nil)
        let url = await signedIn.updatePaymentMethodURL()
        #expect(url.absoluteString == "https://ur.io/app/subscription?auth_code=code-1")

        let withoutCode = makeViewModel(AuthCodeUrApiService(authCode: nil))
        withoutCode.applyPlanData(Self.balance(Self.sdkPastDue(updatePaymentUrl: elsewhere)))
        let fallback = await withoutCode.updatePaymentMethodURL()
        #expect(fallback == Self.manageSubscription)
    }

    // MARK: where it shows

    /// The code of a line, without its `//` comment; a doc or block comment
    /// line is no code.
    private static func code(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("*") || trimmed.hasPrefix("/*") {
            return ""
        }
        guard let comment = line.range(of: "//") else {
            return line
        }
        return String(line[..<comment.lowerBound])
    }

    /// The notice and the trial's status line on both plan cards, each under
    /// no #if that names DIRECT_DOWNLOAD (the crypto lines sit in one), so
    /// every build shows them: iOS and macOS, App Store and direct download.
    @Test func bothPlanCardsShowTheNoticeAndTheTrialInEveryBuild() throws {
        let planCards = [
            "Main/Account/AccountRootView.swift",
            "Main/Connect/ConnectActions/ConnectActions.swift",
        ]
        for path in planCards {
            let source = try String(contentsOf: Self.network.appendingPathComponent(path), encoding: .utf8)
            for view in ["PaymentPastDueNotice(", "TrialStatusLine("] {
                // the conditions of the #if blocks each line is in
                var conditions: [String] = []
                var shown = 0
                for (index, line) in source.components(separatedBy: "\n").enumerated() {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if trimmed.hasPrefix("#if ") {
                        conditions.append(String(trimmed.dropFirst(4)))
                    } else if trimmed.hasPrefix("#elseif "), let last = conditions.popLast() {
                        // the branch depends on the #if's condition too
                        conditions.append(last + " " + trimmed.dropFirst(8))
                    } else if trimmed.hasPrefix("#endif") {
                        _ = conditions.popLast()
                    } else if Self.code(line).contains(view) {
                        shown += 1
                        let gated = conditions.contains { $0.contains("DIRECT_DOWNLOAD") }
                        #expect(!gated, "\(path):\(index + 1) shows \(view) only in some builds")
                    }
                }
                #expect(shown == 1, "\(path) shows \(view) \(shown) times")
            }
        }
    }

    /// Every action of the notice is in the branch of the builds that may lead
    /// to other billing; the App Store builds' branch has words alone.
    @Test func anAppStoreBuildHasTheWordsAndNoWayToPay() throws {
        #expect(!BillingDistribution.appStore.leadsToOtherBilling)
        let source = try String(contentsOf: Self.network.appendingPathComponent("Shared/Views/PaymentPastDueNotice.swift"), encoding: .utf8)
        let code = source.components(separatedBy: "\n").map(Self.code).joined(separator: "\n")
        let body = try #require(code.range(of: "var body: some View {"))
        let actions = try #require(code.range(of: "private var actions: some View {"))
        let shown = String(code[body.upperBound..<actions.lowerBound])
        #expect(shown.contains("if distribution.leadsToOtherBilling {"))
        #expect(shown.contains("Text(verbatim: billedElsewhereText)"))
        for way in ["Button", "openURL", "Link(", "updatePaymentMethodButton", "payWithCrypto", "http"] {
            #expect(!shown.contains(way), "\(way)")
        }
        // the actions are drawn in that one place
        let uses = code.components(separatedBy: "\n").filter { $0.trimmingCharacters(in: .whitespaces) == "actions" }
        #expect(uses.count == 1)
    }

    // MARK: the copy

    private static let notice = "Your UR Pro payment didn't go through. Update your payment method to keep Pro."
    private static let trialNotice = "Your free trial has ended, but the first payment didn't go through. Retry the payment to keep Pro."
    private static let storeNotice = "Your payment didn't go through"
    private static let action = "Update payment method"
    private static let retry = "Retry payment"
    private static let payWithCrypto = "Pay with crypto"

    @Test func theCopyIsTranslatedIntoEveryLanguage() throws {
        let data = try Data(contentsOf: Self.network.appendingPathComponent("Shared/Resources/Localizable.xcstrings"))
        let catalog = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: Any])
        // every language the app ships
        var locales = Set<String>()
        for case let entry as [String: Any] in strings.values {
            if let localizations = entry["localizations"] as? [String: Any] {
                locales.formUnion(localizations.keys)
            }
        }
        #expect(locales.count == 27)

        for key in [Self.notice, Self.trialNotice, Self.storeNotice, Self.action, Self.retry, Self.payWithCrypto] {
            let entry = try #require(strings[key] as? [String: Any], "\(key.debugDescription) is not in the catalog")
            #expect(entry["extractionState"] as? String != "stale", "\(key.debugDescription) is stale")
            let translations = try #require(entry["localizations"] as? [String: Any])
            for locale in locales.sorted() {
                let translation = try #require(translations[locale] as? [String: Any], "\(key.debugDescription) has no \(locale)")
                let unit = try #require(translation["stringUnit"] as? [String: Any])
                let value = try #require(unit["value"] as? String)
                #expect(unit["state"] as? String == "translated")
                if locale == "en" {
                    #expect(value == key)
                } else {
                    #expect(value != key, "\(locale) fell back to English")
                }
                if key == Self.notice {
                    // the product's name stays as it is, as in the other Pro copy
                    #expect(value.contains("UR Pro"), "\(locale) changed the name: \(value)")
                }
            }
        }
    }
}
