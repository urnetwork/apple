//
//  ClientEvents.swift
//  URnetwork
//
//  The app-wide product-event sender. One SDK ClientEventQueue lives for the
//  length of a session (created when the device session comes up, flushed
//  and closed at sign-out); every event goes through the SDK's typed
//  constructors, so the app can only send names and props the server's
//  closed schema accepts. Batching, persistence and retries are the queue's.
//

import Foundation
import URnetworkSdk

/// The onboarding pages in order, as the events name them.
enum IntroStep: Int, CaseIterable {
    case welcome = 0
    case usage
    case participate
    case refer
    case quickConnect
    case offer

    var name: String {
        switch self {
        case .welcome: return "welcome"
        case .usage: return "usage"
        case .participate: return "participate"
        case .refer: return "refer"
        case .quickConnect: return "quickConnect"
        case .offer: return "offer"
        }
    }

    /// The route that presents the step, nil for the first page.
    init?(route: IntroductionRoute) {
        switch route {
        case .usage: self = .usage
        case .participate: self = .participate
        case .refer: self = .refer
        case .quickConnect: self = .quickConnect
        case .offer: self = .offer
        }
    }
}

/// Where a paywall was opened from, for its paywall.shown: an entry point
/// (the sdk's closed SdkPaywallEntryPoint* set, the same on every platform)
/// and, for a Pro feature gate, the SdkPaywallFeature* it is about.
struct PaywallEntry: Equatable {
    var entryPoint: String
    var feature: String = ""

    /// a plan button the user chose with no other reason in view: Get Pro,
    /// Upgrade, Change, Renew
    static let getPro = PaywallEntry(entryPoint: SdkPaywallEntryPointGetPro)
    /// the balance ran out or is running out
    static let outOfData = PaywallEntry(entryPoint: SdkPaywallEntryPointOutOfData)
    /// a payment that did not go through, or a refused purchase tried again
    static let paymentFailed = PaywallEntry(entryPoint: SdkPaywallEntryPointPaymentFailed)
    /// a campaign email's offer link
    static let emailLink = PaywallEntry(entryPoint: SdkPaywallEntryPointEmailLink)
    /// the onboarding's plan picker, its first page
    static let onboardingPlan = PaywallEntry(entryPoint: SdkPaywallEntryPointOnboardingPlan)
    /// the onboarding's welcome-offer page, its last
    static let onboardingOffer = PaywallEntry(entryPoint: SdkPaywallEntryPointOnboardingOffer)
    static let other = PaywallEntry(entryPoint: SdkPaywallEntryPointOther)

    /// a Pro feature the network does not have
    static func featureGate(_ feature: String) -> PaywallEntry {
        PaywallEntry(entryPoint: SdkPaywallEntryPointFeatureGate, feature: feature)
    }
}

/// Where a step's elapsed time comes from: the moment it was shown.
struct IntroStepTiming {
    private var starts: [IntroStep: Date] = [:]

    mutating func shown(_ step: IntroStep, at date: Date = Date()) {
        starts[step] = date
    }

    /// Milliseconds since the step was shown; zero when it never was.
    mutating func elapsedMillis(_ step: IntroStep, at date: Date = Date()) -> Int64 {
        guard let start = starts.removeValue(forKey: step) else { return 0 }
        return max(0, Int64(date.timeIntervalSince(start) * 1000))
    }
}

@MainActor
final class ClientEvents: ObservableObject {

    static let shared = ClientEvents()

    private var queue: SdkClientEventQueue?
    private weak var boundNetworkSpace: SdkNetworkSpace?
    private var timing = IntroStepTiming()

    static var platform: String {
        #if os(macOS)
        return SdkEventPlatformMacos
        #else
        return SdkEventPlatformIos
        #endif
    }

    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    static var locale: String {
        Locale.current.identifier
    }

    /// Binds the sender to the session's network space; a new cold start is
    /// a new session. Re-binding to the same space is a no-op.
    func start(networkSpace: SdkNetworkSpace) {
        if queue != nil, boundNetworkSpace === networkSpace {
            return
        }
        stop(timeoutMillis: 500)
        guard let queue = SdkNewClientEventQueue(networkSpace, Self.platform, Self.appVersion, Self.locale) else {
            return
        }
        queue.newSession()
        self.queue = queue
        boundNetworkSpace = networkSpace
    }

