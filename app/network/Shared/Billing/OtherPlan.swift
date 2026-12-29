//
//  OtherPlan.swift
//  URnetwork
//
//  Another Pro plan beside a payment, in crypto or by card (owner, 2026-12-22):
//  a payment is never refused because of the plan the network already has, and
//  once it is credited the server turns the other plan's renewal off where it
//  can. The plan cards then say what happened, exactly while the sdk's
//  subscription state carries it (SubscriptionStateTracker, see
//  SubscriptionState), in the words of its key:
//  - we turned the other plan's renewal off: the user can close the notice,
//    and the sdk keeps it closed on this device;
//  - it still renews: the notice stays, and "Cancel the other plan" opens the
//    page where it is canceled. ur.io's Manage Subscription opens signed in
//    (PaymentPastDue.updatePaymentMethodURL); any other page as it is.
//
//  Every build shows it. In the App Store builds the sdk names the App
//  Store's subscriptions page alone, and any other store's plan is the text
//  alone: nothing there links to billing outside the App Store, or sells.
//

import Foundation
import URnetworkSdk

/// The other-plan notice (the sdk's OtherPlanNotice).
struct OtherPlan: Equatable {
    /// We turned its renewal off: the notice can be closed, and has no action.
    var renewalOff: Bool
    /// The message's key (SdkOtherPlanMessage*).
    var messageKey: String
    /// "Cancel the other plan": the page where the plan is canceled; nil for
    /// no action.
    var cancelUrl: URL?
    /// That page is ur.io's Manage Subscription, which opens signed in.
    var cancelOnUrIo: Bool
}

extension OtherPlan {

    /// The sdk's notice; nil when the state has none.
    init?(_ notice: SdkOtherPlanNotice?) {
        guard let notice else {
            return nil
        }
        self.init(
            renewalOff: notice.renewalOff,
            messageKey: notice.messageKey,
            cancelUrl: notice.cancelUrl.isEmpty ? nil : URL(string: notice.cancelUrl),
            cancelOnUrIo: notice.cancelOnUrIo
        )
    }

    /// The link "Cancel the other plan" opens now; nil for none. ur.io's comes
    /// from `updatePaymentMethodURL`, with a one-time code, so the code is
    /// never attached to a url the server supplied.
    func cancelLink(updatePaymentMethodURL: () async -> URL) async -> URL? {
        guard let cancelUrl else {
            return nil
        }
        if cancelOnUrIo {
            return await updatePaymentMethodURL()
        }
        return cancelUrl
    }
}
