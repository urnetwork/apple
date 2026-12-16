//
//  OutOfDataUpsell.swift
//  URnetwork
//
//  When the data runs out, Pro first, then data packs (owner 2026-12-15,
//  "implement these across all apps": mmm SPEC D1 to D4), and the alerts
//  before it does. The decisions here are pure, so they are tested; the
//  views and the notices read them.
//
//  - D1: a build sold through the App Store never links out to buy data. It
//    offers Redeem Balance Code with the plain where-to-buy line
//    (balance_code_where_to_buy). The direct-download Mac build (Developer
//    ID, DIRECT_DOWNLOAD) sells outside the store, so it also gets Buy data,
//    which opens ur.io/buy-data.
//  - D2: a network without Pro is offered Pro first: the welcome offer, which
//    this moment issues (surface out_of_data) when the network was never
//    issued one, while it can be shown; otherwise the regular upgrade sheet
//    and its trial. Never data packs.
//  - D3: a Pro network refused at its plan's data (the data limit path) is
//    offered data packs.
//  - D4: a banner when little of today's free data is left (free only), and
//    one when a year of Pro that does not renew is about to end, each with at
//    most one local notification (DataPlanAlertNotice).
//

import Foundation
import SwiftUI

/// What the app offers when the data runs out.
enum OutOfDataOffer: String, Equatable {
    /// the welcome offer on its own (OnboardingOfferSheet)
    case welcome
    /// the regular upgrade sheet: the plans, with the trial the store promises
    case trial
    /// a Pro network: data packs (Buy data where the build may sell them, and
    /// Redeem Balance Code)
    case data
}

/// Why the Pro offer opens: the data ran out (the upsell's own events go
/// out), or little is left (the low-data banner's and alert's Get Pro).
enum OutOfDataUpsellReason: Equatable {
    case outOfData
    case lowData
}

/// One ask for the out-of-data upsell, taken once by the connect view that
/// presents it (ConnectViewModel.takeOutOfDataUpsellRequest).
struct OutOfDataUpsellRequest: Equatable {
    let id = UUID()
    let reason: OutOfDataUpsellReason
}

enum OutOfDataUpsell {

    /// The welcome offer's surface for this moment (POST
    /// /onboarding/offer/issue `surface`). The sdk has no constant for it yet
    /// (its OfferSurface* stop at account); an older server answers "Unknown
    /// surface", which leaves the regular trial.
    static let offerSurface = "out_of_data"

    /// How long the moment waits for the offer to be issued before it shows
    /// the regular trial instead: the out-of-data moment and the low-data
    /// banner's Get Pro alike (SPEC P1, P2).
    static let offerIssueWait: TimeInterval = 4

    /// The longest Buy data waits for its disconnect to reach the sdk before
    /// it opens the page anyway (SPEC P3, the 10 s every app uses).
    static let buyDataDisconnectWait: TimeInterval = 10

    /// What to offer: data packs on Pro, else the welcome offer when it can
    /// be shown on its own (WelcomeOfferSurface.sheetEnabled), else the trial.
    static func offer(isPro: Bool, welcomeOfferShows: Bool) -> OutOfDataOffer {
        if isPro {
            return .data
        }
        return welcomeOfferShows ? .welcome : .trial
    }

    /// Whether the moment asks the server to issue the welcome offer first:
    /// no Pro, none ever issued to the network (an expired, redeemed or
    /// refused one is never issued again, and the trial shows), and the in-app
    /// offer test shows offers to this network (its holdout gets the trial).
    static func issuesOffer(isPro: Bool, offerEverIssued: Bool, offerScreenEnabled: Bool) -> Bool {
        !isPro && !offerEverIssued && offerScreenEnabled
    }

    /// The `plan` prop of the upsell's events.
    static func eventPlan(_ offer: OutOfDataOffer) -> String {
        offer == .data ? "pro" : "free"
    }

    /// The out-of-data action button (SPEC P17, never "Insufficient
    /// balance"): Get Pro on the free plan; on Pro, its D3 action, Buy data
    /// where the build may sell data (buyDataLink) and Redeem Balance Code
    /// where it may not (D1).
    static func action(isPro: Bool, distribution: BillingDistribution) -> OutOfDataAction {
        guard isPro else {
            return .getPro
        }
        return distribution.buyDataLink != nil ? .buyData : .redeemBalanceCode
    }
}

