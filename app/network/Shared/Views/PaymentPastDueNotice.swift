//
//  PaymentPastDueNotice.swift
//  URnetwork
//
//  The plan cards' payment failed notice (see PaymentPastDue): a free trial's
//  first charge or a renewal did not go through, in the words of the sdk's
//  key, with its actions. The first one is the primary action: "Retry
//  payment" when the invoice has a page, else "Update payment method", which
//  opens ur.io's Manage Subscription in the browser. In the plan area like
//  the crypto renewal notice, never a dialog or a system notification, and
//  in every build; an App Store build has the words alone, with no action and
//  no address. Nothing here touches the connection.
//

import SwiftUI

struct PaymentPastDueNotice: View {

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.openURL) private var openURL
    #if DIRECT_DOWNLOAD
    /// Pay with crypto: the method row's coin (the direct-download build).
    @EnvironmentObject var cryptoInvoiceStore: CryptoInvoiceStore
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    #endif

    let pastDue: PaymentPastDue
    /// Makes Update payment method's link, with a new one-time code for each tap.
    let updatePaymentMethodURL: () async -> URL
    /// Pay with crypto: the plan card's upgrade sheet, whose method row sells
    /// the yearly plan for a coin.
    let openUpgradeSheet: () -> Void
    var distribution: BillingDistribution = .current

    /// A tap is still making its code, so another tap waits for it.
    @State private var isOpening = false

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            Text(SubscriptionStateText.paymentFailedMessage(pastDue, distribution: distribution))
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)

            if distribution.leadsToOtherBilling {
                actions
            } else {
                Text(verbatim: billedElsewhereText)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("acceptance.paymentPastDue.billedElsewhere")
            }
        }
        .padding(.vertical, KitSpace.s)
    }

    @ViewBuilder
    private var actions: some View {
        if let retryUrl = pastDue.retryUrl {
            // the failing invoice's page, where the same or another card
            // pays it at once
            Button(action: {
                openURL(retryUrl)
            }) {
                Text("Retry payment")
                    .font(themeManager.currentTheme.secondaryBodyFont)
            }
            .accessibilityIdentifier("acceptance.paymentPastDue.retryPayment")

            updatePaymentMethodButton(primary: false)
        } else {
            updatePaymentMethodButton(primary: true)
        }

        if pastDue.cryptoOffered {
            Button(action: payWithCrypto) {
                Text("Pay with crypto")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            .accessibilityIdentifier("acceptance.paymentPastDue.payWithCrypto")
        }
    }

    /// ur.io's Manage Subscription, signed in with a one-time code. A
    /// secondary action is in the muted color.
    private func updatePaymentMethodButton(primary: Bool) -> some View {
        Button(action: {
            guard !isOpening else {
                return
            }
            isOpening = true
            Task {
                let url = await updatePaymentMethodURL()
                isOpening = false
                openURL(url)
            }
        }) {
            Text("Update payment method")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(primary ? nil : themeManager.currentTheme.textMutedColor)
        }
        .disabled(isOpening)
        .accessibilityIdentifier("acceptance.paymentPastDue.updatePaymentMethod")
    }

    /// The upgrade sheet, its method row on a coin.
    private func payWithCrypto() {
        #if DIRECT_DOWNLOAD
        cryptoInvoiceStore.chooseCoin(tabs: subscriptionBalanceViewModel.cryptoPaymentTabs(offerActive: false))
        #endif
        openUpgradeSheet()
    }
}
