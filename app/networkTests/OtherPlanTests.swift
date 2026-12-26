//
//  OtherPlanTests.swift
//  networkTests
//
//  The other-plan notice (owner, 2026-12-22): a crypto payment arrived beside
//  another Pro plan. It shows exactly while the sdk's subscription state
//  carries it, in the words of the sdk's key: the other plan's renewal is off,
//  which the user can close, or it still renews, with the page where it is
//  canceled. ur.io's opens signed in, never from the server's url. An App
//  Store build links to the App Store's page alone. Both plan cards show it in
//  every build, and its copy is in the string catalog in every language.
//
//  No network and no device: gomobile values, the sdk's own rule
//  (SubscriptionStateFor), a fake tracker, and the Swift sources and the
//  generated string catalog.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Hands out `next`, and leaves the notice out once it was closed, as the
/// sdk's tracker does.
@MainActor
private final class ClosableSubscriptionState: SubscriptionStateTracking {
    var onChange: (() -> Void)?
    var next = SubscriptionState()
    private(set) var closeCount = 0

    var state: SubscriptionState { next }

    func updateBalance(_ balance: SdkSubscriptionBalanceResult) {}

    func refresh() {}

    func closeOtherPlanNotice() {
        closeCount += 1
        next.otherPlan = nil
        onChange?()
    }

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
struct OtherPlanTests {

    private static let appStorePage = "https://apps.apple.com/account/subscriptions"
    private static let urIoPage = "https://ur.io/app/subscription"
    /// 2026-12-22T12:00:00Z
    private static let nowMillis: Int64 = 1_797_940_800_000

    // …/apple/app/networkTests/OtherPlanTests.swift -> …/apple/app/network
    private static let network = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("network")

    /// The notice for a balance as the server sends it, in a build that sells
    /// crypto or in an App Store build.
    private static func notice(store: String, renewalOff: Bool, manageUrl: String, sellsCrypto: Bool) -> OtherPlan? {
        let plan = SdkCryptoOtherPlan()
        plan.store = store
        plan.renewalOff = renewalOff
        plan.creditTime = "2026-12-22T11:00:00Z"
        plan.manageUrl = manageUrl
        let balance = SdkSubscriptionBalanceResult()
        balance.cryptoOtherPlan = plan
        return SubscriptionState(SdkSubscriptionStateFor(balance, nil, sellsCrypto, nowMillis)).otherPlan
    }

    private static func renews(_ store: String) -> String {
        "You have two active payments for Pro. Your crypto payment arrived, but your \(store) plan still renews. Cancel it so you aren't charged again."
    }

    private static func cardRenews(_ store: String) -> String {
        "You have two active payments for Pro. Your card payment arrived, but your \(store) plan still renews. Cancel it so you aren't charged again."
    }

    private static let cardRenewalOff = "Your card payment arrived. We turned off the renewal of your other Pro plan, so you won't be charged for it again."

    private static let renewalOff = "Your crypto payment arrived. We turned off the renewal of your other Pro plan, so you won't be charged for it again."

    // MARK: what it says and opens

    @Test func aRenewalWeTurnedOffIsClosableWithNoAction() throws {
        let notice = try #require(Self.notice(store: "stripe", renewalOff: true, manageUrl: Self.urIoPage, sellsCrypto: true))
        #expect(notice.renewalOff)
        #expect(notice.cancelUrl == nil)
        #expect(SubscriptionStateText.otherPlanMessage(notice) == String(localized: "Your crypto payment arrived. We turned off the renewal of your other Pro plan, so you won't be charged for it again."))
    }

    @Test func aPlanThatStillRenewsNamesItsStore() throws {
        for (store, key) in [
            ("apple", SdkOtherPlanMessageRenewsApple),
            ("google", SdkOtherPlanMessageRenewsGoogle),
            ("stripe", SdkOtherPlanMessageRenewsCard),
            ("gamma", SdkOtherPlanMessageRenewsGamma),
        ] {
            let notice = try #require(Self.notice(store: store, renewalOff: false, manageUrl: "https://store.example/cancel", sellsCrypto: true))
            #expect(!notice.renewalOff)
            #expect(notice.messageKey == key)
            #expect(SubscriptionStateText.otherPlanMessage(notice) != nil)
            #expect(notice.cancelUrl == URL(string: "https://store.example/cancel"))
            #expect(notice.cancelOnUrIo == (store == "stripe"))
        }
        // nothing rather than another store's words
        let newer = OtherPlan(renewalOff: false, messageKey: "other_plan_from_a_newer_sdk", cancelUrl: nil, cancelOnUrIo: false)
        #expect(SubscriptionStateText.otherPlanMessage(newer) == nil)
        #expect(OtherPlan(nil) == nil)
    }

    @Test func anAppStoreBuildLinksToTheAppStoresPageAlone() throws {
        let apple = try #require(Self.notice(store: "apple", renewalOff: false, manageUrl: Self.appStorePage, sellsCrypto: false))
        #expect(apple.cancelUrl == appStoreSubscriptionsURL)
        for (store, page) in [("stripe", Self.urIoPage), ("google", "https://play.google.com/store/account/subscriptions"), ("gamma", "https://gamma.example/cancel")] {
            let other = try #require(Self.notice(store: store, renewalOff: false, manageUrl: page, sellsCrypto: false))
            #expect(other.cancelUrl == nil, "\(store) links outside the App Store")
            #expect(!other.cancelOnUrIo)
        }
    }

