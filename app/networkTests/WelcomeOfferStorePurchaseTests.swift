
import Foundation
import Testing
@testable import URnetwork

/// How the welcome offer's yearly plan is bought on the App Store (owner
/// 2026-12-08). Apple's offer-code redeem sheet carries no appAccountToken,
/// and customers whose code could not be used there bought the plain yearly
/// trial in the sheet, which no network was credited for. The sheet is used
/// only for a code it can redeem, where the in-app sheet can be shown; every
/// other tap buys through the app's own purchase call, with the network's
/// token.
struct WelcomeOfferStorePurchaseTests {

    @Test func aCodeIsRedeemedInTheInAppSheet() {
        #expect(WelcomeOfferStorePurchase.forOffer(code: "WELCOME", redeemSheetAvailable: true) == .redeemSheet(code: "WELCOME"))
    }

    @Test func theCodeForTheSheetIsTrimmed() {
        #expect(WelcomeOfferStorePurchase.forOffer(code: " WELCOME\n", redeemSheetAvailable: true) == .redeemSheet(code: "WELCOME"))
    }

    @Test func withoutACodeTheYearlyPlanIsBoughtWithTheToken() {
        #expect(WelcomeOfferStorePurchase.forOffer(code: "", redeemSheetAvailable: true) == .tokenPurchase)
        #expect(WelcomeOfferStorePurchase.forOffer(code: "  \n", redeemSheetAvailable: true) == .tokenPurchase)
    }

    /// macOS before 15, no window to show the sheet in, or a sheet that failed
    /// to present: never the App Store's own redemption page, where the
    /// purchase would carry no token either.
    @Test func withoutTheInAppSheetTheYearlyPlanIsBoughtWithTheToken() {
        #expect(WelcomeOfferStorePurchase.forOffer(code: "WELCOME", redeemSheetAvailable: false) == .tokenPurchase)
        #expect(WelcomeOfferStorePurchase.forOffer(code: "", redeemSheetAvailable: false) == .tokenPurchase)
    }

    /// The call that shows the sheet also throws when the customer closes it, so
    /// an error buys nothing. Only a sheet with no window to show it in buys with
    /// the token.
    @Test func aClosedRedeemSheetBuysNothing() {
        struct Closed: Error {}
        #expect(WelcomeOfferStorePurchase.afterRedeemSheet(.failure(Closed())) == nil)
        #expect(WelcomeOfferStorePurchase.afterRedeemSheet(.success(true)) == nil)
        #expect(WelcomeOfferStorePurchase.afterRedeemSheet(.success(false)) == .tokenPurchase)
    }

    /// The sdk decides at the tap (`SdkWelcomeOfferAppleRedeemCode`): an offer
    /// that expired while it was on screen never opens Apple's offer-code
    /// sheet, where Apple charged for a redemption the welcome offer's rules no
    /// longer covered (owner 2026-12-08, "Yes, credit every paid one").
    @Test func anOfferExpiredByTheTapIsBoughtWithTheToken() {
        let expiresAt = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(
            WelcomeOfferStorePurchase.forOffer(code: "WELCOME", expiresAt: expiresAt, now: expiresAt.addingTimeInterval(-1), redeemSheetAvailable: true)
                == .redeemSheet(code: "WELCOME")
        )
        #expect(
            WelcomeOfferStorePurchase.forOffer(code: "WELCOME", expiresAt: expiresAt, now: expiresAt, redeemSheetAvailable: true)
                == .tokenPurchase
        )
        #expect(
            WelcomeOfferStorePurchase.forOffer(code: "WELCOME", expiresAt: expiresAt, now: expiresAt.addingTimeInterval(60), redeemSheetAvailable: true)
                == .tokenPurchase
        )
        #expect(
            WelcomeOfferStorePurchase.forOffer(code: " WELCOME\n", expiresAt: expiresAt, now: expiresAt.addingTimeInterval(-60), redeemSheetAvailable: false)
                == .tokenPurchase
        )
    }
}
