//
//  SubscriptionManager.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2025/03/12.
//

import Combine
import Foundation
// StoreKit is not linked in the direct-download build (Stripe billing; see BillingDistribution)
#if !DIRECT_DOWNLOAD
import StoreKit
#endif
import URnetworkSdk

/**
 * For pulling user subscription data from our DB
 */

@MainActor
class SubscriptionBalanceViewModel: ObservableObject {
    
    private let urApiService: UrApiServiceProtocol
    let domain = "[SubscriptionBalanceViewModel]"
    
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var errorFetchingSubscriptionBalance: Bool = false

    /**
     * polling
     */
    // when the user has updated, we want to poll to check their balance + subscription have been bumped
    @Published private(set) var isPolling: Bool = false

    /**
     * The post-purchase confirmation poll runs on the SDK's
     * SubscriptionBalanceViewController (finding A2): 5 s polls against a
     * 120 s polling BUDGET that is paused while the app is inactive, ending in
     * a terminal confirmed / gave-up state.
     *
     * The app used to run its own poll with a wall-clock 120 s deadline that
     * kept running while the app was inactive. A buyer who left the app during
     * checkout (an SCA step, the App Store's own sheets) came back to "we
     * couldn't confirm your purchase" without a single poll having run.
     */
    private let purchaseConfirmation: PurchaseConfirming

    /**
     * True when the confirmation poll gave up without the server ever confirming Pro.
     * StoreKit took the money but we could not verify the entitlement, so the UI must
     * SAY that -- it is the difference between "we're still working on it" and an
     * endless spinner.
     */
    @Published private(set) var purchaseConfirmationTimedOut: Bool = false
    
    // this is used primarily for the data usage bar
    private var backgroundPollingTimer: Timer?
    private var backgroundPollingInterval: TimeInterval = 30.0 // 30 seconds
    private var active = false
    
    @Published private(set) var usedBalanceByteCount: Int = 0
    @Published private(set) var pendingByteCount: Int = 0
    @Published private(set) var availableByteCount: Int = 0
    @Published private(set) var startBalanceByteCount: Int = 0

    /**
     * The server's `guest`: the network has no login method (a legacy guest).
     * Unlike the jwt's guest_mode claim, which every token refresh clears, this
     * is read from the live auth methods. See GuestAccount.isGuest.
     */
    @Published private(set) var isGuest: Bool = false
    /// A balance read succeeded this session, so `isGuest` is the server's
    /// answer and not the default (GuestAccount.isGuestKnown).
    @Published private(set) var isGuestKnown: Bool = false

    private let refreshJwt: () -> Void
    /// Reports a loaded balance's Pro to the sdk's decision (DeviceManager's
    /// SubscriptionProTracker), which answers whether to refresh the jwt now.
    private let planLoaded: (Bool) -> Bool
    /// Reports a balance read that failed to the same decision, which then
    /// shows the plan as not known rather than Free (support inbox 4074).
    private let planReadFailed: () -> Void
    /// Hands a loaded balance to the sdk's low-data warning rules, over the
    /// network space's local state: the warning to show now, if any
    /// (LowDataWarningForBalance), and whether the one that showed is over,
    /// since new data arrived (LowDataWarningEndedForBalance).
    private let lowDataWarning: (SdkSubscriptionBalanceResult) -> LowDataWarningReading
    private var isPro: Bool

    /// The low-data warning's message while its alert shows (LowDataWarningAlert).
    @Published private(set) var lowDataWarningMessage: String?

    // the last balance published for the Home Screen dashboard, so the
    // 30 s poll only rewrites the snapshot (and reloads the widget) on change.
    // Published, stamped with every fetch: the connect views feed each
    // reading to the balance recovery and read why the balance is out from it
    @Published private(set) var lastWidgetBalanceSnapshot: WidgetBalanceSnapshot?