    @Test func urIoOpensSignedInAndNeverFromTheWire() async throws {
        let signedIn = URL(string: "https://ur.io/app/subscription?auth_code=code-1")!
        let card = try #require(Self.notice(store: "stripe", renewalOff: false, manageUrl: "https://elsewhere.example/collect", sellsCrypto: true))
        let cardLink = await card.cancelLink { signedIn }
        #expect(cardLink == signedIn)

        // any other store's page opens as it is, and no code is made
        let apple = try #require(Self.notice(store: "apple", renewalOff: false, manageUrl: Self.appStorePage, sellsCrypto: true))
        var codeCount = 0
        let appleLink = await apple.cancelLink {
            codeCount += 1
            return signedIn
        }
        #expect(appleLink == appStoreSubscriptionsURL)
        #expect(codeCount == 0)

        let off = try #require(Self.notice(store: "stripe", renewalOff: true, manageUrl: Self.urIoPage, sellsCrypto: true))
        let offLink = await off.cancelLink { signedIn }
        #expect(offLink == nil)
    }

    /// Beside a card payment the notice says so, in its own sentences.
    @Test func aCardPaymentBesideAnotherPlanHasItsOwnWords() throws {
        let messages = [
            SdkOtherPlanCardMessageRenewalOff: Self.cardRenewalOff,
            SdkOtherPlanCardMessageRenewsApple: Self.cardRenews("App Store"),
            SdkOtherPlanCardMessageRenewsGoogle: Self.cardRenews("Google Play"),
            SdkOtherPlanCardMessageRenewsGamma: Self.cardRenews("Gamma"),
        ]
        #expect(messages.count == 4)
        for (key, words) in messages {
            let notice = OtherPlan(renewalOff: key == SdkOtherPlanCardMessageRenewalOff, messageKey: key, cancelUrl: nil, cancelOnUrIo: false)
            #expect(SubscriptionStateText.otherPlanMessage(notice) == Bundle.main.localizedString(forKey: words, value: nil, table: nil))
        }
    }

    // MARK: the close

    @Test func closingTheNoticeGoesToTheSdkAndHidesIt() {
        let tracker = ClosableSubscriptionState()
        let urApiService = MockUrApiService()
        let viewModel = SubscriptionBalanceViewModel(
            urApiService: urApiService,
            refreshJwt: {},
            balanceController: FakeSubscriptionBalanceController(urApiService: urApiService),
            subscriptionState: tracker
        )
        let notice = OtherPlan(renewalOff: true, messageKey: SdkOtherPlanMessageRenewalOff, cancelUrl: nil, cancelOnUrIo: false)
        tracker.next.otherPlan = notice
        viewModel.applySubscriptionState(SdkSubscriptionBalanceResult())
        #expect(viewModel.otherPlan == notice)

        viewModel.closeOtherPlanNotice()
        #expect(tracker.closeCount == 1)
        #expect(viewModel.otherPlan == nil)
    }

    // MARK: where it shows

    /// Once on each plan card, right after the payment failed notice, under no
    /// #if: every build shows it.
    @Test func bothPlanCardsShowTheNoticeInEveryBuild() throws {
        for path in ["Main/Account/AccountRootView.swift", "Main/Connect/ConnectActions/ConnectActions.swift"] {
            let source = try String(contentsOf: Self.network.appendingPathComponent(path), encoding: .utf8)
            #expect(source.components(separatedBy: " OtherPlanNotice(").count == 2, "\(path)")
            let notice = try #require(source.range(of: " OtherPlanNotice("))
            let paymentFailed = try #require(source.range(of: " PaymentPastDueNotice("))
            #expect(paymentFailed.upperBound < notice.lowerBound)
            #expect(!source[paymentFailed.upperBound..<notice.lowerBound].contains("#"), "\(path) shows it only in some builds")
        }
    }

    // MARK: the copy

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
        #expect(locales.count > 1)

        let keys = [Self.renewalOff, "Cancel the other plan"]
            + ["App Store", "Google Play", "card", "Gamma"].map(Self.renews)
            + [Self.cardRenewalOff]
            + ["App Store", "Google Play", "Gamma"].map(Self.cardRenews)
        for key in keys {
            let entry = try #require(strings[key] as? [String: Any], "\(key.debugDescription) is not in the catalog")
            let translations = try #require(entry["localizations"] as? [String: Any])
            for locale in locales.sorted() {
                let translation = try #require(translations[locale] as? [String: Any], "\(key.debugDescription) has no \(locale)")
                let unit = try #require(translation["stringUnit"] as? [String: Any])
                let value = try #require(unit["value"] as? String)
                #expect(unit["state"] as? String == "translated")
                #expect((value == key) == (locale == "en"), "\(locale): \(value)")
            }
        }
    }
}