    /// Flushes what is pending (bounded by the timeout) and drops the queue;
    /// sign-out and a session change go through here.
    func stop(timeoutMillis: Int64 = 2000) {
        guard let queue else { return }
        queue.flushAndWait(timeoutMillis)
        queue.close()
        self.queue = nil
        boundNetworkSpace = nil
    }

    /// Sends what is pending without waiting; the background transition calls this.
    func flush() {
        queue?.flush()
    }

    /// The session's queue, for an sdk object that queues its own events
    /// (Reengagement); nil without a session.
    var eventQueue: SdkClientEventQueue? {
        queue
    }

    func add(_ event: SdkClientEvent?) {
        guard let event else { return }
        queue?.add(event)
    }

    // MARK: onboarding steps

    func stepShown(_ step: IntroStep) {
        timing.shown(step)
        add(SdkNewOnboardingStepShownEvent(step.name, step.rawValue, 0))
    }

    func stepCompleted(_ step: IntroStep) {
        add(SdkNewOnboardingStepCompletedEvent(step.name, step.rawValue, timing.elapsedMillis(step)))
    }

    func stepSkipped(_ step: IntroStep) {
        add(SdkNewOnboardingStepSkippedEvent(step.name, step.rawValue, timing.elapsedMillis(step)))
    }

    // MARK: the welcome offer

    func offerScreenShown(
        surface: String,
        experiment: String,
        variant: String,
        tier: String,
        priceShown: Double,
        currency: String,
        expiresInSeconds: Int64
    ) {
        add(SdkNewOfferScreenShownEvent(surface, experiment, variant, tier, priceShown, currency, expiresInSeconds))
    }

    func offerCardTapped(plan: String) {
        add(SdkNewOfferCardTappedEvent(plan))
    }

    func offerCtaTapped(plan: String, store: String = SdkEventStoreApple) {
        add(SdkNewOfferCtaTappedEvent(plan, store))
    }

    func offerDeclined(control: String, elapsedMillis: Int64) {
        add(SdkNewOfferDeclinedEvent(control, elapsedMillis))
    }

    /// `offer.screen.eligible`: the onboarding's welcome offer decision
    /// (SdkWelcomeOfferShows), sent in every arm, the holdout where it would
    /// have seen the offer, so the in-app offer experiments count the
    /// networks that reached it. None when this app cannot show the offer in
    /// any arm (`available` false); the server keeps the first per network
    /// and surface.
    func offerScreenEligible(surface: String, experiment: String, variant: String, available: Bool) {
        add(SdkNewOfferScreenEligibleEvent(surface, experiment, variant, available))
    }

    // MARK: the paywall

    /// paywall.shown: a surface that sells Pro was presented, opened from
    /// `entry`, with the welcome offer on it or not. Once per presentation:
    /// the caller guards it.
    func paywallShown(entry: PaywallEntry, offer: Bool) {
        add(SdkNewPaywallShownEvent(entry.entryPoint, entry.feature, offer))
    }

    // MARK: purchases

    /// The purchase attempt in flight, one at a time in the app: started by
    /// `startPurchase`, ended by `endPurchase`.
    private var purchaseAttempt: SdkPurchaseAttempt?

    /// The attempt in flight, for an end observed away from its start.
    var currentPurchase: SdkPurchaseAttempt? {
        purchaseAttempt
    }

    /// A purchase attempt (the sdk's PurchaseAttempt) for the purchase the
    /// user just committed to: sends its purchase.started, with the attempt's
    /// purchase_id, and first abandons an attempt an earlier purchase left
    /// open, so every start gets exactly one end. `store` is the App Store
    /// unless the caller sells through another one (the direct-download
    /// build's StripeSubscriptionStore, a coin's invoice).
    @discardableResult
    func startPurchase(store: String = SdkEventStoreApple, product: String, plan: String, trial: Bool, price: Double, currency: String) -> SdkPurchaseAttempt? {
        guard let attempt = SdkNewPurchaseAttempt(store, product, plan, trial, price, currency) else {
            return nil
        }
        if let previous = purchaseAttempt {
            add(previous.abandon())
        }
        purchaseAttempt = attempt
        add(attempt.start())
        return attempt
    }

    /// Sends `attempt`'s end, the one event `end` builds from it (complete,
    /// cancel, fail or abandon; the sdk builds nothing for an attempt already
    /// ended), and forgets the attempt.
    func endPurchase(_ attempt: SdkPurchaseAttempt?, _ end: (SdkPurchaseAttempt) -> SdkClientEvent?) {
        guard let attempt else { return }
        if purchaseAttempt === attempt {
            purchaseAttempt = nil
        }
        add(end(attempt))
    }