    /**
     * The plan data the server sends with the balance: the price tier resolved
     * for this storefront, the welcome offer (only while active), and the
     * experiment assignments. Every plan surface renders from these.
     */
    @Published private(set) var priceTier: PlanTier?
    @Published private(set) var onboardingOffer: PlanOffer?
    @Published private(set) var experimentVariants: [String: String] = [:]
    @Published private(set) var experimentIds: [String: String] = [:]
    /// The App Store storefront's country, read once from StoreKit and sent
    /// with every balance request so the tier follows the store's territory.
    private(set) var storefrontCountry: String?
    private var storefrontResolved = false
    /// The one StoreKit storefront lookup. A balance read waits on it at most
    /// storefrontLookupTimeout and then reads without it, as with no
    /// storefront (the server resolves the tier from the request); a late
    /// answer serves the reads after it.
    private var storefrontLookup: Task<String?, Never>?
    /// Seconds a balance read waits on the storefront. StoreKit's lookup has
    /// no deadline and can't be cancelled, and while a read waited on it
    /// isLoading held the welcome screen's Enter disabled (found with the App
    /// Store review rejection of iOS 2026.11.19). Non-positive reads at once
    /// unless the lookup has already answered.
    private let storefrontLookupTimeout: TimeInterval
    private let lookupStorefrontCountry: () async -> String?

    /// Whether the plan response has assigned the in-app offer surface. This
    /// app shows the welcome offer only then, so it is what the sdk's welcome
    /// offer decision takes as whether the offer can be shown here at all.
    var offerExperimentAssigned: Bool {
        experimentVariants[SdkExperimentSurfaceOfferInApp] != nil
    }

    /// The in-app offer surface's assignment: the intro plan step and the
    /// final offer screen show the welcome offer unless the network is in the
    /// holdout, or the server has not assigned it at all (the sdk's welcome
    /// offer decision, SdkWelcomeOfferShows).
    var offerScreenEnabled: Bool {
        SdkWelcomeOfferShows(offerExperimentVariant, offerExperimentAssigned)
    }

    var offerExperimentId: String {
        experimentIds[SdkExperimentSurfaceOfferInApp] ?? ""
    }

    var offerExperimentVariant: String {
        experimentVariants[SdkExperimentSurfaceOfferInApp] ?? ""
    }

    /// The storefront country's name in the user's language, for the regional tier's billing line.
    var storefrontCountryName: String? {
        guard let storefrontCountry else { return nil }
        return Locale.current.localizedString(forRegionCode: storefrontCountry)
    }

    /**
     * The crypto payments the balance carries (crypto-pay CONTRACT §2.2), for
     * the direct-download build's method row and account screen; the App
     * Store builds show none of them. Per plan a coin can buy (yearly,
     * yearly_onboarding): the SDK's coin tabs (CryptoPaymentTabs) over
     * `crypto_assets`, which follow Card on the row: USDC on Solana, Zcash,
     * Monero and More coins. No tab (or nothing yet) shows no method row.
     */
    @Published private(set) var cryptoPaymentTabs: [String: [CryptoPayTab]] = [:]
    /// The network's latest one-time crypto credit whose grace has not ended.
    @Published private(set) var cryptoTerm: CryptoTerm?
    /// The current subscription's store family (ClassifySubscriptionStore):
    /// "crypto" for a one-time crypto year and "gift" for a redeemed gift
    /// year, neither of which renews.
    @Published private(set) var currentSubscriptionStoreClass: String = ""

    /// The payment the store is retrying after it did not go through, for
    /// the plan cards' notice in every build: set exactly while the sdk's
    /// subscription state carries one (see PaymentPastDue).
    @Published private(set) var paymentPastDue: PaymentPastDue?
    /// The free trial's status line on the plan cards (TrialStatusLine), while
    /// the network is in a store's free trial.
    @Published private(set) var trialStatus: TrialStatus?

    /// The sdk's subscription state for this session (SubscriptionState): every
    /// balance read here is fed to it, and the notice and the trial come from it.
    private let subscriptionState: SubscriptionStateTracking
    /// Applies its trial reminder plan to the local notification.
    private let trialReminder: TrialReminderScheduler
    private var trialReminderSwitch: AnyCancellable?

    /// The method row's coin tabs for the plan a coin buys on a surface: the
    /// welcome offer while one is active, else yearly.
    func cryptoPaymentTabs(offerActive: Bool) -> [CryptoPayTab] {
        cryptoPaymentTabs[PaymentMethodRules.coinPlan(offerActive: offerActive)] ?? []
    }


