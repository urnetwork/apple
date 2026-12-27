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
 * The network's balance and plan, as the plan cards, the usage bar and the
 * purchase flows draw them. The SDK's SubscriptionBalanceViewController reads
 * them (owner 2026-12-08: every app onto that controller; Apple first): its
 * background poll and the rule that stops it (Pro with data left and nothing
 * pending), its read on every return to the foreground, Pro or not, and the
 * purchase confirmation's poll. This view model applies what it reads.
 *
 * It used to run its own 30 s poll, started only while the network was not
 * Pro, so a plan bought or lapsed on the web stayed stale on iOS and macOS
 * until Account opened or the app relaunched.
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
     * The SDK's SubscriptionBalanceViewController for this session: the
     * balance poll, the foreground read and the post-purchase confirmation
     * (finding A2: 5 s polls against a 120 s polling BUDGET that pauses while
     * the app is inactive, ending in a terminal confirmed / gave-up state).
     */
    private let balanceController: SubscriptionBalanceControlling

    /**
     * True when the confirmation poll gave up without the server ever confirming Pro.
     * StoreKit took the money but we could not verify the entitlement, so the UI must
     * SAY that -- it is the difference between "we're still working on it" and an
     * endless spinner.
     */
    @Published private(set) var purchaseConfirmationTimedOut: Bool = false
    
    private var active = false
    /// A balance was applied this session (applyBalance): the figures show it
    /// from then on, through a later failed read too.
    @Published private(set) var balanceLoaded = false

    /**
     * The balance figures' state: the usage bar's split and its Daily Data
     * Balance. The balance once a read loaded it, a spinner while the first
     * read is on its way, and the failure with a retry once a read failed, or
     * ran past the sdk controller's deadline, with none loaded. The figures
     * used to print "0 B" before the server answered, and a read whose answer
     * never came back kept them there (monitor alert 213); the sdk now fails
     * such a read at its deadline (SubscriptionBalanceViewController).
     */
    var balanceFiguresLoad: SectionLoad {
        SectionLoad.of(
            hasData: balanceLoaded,
            settled: balanceLoaded,
            failed: errorFetchingSubscriptionBalance
        )
    }
    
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
    /// answer and not the default: the plans for Burner and Bot wait for it
    /// (ComputePlans.guestId).
    @Published private(set) var isGuestKnown: Bool = false
    @Published private(set) var earlyAccess: EarlyAccessState?

    /// Discard the previous place and links immediately. RefreshThen waits
    /// for a read started after the tap, even during another balance read.
    func refreshEarlyAccess() async {
        earlyAccess = nil
        _ = await balanceController.refresh()
    }

    /**
     * The server takes this network's payment while it is a guest
     * (`guest_can_pay`), so it pays first and adds a sign-in after
     * (guestSignInAsked). False until the server says so, and always with an
     * older one, where a guest adds the sign-in first (GuestAccount).
     */
    @Published private(set) var guestCanPay: Bool = false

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

    /// The low-data warning's message while its alert shows (LowDataWarningAlert).
    @Published private(set) var lowDataWarningMessage: String?

    // the last balance published for the Home Screen dashboard, so the
    // sdk's poll only rewrites the snapshot (and reloads the widget) on change.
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
    /// The server has issued this network a welcome offer, in any state
    /// (the balance carries it once issued, expired and redeemed included):
    /// the out-of-data moment issues one only when none ever was.
    private(set) var onboardingOfferEverIssued = false
    /// Takes the published offer off when it expires (applyOffer).
    private var offerExpiry: Task<Void, Never>?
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
    /// That store itself, as the server names it (planStore).
    @Published private(set) var currentSubscriptionStore: String = ""

    /// The payment the store is retrying after it did not go through, for
    /// the plan cards' notice in every build: set exactly while the sdk's
    /// subscription state carries one (see PaymentPastDue).
    @Published private(set) var paymentPastDue: PaymentPastDue?
    /// Another plan beside a crypto payment, for the plan cards' notice in
    /// every build (see OtherPlan); nil too once the user closed it.
    @Published private(set) var otherPlan: OtherPlan?
    /// The free trial's status line on the plan cards (TrialStatusLine), while
    /// the network is in a store's free trial.
    @Published private(set) var trialStatus: TrialStatus?
    /// A guest that has paid is asked to add a sign-in now, by the sdk: right
    /// after the payment and at every start until there is one, unless it was
    /// put off since this start (GuestPaidSignInPresenter).
    @Published private(set) var guestSignInAsked = false
    /// Counts what the sdk's subscription state took in. A view that asks it
    /// (buyProOffer, planNote) is drawn again as it changes.
    @Published private(set) var subscriptionStateRevision = 0
    /// Hears whether a sign out would lose what the guest paid for, each time
    /// the state changes once a balance was read (GuestPaidSignOut). Before
    /// that it hears nothing: a window opened anew must not take back what the
    /// one before it read.
    var onAsksBeforeSignOut: ((Bool) -> Void)? {
        didSet {
            tellAsksBeforeSignOut()
        }
    }
    private var subscriptionStateHasBalance = false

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
        refreshJwt: @escaping () -> Void,
        planLoaded: @escaping (Bool) -> Bool = { _ in false },
        planReadFailed: @escaping () -> Void = {},
        lowDataWarning: @escaping (SdkSubscriptionBalanceResult) -> LowDataWarningReading = { _ in LowDataWarningReading() },
        balanceController: SubscriptionBalanceControlling,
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
        self.balanceController = balanceController
        self.storefrontLookupTimeout = storefrontLookupTimeout
        self.lookupStorefrontCountry = lookupStorefrontCountry
        let subscriptionState = subscriptionState ?? NoSubscriptionState()
        self.subscriptionState = subscriptionState
        self.trialReminder = TrialReminderScheduler(makePlan: { enabled, scheduledReminderId in
            subscriptionState.trialReminderPlan(enabled: enabled, scheduledReminderId: scheduledReminderId)
        })
        balanceController.onBalance = { [weak self] result in
            self?.applyBalance(result)
        }
        balanceController.onFetchFailed = { [weak self] message in
            self?.balanceFetchFailed(message)
        }
        balanceController.onConfirmationStateChanged = { [weak self] state in
            self?.purchaseConfirmationStateChanged(state)
        }
        // the session's poll, from sign-in to sign-out: paused until the app
        // is active (setActive)
        balanceController.setForeground(active)
        balanceController.start()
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

    /// The app is active (or not): the sdk's poll and the confirmation budget
    /// pause with it, and every return reads the balance again, Pro or not,
    /// so a plan bought or lapsed on the web shows on the next foreground.
    func setActive(_ nextActive: Bool) {
        guard active != nextActive else {
            return
        }
        active = nextActive
        balanceController.setForeground(active)
        if active && !balanceLoaded {
            // the session's first read, which the welcome screen waits on
            // (isLoading), with the App Store storefront the plan fields need
            Task { await fetchSubscriptionBalance() }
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
        // two levels: the outer nil is no answer within the bound (a later
        // read waits on the lookup again), the inner one StoreKit's answer of
        // no storefront
        guard let answer = await taskValue(lookup, within: storefrontLookupTimeout) else {
            print("\(domain) no App Store storefront within \(storefrontLookupTimeout)s; reading the balance without it")
            return
        }
        storefrontCountry = answer
        storefrontResolved = true
        // sent with every read from now on; a change reads again. No
        // storefront is the sdk's "" (its default, as on the desktop and the
        // web): the server resolves the tier from the request
        balanceController.setStorefrontCountry(answer ?? "")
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
        earlyAccess = EarlyAccessState.read(
            SdkNewEarlyAccessSnapshot(EarlyAccessProgram.sidecar, result, result.guest)
        )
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
        subscriptionStateHasBalance = true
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
        if state.otherPlan != otherPlan { otherPlan = state.otherPlan }
        if state.trial != trialStatus { trialStatus = state.trial }
        let asked = state.guestSignIn == SdkGuestSignInAfterPayment
        if asked != guestSignInAsked { guestSignInAsked = asked }
        subscriptionStateRevision += 1
        tellAsksBeforeSignOut()
    }

    private func tellAsksBeforeSignOut() {
        guard subscriptionStateHasBalance else {
            return
        }
        onAsksBeforeSignOut?(subscriptionState.asksBeforeSignOut)
    }

    /// The button that sells Pro beside the plan shown, nil for none.
    func buyProOffer(_ shownPlan: ShownPlan) -> BuyProOffer? {
        subscriptionState.buyProOffer(shownPlan: shownPlan.sdkPlan)
    }

    /// Whether the network can buy Pro at all: not a Team. For the last
    /// question before a payment opens (ProSaleGate).
    func canBuyPro() -> Bool {
        subscriptionState.canBuyPro()
    }

    /// The line under the button that buys a plan, nil for none: a plan bought
    /// while there is paid time left starts when that ends.
    func planNote(_ plan: PaymentOption, card: Bool) -> String? {
        SubscriptionStateText.buyProNote(subscriptionState.planNote(yearly: plan == .yearly, card: card))
    }

    /// The user put the request to add a sign-in off: it comes back at the next
    /// start.
    func putOffGuestSignIn() {
        subscriptionState.putOffGuestSignIn()
    }

    /**
     * The email or phone this network added before without entering its code,
     * which the request to add a sign-in goes on with; "" for none, also when
     * the account could not be read (the sign-in methods show then). Read from
     * the account only where the sdk could name one: a network with something
     * paid for and no guest any more.
     */
    func guestSignInCodeUserAuth() async -> String {
        guard subscriptionState.asksBeforeSignOut, !isGuest else {
            return ""
        }
        let user = try? await urApiService.networkUser()
        return subscriptionState.guestSignInCodeUserAuth(user)
    }

    /// A screen that shows the plan opened: the sdk reads the subscription's
    /// details again (the trial's end and price, and whether it renews).
    func refreshSubscriptionState() {
        subscriptionState.refresh()
    }

    /// The user closed the other-plan notice: the sdk keeps it closed, and its
    /// state comes back without it.
    func closeOtherPlanNotice() {
        subscriptionState.closeOtherPlanNotice()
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
        let store = planStore(
            currentStore: result.currentSubscription?.store ?? "",
            activeStores: CryptoPaymentSdk.stores(result.subscriptions)
        )
        if store != currentSubscriptionStore { currentSubscriptionStore = store }
        let storeClass = CryptoPaymentSdk.storeClass(store)
        if storeClass != currentSubscriptionStoreClass { currentSubscriptionStoreClass = storeClass }
    }

    /**
     * Publishes the welcome offer while the sdk says it can be redeemed
     * (`isRedeemable`: the server answered it active and not redeemed, and its
     * expiry is still ahead on this clock), and takes it off every surface
     * when it expires. The server's state alone kept an offer read before its
     * expiry on screen after it, and a tap then opened Apple's offer-code sheet
     * for a code the welcome offer's rules no longer covered (owner
     * 2026-12-08, "Yes, credit every paid one": the app stops showing the
     * welcome offer once it has expired).
     */
    private func applyOffer(_ offer: SdkOnboardingOffer?) {
        if offer != nil {
            onboardingOfferEverIssued = true
        }
        offerExpiry?.cancel()
        offerExpiry = nil
        var next: PlanOffer? = nil
        if let offer, offer.isRedeemable() {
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
                // read the same offer again when it expires: the sdk then
                // says it is not redeemable, and it goes
                let seconds = offer.secondsUntilExpiry() + 1
                offerExpiry = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
                    guard !Task.isCancelled else { return }
                    self?.applyOffer(offer)
                }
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
    
    /// Reads the balance now and returns once a read made after the call has
    /// settled (the sdk controller's RefreshThen): pull to refresh, the plan
    /// after a sign-in method was added, a redeem. What it read arrives first,
    /// through applyBalance or balanceFetchFailed.
    func fetchSubscriptionBalance() async {

        if self.isLoading { return }

        self.isLoading = true
        // the storefront the plan fields need, at most storefrontLookupTimeout
        await resolveStorefrontIfNeeded()
        _ = await balanceController.refresh()
        self.isLoading = false

    }

    /// A balance the sdk's controller read: the plan data, the usage bar's
    /// numbers, the guest status, the dashboard's snapshot, the jwt's Pro and
    /// the low-data warning.
    private func applyBalance(_ result: SdkSubscriptionBalanceResult) {

        balanceLoaded = true
        applyPlanData(result)
        
        self.availableByteCount = Int(result.balanceByteCount)
        self.pendingByteCount = Int(result.openTransferByteCount)
        // the sdk's rule, never below 0: the three counts are sampled on their
        // own, and the raw difference could print "-N B"
        self.usedBalanceByteCount = Int(SdkUsedBalanceByteCount(result))
        self.startBalanceByteCount = Int(result.startBalanceByteCount)
        self.guestCanPay = result.guestCanPay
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
            // the free plan's low-data notice is D4's alone (the connect
            // screen's banner and DataPlanAlertNotice below, with its Pro
            // pitch): the sdk's warning, alert and notification, is Pro's
            // (SPEC cross-app rules, 2026-12-15)
            if serverIsPro {
                let body = LowDataWarningNotice.body(warning)
                self.lowDataWarningMessage = body
                LowDataWarningNotice.post(body: body)
            }
        } else if lowData.ended {
            // new data arrived since the warning showed: it is over
            // (owner, 2026-12-04), its alert and its notification
            dismissLowDataWarning()
            LowDataWarningNotice.withdraw()
        }

        // most of today's free data used (SPEC D4): the free plan's
        // notification, at most once a UTC day, while the switch is on
        if !serverIsPro, lowDataAlertDue(
            planKnownFree: true,
            startBalanceByteCount: Int(result.startBalanceByteCount),
            availableByteCount: Int(result.balanceByteCount)
        ) {
            DataPlanAlertNotice.lowDataDue(availableByteCount: Int(result.balanceByteCount))
        }

        self.errorFetchingSubscriptionBalance = false

    }

    /// A read the sdk's controller made failed: its last answer stays.
    private func balanceFetchFailed(_ message: String) {
        print("\(domain) error fetching subscription balance \(message)")
        self.errorFetchingSubscriptionBalance = true
        // the plan is the server's last answer, or not known yet, never Free
        // (support inbox 4074)
        planReadFailed()
        // a read that can't reach the platform raises the app's prompt, as
        // every api call's failure does
        _ = reportUrnetworkReachability(NSError(domain: domain, code: 0, userInfo: [NSLocalizedDescriptionKey: message]))
    }
    
    /**
     * Start the post-purchase confirmation on the SDK controller: a plan
     * purchase (every purchase this app makes gives Pro), confirmed on the
     * server's Pro with data left, the rule this poll always used. A network
     * already Pro (a store's renewal, a restore) confirms at the next read. A
     * payment on an account that already was Pro (purchaseAwaitsCredit) is not
     * confirmed by that Pro: the balance has to grow, or the store hear that
     * the payment is credited (purchaseCredited), within the sdk's budget.
     */
    func startPolling() {

        guard !isPolling else { return }

        // a fresh confirmation attempt: clear any previous give-up
        if self.purchaseConfirmationTimedOut {
            self.purchaseConfirmationTimedOut = false
        }
        self.setIsPolling(true)

        if purchaseAwaitsCredit() {
            balanceController.startPurchaseConfirmation()
        } else {
            balanceController.startPlanPurchaseConfirmation()
        }
    }

    /// Whether the purchase being confirmed was made on an account that already
    /// was Pro, and is not known to be credited (MainView: the stores').
    var purchaseAwaitsCredit: () -> Bool = { false }
    /// Runs when the server's balance confirmed the purchase.
    var onPurchaseConfirmed: (() -> Void)?

    /// The server said the payment being confirmed is credited: the next read,
    /// which also refreshes the jwt, ends the confirmation.
    func purchaseCredited() {
        guard isPolling else {
            clearPurchaseConfirmationTimeout()
            return
        }
        balanceController.startPlanPurchaseConfirmation()
    }

    private func purchaseConfirmationStateChanged(_ state: String) {
        guard isPolling else {
            // a stop (or the idle that follows it) after this view model moved on
            return
        }
        switch state {
        case SdkPurchaseConfirmationStateConfirmed:
            // the read that confirmed it is applied (applyBalance), which also
            // refreshes the jwt to pro
            endPurchaseConfirmation()
            onPurchaseConfirmed?()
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
        default:
            break
        }
    }

    /// The terminal state was read: the sdk's controller goes back to idle,
    /// and its session poll goes on.
    private func endPurchaseConfirmation() {
        setIsPolling(false)
        balanceController.clearPurchaseConfirmation()
    }

    /**
     * The server refused a purchase because the network is a legacy guest
     * (`guest_sign_in_required`): the app had not read the server's `guest`
     * yet. The refusal reads the same live auth methods, so the network is a
     * guest until a sign-in method is added, which the next balance read
     * reflects. GuestPurchaseGate opens the add-sign-in sheet from this.
     */
    func serverRefusedGuestPurchase() {
        // refused as a guest, whatever the last balance said
        guestCanPay = false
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
     * cleared: the refusal takes its place. The sdk's session poll goes on.
     */
    func cancelPurchaseConfirmation() {
        if isPolling {
            setIsPolling(false)
            balanceController.cancelPurchaseConfirmation()
        }
        clearPurchaseConfirmationTimeout()
    }
    
}

/**
 * The SDK's SubscriptionBalanceViewController as the view model drives it (a
 * protocol so tests can drive it): the session's balance poll and its stop
 * rule, the read on every return to the foreground, the reads a screen waits
 * for, and the purchase confirmation. What it reads and every confirmation
 * state arrive on the main actor, in order.
 */
@MainActor
protocol SubscriptionBalanceControlling: AnyObject {
    /// A balance a read loaded.
    var onBalance: ((SdkSubscriptionBalanceResult) -> Void)? { get set }
    /// A read that failed, with its error; the last balance stays.
    var onFetchFailed: ((String) -> Void)? { get set }
    /// A purchase confirmation state (SdkPurchaseConfirmationState*).
    var onConfirmationStateChanged: ((String) -> Void)? { get set }
    func start()
    func stop()
    func setForeground(_ foreground: Bool)
    func setStorefrontCountry(_ country: String)
    /// Reads now and returns once a read made after the call has settled:
    /// true when it loaded, false when it failed or the session ended.
    func refresh() async -> Bool
    /// Confirms on the server's Pro with data left.
    func startPlanPurchaseConfirmation()
    /// Confirms on what changed since the last loaded balance: Pro, or more data.
    func startPurchaseConfirmation()
    func cancelPurchaseConfirmation()
    func clearPurchaseConfirmation()
}

/**
 * The SDK controller, for one signed-in session: started by the view model and
 * closed with this object. Its listeners fire on Go threads; what they carry
 * is hopped to the main actor in order.
 */
@MainActor
final class SdkSubscriptionBalance: SubscriptionBalanceControlling {

    var onBalance: ((SdkSubscriptionBalanceResult) -> Void)?
    var onFetchFailed: ((String) -> Void)?
    var onConfirmationStateChanged: ((String) -> Void)?

    private let controller: SdkSubscriptionBalanceViewController?
    private var listenerSubs: [SdkSubProtocol] = []

    init(api: SdkApi) {
        let controller = SdkNewSubscriptionBalanceViewController(api)
        self.controller = controller
        guard let controller else { return }
        // each change carries the read's whole answer; a change without one
        // (the session's start and end) carries nothing to apply
        if let sub = controller.add(SubscriptionBalanceChangeListener { [weak self, weak controller] in
            let result = controller?.getSubscriptionBalanceResult()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let result {
                        self?.onBalance?(result)
                    }
                }
            }
        }) {
            listenerSubs.append(sub)
        }
        if let sub = controller.add(SubscriptionBalanceFetchErrorListener { [weak self] message in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.onFetchFailed?(message)
                }
            }
        }) {
            listenerSubs.append(sub)
        }
        if let sub = controller.add(PurchaseConfirmationListener { [weak self] state in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.onConfirmationStateChanged?(state)
                }
            }
        }) {
            listenerSubs.append(sub)
        }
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

    func setStorefrontCountry(_ country: String) {
        controller?.setStorefrontCountry(country)
    }

    func refresh() async -> Bool {
        guard let controller else { return false }
        // the sdk tells the callback once, after the change listeners of the
        // same read, so the read is applied (main queue, in order) first
        return await withCheckedContinuation { continuation in
            controller.refreshThen(SubscriptionBalanceRefreshCallback { ok in
                DispatchQueue.main.async {
                    continuation.resume(returning: ok)
                }
            })
        }
    }

    func startPlanPurchaseConfirmation() {
        controller?.startPlanPurchaseConfirmation()
    }

    func startPurchaseConfirmation() {
        controller?.startPurchaseConfirmation()
    }

    func cancelPurchaseConfirmation() {
        controller?.cancelPurchaseConfirmation()
    }

    func clearPurchaseConfirmation() {
        controller?.clearPurchaseConfirmation()
    }

    deinit {
        for sub in listenerSubs {
            sub.close()
        }
        controller?.stop()
        controller?.close()
    }
}

private class SubscriptionBalanceChangeListener: NSObject, SdkSubscriptionBalanceChangeListenerProtocol {
    private let callback: () -> Void

    init(callback: @escaping () -> Void) {
        self.callback = callback
    }

    func subscriptionBalanceChanged() {
        callback()
    }
}

private class SubscriptionBalanceFetchErrorListener: NSObject, SdkSubscriptionBalanceFetchErrorListenerProtocol {
    private let callback: (String) -> Void

    init(callback: @escaping (String) -> Void) {
        self.callback = callback
    }

    func message(_ p0: String?) {
        callback(p0 ?? "")
    }
}

private class SubscriptionBalanceRefreshCallback: NSObject, SdkSubscriptionBalanceRefreshCallbackProtocol {
    private let callback: (Bool) -> Void

    init(callback: @escaping (Bool) -> Void) {
        self.callback = callback
    }

    func balanceRefreshed(_ ok: Bool) {
        callback(ok)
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