/// The out-of-data action button's words (OutOfDataUpsell.action).
enum OutOfDataAction: Equatable {
    case getPro
    case buyData
    case redeemBalanceCode

    var title: LocalizedStringKey {
        switch self {
        case .getPro:
            return "Get Pro"
        case .buyData:
            return "Buy data"
        case .redeemBalanceCode:
            return "Redeem Balance Code"
        }
    }
}

// MARK: - D1: where data is sold

/// ur.io's data packs, opened by Buy data on a build that may sell outside its
/// store.
let buyDataURL = URL(string: "https://ur.io/buy-data")!

extension BillingDistribution {

    /// Buy data's link: the direct download only. The App Store builds never
    /// show a button or a link that buys data outside the store (D1); they
    /// say where codes come from in plain text instead.
    var buyDataLink: URL? {
        switch self {
        case .appStore:
            return nil
        case .direct:
            return buyDataURL
        }
    }
}

/// What a Buy data tap does (buyDataStep).
enum BuyDataStep: Equatable {
    /// no connection in the way: the page opens at once
    case open
    /// the connection is dropped first, then the page opens
    case disconnectThenOpen
    /// the kill switch would drop the page's traffic: nothing opens, and the
    /// sheet says why
    case killSwitchBlocks
}

/**
 * What Buy data does before it opens ur.io/buy-data. At the data limit a
 * running connection holds all of its traffic in the tunnel until the user
 * disconnects (sdk/connect_start_gate.go), so the page cannot load through
 * it: a connection the user requested, however far it got (connecting,
 * connected, failed and still trying), is dropped first (SPEC D3 addendum,
 * owner 2026-12-15: "Disconnect first, say so"). With the app's kill switch on
 * and a tunnel there or coming, a disconnect leaves the tunnel up dropping
 * what it captures (VPNDesiredState.shouldRun), so nothing is dropped and
 * nothing opens (SPEC D3 addendum 2), as for the Mac App Store purchase
 * (ConnectViewModel.purchaseAroundConnection). Otherwise the page opens at
 * once. Never by exempting ur.io from the tunnel.
 */
func buyDataStep(connectionStatus: ConnectionStatus?, tunnelRunning: Bool, killSwitchOn: Bool) -> BuyDataStep {
    let requested = connectAttempt(connectionStatus: connectionStatus) == .alreadyConnected
    if killSwitchOn && (requested || tunnelRunning) {
        return .killSwitchBlocks
    }
    return requested ? .disconnectThenOpen : .open
}

// MARK: - D4: little of today's free data left

/// The share of the day's free data at or under which the low-data banner
/// shows: one fifth (20%).
let lowDataAlertShareDivisor = 5

/**
 * Whether the low-data banner shows: a plan known to be free, a day's grant
 * read, and some data still available but no more than a fifth of the day's
 * start (the numbers the usage bar shows: available is what new connections
 * can still reserve). None on Pro, and none at zero: out of data, the
 * out-of-balance notice and the upsell take over.
 */
func lowDataAlertDue(
    planKnownFree: Bool,
    startBalanceByteCount: Int,
    availableByteCount: Int
) -> Bool {
    guard planKnownFree, 0 < startBalanceByteCount, 0 < availableByteCount else {
        return false
    }
    return availableByteCount * lowDataAlertShareDivisor <= startBalanceByteCount
}

/// The UTC day of `date` ("2026-12-15"): the free data refreshes at 00:00 UTC,
/// so the low-data notification and the alerts' events count by it.
func utcDayKey(_ date: Date) -> String {
    let day = Int((date.timeIntervalSince1970 / 86_400).rounded(.down))
    let start = Date(timeIntervalSince1970: TimeInterval(day) * 86_400)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let parts = calendar.dateComponents([.year, .month, .day], from: start)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
}

// MARK: - D4: a year of Pro that does not renew

/// How long before a non-renewing Pro window ends its banner shows, and when
/// its one notification fires.
let proEndingLead: TimeInterval = 14 * 24 * 60 * 60