    init(
        urApiService: UrApiServiceProtocol,
        isPro: Bool,
        refreshJwt: @escaping () -> Void,
        planLoaded: @escaping (Bool) -> Bool = { _ in false },
        planReadFailed: @escaping () -> Void = {},
        lowDataWarning: @escaping (SdkSubscriptionBalanceResult) -> LowDataWarningReading = { _ in LowDataWarningReading() },
        purchaseConfirmation: PurchaseConfirming,
        storefrontLookupTimeout: TimeInterval = 2,
        lookupStorefrontCountry: @escaping () async -> String? = SubscriptionBalanceViewModel.appStoreStorefrontCountry,
        // the session's SubscriptionStateTracker; none shows nothing
        subscriptionState: SubscriptionStateTracking? = nil
    ) {
        self.urApiService = urApiService
        self.refreshJwt = refreshJwt
        self.planLoaded = planLoaded
        self.planReadFailed = planReadFailed
        self.lowDataWarning = lowDataWarning
        self.isPro = isPro
        self.purchaseConfirmation = purchaseConfirmation
        self.storefrontLookupTimeout = storefrontLookupTimeout
        self.lookupStorefrontCountry = lookupStorefrontCountry
        let subscriptionState = subscriptionState ?? NoSubscriptionState()
        self.subscriptionState = subscriptionState
        self.trialReminder = TrialReminderScheduler(makePlan: { enabled, scheduledReminderId in
            subscriptionState.trialReminderPlan(enabled: enabled, scheduledReminderId: scheduledReminderId)
        })
        purchaseConfirmation.setForeground(active)
        purchaseConfirmation.onStateChanged = { [weak self] state in
            self?.purchaseConfirmationStateChanged(state)
        }
        subscriptionState.onChange = { [weak self] in
            self?.subscriptionStateChanged()
        }
        // the switch in Settings, from any window
        trialReminderSwitch = TrialReminderPreference.shared.$enabled.dropFirst().sink { [weak self] _ in
            self?.trialReminder.apply()
        }
        // at start: the sdk leaves the reminder as it is until the trial is
        // known (TrialReminderScheduler)
        trialReminder.apply()
    }

    deinit {
        backgroundPollingTimer?.invalidate()
    }

    func setActive(_ nextActive: Bool) {
        guard active != nextActive else {
            return
        }
        active = nextActive
        // the confirmation budget pauses and resumes with the app
        purchaseConfirmation.setForeground(active)

        if !active {
            pauseTimers()
            return
        }

        if !isPolling && !isPro {
            startBackgroundPolling()
        }
    }
    
    func updateIsPro(_ isPro: Bool) {
        
        print("updating is pro in SubscriptionBalanceViewModel")
        
        guard isPro != self.isPro else { return }
        self.isPro = isPro

        // If user becomes Pro, stop background polling; if they revert, start it
        if isPro {
            stopPolling()
        } else {
            stopPolling()
            if active {
                startBackgroundPolling()
            }
        }
        
    }
    
    private func setIsPolling(_ isPolling: Bool) {
        if self.isPolling != isPolling {
            self.isPolling = isPolling
        }
    }
    
//    func setCurrentPlan(_ plan: Plan) {
//        self.currentPlan = plan
//    }
    
    private func resolveStorefrontIfNeeded() async {
        guard !storefrontResolved else { return }
        // no App Store storefront on the direct-download build: the server
        // resolves the tier from the request
        #if DIRECT_DOWNLOAD
        storefrontResolved = true
        #else
        let lookup: Task<String?, Never>
        if let storefrontLookup {
            lookup = storefrontLookup
        } else {
            let lookupStorefrontCountry = self.lookupStorefrontCountry
            lookup = Task { await lookupStorefrontCountry() }
            storefrontLookup = lookup
        }
        guard let country = await taskValue(lookup, within: storefrontLookupTimeout) else {
            print("\(domain) no App Store storefront within \(storefrontLookupTimeout)s; reading the balance without it")
            return
        }
        storefrontCountry = country
        storefrontResolved = true
        #endif
    }

