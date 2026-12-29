//
//  UpgradeSubscriptionSheet.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/31.
//

import SwiftUI
// StoreKit is not linked in the direct-download build (Stripe billing; see BillingDistribution)
#if !DIRECT_DOWNLOAD
import StoreKit
#endif
import URnetworkSdk

struct UpgradeSubscriptionSheet: View {

    @EnvironmentObject var themeManager: ThemeManager
    /// The tier, the welcome offer and the storefront every plan surface renders from.
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel

    var monthlyProduct: Product?
    var yearlyProduct: Product?
    /// The yearly trial StoreKit says this user may get; nil promises none.
    var yearlyTrialDays: Int? = nil
    /// The welcome offer's App Store path when the offer is active (see step 5); nil buys the plan.
    var redeemOffer: ((PlanOffer) -> Void)? = nil
    /// A tap on a plan whose product has not arrived from the store (see SubscriptionPlanPrices).
    var purchaseUnavailable: () -> Void = {}
    /// The presentation the store computed (StripeSubscriptionStore); nil builds
    /// it from the StoreKit products as always.
    var presentationOverride: PlanPresentation? = nil
    var purchase: (Product) -> Void = { _ in }
    /// Buys the selected plan through a SubscriptionStore; when set, `purchase`
    /// and `purchaseUnavailable` are not used.
    var purchasePlan: ((PaymentOption) -> Void)? = nil
    /// Buys the yearly plan at once through the SubscriptionStore, without its
    /// free trial, at the prices the sheet shows.
    var purchaseWithoutTrial: (PlanPresentation) -> Void = { _ in }
    /// A checkout page in progress (the direct-download build's Stripe pay
    /// sheet): shown over the plans while it is open.
    var checkout: AnyView? = nil
    var isPurchasing: Bool
    var purchaseSuccess: Bool
    /**
     * The server has confirmed the entitlement (the confirmation poll saw the
     * subscription and the jwt refreshed to pro). Until this is true,
     * `purchaseSuccess` only means StoreKit took the payment — the success
     * screen must stay processing-shaped, not premium-shaped.
     */
    var purchaseConfirmed: Bool = false
    /**
     * StoreKit accepted the purchase but it is awaiting approval (Ask to Buy) or
     * another auth step. It is NOT complete and no transaction arrives now.
     */
    var purchasePending: Bool = false
    /**
     * The confirmation poll gave up (2 minutes) without the server confirming.
     * The money was taken; the entitlement will land via the background poll or
     * a restore — but the user must be told, not left on a success screen.
     */
    var purchaseConfirmationTimedOut: Bool = false
    /**
     * Localized description of a failed purchase attempt (nil when none).
     */
    var purchaseError: String? = nil
    /**
     * The plan Try again buys by card when `purchaseError` is a refused card
     * (the direct download's Stripe purchase: a new payment form); nil keeps
     * Restore purchases beside the error.
     */
    var purchaseRetryPlan: PaymentOption? = nil
    /// That purchase was one without its free trial, and so is Try again's.
    var purchaseRetrySkipsTrial: Bool = false
    /**
     * The product fetch failed and there is nothing to sell; shows a retry
     * instead of the old eternal spinner.
     */
    var productsLoadFailed: Bool = false
    var retryFetchProducts: () -> Void = {}
    var restorePurchases: () -> Void = {}
    var isRestoringPurchases: Bool = false
    var restoreMessage: String? = nil
    /// The confirming screen's title and copy for a store other than the App
    /// Store; nil keeps the StoreKit copy.
    var purchaseConfirmingTitle: String? = nil
    var purchaseConfirmingMessage: String? = nil
    /// A start connect blocked by the balance opened the sheet: it leads with
    /// when the free data refreshes and offers Wait for refresh, which
    /// dismisses it (upgradeShowsFreeRefresh).
    var showsFreeRefresh: Bool = false
    /// The free plan's data ran out and this sheet is its upsell, the regular
    /// trial (OutOfDataUpsell, SPEC D2): it says so under the title and sends
    /// upsell.out_of_data.shown and .tapped (offer trial).
    var outOfDataUpsell: Bool = false
    /// Where the sheet was opened from, for its paywall.shown, sent once per
    /// presentation; nil when it opens on something other than the plans.
    var paywallEntry: PaywallEntry? = .other
    /// The signed-in network's name: the success view says which account the
    /// plan is on.
    let networkName: String?
    var dismiss: () -> Void

