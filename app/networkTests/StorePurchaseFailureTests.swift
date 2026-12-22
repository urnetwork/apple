//
//  StorePurchaseFailureTests.swift
//  networkTests
//
//  What a failed payment says: whether money moved (owner 2026-12-22). An App
//  Store purchase that failed said "The purchase could not be completed.
//  Please try again." for everything, a lost connection after the buyer had
//  confirmed included, which invited a second purchase.
//

import Foundation
#if !DIRECT_DOWNLOAD
import StoreKit
#endif
import Testing
@testable import URnetwork

struct StorePurchaseFailureTests {

    /// The three lines are the localizations store's texts, each in the
    /// catalog the app reads.
    @Test func theLinesAreTheCatalogs() throws {
        let catalog = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("network/Shared/Resources/Localizable.xcstrings")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: catalog)) as? [String: Any]
        let strings = try #require(json?["strings"] as? [String: Any])
        for source in [
            "Your payment didn't go through, and nothing was charged. Try again, or pay another way.",
            "We couldn't tell whether your payment went through. Check your plan in a few minutes before you pay again.",
            "We couldn't confirm checkout started. Nothing was charged, so you can try again.",
        ] {
            #expect(strings[source] != nil, "\(source)")
        }
    }

    /// A return from the checkout page that names no failure could not be
    /// read, and the pay page's form was up: the app cannot know.
    @Test func aReturnTheAppCannotReadIsUnknown() {
        #expect(BillingDeepLink.checkoutFailed(code: nil, message: nil).errorMessage == CheckoutRefusal.outcomeUnknownLine)
        #expect(BillingDeepLink.checkoutFailed(code: "", message: "").errorMessage == CheckoutRefusal.outcomeUnknownLine)
        #expect(BillingDeepLink.checkoutFailed(code: "-1", message: nil).errorMessage == CheckoutRefusal.notChargedLine)
        #expect(BillingDeepLink.payError(message: nil).errorMessage == CheckoutRefusal.outcomeUnknownLine)
    }

    #if !DIRECT_DOWNLOAD
    private struct AnotherError: Error {}

    @Test func aPurchaseTheStoreDidNotStartChargedNothing() {
        let errors: [Error] = [
            Product.PurchaseError.productUnavailable,
            Product.PurchaseError.purchaseNotAllowed,
            Product.PurchaseError.ineligibleForOffer,
            StoreKitError.notAvailableInStorefront,
            StoreKitError.notEntitled,
            SKError(.paymentNotAllowed),
            SKError(.paymentInvalid),
            SKError(.storeProductNotAvailable),
        ]
        for error in errors {
            #expect(AppStoreSubscriptionManager.failureLine(error) == CheckoutRefusal.notChargedLine, "\(error)")
        }
    }

    @Test func anyOtherFailureIsUnknown() {
        let errors: [Error] = [
            StoreKitError.networkError(URLError(.networkConnectionLost)),
            StoreKitError.systemError(AnotherError()),
            StoreKitError.unknown,
            SKError(.unknown),
            SKError(.cloudServiceNetworkConnectionFailed),
            URLError(.timedOut),
            AnotherError(),
        ]
        for error in errors {
            #expect(AppStoreSubscriptionManager.failureLine(error) == CheckoutRefusal.outcomeUnknownLine, "\(error)")
        }
    }
    #endif
}