    /// The App Store storefront's country, from StoreKit; nil without one.
    /// The direct-download build has no storefront.
    nonisolated static func appStoreStorefrontCountry() async -> String? {
        #if DIRECT_DOWNLOAD
        return nil
        #else
        return await Storefront.current?.countryCode
        #endif
    }

    /// Reads the tier, the offer and the assignments off a balance result.
    func applyPlanData(_ result: SdkSubscriptionBalanceResult) {
        if let tier = result.priceTier {
            let next = PlanTier(
                name: tier.name,
                yearlyUsd: tier.yearlyUsd,
                monthlyUsd: tier.monthlyUsd,
                isRegional: tier.isRegional()
            )
            if next != priceTier { priceTier = next }
        }
        applyOffer(result.onboardingOffer)
        if let experiments = result.experiments {
            var variants: [String: String] = [:]
            var ids: [String: String] = [:]
            for i in 0..<experiments.len() {
                if let assignment = experiments.get(i) {
                    variants[assignment.surface] = assignment.variant
                    ids[assignment.surface] = assignment.experimentId
                }
            }
            if variants != experimentVariants { experimentVariants = variants }
            if ids != experimentIds { experimentIds = ids }
        }
        applyCryptoPayments(result)
        applySubscriptionState(result)
        // the reminder test's arm and the dated "what changed" items
        Reengagement.shared.setPlan(result)
    }

    /// Feeds a balance result to the sdk's subscription state and shows what
    /// it makes of it: the payment failed notice (a balance without
    /// payment_past_due, or an older server's, clears it) and the trial. The
    /// details the trial needs come later, as a change.
    func applySubscriptionState(_ result: SdkSubscriptionBalanceResult) {
        subscriptionState.updateBalance(result)
        publishSubscriptionState()
    }

    /// The sdk's subscription state changed: a balance moved it, or its
    /// details read answered. The reminder follows.
    private func subscriptionStateChanged() {
        publishSubscriptionState()
        trialReminder.apply()
    }

    private func publishSubscriptionState() {
        let state = subscriptionState.state
        if state.paymentPastDue != paymentPastDue { paymentPastDue = state.paymentPastDue }
        if state.trial != trialStatus { trialStatus = state.trial }
    }

    /// A screen that shows the plan opened: the sdk reads the subscription's
    /// details again (the trial's end and price, and whether it renews).
    func refreshSubscriptionState() {
        subscriptionState.refresh()
    }

    /// The past-due notice's link, with a one-time auth code made for it (see
    /// PaymentPastDue.updatePaymentMethodURL).
    func updatePaymentMethodURL() async -> URL {
        let urApiService = self.urApiService
        return await PaymentPastDue.updatePaymentMethodURL {
            try await urApiService.createAuthCode().authCode
        }
    }

    /// Reads the crypto payment tabs (over the coins payable now and the ones
    /// the server cannot quote now, which stay greyed), the crypto term and the
    /// family of the store the plan row describes (planStore: a gift gives way
    /// to another store still billing) off a balance result (an older server
    /// sends none).
    func applyCryptoPayments(_ result: SdkSubscriptionBalanceResult) {
        let tabs = CryptoPaymentSdk.tabsByPlan(result.cryptoAssets, result.cryptoUnavailableAssets)
        if tabs != cryptoPaymentTabs { cryptoPaymentTabs = tabs }
        let term = CryptoPaymentSdk.term(result.cryptoTerm)
        if term != cryptoTerm { cryptoTerm = term }
        let storeClass = CryptoPaymentSdk.storeClass(planStore(
            currentStore: result.currentSubscription?.store ?? "",
            activeStores: CryptoPaymentSdk.stores(result.subscriptions)
        ))
        if storeClass != currentSubscriptionStoreClass { currentSubscriptionStoreClass = storeClass }
    }

    private func applyOffer(_ offer: SdkOnboardingOffer?) {
        var next: PlanOffer? = nil
        if let offer, offer.isActive() {
            let expiresAt = Date(timeIntervalSince1970: TimeInterval(offer.expiresAtUnixMillis()) / 1000)
            let issued = PlanOffer(
                percentOff: offer.percentOff,
                monthsFree: offer.monthsFree,
                expiresAt: expiresAt,
                appleOfferCode: offer.appleOfferCode
            )
            // an offer this build cannot redeem at its price (the App Store
            // build without an offer code) is not shown on any surface
            if WelcomeOfferSurface.redeemable(issued, distribution: .current) {
                next = issued
            }
        }
        if next != onboardingOffer { onboardingOffer = next }
    }