    @State var selectedPaymentOption: PaymentOption = .yearly

    /// What the plans show: the welcome offer only when a tap on yearly gets
    /// it (WelcomeOfferSurface.sheetPresentation). Without a redeem path the
    /// App Store sheet buys the product outright, so it shows the product's
    /// own StoreKit price, never the offer's first year.
    private var presentation: PlanPresentation {
        WelcomeOfferSurface.sheetPresentation(
            storePresentation,
            distribution: .current,
            redeemsOffer: redeemOffer != nil
        )
    }

    private var storePresentation: PlanPresentation {
        if let presentationOverride {
            return presentationOverride
        }
        return .current(
            monthly: monthlyProduct,
            yearly: yearlyProduct,
            tier: subscriptionBalanceViewModel.priceTier,
            offer: subscriptionBalanceViewModel.onboardingOffer,
            storefrontCountryName: subscriptionBalanceViewModel.storefrontCountryName,
            yearlyTrialDays: yearlyTrialDays
        )
    }

    /// The Pro celebration: launched once when the server confirms the purchase, over the
    /// success view.
    @EnvironmentObject var proCelebration: ProCelebrationState
    @State private var celebratedPurchase: Bool = false
    /// paywall.shown went out for this presentation.
    @State private var paywallShownReported: Bool = false
    /// upsell.out_of_data.shown went out for this presentation.
    @State private var outOfDataUpsellReported: Bool = false

    #if DIRECT_DOWNLOAD
    /// The direct-download build's crypto invoice (the method row's coins).
    @EnvironmentObject var cryptoInvoiceStore: CryptoInvoiceStore
    #endif

    /// The store's purchase, or (the direct-download build) a crypto invoice, went through.
    private var succeeded: Bool {
        #if DIRECT_DOWNLOAD
        return purchaseSuccess || cryptoInvoiceStore.purchaseSucceeded
        #else
        return purchaseSuccess
        #endif
    }

    /// A paid crypto invoice's refund code, which the success view shows
    /// again (the direct-download build); "" for every other success.
    private var successRefundCode: String {
        #if DIRECT_DOWNLOAD
        return cryptoInvoiceStore.successRefundCode
        #else
        return ""
        #endif
    }

    /// The method row (the direct-download build): Card, and the coins the
    /// server lists for the plan a coin buys here.
    private var methodRow: PaymentMethodRowState {
        #if DIRECT_DOWNLOAD
        return cryptoInvoiceStore.methodRow(
            tabs: subscriptionBalanceViewModel.cryptoPaymentTabs(offerActive: presentation.offer != nil)
        )
        #else
        return .card
        #endif
    }

    /// The failed attempt's words: the store's, else a refused crypto start's.
    private var failureMessage: String? {
        #if DIRECT_DOWNLOAD
        return purchaseError ?? cryptoInvoiceStore.refusal.map(CheckoutRefusal.refusal)
        #else
        return purchaseError
        #endif
    }

    /// Closes the sheet; the purchase state describes one attempt.
    private func close() {
        #if DIRECT_DOWNLOAD
        cryptoInvoiceStore.resetPurchaseState()
        #endif
        dismiss()
    }

    private func celebrateIfConfirmed() {
        if succeeded && purchaseConfirmed && !celebratedPurchase {
            celebratedPurchase = true
            proCelebration.launch()
        }
    }