/// One store's Pro window, from GET /subscription/details.
struct ProWindow: Equatable {
    /// the sdk's ClassifySubscriptionStore family: stripe, apple, google,
    /// crypto, gift or other (manual, x402, gamma, ...)
    var storeClass: String
    /// when the window ends (and Pro with it, the grace included), nil when
    /// the server sent none
    var end: Date?
    /// the store bills again at the end
    var renews: Bool
    /// the server's store (market) id as sent, lowercased: "apple",
    /// "manual", "gamma", "x402", "apple_family", ...
    var store: String = ""
    /// the details' cadence: "yearly", "monthly" (SdkSubscriptionCadence*)
    /// or empty
    var cadence: String = ""
    /// the window is in a store's free trial
    var inTrial: Bool = false

    /**
     * Whether a store renews a window (SPEC P5): off when the store lets the
     * period run out, else its own answer when it gave one
     * (`autoRenewKnown`), and renewing when the answer is not known, for
     * every store: the server answers for gift, manual, coin and x402
     * windows itself, so an unknown answer is only ever a store lookup that
     * failed, and no banner claims an end it may not have. An App Store
     * family member's Pro rides on the organizer's subscription and renews
     * with it ("apple_family", which the server answers as not renewing).
     */
    static func renews(
        store: String,
        autoRenew: Bool,
        autoRenewKnown: Bool,
        cancelAtPeriodEnd: Bool
    ) -> Bool {
        if store.lowercased() == appleFamilyStore {
            return true
        }
        if cancelAtPeriodEnd {
            return false
        }
        return !autoRenewKnown || autoRenew
    }

    /// The server's market for an App Store family member's Pro
    /// (SubscriptionMarketAppleFamily).
    static let appleFamilyStore = "apple_family"
}

/// Whether the store family is a store subscription (Stripe, the App Store,
/// Google Play): with renewal off, its Renew goes where it is managed.
func proWindowStoreRenews(_ storeClass: String) -> Bool {
    storeClass == "stripe" || storeClass == "apple" || storeClass == "google"
}

/// The stores whose Pro ending may post the one local notification besides a
/// gift (SPEC P7): a manual grant, and a store subscription with renewal off
/// (Google Play, the App Store, a card, gamma). Coins and x402 never.
let proEndingNotifyingStores: Set<String> = ["manual", "google", "apple", "stripe", "gamma"]

/// Whether the end of a window of `store` (its family `storeClass`) may post
/// the Pro-ending notification (proEndingNotifyingStores, or a gift).
func proEndingStoreNotifies(store: String, storeClass: String) -> Bool {
    storeClass == "gift" || proEndingNotifyingStores.contains(store.lowercased())
}

/// When Pro ends with nothing to renew it, and whether its Renew is the
/// store's (turn renewal back on where it was bought) or a new purchase.
struct ProEnding: Equatable {
    /// for a crypto year, the grace's end (the window's end_time, the
    /// balance's CryptoTerm.graceEndTime), the date the server's pro_ending
    /// email names too
    var end: Date
    /// the window that ends last is a store subscription with renewal off:
    /// Renew goes where the subscription is managed (the Account screen),
    /// never a second purchase that would bill twice
    var renewsInStore: Bool
    /// the window that ends last is a crypto year: no prompt before its paid
    /// term ends (SPEC D4 addendum)
    var crypto: Bool = false
    /// the window that ends last is one whose end may post the local
    /// notification (proEndingStoreNotifies)
    var notifies: Bool = true
}

/**
 * The end of Pro when no window renews: every Pro window lets its period run
 * out (a crypto year, a gift, a manual grant, or a store subscription with
 * renewal off), and the latest end among them is when Pro stops. The banner
 * and its notification say "Your year of Pro", so only a year counts (SPEC
 * P6): nil when any window is in a store's free trial (the trial's own
 * reminder speaks for it) or when the window that ends last is a monthly
 * one. Nil too when there is no window, when any window renews (Pro goes
 * on), or when no window has an end. Several windows (SPEC P21): only the
 * windows in force at `now` count (one with no end is taken as in force),
 * so a renewing window that has already ended keeps no banner away.
 */