    /// Issues the welcome offer for this network (the server returns the
    /// existing one on a repeat call) and publishes it. Nothing happens for the
    /// holdout, and a failure leaves the surface without an offer.
    func issueOnboardingOffer(surface: String) async {
        guard offerScreenEnabled || surface == SdkOfferSurfaceAccount else { return }
        if onboardingOffer != nil { return }
        do {
            let offer = try await urApiService.issueOnboardingOffer(surface: surface, storefrontCountry: storefrontCountry)
            applyOffer(offer)
        } catch {
            print("\(domain) error issuing the onboarding offer \(error)")
        }
    }
    
    func fetchSubscriptionBalance() async {
        
        print("fetchSubscriptionBalance hit. isLoading? \(self.isLoading)")
        
        if self.isLoading { return }
        
        self.isLoading = true
        
        do {

            await resolveStorefrontIfNeeded()
            
            let result = try await urApiService.fetchSubscriptionBalance(storefrontCountry: storefrontCountry)

            applyPlanData(result)
            
            self.availableByteCount = Int(result.balanceByteCount)
            self.pendingByteCount = Int(result.openTransferByteCount)
            self.usedBalanceByteCount = Int(result.startBalanceByteCount) - self.availableByteCount - self.pendingByteCount
            self.startBalanceByteCount = Int(result.startBalanceByteCount)
            self.isGuest = result.guest
            if !self.isGuestKnown {
                self.isGuestKnown = true
            }

            // The server is the source of truth for Pro, and `currentSubscription` is
            // non-nil exactly when the network is Pro. The jwt's `pro` claim is baked
            // in when the token is issued, so it goes stale on BOTH an upgrade and a
            // lapse. Refresh the jwt whenever the two disagree, in either direction.
            //
            // The downgrade case used to live inside `if let currentSubscription`,
            // which is nil precisely when the user is no longer pro -- so it could
            // never run. A lapsed subscriber kept showing "Supporter", kept Pro
            // behavior, and kept the upgrade CTA hidden until the app was relaunched.
            let serverIsPro = result.currentSubscription != nil

            // the Home Screen dashboard's balance bar reads this snapshot;
            // the tunnel extension refreshes it on its own slow cadence while
            // the tunnel is up, the app whenever it fetches
            let balanceSnapshot = WidgetBalanceSnapshot(
                updatedAt: Date(),
                startBalanceByteCount: result.startBalanceByteCount,
                balanceByteCount: result.balanceByteCount,
                openTransferByteCount: result.openTransferByteCount,
                isPro: serverIsPro
            )
            // saved on every fetch, so its time stamp tells the start connect
            // gate how fresh it is; the widgets reload only on a change
            let balanceChanged = balanceSnapshot.usedByteCount != lastWidgetBalanceSnapshot?.usedByteCount
                || balanceSnapshot.balanceByteCount != lastWidgetBalanceSnapshot?.balanceByteCount
                || balanceSnapshot.startBalanceByteCount != lastWidgetBalanceSnapshot?.startBalanceByteCount
            lastWidgetBalanceSnapshot = balanceSnapshot
            if WidgetSnapshotStore.save(balanceSnapshot) && balanceChanged {
                WidgetRefresh.reloadDashboard()
            }

            // The sdk decides Pro and the refresh (SubscriptionProTracker, in
            // DeviceManager): Pro is the server's from here on, and a claim
            // that disagrees asks for one refresh per stored jwt. The refresh
            // renews the client token and leaves the stored jwt, and its
            // claim, as it was, so asking whenever the two disagreed
            // refreshed on every poll (support inbox 8211).
            if planLoaded(serverIsPro) {
                refreshJwt()
            }

            // little data left: the sdk says when, once per threshold per
            // balance period. It only informs; nothing disconnects
            let lowData = lowDataWarning(result)
            if let warning = lowData.warning {
                let body = LowDataWarningNotice.body(warning)
                self.lowDataWarningMessage = body
                LowDataWarningNotice.post(body: body)
            } else if lowData.ended {
                // new data arrived since the warning showed: it is over
                // (owner, 2026-12-04), its alert and its notification
                dismissLowDataWarning()
                LowDataWarningNotice.withdraw()
            }

            self.isLoading = false
            self.errorFetchingSubscriptionBalance = false
            
            
        } catch(let error) {
            print("\(domain) error fetching subscription balance \(error)")
            self.isLoading = false
            self.errorFetchingSubscriptionBalance = true
            // an error or no result: the plan is the server's last answer, or
            // not known yet, never Free (support inbox 4074)
            planReadFailed()
        }

    }
    
