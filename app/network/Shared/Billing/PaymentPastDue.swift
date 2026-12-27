//
//  PaymentPastDue.swift
//  URnetwork
//
//  A payment that did not go through and which the store is still retrying:
//  the balance's payment_past_due (a declined card on a Stripe renewal, or on
//  a free trial's first charge). Stripe retries for about two weeks and then
//  cancels the subscription, and an account with no email learns of it only
//  in the app. So the plan cards show the notice exactly while the sdk's
//  subscription state carries it (SubscriptionStateTracker, see
//  SubscriptionState), in the words of its key and with its actions:
//  - "Retry payment" opens the failing invoice's Stripe-hosted page in the
//    browser, where the same or another card pays it at once: only when the
//    server named one, and then it is the first action;
//  - "Update payment method" opens ur.io's Manage Subscription signed in with
//    a one-time auth code, the first action when there is no invoice page;
//  - "Pay with crypto" opens the upgrade sheet on a coin, where the sdk
//    offers it: only the direct-download build sells crypto.
//  There is no time rule and no state of its own: a balance without it (no
//  failing payment, or an older server) hides the notice.
//
//  Every build shows it. The App Store builds lead to no billing outside the
//  App Store (BillingDistribution.leadsToOtherBilling): there the notice has
//  none of these actions, and says that the plan is billed somewhere else.
//
//  The wire's update_payment_url is not kept: the link is always
//  manageSubscriptionOnWebBaseURL, so a sign-in code is never attached to a
//  server-supplied URL. The invoice page is opened as it is, with no code.
//

import Foundation
import URnetworkSdk

/// The payment failed notice (the sdk's PaymentFailedNotice), without its
/// update payment url.
struct PaymentPastDue: Equatable {
    /// The store retrying the payment: "stripe".
    var store: String
    /// When the payment first failed, unix milliseconds; 0 when not known.
    var failTimeMillis: Int64
    /// A free trial's first charge failed, not a renewal.
    var firstCharge: Bool
    /// The message's key (SdkPaymentFailedMessage*).
    var messageKey: String
    /// "Retry payment": the failing invoice's Stripe-hosted page; nil when
    /// none is on file.
    var retryUrl: URL?
    /// "Pay with crypto": this build sells crypto, and the balance lists a coin.
    var cryptoOffered: Bool
}

extension PaymentPastDue {

    /// The sdk's notice; nil when the state has none.
    init?(_ notice: SdkPaymentFailedNotice?) {
        guard let notice else {
            return nil
        }
        self.init(
            store: notice.store,
            failTimeMillis: notice.failTimeMillis,
            firstCharge: notice.firstCharge,
            messageKey: notice.messageKey,
            retryUrl: notice.retryUrl.isEmpty ? nil : URL(string: notice.retryUrl),
            cryptoOffered: notice.cryptoOffered
        )
    }

    /// "Update payment method"'s link: ur.io's Manage Subscription signed in
    /// with a one-time auth code, or without a code when none could be made
    /// (the web then asks the user to sign in).
    static func updatePaymentMethodURL(createAuthCode: () async throws -> String) async -> URL {
        if let authCode = try? await createAuthCode(), let url = manageSubscriptionOnWebURL(authCode: authCode) {
            return url
        }
        return manageSubscriptionOnWebBaseURL
    }
}
