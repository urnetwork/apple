//
//  SubscriptionManager.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/31.
//

import Combine
import Foundation
// StoreKit is not linked in the direct-download build (Stripe billing; see BillingDistribution)
#if !DIRECT_DOWNLOAD
import StoreKit
#endif
import URnetworkSdk

/**
 * The outcome of a restore-purchases pass, so the caller knows whether to
 * start the confirmation poll (`.restored` only — a purchase made under a
 * DIFFERENT network must not spin this network's poll).
 */
enum RestorePurchasesOutcome {
    case restored
    case restoredOtherNetwork
    case nothingToRestore
    case failed
}

/**
 * How a tap on the welcome offer's yearly plan buys on the App Store.
 *
 * Apple's offer-code redeem sheet applies the code but takes no
 * appAccountToken: no StoreKit redemption API carries one (iOS 27's
 * `presentOfferCodeRedeemSheet(from:options:)` takes a `RedeemOption` set
 * with no token option), and whatever the customer buys in the sheet names
 * no network. When the code could not be used there, customers bought the
 * plain yearly trial in the sheet, and the server could not tell whose it
 * was. So the sheet is used only for a code it can redeem, where the in-app
 * sheet can be shown; everything else buys the yearly plan through the app's
 * own purchase call, which carries the network's token. A sheet that cannot
 * be shown falls back to that purchase too, never to the App Store's own
 * redemption page. A purchase made in the sheet anyway is still reported for
 * the signed-in network by the transaction monitor, which the server binds it
 * to (server apple_offer_code_binding_controller.go, owner 2026-12-08).
 */
enum WelcomeOfferStorePurchase: Equatable {
    /// The redeem sheet, for this code.
    case redeemSheet(code: String)
    /// The yearly plan's purchase with the network's appAccountToken.
    case tokenPurchase

    /// A blank code redeems nothing, and without the in-app sheet (macOS
    /// before 15, no window to show it in, or a sheet that failed to
    /// present) the only redemption left is outside the app.
    static func forOffer(code: String, redeemSheetAvailable: Bool) -> WelcomeOfferStorePurchase {
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCode.isEmpty, redeemSheetAvailable else {
            return .tokenPurchase
        }
        return .redeemSheet(code: trimmedCode)
    }

    /**
     * The route at the tap for the offer a surface shows, expiring at
     * `expiresAt`: the sdk decides whether its code may still be redeemed in
     * Apple's sheet (`SdkWelcomeOfferAppleRedeemCode`: a code, and an expiry
     * still ahead of `now`). An offer that expired while it was on screen
     * never opens the sheet: Apple would charge for a redemption the welcome
     * offer's rules no longer cover. It buys the yearly plan with the token,
     * and Apple's sheet shows the price it charges.
     */
    static func forOffer(code: String, expiresAt: Date, now: Date, redeemSheetAvailable: Bool) -> WelcomeOfferStorePurchase {
        let redeemableCode = SdkWelcomeOfferAppleRedeemCode(code, unixMillis(expiresAt), unixMillis(now))
        return forOffer(code: redeemableCode, redeemSheetAvailable: redeemSheetAvailable)
    }

    /**
     * What follows once the call that shows the redeem sheet has ended, by its
     * result (whether there was a window to show the sheet in); nil is nothing
     * more. The call also throws when the customer closes the sheet, so an
     * error never starts a purchase.
     */
    static func afterRedeemSheet(_ shown: Result<Bool, Error>) -> WelcomeOfferStorePurchase? {
        if case .success(false) = shown {
            return .tokenPurchase
        }
        return nil
    }

    private static func unixMillis(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
    }
}

// The direct-download build bills through Stripe and does not link StoreKit:
// it compiles the inert stand-in in Billing/DirectDownloadStoreKitStubs.swift
// instead (same observable surface, nothing to sell).
#if !DIRECT_DOWNLOAD

/**
 * For creating a subscription with the App Store
 */
@MainActor
class AppStoreSubscriptionManager: ObservableObject {
    // @Published var products: [Product] = []

    @Published var monthlySubscription: Product?
    @Published var yearlySubscription: Product?
    /// The yearly plan's free trial in days when StoreKit says this user may get one; nil
    /// (nothing promised) until eligibility is known or when the user is not eligible.
    @Published private(set) var yearlyTrialDays: Int?
    /**
     * This Apple ID holds an active App Store subscription (any supporter
     * product, including the older ones, under any network), so the account
     * screen offers "Manage subscription" (see ManageSubscription).
     */
    @Published private(set) var hasAppStoreSubscription: Bool = false

