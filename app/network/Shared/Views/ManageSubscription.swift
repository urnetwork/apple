//
//  ManageSubscription.swift
//  URnetwork
//
//  Where "Manage subscription" goes. An App Store subscription can only be
//  changed or cancelled by Apple, so the app hands off to the system: the
//  StoreKit manage-subscriptions sheet on iOS, and the App Store account's
//  subscriptions page on macOS (the sheet is not available there). That is
//  offered whenever this Apple ID holds an App Store subscription, whether or
//  not it is the one the signed-in network is using, and for a network whose
//  plan the App Store bills.
//
//  A Pro plan billed elsewhere (Stripe on the web, Google Play) cannot be
//  managed through StoreKit, and an App Store build leads to no other billing
//  (BillingDistribution.leadsToOtherBilling): its plan row says that the plan
//  is billed somewhere else (planBilledElsewhereLine), and opens nothing.
//

import Foundation
import URnetworkSdk

enum ManageSubscriptionPlatform: Equatable {
    case iOS
    case macOS

    static var current: ManageSubscriptionPlatform {
        #if os(macOS)
        return .macOS
        #else
        return .iOS
        #endif
    }
}

enum ManageSubscriptionAction: Equatable {
    /// StoreKit's manage-subscriptions sheet, in the app.
    case storeKitSheet
    /// Open the App Store's subscriptions page.
    case openURL(URL)
    /// The Stripe customer portal (POST /stripe/customer-portal), opened in
    /// the browser: the direct-download build's plans are billed by Stripe.
    case stripePortal
}

/// The App Store account's subscriptions page (Apple's own URL).
let appStoreSubscriptionsURL = URL(string: "https://apps.apple.com/account/subscriptions")!

/// ur.io's Manage Subscription, which manages every billing store (Stripe,
/// Google Play, the App Store) for the signed-in network. The direct-download
/// build's "Update payment method" opens it.
let manageSubscriptionOnWebBaseURL = URL(string: "https://ur.io/app/subscription")!

/// The Manage Subscription link carrying a one-time auth code (POST
/// /auth/code-create), or nil for a blank code. The code is percent-encoded
/// as one query value, so no character in it can add a parameter or a
/// fragment ("+" included, which the web would read as a space).
func manageSubscriptionOnWebURL(authCode: String) -> URL? {
    let code = authCode.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !code.isEmpty else {
        return nil
    }
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "&=+#?")
    guard
        let encoded = code.addingPercentEncoding(withAllowedCharacters: allowed),
        var components = URLComponents(url: manageSubscriptionOnWebBaseURL, resolvingAgainstBaseURL: false)
    else {
        return nil
    }
    components.percentEncodedQuery = "auth_code=\(encoded)"
    return components.url
}

/// The manage-subscription action for this platform and distribution, or nil
/// when there is nothing to manage. On the App Store builds: this Apple ID's
/// App Store subscription, or the network's App Store plan, through Apple, and
/// nothing else. On the direct-download build: the network's Pro plan in the Stripe
/// portal (StoreKit is never consulted), except a one-time crypto year
/// (`storeClass` "crypto", ClassifySubscriptionStore), which never renews and
/// has nothing to manage. Nothing to manage on the network for a redeemed
/// gift year either (`storeClass` "gift", which planStore gives only while no
/// other store bills the network): the plan row says it doesn't renew
/// instead (giftPlanLine). An App Store subscription this Apple ID holds is
/// still Apple's to manage, next to a gift as next to any plan.
func manageSubscriptionAction(
    platform: ManageSubscriptionPlatform,
    distribution: BillingDistribution = .current,
    hasAppStoreSubscription: Bool,
    isPro: Bool = false,
    storeClass: String = ""
) -> ManageSubscriptionAction? {
    if distribution == .direct {
        return isPro && !subscriptionStoreIsCrypto(storeClass) && !subscriptionStoreIsGift(storeClass) ? .stripePortal : nil
    }
    guard hasAppStoreSubscription || (isPro && storeClass == SdkSubscriptionStoreApple) else {
        return nil
    }
    switch platform {
    case .iOS:
        return .storeKitSheet
    case .macOS:
        return .openURL(appStoreSubscriptionsURL)
    }
}

/// The plan row's line where "Manage subscription" would be in an App Store
/// build, for a Pro plan that another store bills: it is changed there, and the
/// line names no address. nil for every other plan, and while the store isn't
/// known. A crypto year, a gift, and Pro that we granted by hand or that was
/// paid once by x402 are billed by no one. Pro that a Compute plan includes names
/// no store ("compute_tier"), the App Store may bill it too, and that plan's own
/// page says where it is billed. `store` is the plan's own
/// (SubscriptionBalanceViewModel.currentSubscriptionStore).
func planBilledElsewhereLine(
    distribution: BillingDistribution = .current,
    isPro: Bool,
    store: String
) -> String? {
    guard isPro, !distribution.leadsToOtherBilling, !["manual", "x402", "compute_tier"].contains(store.lowercased()) else {
        return nil
    }
    switch CryptoPaymentSdk.storeClass(store) {
    case "", SdkSubscriptionStoreApple, SdkSubscriptionStoreCrypto, SdkSubscriptionStoreGift:
        return nil
    default:
        return billedElsewhereText
    }
}

/// Where a plan is changed that this build may not lead to.
var billedElsewhereText: String {
    sidecarText("compute_plan_change_there")
}

/// Whether the current subscription is a redeemed gift code's year of Pro
/// (the SDK's ClassifySubscriptionStore family "gift", the store "gift"):
/// someone else paid for it and it never renews, so there is nothing to
/// manage or cancel (mmm/GIFTOFPRIVACY.md 10.5, "After redemption,
/// everywhere").
func subscriptionStoreIsGift(_ storeClass: String) -> Bool {
    storeClass == "gift"
}

/// The store the plan row describes (Android's planStore): the current
/// subscription's, except a gift while another store also bills the network.
/// A gift year starts after any paid period, and a store subscription that
/// renews after that overlaps it and keeps charging (a redeem bills no one).
/// The server names one active store as current, which can be the gift, so
/// then the first store of `activeStores` (the balance's `subscriptions`:
/// every store billing the network now) that is not a gift is described, and
/// its manage action stays.
func planStore(currentStore: String, activeStores: [String]) -> String {
    guard subscriptionStoreIsGift(CryptoPaymentSdk.storeClass(currentStore)) else {
        return currentStore
    }
    return activeStores.first { store in
        !store.isEmpty && !subscriptionStoreIsGift(CryptoPaymentSdk.storeClass(store))
    } ?? currentStore
}

/// The plan row's line where "Manage subscription" would be, for a redeemed
/// gift year of Pro: the gift's twin of a one-time crypto year's
/// does-not-renew line. nil for every other plan.
func giftPlanLine(isPro: Bool, storeClass: String) -> String? {
    guard isPro, subscriptionStoreIsGift(storeClass) else {
        return nil
    }
    return String(localized: "A gift. It doesn't renew.")
}