    private func startBackgroundPolling() {
        guard active, !isPro, !isPolling, backgroundPollingTimer == nil else {
            return
        }
        Task {
            
            await fetchSubscriptionBalance()
            
            if (self.isSupporterWithBalance()) {
                stopPolling()
                return
            }
            guard active, !isPro, !isPolling, backgroundPollingTimer == nil else {
                return
            }

            backgroundPollingTimer = Timer.scheduledTimer(
                withTimeInterval: backgroundPollingInterval,
                repeats: true
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.active else {
                        return
                    }
                    await self.fetchSubscriptionBalance()

                    if self.isSupporterWithBalance() {
                        self.stopPolling()
                    }
                }
            }
        }
    }
    
    /**
     * Start the post-purchase confirmation on the SDK controller. The
     * controller is started only for the confirmation (the balance itself is
     * fetched here, with the storefront the plan data needs), and with no
     * loaded snapshot it confirms on Pro with a positive balance, the rule
     * this poll always used.
     */
    func startPolling() {

        guard !isPolling else { return }

        backgroundPollingTimer?.invalidate()
        backgroundPollingTimer = nil

        // a fresh confirmation attempt: clear any previous give-up
        if self.purchaseConfirmationTimedOut {
            self.purchaseConfirmationTimedOut = false
        }
        self.setIsPolling(true)

        // confirmation first, so the controller starts with the budget armed
        // and no baseline snapshot
        purchaseConfirmation.startPurchaseConfirmation()
        purchaseConfirmation.start()
    }

    private func purchaseConfirmationStateChanged(_ state: String) {
        guard isPolling else {
            // a stop (or the idle that follows it) after this view model moved on
            return
        }
        switch state {
        case SdkPurchaseConfirmationStateConfirmed:
            endPurchaseConfirmation()
            // the server reflects the purchase: load it here, which also
            // refreshes the jwt to pro
            Task {
                await fetchSubscriptionBalance()
            }
        case SdkPurchaseConfirmationStateConfirmationGaveUp:
            /**
             * Give up waiting for the server to confirm the purchase. The money was
             * taken by StoreKit; we simply could not verify the entitlement in time (a
             * lost or slow App Store webhook). Raise the flag so the UI can show a real
             * message -- the purchase is still likely to land, and the background poll
             * and the next app launch will pick it up.
             */
            endPurchaseConfirmation()
            if !purchaseConfirmationTimedOut {
                purchaseConfirmationTimedOut = true
            }
            if active && !isPro {
                startBackgroundPolling()
            }
        default:
            break
        }
    }

    private func endPurchaseConfirmation() {
        setIsPolling(false)
        purchaseConfirmation.stop()
    }

    /**
     * The server refused a purchase because the network is a legacy guest
     * (`guest_sign_in_required`): the app had not read the server's `guest`
     * yet. The refusal reads the same live auth methods, so the network is a
     * guest until a sign-in method is added, which the next balance read
     * reflects. GuestPurchaseGate opens the add-sign-in sheet from this.
     */
    func serverRefusedGuestPurchase() {
        isGuest = true
    }

    func clearPurchaseConfirmationTimeout() {
        if purchaseConfirmationTimedOut {
            purchaseConfirmationTimedOut = false
        }
    }

    /// The low-data warning's alert was dismissed.
    func dismissLowDataWarning() {
        if lowDataWarningMessage != nil {
            lowDataWarningMessage = nil
        }
    }

    /**
     * The store refused the purchase this poll confirms: the server turned
     * the card down after checkout (a yearly trial whose card failed its CVC
     * check, StripeSubscriptionStore.purchaseRefusal). No Pro is coming, so
     * the confirmation ends now instead of spending its budget and then
     * saying the purchase may still land, and a give-up it already raised is
     * cleared: the refusal takes its place. The balance goes back to the
     * background poll, as after a give-up.
     */
    func cancelPurchaseConfirmation() {
        if isPolling {
            endPurchaseConfirmation()
        }
        clearPurchaseConfirmationTimeout()
        if active && !isPro {
            startBackgroundPolling()
        }
    }
    
    func isSupporterWithBalance() -> Bool {
        print("is supporter with balance? pro=\(isPro) availableByteCount=\(self.availableByteCount)")
        return isPro && self.availableByteCount > 0
    }
    
    func stopPolling() {
        if isPolling {
            endPurchaseConfirmation()
        }
        backgroundPollingTimer?.invalidate()
        backgroundPollingTimer = nil
    }

    private func pauseTimers() {
        backgroundPollingTimer?.invalidate()
        backgroundPollingTimer = nil
    }
    
}