    @Published var isPurchasing: Bool = false
    @Published private(set) var purchaseSuccess: Bool = false
    /// The account already was Pro when the purchase started, and the server
    /// has not said yet that this one is credited (the report did not get
    /// through): Pro says nothing about it.
    @Published private(set) var purchaseAwaitsCredit: Bool = false

    /**
     * StoreKit ACCEPTED the purchase but it is not complete: it needs approval
     * (Ask to Buy) or another auth step (SCA). No transaction arrives now -- it lands
     * later on `Transaction.updates`.
     *
     * This used to be swallowed: `case .pending` only printed, so the sheet's spinner
     * simply stopped and dropped the user back on the product list with no
     * explanation. They reasonably conclude the purchase failed -- and try to buy
     * again.
     */
    @Published private(set) var purchasePending: Bool = false

    /**
     * A user-facing, localized description of why the purchase attempt failed.
     *
     * Every failure path used to end in `print` -- a thrown StoreKit error, an
     * unverified transaction, even a nil/unparseable networkId (which silently
     * returned before the App Store was ever contacted). The user tapped "buy",
     * the spinner stopped, and nothing explained what happened. The upgrade
     * surfaces render this inline. nil while there is no error. User
     * cancellation is deliberately NOT an error.
     */
    @Published private(set) var purchaseError: String?

    /**
     * The product fetch at init failed (or returned no products). Without this
     * flag the upgrade sheet showed an eternal spinner: `fetchProducts` ran
     * once at init and was never retried. The sheet retries on open via
     * `retryFetchProductsIfNeeded` and shows a retry affordance when this is
     * set.
     */
    @Published private(set) var fetchProductsError: Bool = false

    /**
     * A restore pass is running (`AppStore.sync()` can prompt for App Store
     * credentials, so this can be slow).
     */
    @Published private(set) var isRestoringPurchases: Bool = false

    /**
     * Localized outcome of the last restore pass, for inline display or a
     * snackbar. Cleared with the rest of the per-attempt state.
     */
    @Published private(set) var restoreResultMessage: String?

    private var networkId: SdkId?
    var onPurchaseSuccess: (() -> Void)?
    /// The signed-in network now (MainView: the device manager's jwt), for a
    /// manager made before the jwt was read.
    var signedInNetworkId: () -> SdkId? = { nil }
    /// Whether the account is Pro now (MainView: the device manager's).
    var accountIsPro: () -> Bool = { false }
    /// Runs when the server says a purchase that awaited its credit has it
    /// (MainView: the confirmation poll ends at the next read).
    var onPurchaseCredited: (() -> Void)?
    /// Asked right before each of the App Store's sheets for Pro.
    let proSaleGate = ProSaleGate()

    /**
     * Bumped for every transaction the process-scoped
     * `AppStoreTransactionMonitor` delivers FOR THIS NETWORK — an Ask to Buy
     * approval that came through later, a purchase made on another device, a
     * renewal, anything that completed while the app was closed or logged out.
     *
     * The monitor listens from process launch; this manager only exists after
     * login. The subscription below replays the monitor's current state at
     * init, so a transaction that arrived while the login screen was up is
     * picked up the moment its network logs in (see the onAppear catch-up in
     * `MainView`). Transactions credited to a network other than this
     * manager's networkId (by appAccountToken, or for an offer-code
     * redemption without one, by the session the server credited) are
     * ignored: they belong to a different network and must not start this
     * network's confirmation poll.
     */
    @Published private(set) var transactionUpdateSequence: Int = 0

    private var isFetchingProducts = false
    private var monitorCancellable: AnyCancellable?
    private let transactionMonitor: AppStoreTransactionMonitor