func nonRenewingProEnd(_ windows: [ProWindow], now: Date = Date()) -> ProEnding? {
    let current = windows.filter { window in window.end.map { now < $0 } ?? true }
    guard !current.isEmpty, !current.contains(where: { $0.renews || $0.inTrial }) else {
        return nil
    }
    guard let last = current.filter({ $0.end != nil }).max(by: { $0.end! < $1.end! }),
          let end = last.end else {
        return nil
    }
    guard last.cadence.lowercased() != proWindowCadenceMonthly else {
        return nil
    }
    return ProEnding(
        end: end,
        renewsInStore: proWindowStoreRenews(last.storeClass),
        crypto: subscriptionStoreIsCrypto(last.storeClass),
        notifies: proEndingStoreNotifies(store: last.store, storeClass: last.storeClass)
    )
}

/// SubscriptionDetail.cadence for a monthly plan (SdkSubscriptionCadenceMonthly).
let proWindowCadenceMonthly = "monthly"

/**
 * When the Pro-ending banner and notification may start: `proEndingLead`
 * before the end. A crypto year's end is its grace's end, and a crypto
 * renewal is never prompted before the paid term ends (the balance's
 * CryptoTerm.termEndTime), so it starts at the later of the two; with that
 * term unknown it never starts (SPEC D4 addendum).
 */
func proEndingPromptStart(_ ending: ProEnding, cryptoTermEnd: Date?) -> Date? {
    let lead = ending.end.addingTimeInterval(-proEndingLead)
    guard ending.crypto else {
        return lead
    }
    guard let cryptoTermEnd else {
        return nil
    }
    return max(lead, cryptoTermEnd)
}

/**
 * Whether the Pro ending gets its one local notification (SPEC P7): a gift
 * year, a manual window, or a store subscription with renewal off (Google
 * Play, the App Store, a card, gamma). A crypto year never: its renewal
 * notice is in the app only (ZCASH-CONTRACT §6.2), and the server emails at
 * 14 and 2 days before the grace ends (SPEC cross-app rules, 2026-12-15).
 * x402 never either.
 */
func proEndingNotifies(_ ending: ProEnding) -> Bool {
    ending.notifies && !ending.crypto
}

/// Whether the Pro-ending banner shows now: from its start
/// (proEndingPromptStart) until the end.
func proEndingDue(_ ending: ProEnding?, cryptoTermEnd: Date? = nil, now: Date) -> Bool {
    guard let ending, let start = proEndingPromptStart(ending, cryptoTermEnd: cryptoTermEnd) else {
        return false
    }
    return start <= now && now < ending.end
}

/// The alert banner the connect screen shows, the Pro one first.
enum DataPlanAlert: Equatable {
    /// little of today's free data is left: what is still available
    case lowData(availableByteCount: Int)
    /// a year of Pro that does not renew ends soon
    case proEnding(ProEnding)
}

/// The banner to show now, if any: Pro ending on Pro, low data on the plan
/// known to be free (never both). One dismissed today does not show again
/// until the next UTC day. On a screen that shows the crypto term notice
/// (the paid crypto year has ended, CryptoTermNotice), the notice is the one
/// renewal notice: no Pro-ending banner beside it (SPEC D4 addendum, P15).
func dataPlanAlert(
    isPro: Bool,
    planKnownFree: Bool,
    startBalanceByteCount: Int,
    availableByteCount: Int,
    proEnding ending: ProEnding?,
    cryptoTermEnd: Date? = nil,
    cryptoTermNoticeShowing: Bool = false,
    now: Date,
    dismissedToday: (DataPlanAlertKind) -> Bool = { _ in false }
) -> DataPlanAlert? {
    if isPro {
        if let ending, !cryptoTermNoticeShowing,
           proEndingDue(ending, cryptoTermEnd: cryptoTermEnd, now: now),
           !dismissedToday(.proEnding) {
            return .proEnding(ending)
        }
        return nil
    }
    if lowDataAlertDue(
        planKnownFree: planKnownFree,
        startBalanceByteCount: startBalanceByteCount,
        availableByteCount: availableByteCount
    ), !dismissedToday(.lowData) {
        return .lowData(availableByteCount: availableByteCount)
    }
    return nil
}

/// The two alerts, as their stores and events name them.
enum DataPlanAlertKind: String, CaseIterable {
    case lowData = "data_low"
    case proEnding = "pro_ending"
}
