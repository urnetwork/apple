//
//  SubscriptionStore.swift
//  URnetwork
//
//  What an upgrade surface needs from whoever sells Pro: the plans (as the
//  presentation shows them), a purchase of a plan, the manage/cancel hand-off
//  and the per-attempt state the sheet renders. The App Store build goes
//  through StoreKitSubscriptionStore (AppStoreSubscriptionManager, unchanged);
//  the direct-download build through StripeSubscriptionStore.
//

import Foundation
import SwiftUI

@MainActor
protocol SubscriptionStore: AnyObject {

    /// The store the purchase events carry (SdkEventStoreApple / SdkEventStoreStripe).
    var storeName: String { get }
    var distribution: BillingDistribution { get }

    // MARK: plans

    /// The presentation of the plans this store sells, or nil when the sheet
    /// should build it from the StoreKit products as it always has.
    func presentation(tier: PlanTier?, offer: PlanOffer?, storefrontCountryName: String?) -> PlanPresentation?
    /// The plans could not be loaded (nothing to sell; the sheet offers a retry).
    var plansLoadFailed: Bool { get }
    func retryLoadPlansIfNeeded(storefrontCountry: String?)

    // MARK: purchase

    /// Whether this store may sell Pro to the network now. Where it may not, the
    /// Team's plan opened instead or `purchaseError` says why. The store asks
    /// again right before its own sheet; this is for what comes before that.
    func maySellPro() -> Bool
    /// Buys the plan. `onSuccess` runs when the store took the payment: the
    /// caller starts the confirmation poll (the server only believes the
    /// store's webhook). Errors surface through `purchaseError`.
    func purchase(plan: PaymentOption, onSuccess: @escaping () -> Void) async
    /// Buys the yearly plan with the welcome offer (the onboarding plan step
    /// and the offer surfaces): the App Store offer code through the redeem
    /// sheet, or the Stripe purchase the server applies the coupon to.
    func redeemOffer(_ offer: PlanOffer, onSuccess: @escaping () -> Void) async
    /// Buys the yearly plan by card, charged now, without its free trial (the
    /// welcome offer applied while there is one). `shown` is what the page shows: after a
    /// free trial that the server refused, the store asks first, with its price
    /// (PayNowQuestion).
    func purchaseWithoutTrial(shown: PlanPresentation, onSuccess: @escaping () -> Void) async
    var isPurchasing: Bool { get }
    var purchaseSuccess: Bool { get }
    /// The account already was Pro when the purchase started (a plan beside
    /// another), so Pro says nothing about it: true until the server says this
    /// payment is credited.
    var purchaseAwaitsCredit: Bool { get }
    var purchasePending: Bool { get }
    var purchaseError: String? { get }
    /// The plan to buy again from Try again beside `purchaseError`, when the
    /// error is a refused card (the direct download's Stripe purchase: a new
    /// payment form); nil for any other error, and always on the App Store.
    var purchaseRetryPlan: PaymentOption? { get }
    /// That purchase was one without its free trial, and so is Try again's.
    var purchaseRetrySkipsTrial: Bool { get }
    /// The success screen's title and copy while the server confirms; nil for
    /// the StoreKit defaults.
    var purchaseConfirmingTitle: String? { get }
    var purchaseConfirmingMessage: String? { get }
    /// The in-app checkout page while one is open (the sheet shows it over the plans).
    var checkoutView: AnyView? { get }
    func resetPurchaseState()

    // MARK: restore

    func restorePurchases() async -> RestorePurchasesOutcome
    var isRestoringPurchases: Bool { get }
    var restoreResultMessage: String? { get }
}

extension SubscriptionStore {
    /// A store that takes no money before the server agreed.
    func maySellPro() -> Bool { true }

    /// Whether the purchase the store took is confirmed, for the success
    /// screen's words and the celebration.
    func purchaseConfirmed(isPro: Bool) -> Bool {
        PurchaseCredit.confirmed(isPro: isPro, purchaseSuccess: purchaseSuccess, awaitsCredit: purchaseAwaitsCredit)
    }
}

enum PurchaseCredit {
    /// Pro confirms a purchase, unless the account was Pro before it and the
    /// server has not said yet that the payment is credited: that account used
    /// to read "You're premium." for a payment nobody had confirmed. A crypto
    /// invoice (no `purchaseSuccess` of the store) is paid when it says so.
    static func confirmed(isPro: Bool, purchaseSuccess: Bool, awaitsCredit: Bool) -> Bool {
        isPro && !(purchaseSuccess && awaitsCredit)
    }
}

/// What a purchase cannot start without, waited for with the same tap.
enum PurchaseAccount {

    /// How long a purchase waits for the account before the user is told.
    static let readyWait: TimeInterval = 5
    private static let checkInterval: TimeInterval = 0.1

    /// `read`'s value at once when it is there, else as soon as it is; nil
    /// when it does not come within `readyWait`.
    @MainActor
    static func ready<Value>(
        pause: (TimeInterval) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) },
        _ read: @MainActor () -> Value?
    ) async -> Value? {
        let checks = Int((readyWait / checkInterval).rounded())
        for _ in 0..<checks {
            if let value = read() {
                return value
            }
            await pause(checkInterval)
        }
        return read()
    }
}

/// The store a surface sells through, by distribution, with the connection out
/// of its purchases' way (ConnectionAwareSubscriptionStore).
@MainActor
func makeSubscriptionStore(
    for distribution: BillingDistribution,
    appStore: AppStoreSubscriptionManager,
    stripe: StripeSubscriptionStore,
    connection: ConnectViewModel
) -> any SubscriptionStore {
    let store: any SubscriptionStore
    switch distribution {
    case .appStore:
        store = StoreKitSubscriptionStore(manager: appStore)
    case .direct:
        store = stripe
    }
    return ConnectionAwareSubscriptionStore(store: store, connection: connection)
}