    init(networkId: SdkId?, transactionMonitor: AppStoreTransactionMonitor = .shared) {
        self.networkId = networkId
        self.transactionMonitor = transactionMonitor

        // Note this sink fires immediately with the monitor's current value
        // (catch-up for transactions delivered before login), then again for
        // every new transaction.
        monitorCancellable = transactionMonitor.$transactionSequence
            .sink { [weak self] sequence in
                guard let self, 0 < sequence else {
                    return
                }
                // per-network gating: only a transaction credited to THIS
                // network (its appAccountToken, or for an offer-code
                // redemption without one the session network the server
                // credited) may start its confirmation poll
                guard
                    let creditedNetworkId = transactionMonitor.lastCreditedNetworkId,
                    let networkId = self.networkId,
                    let networkUUID = UUID(uuidString: networkId.idStr),
                    creditedNetworkId == networkUUID
                else {
                    return
                }
                if self.purchaseAwaitsCredit {
                    self.purchaseAwaitsCredit = false
                    self.onPurchaseCredited?()
                }
                // The in-flight purchase callback, when there IS one.
                self.onPurchaseSuccess?()
                // ...and the signal that always fires (the callback is only
                // assigned inside purchase(), so it is nil on a fresh launch).
                self.transactionUpdateSequence += 1
                // a purchase can use up the introductory offer
                Task { await self.refreshYearlyTrialDays() }
                Task { await self.refreshHasAppStoreSubscription() }
            }

        /**
         * This manager only exists once a session does (it is created with
         * MainView, post-login), so this is the "a session now exists" signal
         * the report-then-finish sequence waits on: anything whose report was
         * deferred while logged out (or that ran out of in-session retries)
         * gets re-reported now.
         */
        transactionMonitor.retryDeferredReports()

        /**
         * The launch scan (finding A1): report this network's current
         * entitlements, report-only, so a purchase finished before any server
         * contact whose webhook was lost is credited without the user having
         * to find "Restore purchases". Each entitlement is reported once.
         */
        let launchScanNetworkId = networkId.flatMap { UUID(uuidString: $0.idStr) }
        if launchScanNetworkId != nil {
            Task {
                _ = await transactionMonitor.reportEntitlements(networkId: launchScanNetworkId, force: false)
            }
        }

        Task {
            await fetchProducts()
            await refreshHasAppStoreSubscription()
        }
    }