/**
 * The purchase-confirmation half of the SDK SubscriptionBalanceViewController,
 * as the view model drives it (a protocol so tests can drive the states).
 * State changes arrive on the main actor.
 */
@MainActor
protocol PurchaseConfirming: AnyObject {
    var onStateChanged: ((String) -> Void)? { get set }
    func start()
    func stop()
    func setForeground(_ foreground: Bool)
    func startPurchaseConfirmation()
}

/**
 * The SDK controller, closed with this object. Its listener fires on a Go
 * thread; states are hopped to the main actor in order.
 */
@MainActor
final class SdkPurchaseConfirmation: PurchaseConfirming {

    var onStateChanged: ((String) -> Void)?

    private let controller: SdkSubscriptionBalanceViewController?
    private var listenerSub: SdkSubProtocol?

    init(api: SdkApi) {
        controller = SdkNewSubscriptionBalanceViewController(api)
        listenerSub = controller?.add(PurchaseConfirmationListener { [weak self] state in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.onStateChanged?(state)
                }
            }
        })
    }

    func start() {
        controller?.start()
    }

    func stop() {
        controller?.stop()
    }

    func setForeground(_ foreground: Bool) {
        controller?.setForeground(foreground)
    }

    func startPurchaseConfirmation() {
        controller?.startPurchaseConfirmation()
    }

    deinit {
        listenerSub?.close()
        controller?.close()
    }
}

private class PurchaseConfirmationListener: NSObject, SdkPurchaseConfirmationListenerProtocol {
    private let callback: (String) -> Void

    init(callback: @escaping (String) -> Void) {
        self.callback = callback
    }

    func purchaseConfirmationStateChanged(_ state: String?) {
        callback(state ?? "")
    }
}

/// `task`'s value, or nil when it has not answered within `timeout` seconds.
/// The task keeps running, and a later wait gets its answer: this bounds an
/// await that has no deadline and can't be cancelled, such as StoreKit's
/// storefront lookup.
func taskValue<Value: Sendable>(_ task: Task<Value, Never>, within timeout: TimeInterval) async -> Value? {
    await withCheckedContinuation { (continuation: CheckedContinuation<Value?, Never>) in
        let once = TaskValueResume(continuation)
        let bound = Task {
            do {
                try await Task.sleep(nanoseconds: UInt64(max(0, timeout) * 1_000_000_000))
            } catch {
                // the answer came first
                return
            }
            once.resume(returning: nil)
        }
        Task {
            let value = await task.value
            // resumed before the bound is cancelled, so the bound can't win
            once.resume(returning: value)
            bound.cancel()
        }
    }
}

/// Resumes exactly once, whichever of the answer and the bound lands first.
private final class TaskValueResume<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value?, Never>?

    init(_ continuation: CheckedContinuation<Value?, Never>) {
        self.continuation = continuation
    }

    func resume(returning value: Value?) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: value)
    }
}