    /// A purchase.failed error class from an error: its type's name as a
    /// token (letters, digits, underscores and dots), never its message.
    static func errorClass(_ error: Error) -> String {
        let name = String(describing: type(of: error))
        let token = name.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == ".") }
        return token.isEmpty ? "error" : String(token.prefix(64))
    }

    /// A purchase that completed with no attempt in this process: a coin's
    /// invoice an earlier session started (CryptoInvoiceStore). Every purchase
    /// this process starts goes through `startPurchase`.
    func purchaseCompleted(store: String, product: String, plan: String, trial: Bool, price: Double, currency: String) {
        add(SdkNewPurchaseCompletedEvent(store, product, plan, trial, price, currency))
    }

    // MARK: activation

    private static let connectFirstKey = "clientEvents.connectFirst"

    /// Once per network: the first successful connection.
    func connectFirst(networkId: String) {
        let key = Self.connectFirstKey + "." + networkId
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        add(SdkNewConnectFirstEvent())
    }

    private static let widgetKindsKey = "clientEvents.widgetKinds"

    /// The widget kinds the app has seen placed; new ones are reported once.
    func widgetsPlaced(kinds: [String]) {
        let seen = Set(UserDefaults.standard.stringArray(forKey: Self.widgetKindsKey) ?? [])
        let fresh = Set(kinds).subtracting(seen)
        guard !fresh.isEmpty else { return }
        for kind in fresh.sorted() {
            add(SdkNewWidgetAddedEvent(kind))
        }
        UserDefaults.standard.set(Array(seen.union(fresh)).sorted(), forKey: Self.widgetKindsKey)
    }

    func feedbackSubmitted(rating: Int, reason: String, text: String) {
        add(SdkNewFeedbackSubmittedEvent(rating, reason, text))
    }

    func signupOptoutChanged(productUpdates: Bool) {
        add(SdkNewSignupOptoutChangedEvent(productUpdates))
    }

    // MARK: the out-of-data upsell and the data and plan alerts

    /// `alert.data_low.shown` or `alert.pro_ending.shown`: the banner showed
    /// (once per UTC day, DataPlanAlertsPreference.bannerShown).
    func dataPlanAlertShown(_ kind: DataPlanAlertKind) {
        add(Self.namedEvent("alert.\(kind.rawValue).shown", props: [:]))
    }

    /// `upsell.out_of_data.shown`: the out-of-data upsell showed, on the free
    /// plan or Pro, offering the welcome offer, the trial or data.
    func outOfDataUpsellShown(_ offer: OutOfDataOffer) {
        add(Self.namedEvent("upsell.out_of_data.shown", props: Self.upsellProps(offer)))
    }

    /// `upsell.out_of_data.tapped`: its action was tapped.
    func outOfDataUpsellTapped(_ offer: OutOfDataOffer) {
        add(Self.namedEvent("upsell.out_of_data.tapped", props: Self.upsellProps(offer)))
    }

    static func upsellProps(_ offer: OutOfDataOffer) -> [String: String] {
        ["plan": OutOfDataUpsell.eventPlan(offer), "offer": offer.rawValue]
    }

    /**
     * An event the sdk has no constructor for yet (the four above, owner
     * 2026-12-15): built from its wire form, which the queue sends as it is
     * (ClientEvent.UnmarshalJSON; the queue fills the platform, the version,
     * the locale and the session). Best-effort: the server refuses an event
     * it does not know on its own, and nothing waits on it. Replace with the
     * sdk's New*Event constructors once it has them.
     */
    static func namedEvent(_ name: String, props: [String: String], at: Date = Date()) -> SdkClientEvent? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var wire: [String: Any] = ["name": name, "at": formatter.string(from: at)]
        if !props.isEmpty {
            wire["props"] = props
        }
        guard let data = try? JSONSerialization.data(withJSONObject: wire) else {
            return nil
        }
        let event = SdkClientEvent()
        do {
            try event.unmarshalJSON(data)
        } catch {
            return nil
        }
        return event
    }
}

/// The widget kinds as the events name them.
enum WidgetEventKind {
    static func name(forWidgetKind kind: String) -> String? {
        switch kind {
        case WidgetKinds.dashboard: return "dashboard"
        case WidgetKinds.providerGlobe: return "globe"
        case WidgetKinds.contracts: return "contracts"
        default: return nil
        }
    }
}