    /// Re-reads whether this Apple ID holds an active App Store subscription.
    func refreshHasAppStoreSubscription() async {
        var found = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  transaction.revocationDate == nil,
                  transaction.productType == .autoRenewable else {
                continue
            }
            found = true
        }
        self.hasAppStoreSubscription = found
    }

    func fetchProducts() async {
        guard !isFetchingProducts else {
            return
        }
        isFetchingProducts = true
        defer { isFetchingProducts = false }

        do {
            let productIdentifiers = ["supporter_monthly_26", "supporter_yearly_26"]

            let storeProducts = try await Product.products(for: productIdentifiers)

            if let monthlySub = storeProducts.first(where: { $0.id == "supporter_monthly_26" }) {
                self.monthlySubscription = monthlySub
            }

            if let yearlySub = storeProducts.first(where: { $0.id == "supporter_yearly_26" }) {
                self.yearlySubscription = yearlySub
            }

            print("Retrieved products: \(storeProducts.count)")

            await refreshYearlyTrialDays()

            // an empty result is a failure for the UI's purposes: there is
            // nothing to render and nothing to buy
            self.fetchProductsError = (monthlySubscription == nil || yearlySubscription == nil)
        } catch {
            print("Failed to fetch products: \(error)")
            self.fetchProductsError = true
        }
    }

    /// Re-reads the yearly plan's trial eligibility from StoreKit.
    func refreshYearlyTrialDays() async {
        self.yearlyTrialDays = await storeYearlyTrialDays(for: yearlySubscription)
    }

    /**
     * Retry the product fetch if it never succeeded. Called when an upgrade
     * surface appears: the init-time fetch used to be the only attempt, so a
     * transient network failure at launch left the sheet spinning forever.
     */
    func retryFetchProductsIfNeeded() {
        guard monthlySubscription == nil || yearlySubscription == nil else {
            return
        }
        Task {
            await fetchProducts()
        }
    }

    @MainActor
    private func setIsPurchasing(_ isPurchasing: Bool) async {
        self.isPurchasing = isPurchasing
    }

    /**
     * VPN + purchase (finding A6):
     *
     * The Mac App Store build tells the user, disconnects the tunnel around this
     * call ("purchase fails in mac app store if vpn is connected") and reconnects
     * after, in one place (ConnectViewModel.purchaseAroundConnection,
     * BillingDistribution.purchaseDropsConnection). iOS deliberately does NOT
     * copy that:
     *
     * - The iOS App Store purchase path runs out of process, in Apple's system
     *   daemons (`appstored`/`itunesstored`) and the StoreKit system UI, not in
     *   the app.
     * - The tunnel (extension `PacketTunnelProvider` + `VPNManager`) does not
     *   set `includeAllNetworks`; it installs a default IPv4 route with only
     *   the sdk's local destinations excluded (the private networks, the
     *   shared address space, link-local, multicast and broadcast), and sets
     *   `excludeCellularServices`, `excludeAPNs`,
     *   and (17.4+) `excludeDeviceCommunication`. Without `includeAllNetworks`,
     *   iOS routes Apple system-service traffic — including App Store
     *   purchases — outside NEPacketTunnelProvider tunnels. (This is the
     *   OS behavior privacy researchers report as the "iOS VPN leak" of Apple
     *   services; here it is what makes purchasing safe while connected.)
     * - Empirically the failure was only ever observed on the Mac App Store,
     *   where the store client does honor the tunnel's default route.
     *
     * So an iOS purchase does not ride the tunnel, and disconnecting the VPN
     * here would be gratuitous churn for the buyer most likely to be
     * connected. If Apple ever changes the exclusion, the failure is no longer
     * silent: purchase errors surface via `purchaseError`, and "Restore
     * purchases" recovers a purchase that completed but was not observed.
     */
    /// The plan a product id sells, as the events name it.
    static func plan(forProductId id: String) -> String {
        id == "supporter_monthly_26" ? SdkPlanMonthly : SdkPlanYearly
    }

    /// The product's price and currency for the purchase events.
    private static func eventPrice(_ product: Product) -> (price: Double, currency: String) {
        let price = NSDecimalNumber(decimal: product.price).doubleValue
        let currency = product.priceFormatStyle.currencyCode
        return (price, currency)
    }

    private static func hasFreeTrial(_ product: Product) -> Bool {
        product.subscription?.introductoryOffer?.paymentMode == .freeTrial
    }

    /**
     * The welcome offer on the App Store: the offer code the server issued is
     * redeemed through the system sheet (the user pastes the code, which is on
     * the pasteboard), and the transaction it produces arrives on
     * `Transaction.updates` like any other, where the monitor reports it and
     * the server stamps the offer. The sheet carries no appAccountToken, so it
     * is used only where `WelcomeOfferStorePurchase` says it can redeem the
     * code. With no code (the store side still pending), an offer the sdk
     * says has expired by the tap (`expiresAt` on this clock), without the
     * in-app sheet, or without a window to show it in, this is the plain
     * yearly purchase with the trial, which carries the network's token. A
     * sheet the customer closes buys nothing.
     */
    func redeemOffer(code: String, expiresAt: Date, yearly: Product?, onSuccess: @escaping (() -> Void)) async {
        guard !isPurchasing else { return }
        let route = WelcomeOfferStorePurchase.forOffer(
            code: code,
            expiresAt: expiresAt,
            now: Date(),
            redeemSheetAvailable: Self.redeemSheetAvailable()
        )
        guard case .redeemSheet(let redeemCode) = route else {
            await purchaseYearlyWithToken(yearly, onSuccess: onSuccess)
            return
        }

        await setIsPurchasing(true)
        setPurchaseSuccess(false)
        setPurchasePending(false)
        self.purchaseAwaitsCredit = false
        self.purchaseError = nil
        self.restoreResultMessage = nil

        let productId = yearly?.id ?? "supporter_yearly_26"
        let (price, currency) = yearly.map(Self.eventPrice) ?? (-1, "")
        // the attempt the redeemed transaction ends; a redeem sheet closed
        // without a redemption leaves it open, for the next attempt to abandon
        let attempt = ClientEvents.shared.startPurchase(product: productId, plan: SdkPlanYearly, trial: true, price: price, currency: currency)

        // the redeemed transaction lands through the monitor; the sink in init
        // calls this, which shows the success screen and starts the poll
        self.onPurchaseSuccess = { [weak self] in
            guard let self else { return }
            self.setPurchaseSuccess(true)
            // the transaction the server just credited: its id is the ledger's
            let transactionId = self.transactionMonitor.lastCreditedTransactionId.map { String($0) } ?? ""
            ClientEvents.shared.endPurchase(attempt) { $0.complete(transactionId) }
            onSuccess()
        }

        // the sheet sells Pro, and no server is asked before it takes the money
        guard maySellPro() else {
            ClientEvents.shared.endPurchase(attempt) { $0.fail(Self.teamHasOwnPlan, storeId: "") }
            self.onPurchaseSuccess = nil
            await setIsPurchasing(false)
            return
        }

        #if os(iOS)
        UIPasteboard.general.string = redeemCode
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(redeemCode, forType: .string)
        #endif

        let redeemSheetShown: Result<Bool, Error>
        do {
            redeemSheetShown = .success(try await Self.presentRedeemSheet())
        } catch {
            print("offer code redeem sheet ended: \(error)")
            redeemSheetShown = .failure(error)
        }

        await setIsPurchasing(false)

        if WelcomeOfferStorePurchase.afterRedeemSheet(redeemSheetShown) == .tokenPurchase {
            /**
             * There was no window to show the sheet in. The App Store's own
             * redemption page (the redeem link) would leave the customer
             * buying outside the app, with no token, so buy the yearly plan
             * here instead: `WelcomeOfferStorePurchase.forOffer` without the
             * sheet.
             */
            ClientEvents.shared.endPurchase(attempt) { $0.fail("redeem_sheet", storeId: "") }
            await purchaseYearlyWithToken(yearly, onSuccess: onSuccess)
        }
    }

    /// The yearly plan, with its trial, through `purchase(product:)`, which
    /// carries the network's appAccountToken.
    private func purchaseYearlyWithToken(_ yearly: Product?, onSuccess: @escaping (() -> Void)) async {
        guard let yearly else {
            reportProductsUnavailable()
            return
        }
        try? await purchase(product: yearly, onSuccess: onSuccess)
    }

    /// Whether the in-app offer-code redeem sheet can be shown now: a window
    /// scene on iOS, a key window on macOS 15 and later (offer codes for
    /// subscriptions, and the in-app sheet, start at macOS 15).
    private static func redeemSheetAvailable() -> Bool {
        #if os(iOS)
        return redeemSheetScene() != nil
        #elseif os(macOS)
        if #available(macOS 15.0, *) {
            return NSApplication.shared.keyWindow?.contentViewController != nil
        }
        return false
        #else
        return false
        #endif
    }

    #if os(iOS)
    private static func redeemSheetScene() -> UIWindowScene? {
        UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene
            ?? UIApplication.shared.connectedScenes.first as? UIWindowScene
    }
    #endif

    /// Shows the redeem sheet and returns when it closes; false when there is
    /// nothing to show it in.
    private static func presentRedeemSheet() async throws -> Bool {
        #if os(iOS)
        guard let scene = redeemSheetScene() else {
            return false
        }
        try await AppStore.presentOfferCodeRedeemSheet(in: scene)
        return true
        #elseif os(macOS)
        if #available(macOS 15.0, *), let controller = NSApplication.shared.keyWindow?.contentViewController {
            try await AppStore.presentOfferCodeRedeemSheet(from: controller)
            return true
        }
        return false
        #else
        return false
        #endif
    }

    /// Why a purchase ended before the App Store opened, on the events.
    private static let teamHasOwnPlan = "team_has_own_plan"

    private static var notReadyLine: String {
        String(localized: "Your account isn't ready for purchases. Please restart the app and try again.")
    }

    /// Whether the App Store may open a sheet that sells Pro now. For a Team its
    /// own plan opens instead, or, in an app without that page, the sheet says
    /// that nothing can be bought.
    func maySellPro() -> Bool {
        switch proSaleGate.ask() {
        case .sells:
            return true
        case .teamPlan:
            return false
        case .notReady:
            self.purchaseError = Self.notReadyLine
            return false
        }
    }

    func purchase(product: Product, onSuccess: @escaping (() -> Void)) async throws {
        guard !isPurchasing else { return }

        await setIsPurchasing(true)

        let plan = Self.plan(forProductId: product.id)
        let trial = Self.hasFreeTrial(product)
        let (price, currency) = Self.eventPrice(product)
        // the purchase's attempt: every way out below ends it once, and a way
        // out that knows no outcome abandons it
        let attempt = ClientEvents.shared.startPurchase(product: product.id, plan: plan, trial: trial, price: price, currency: currency)
        defer {
            ClientEvents.shared.endPurchase(attempt) { $0.abandon() }
        }

        /**
         * A new attempt starts clean.
         *
         * Without this, `purchaseSuccess` from an EARLIER attempt survives: the
         * manager is a @StateObject on MainView, so it lives for the whole session and
         * nothing ever set the flag back to false. Reopening the upgrade sheet then
         * renders PurchaseSuccessView immediately -- "You're premium." -- to a user
         * whose purchase never actually completed.
         */
        setPurchaseSuccess(false)
        setPurchasePending(false)
        self.purchaseAwaitsCredit = accountIsPro()
        self.purchaseError = nil
        self.restoreResultMessage = nil

        self.onPurchaseSuccess = onSuccess

        do {
            var purchaseOptions: Set<Product.PurchaseOption> = []

            /**
             * The purchase is attributed to the network via appAccountToken.
             * With no usable networkId the App Store webhook could never
             * credit anyone. A manager made before the jwt was read has none
             * yet: the same tap waits for it and goes on, and only when it
             * does not come is the user told -- never a silent return (the
             * user tapped "buy" and nothing at all happened).
             */
            guard let networkUUID = await PurchaseAccount.ready({ self.signedInNetworkUUID() }) else {
                ClientEvents.shared.endPurchase(attempt) { $0.fail("network_not_found", storeId: "") }
                self.purchaseError = Self.notReadyLine
                await setIsPurchasing(false)
                return
            }

            purchaseOptions.insert(.appAccountToken(networkUUID))

            // asked last, after every wait: the App Store takes the money
            // before the server hears of the purchase
            guard maySellPro() else {
                ClientEvents.shared.endPurchase(attempt) { $0.fail(Self.teamHasOwnPlan, storeId: "") }
                self.onPurchaseSuccess = nil
                await setIsPurchasing(false)
                return
            }

            let result = try await product.purchase(options: purchaseOptions)

            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    print("✅ Purchase verified: \(transaction.id)")

                    logTransactionDetails(transaction)

                    /**
                     * Report-then-finish (finding A1): the transaction JWS is
                     * persisted and reported to the server, and finish() only
                     * happens after a terminal answer — through the SAME
                     * sequence the process-scoped monitor runs for every other
                     * delivery path. Finishing here without server contact is
                     * what made a lost webhook a permanent dead end: a
                     * finished transaction is never redelivered.
                     */
                    let outcome = await transactionMonitor.process(
                        transaction: transaction,
                        jws: verification.jwsRepresentation
                    )

                    // the transaction id is the ledger's (subscription_renewal.transaction_id):
                    // the App Store took the purchase, unless the server refused it
                    let transactionId = String(transaction.id)
                    switch outcome {
                    case .wrongNetwork:
                        ClientEvents.shared.endPurchase(attempt) { $0.fail("wrong_network", storeId: transactionId) }
                    case .invalid:
                        ClientEvents.shared.endPurchase(attempt) { $0.fail("invalid", storeId: transactionId) }
                    case .sandboxPurchase:
                        ClientEvents.shared.endPurchase(attempt) { $0.fail("sandbox_purchase", storeId: transactionId) }
                    case .credited, .deferredNoSession, .transientFailure, .alreadyInFlight:
                        ClientEvents.shared.endPurchase(attempt) { $0.complete(transactionId) }
                    }

                    switch outcome {
                    case .credited:
                        /**
                         * The server acknowledged the credit. The monitor
                         * bumped its sequence, and the sink in init already
                         * invoked `onPurchaseSuccess` (which starts the
                         * confirmation poll) — don't double-start it here.
                         *
                         * NOTE: this flag still only shapes the sheet; the
                         * success screens key their copy off the poll's
                         * outcome, and the poll closes the loop by refreshing
                         * the jwt to pro.
                         */
                        self.purchaseAwaitsCredit = false
                        setPurchaseSuccess(true)

                    case .wrongNetwork:
                        /**
                         * Real purchase, different network (the session
                         * changed under the flow). It was finished — the
                         * linked network is credited via webhook/reconciler —
                         * but this network must not show success or poll.
                         */
                        self.purchaseError = String(localized: "Your subscription was purchased under a different account. Log in to that account to use it.")

                    case .invalid:
                        /**
                         * The server says this proof will never verify. The
                         * transaction was finished so StoreKit stops
                         * redelivering it; tell the user with a recourse
                         * instead of a silent success.
                         */
                        self.purchaseError = String(localized: "This purchase couldn't be verified with the App Store, so it can't be applied to your account. If you were charged and your plan doesn't update, please contact support.")

                    case .sandboxPurchase:
                        /**
                         * A purchase in a test build (TestFlight's sandbox) on
                         * an account that is not an internal tester: free, so
                         * it unlocks nothing (owner 2026-11-17, "Keep buttons,
                         * neutral notice"). Finished like invalid. The line is
                         * neutral on purpose and names no other way to pay.
                         */
                        self.purchaseError = String(localized: "Test purchases in test builds don't unlock Pro.")

                    case .deferredNoSession, .transientFailure, .alreadyInFlight:
                        /**
                         * The server couldn't be reached (or answered
                         * non-terminally): the JWS is persisted, the
                         * transaction stays UNFINISHED, and StoreKit will
                         * redeliver it — the report retries at next launch /
                         * login / restore. Meanwhile the webhook may still
                         * credit the purchase, so start the confirmation poll
                         * (no monitor bump happened, so start it directly) and
                         * show the poll-keyed confirming screen.
                         */
                        setPurchaseSuccess(true)
                        self.onPurchaseSuccess?()
                    }

                case .unverified( _, let error):
                    print("Purchase unverified: \(error)")
                    throw error
                }

            case .userCancelled:
                print("Purchase cancelled by user")
                ClientEvents.shared.endPurchase(attempt) { $0.cancel() }
                throw SKError(.paymentCancelled)

            case .pending:
                /**
                 * Ask to Buy (a child needing a parent's approval) or an SCA step. The
                 * purchase is NOT done and no transaction arrives now -- it lands later
                 * on Transaction.updates. Surface it, so the sheet can tell the user
                 * their purchase is awaiting approval instead of silently returning
                 * them to the product list as if nothing happened.
                 */
                print("Purchase pending approval")
                // not complete: its transaction lands later on Transaction.updates
                ClientEvents.shared.endPurchase(attempt) { $0.fail("pending", storeId: "") }
                setPurchasePending(true)

            @unknown default:
                print("Unknown purchase result")
            }
        } catch {
            print("Purchase failed: \(error)")
            if Self.isUserCancellation(error) {
                ClientEvents.shared.endPurchase(attempt) { $0.cancel() }
            } else {
                ClientEvents.shared.endPurchase(attempt) { $0.fail(ClientEvents.errorClass(error), storeId: "") }
                self.purchaseError = Self.failureLine(error)
            }
            await setIsPurchasing(false)
            throw error
        }

        await setIsPurchasing(false)
    }

    /// The signed-in network's id, read again while it is not known: this
    /// manager's id is the one it was made with, from a jwt that may not have
    /// been read yet. Once known it stays: a session has one network.
    @MainActor
    private func signedInNetworkUUID() -> UUID? {
        if networkId == nil {
            networkId = signedInNetworkId()
        }
        return networkId.flatMap { UUID(uuidString: $0.idStr) }
    }

    /// The confirmation poll saw the purchase's credit in the balance.
    @MainActor
    func purchaseCreditSeen() {
        if purchaseSuccess && purchaseAwaitsCredit {
            purchaseAwaitsCredit = false
        }
    }

    /**
     * What a failed App Store purchase says: that nothing was charged when
     * StoreKit names a purchase it did not start, else (no connection, a fault
     * at the App Store, a transaction that could not be verified, an error this
     * app does not know) that the outcome is unknown, so the person looks at
     * their plan before buying again (owner 2026-12-22).
     */
    nonisolated static func failureLine(_ error: Error) -> String {
        if error is Product.PurchaseError {
            return CheckoutRefusal.notChargedLine
        }
        if let storeKitError = error as? StoreKitError {
            switch storeKitError {
            case .notAvailableInStorefront, .notEntitled:
                return CheckoutRefusal.notChargedLine
            default:
                return CheckoutRefusal.outcomeUnknownLine
            }
        }
        if let skError = error as? SKError {
            switch skError.code {
            case .paymentInvalid, .paymentNotAllowed, .storeProductNotAvailable, .clientInvalid:
                return CheckoutRefusal.notChargedLine
            default:
                return CheckoutRefusal.outcomeUnknownLine
            }
        }
        return CheckoutRefusal.outcomeUnknownLine
    }

    /**
     * The user backing out of the payment sheet is not an error and must not
     * render as one.
     */
    private static func isUserCancellation(_ error: Error) -> Bool {
        if let skError = error as? SKError, skError.code == .paymentCancelled {
            return true
        }
        if let storeKitError = error as? StoreKitError, case .userCancelled = storeKitError {
            return true
        }
        return false
    }

    /**
     * Restore purchases (finding A3): the only user-triggerable resync.
     *
     * Sync with the App Store, finish anything unfinished (an unfinished
     * transaction is redelivered forever but was previously only consumed by a
     * listener that might not be running), and scan current entitlements. An
     * entitlement purchased under THIS network reports `.restored` — the
     * caller starts the confirmation poll so the server-side credit (via
     * webhook) is picked up. An entitlement under a different network is
     * reported as such, not silently dropped.
     */
    func restorePurchases() async -> RestorePurchasesOutcome {
        guard !isRestoringPurchases else {
            return .failed
        }
        isRestoringPurchases = true
        restoreResultMessage = nil
        defer { isRestoringPurchases = false }

        // AppStore.sync() forces a refresh of signed transactions from the
        // App Store; it throws if the user cancels the credentials prompt.
        // Local entitlements are still worth scanning either way.
        var syncFailed = false
        do {
            try await AppStore.sync()
        } catch {
            print("[restorePurchases] AppStore.sync failed: \(error)")
            syncFailed = true
        }

        /**
         * Unfinished transactions are exactly the ones whose report never
         * reached a terminal status (the monitor no longer finishes anything
         * the server hasn't acknowledged). Route them through the same
         * report-then-finish sequence rather than finishing blind — a restore
         * pass with the network back is often what completes a report that
         * failed at purchase time. Credited outcomes bump the monitor
         * sequence, which starts the confirmation poll via the per-network
         * gate.
         */
        for await result in Transaction.unfinished {
            if case .verified(let transaction) = result {
                _ = await transactionMonitor.process(
                    transaction: transaction,
                    jws: result.jwsRepresentation
                )
            }
        }

        /**
         * Report-only scan of current entitlements (finding A1): each one
         * purchased under this network is reported to the server, so a
         * purchase finished before any server contact whose webhook was lost
         * is credited now. Nothing here is finished; that stays with the
         * report-then-finish sequence above.
         */
        let currentNetworkUUID: UUID? = networkId.flatMap { UUID(uuidString: $0.idStr) }
        let scan = await transactionMonitor.reportEntitlements(networkId: currentNetworkUUID, force: true)
        let foundCurrent = scan.foundCurrent
        let foundOther = scan.foundOther

        if scan.sandboxRefused {
            // a test build's purchase on an account that is not an internal
            // tester: nothing to confirm, and nothing to poll
            restoreResultMessage = String(localized: "Test purchases in test builds don't unlock Pro.")
            return .failed
        }
        if foundCurrent {
            restoreResultMessage = String(localized: "Purchase found. Confirming your plan — it will update automatically.")
            return .restored
        }
        if foundOther && 0 < scan.retryDayMillis {
            // on a guest account used in the last 30 days: when that was on a
            // lost phone, a restore from this day on moves it here
            restoreResultMessage = String(localized: "This plan is on an account that was used in the last 30 days. If that was on a phone you no longer have, tap Restore purchases again from \(Self.retryDay(scan.retryDayMillis)).")
            return .restoredOtherNetwork
        }
        if foundOther {
            restoreResultMessage = String(localized: "Your subscription was purchased under a different account. Log in to that account to use it.")
            return .restoredOtherNetwork
        }
        if syncFailed {
            restoreResultMessage = String(localized: "Couldn't restore purchases. Please try again.")
            return .failed
        }
        restoreResultMessage = String(localized: "No previous purchases were found.")
        return .nothingToRestore
    }

    /// The server's calendar day in the person's language ("January 24"). It is
    /// the start of that day in UTC, so it is written in UTC.
    nonisolated static func retryDay(_ dayMillis: Int64, locale: Locale = .autoupdatingCurrent) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.setLocalizedDateFormatFromTemplate("MMMMd")
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(dayMillis) / 1000))
    }

    @MainActor
    func setPurchaseSuccess(_ success: Bool) {
        self.purchaseSuccess = success
    }

    @MainActor
    func setPurchasePending(_ pending: Bool) {
        self.purchasePending = pending
    }

    /**
     * Clear the terminal states so the upgrade sheet opens fresh. Called when the
     * sheet is dismissed: the flags describe ONE attempt, and letting them leak into
     * the next presentation is what showed "You're premium." to a user who was not.
     */
    @MainActor
    func resetPurchaseState() {
        // publish only what actually changes: the sheets that call this also
        // observe these values
        if self.purchaseSuccess { self.purchaseSuccess = false }
        if self.purchasePending { self.purchasePending = false }
        if self.purchaseError != nil { self.purchaseError = nil }
        if self.restoreResultMessage != nil { self.restoreResultMessage = nil }
    }

    /**
     * The picker renders the plans before StoreKit answers (and when it never does), so a
     * tap can land with no product to buy. Say so where a failed purchase reports itself and
     * ask the store again, rather than ignoring the tap.
     */
    @MainActor
    func reportProductsUnavailable() {
        let message = String(localized: "Couldn't load subscription options. Check your connection and retry.")
        if self.purchaseError != message { self.purchaseError = message }
        retryFetchProductsIfNeeded()
    }

    private func logTransactionDetails(_ transaction: Transaction) {
        print("Transaction ID: \(transaction.id)")
        print("Product ID: \(transaction.productID)")
        print("Purchase Date: \(transaction.purchaseDate)")
        // whether there is one: the token itself names the account
        print("App Account Token: \(transaction.appAccountToken != nil)")
    }
}

#endif