    var body: some View {

        ZStack {

            if (succeeded) {

                PurchaseSuccessView(
                    phase: purchaseConfirmed
                        ? .confirmed
                        : (purchaseConfirmationTimedOut ? .delayed : .confirming),
                    restore: restorePurchases,
                    isRestoring: isRestoringPurchases,
                    restoreMessage: restoreMessage,
                    confirmingTitle: purchaseConfirmingTitle,
                    confirmingMessage: confirmingMessage,
                    networkName: networkName,
                    refundCode: successRefundCode,
                    dismiss: close
                )
                .transition(.opacity)
                .frame(maxWidth: .infinity)

            } else if showsCryptoInvoice {

                #if DIRECT_DOWNLOAD
                // the crypto invoice swaps in over the plans like the checkout
                // page; closing it keeps it (the account screen reopens it)
                CryptoInvoiceView(store: cryptoInvoiceStore)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity)
                #endif

            } else if let checkout {

                // the checkout page swaps in over the plans (its own header
                // carries the close), like the Windows and Linux sheets
                checkout
                    .transition(.opacity)
                    .frame(maxWidth: .infinity)

            } else if (purchasePending) {

                /**
                 * Ask to Buy / SCA. The purchase is not done, and the transaction lands
                 * later on Transaction.updates -- so there is nothing to wait for here.
                 *
                 * This state used to be swallowed entirely: the spinner just stopped and
                 * the user was returned to the product list as if nothing had happened.
                 * The natural conclusion is that it failed, so they buy again.
                 */
                VStack(spacing: 12) {

                    Spacer()

                    Image(systemName: "clock")
                        .font(.system(size: 40))
                        .foregroundColor(themeManager.currentTheme.textMutedColor)

                    Text("Waiting for approval")
                        .font(themeManager.currentTheme.titleCondensedFont)
                        .foregroundColor(themeManager.currentTheme.textColor)

                    Text("Your purchase needs to be approved before it can complete. UR Pro will turn on by itself once it goes through — there's no need to buy again.")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)

                    Spacer()

                    UrButton(text: "Got it", action: dismiss)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                }
                .transition(.opacity)
                .frame(maxWidth: .infinity)

            } else {

                VStack {

                    if (isPurchasing) {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle())
                    } else {


                            VStack(alignment: .leading) {

                                #if os(macOS)

                                HStack {
                                    Spacer()
                                    Button(action: {
                                        close()
                                    }) {
                                        Image(systemName: "xmark")
                                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                                    }
                                    .buttonStyle(.plain)
                                }

                                Spacer().frame(height: 8)

                                #endif

                                HStack {
                                    Text("Get Pro")
                                        .font(themeManager.currentTheme.titleFont)
                                        .foregroundColor(themeManager.currentTheme.textColor)

                                    Spacer()
                                }

                                // what Pro adds, under the title of every Get Pro
                                // sheet, never a price; when the free plan's data
                                // ran out, the out-of-data header says so above it
                                Spacer().frame(height: 8)

                                if outOfDataUpsell {
                                    OutOfDataFreeHeader()
                                } else {
                                    ProBenefitsText()
                                }

                                // Then the two plan options. A blocked connect also
                                // says more: upgrading must not read as the only way
                                // back, so it says when the free data refreshes and
                                // offers to wait for it.
                                if showsFreeRefresh {
                                    Spacer().frame(height: 8)

                                    FreeRefreshCountdownText()

                                    // reserved data may come back before the
                                    // refresh; used up does not
                                    let balance = subscriptionBalanceViewModel.lastWidgetBalanceSnapshot
                                    if outOfBalanceKind(balance) != .unknown {
                                        Spacer().frame(height: 8)

                                        OutOfBalanceKindText(
                                            kind: outOfBalanceKind(balance),
                                            reservedByteCount: Int(balance?.openTransferByteCount ?? 0)
                                        )
                                    }

                                    Spacer().frame(height: 16)

                                    UrButton(
                                        text: "Wait for refresh",
                                        action: dismiss,
                                        style: .outlineSecondary,
                                        accessibilityIdentifier: "acceptance.upgrade.waitForRefresh"
                                    )
                                }

                                Spacer().frame(height: 24)

                                /**
                                 * A failed attempt renders its reason inline
                                 * (finding A5) with the manual resync beside it
                                 * (finding A3) -- a purchase can have completed
                                 * on Apple's side even when the attempt here
                                 * reported an error.
                                 */
                                if let purchaseError = failureMessage {

                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(purchaseError)
                                            .font(themeManager.currentTheme.secondaryBodyFont)
                                            .foregroundColor(themeManager.currentTheme.dangerColor)

                                        if let purchaseRetryPlan, purchaseError == self.purchaseError {

                                            // a card the server refused (its CVC check
                                            // failed): nothing was bought to restore, and
                                            // the remedy is a new payment form
                                            Button(action: {
                                                selectedPaymentOption = purchaseRetryPlan
                                                if purchaseRetrySkipsTrial {
                                                    payNow()
                                                } else {
                                                    buyByCard(purchaseRetryPlan)
                                                }
                                            }) {
                                                Text("Try again")
                                                    .font(themeManager.currentTheme.secondaryBodyFont)
                                            }
                                            .buttonStyle(.plain)
                                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                                            .underline()
                                            .disabled(isPurchasing)

                                        } else {

                                            Button(action: restorePurchases) {
                                                if isRestoringPurchases {
                                                    ProgressView()
                                                        .progressViewStyle(CircularProgressViewStyle())
                                                } else {
                                                    Text("Restore purchases")
                                                        .font(themeManager.currentTheme.secondaryBodyFont)
                                                }
                                            }
                                            .buttonStyle(.plain)
                                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                                            .underline()

                                            if let restoreMessage {
                                                Text(restoreMessage)
                                                    .font(themeManager.currentTheme.secondaryBodyFont)
                                                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                                            }
                                        }
                                    }

                                    Spacer().frame(height: 18)
                                }

                                if productsLoadFailed {

                                    // the store did not answer; the plans still render
                                    // from their list prices, and this offers a retry
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Couldn't load subscription options. Check your connection and retry.")
                                            .font(themeManager.currentTheme.secondaryBodyFont)
                                            .foregroundColor(themeManager.currentTheme.textMutedColor)

                                        Button(action: retryFetchProducts) {
                                            Text("Retry")
                                                .font(themeManager.currentTheme.secondaryBodyFont)
                                        }
                                        .buttonStyle(.plain)
                                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                                        .underline()
                                    }

                                    Spacer().frame(height: 18)
                                }

                                // room for the plan box's halo
                                Spacer().frame(height: 16)

                                SubscriptionPlanPicker(
                                    presentation: presentation,
                                    selectedPaymentOption: $selectedPaymentOption,
                                    purchase: {
                                        #if DIRECT_DOWNLOAD
                                        // a coin: the invoice, never the store (and the
                                        // VPN stays up: the wallet pays outside the app)
                                        let method = methodRow.selected
                                        if method.isCoin {
                                            payWithCoin(method)
                                            return
                                        }
                                        #endif
                                        buyByCard(selectedPaymentOption)
                                    },
                                    payNow: payNow,
                                    onCardTapped: { option in
                                        if presentation.hasOffer {
                                            ClientEvents.shared.offerCardTapped(
                                                plan: option == .monthly ? SdkPlanMonthly : SdkPlanYearly
                                            )
                                        }
                                    },
                                    methodRow: methodRow,
                                    chooseMethod: { method in
                                        #if DIRECT_DOWNLOAD
                                        cryptoInvoiceStore.choose(method)
                                        #endif
                                    },
                                    planNote: { subscriptionBalanceViewModel.planNote($0, card: $1) }
                                )

                                Spacer().frame(minHeight: 18)

                                VStack(alignment: .leading) {

                                    HStack {
                                        Text("By subscribing, you agree to URnetwork's [Terms and Services](https://ur.io/terms) and [Privacy Policy](https://ur.io/privacy)")
                                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                                            .font(themeManager.currentTheme.secondaryBodyFont)

                                        Spacer()
                                    }

                                }

                            }


                    }

                }
                .transition(.opacity)
                .padding()
                .frame(maxWidth: .infinity)

            }

        }
        .frame(maxWidth: .infinity)
        .animation(.easeIn(duration: 0.25), value: succeeded)
        .onSheetClose(close)
        // the celebration draws over the sheet, which sits above the app root
        .proCelebrationLayer()
        .onChange(of: purchaseConfirmed) { _ in
            celebrateIfConfirmed()
        }
        .onChange(of: purchaseSuccess) { success in
            if !success {
                // the flags describe one attempt; the next purchase celebrates again
                celebratedPurchase = false
            }
            celebrateIfConfirmed()
        }
        .onAppear {
            // the paywall impression, once per presentation: a sheet covered
            // by another and shown again sends none
            if let paywallEntry, !paywallShownReported {
                paywallShownReported = true
                ClientEvents.shared.paywallShown(entry: paywallEntry, offer: presentation.offer != nil)
            }
            if outOfDataUpsell, !outOfDataUpsellReported {
                outOfDataUpsellReported = true
                ClientEvents.shared.outOfDataUpsellShown(.trial)
            }
            // the sheet can't be allowed to spin forever on a product fetch
            // that failed at app init -- retry when it opens
            retryFetchProducts()
            celebrateIfConfirmed()
            #if DIRECT_DOWNLOAD
            // a crypto invoice in progress shows before the plans: paying
            // again by another way would pay twice
            if cryptoInvoiceStore.resume() {
                cryptoInvoiceStore.presentInvoice()
            }
            #endif
        }
        #if DIRECT_DOWNLOAD
        .onChange(of: cryptoInvoiceStore.purchaseSucceeded) { _ in
            celebrateIfConfirmed()
        }
        .onDisappear {
            // closed by the system (Escape): the next opening starts clean
            cryptoInvoiceStore.resetPurchaseState()
        }
        #endif

    }

    private func payNow() {
        if outOfDataUpsell {
            ClientEvents.shared.outOfDataUpsellTapped(.trial)
        }
        purchaseWithoutTrial(presentation)
    }

    /// Buys `option` through the store (the card, on the direct download):
    /// the active welcome offer on the yearly plan goes through the App Store
    /// offer code; everything else is a plain purchase.
    private func buyByCard(_ option: PaymentOption) {
        if outOfDataUpsell {
            ClientEvents.shared.outOfDataUpsellTapped(.trial)
        }
        if option == .yearly,
           let offer = presentation.offer,
           let redeemOffer {
            ClientEvents.shared.offerCtaTapped(plan: SdkPlanYearly)
            redeemOffer(offer)
            return
        }
        if let purchasePlan {
            purchasePlan(option)
            return
        }
        let product = option == .monthly
            ? monthlyProduct
            : yearlyProduct
        if let product {
            purchase(product)
        } else {
            purchaseUnavailable()
        }
    }

    /// The success view's line while the server confirms: the store's, or for
    /// a paid crypto invoice the confirmation every non-store purchase shows.
    private var confirmingMessage: String? {
        #if DIRECT_DOWNLOAD
        if !purchaseSuccess && cryptoInvoiceStore.purchaseSucceeded {
            return CryptoPayCopy.confirmingMessage
        }
        #endif
        return purchaseConfirmingMessage
    }

    /// The crypto invoice shows over the plans (the direct-download build).
    private var showsCryptoInvoice: Bool {
        #if DIRECT_DOWNLOAD
        return cryptoInvoiceStore.isPresented
        #else
        return false
        #endif
    }

    #if DIRECT_DOWNLOAD
    /// A coin's plan: yearly, or the welcome offer's year while the sheet
    /// shows the offer (the card keeps its own coupon handling).
    private func payWithCoin(_ method: PaymentMethod) {
        let offerActive = presentation.offer != nil
        if offerActive {
            ClientEvents.shared.offerCtaTapped(plan: SdkPlanYearly, store: method.eventStore)
        }
        cryptoInvoiceStore.startInvoice(
            method,
            plan: PaymentMethodRules.coinPlan(offerActive: offerActive),
            storefrontCountry: subscriptionBalanceViewModel.storefrontCountry
        )
    }
    #endif
}

//#Preview {
//
//    let themeManager = ThemeManager.shared
//
//    let mockProduct = MockSKProduct(
//        localizedTitle: "URnetwork Supporter",
//        localizedDescription: "Support us in building a new kind of network that gives instead of takes.",
//        price: 5.00,
//        priceLocale: Locale(identifier: "en_US")
//    )
//
//    VStack {
//        UpgradeSubscriptionSheet(
//            subscriptionProduct: mockProduct,
//            purchase: {_ in}
//        )
//    }
//    .environmentObject(themeManager)
//    .background(themeManager.currentTheme.backgroundColor)
//    .frame(maxWidth: .infinity, maxHeight: .infinity)
//
//}
