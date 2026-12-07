//
//  InsufficientBalancePolicy.swift
//  URnetwork
//
//  Pure decisions for the insufficient balance state, shared by iOS and
//  macOS (urnetwork/android#483). Insufficient balance never disconnects on
//  its own: dropping the connect request could release traffic outside the
//  tunnel without the user knowing. Instead the tunnel keeps holding traffic,
//  the user is told once per out of balance episode, and an explicit
//  disconnect stays in reach next to the upgrade button. The health audit does
//  not restart such a tunnel either (VPNOutOfBalanceHold,
//  VPNReconciliationSupport.swift): a restart lets traffic out while it runs.
//
//  "Held in the tunnel" is a claim about a running tunnel. A connection can be
//  requested with none (the extension not up yet, a permission refused, its link
//  dropped), and then nothing is held: the notice and the alert say what the
//  traffic is doing (refusedTraffic).
//
//  A paying account refused at a data limit gets the same alert and notice in
//  words for the limit, with no upgrade on offer (DataLimitGate).
//
//  Where the checkout has to go through the tunnel (the direct download,
//  BillingDistribution.checkoutRidesTunnel) a held tunnel stops a purchase too.
//  There is no way around it, which could leak: the alert says to disconnect
//  first (OutOfBalanceNotice.disconnectFirst), and the user does.
//
//  A connect the user does not have yet is different: starting one out of
//  balance is blocked at every entry point (the connect view, the macOS menu
//  bar, Shortcuts and Siri, the Control Center control, the widget), which
//  show the upgrade path instead. Only a start is gated; a connection that
//  already exists is never dropped or refused because of balance.
//
//  A start is decided on the account balance fetched in the last minute: the
//  contract status is empty until a connection is requested and is reset
//  with every destination change, so it cannot see an empty account from
//  the disconnected state. An older balance is fetched again first, and a
//  failed fetch does not block. The widget extension cannot fetch, so it
//  blocks only on a fresh App Group balance.
//
//  Foundation only: compiled into the app and the widget extension (which
//  runs without the SDK), so every surface applies the same decision.
//

import Foundation

enum ConnectionStatus: String {
    case disconnected = "DISCONNECTED"
    case connecting = "CONNECTING"
    case destinationSet = "DESTINATION_SET"
    case connected = "CONNECTED"
    // the sdk's CONNECT_FAILED: the connect window passed both of its outcome
    // deadlines with no provider added. The session is still standing and
    // keeps trying, so a provider that lands later moves it back to connecting
    // or connected; until then the connect view shows the failure and offers
    // Retry.
    case connectFailed = "CONNECT_FAILED"
}

enum Plan: String {
    case supporter = "supporter"
    case none = "none"
}

/// The upgrade gate: out of balance, not a supporter, and not waiting on a
/// subscription balance poll that may clear it.
func insufficientBalanceGateActive(
    insufficientBalance: Bool,
    plan: Plan,
    isPollingSubscriptionBalance: Bool
) -> Bool {
    insufficientBalance && plan != .supporter && !isPollingSubscriptionBalance
}

/// Which buttons the connect actions block shows.
struct ConnectActionButtons: Equatable {
    var upgrade: Bool = false
    var connect: Bool = false
    var disconnect: Bool = false
    var reconnect: Bool = false
    // shown beside disconnect
    var retry: Bool = false
}

/// In the gate the upgrade button replaces connect and reconnect, but
/// disconnect stays whenever a connect is requested, so the user can always
/// release the tunnel. Outside the gate the rules are unchanged (a nil status
/// shows disconnect, as before). A failed connect (the sdk's CONNECT_FAILED)
/// offers retry next to disconnect: the session is still standing, and a
/// retry connects to the selected location again, which the sdk rebuilds.
/// The gate never offers it (out of balance a retry cannot succeed), and a
/// tunnel to reconnect replaces it (reconnecting comes first).
func connectActionButtons(
    gateActive: Bool,
    connectionStatus: ConnectionStatus?,
    displayReconnectTunnel: Bool
) -> ConnectActionButtons {
    if gateActive {
        return ConnectActionButtons(
            upgrade: true,
            disconnect: connectionStatus != nil && connectionStatus != .disconnected
        )
    }
    return ConnectActionButtons(
        connect: connectionStatus == .disconnected,
        disconnect: connectionStatus != .disconnected && !displayReconnectTunnel,
        reconnect: displayReconnectTunnel,
        retry: connectionStatus == .connectFailed && !displayReconnectTunnel
    )
}

/// What the traffic is doing while a connection is refused. The tunnel is what
/// holds it: with none running, nothing is held and the traffic goes out the
/// normal way, and saying otherwise implies a protection the user does not have.
enum RefusedTraffic: Equatable {
    // no connection is requested: nothing to say about the traffic
    case none
    // the tunnel runs and captures the traffic, which waits in it
    case held
    // a connection is requested and no tunnel is running
    case notProtected
}

func refusedTraffic(connectRequested: Bool, tunnelStarted: Bool) -> RefusedTraffic {
    guard connectRequested else { return .none }
    return tunnelStarted ? .held : .notProtected
}

/// A refusal the plan does not explain. The server refuses a paying account with
/// the same status it gives an empty one when a data limit stands in the way: the
/// client's own data cap, or the plan's data. The upgrade gate never applies to
/// it, so without this the account hears nothing.
///
/// A supporter and the status together do not always mean that. A refusal made
/// before a purchase still stands right after it: the status changes only with
/// the next contract result, and a held connection that sends nothing may not get
/// one. So a refusal seen on a plan known not to be a supporter's says nothing
/// about the supporter plan until it clears. A plan not reported yet decides
/// nothing.
struct DataLimitGate {
    private var refusedBeforeSupporter = false

    mutating func observe(insufficientBalance: Bool, plan: Plan?, isPolling: Bool) -> Bool {
        guard insufficientBalance else {
            refusedBeforeSupporter = false
            return false
        }
        if plan == Plan.none {
            refusedBeforeSupporter = true
        }
        return plan == .supporter && !refusedBeforeSupporter && !isPolling
    }
}

enum InsufficientBalanceNoticeAction: Equatable {
    case none
    // post the notice for this refusal
    case post(dataLimit: Bool, traffic: RefusedTraffic)
    // the notice still up has stopped being true: replace it in place
    case update(dataLimit: Bool, traffic: RefusedTraffic)
    // the episode ended: withdraw the delivered notice
    case remove
}

/// Decides the notice once per episode of refusal. An episode starts when
/// insufficient balance turns on and ends only when it turns off. The notice
/// posts the first time the gate holds (or the data limit reads) within the
/// episode with a connection requested, so a supporter or a polling balance at
/// entry suppresses it until then, and it never posts again until the episode
/// ends. If what it says stops being true (the tunnel came up, or went away) it
/// is replaced in place.
struct InsufficientBalanceNoticeTracker {
    private var inEpisode = false
    private var said: InsufficientBalanceNoticeAction? = nil

    mutating func update(
        insufficientBalance: Bool,
        isSupporter: Bool,
        isPolling: Bool,
        dataLimit: Bool,
        traffic: RefusedTraffic
    ) -> InsufficientBalanceNoticeAction {
        guard insufficientBalance else {
            let wasPosted = said != nil
            inEpisode = false
            said = nil
            return wasPosted ? .remove : .none
        }
        inEpisode = true
        guard traffic != .none, dataLimit || (!isSupporter && !isPolling) else {
            return .none
        }
        let now = InsufficientBalanceNoticeAction.post(dataLimit: dataLimit, traffic: traffic)
        if said == now {
            return .none
        }
        let replacing = said != nil
        said = now
        return replacing ? .update(dataLimit: dataLimit, traffic: traffic) : now
    }
}

/// The sdk's quiet time for the notice (InsufficientBalanceNoticeQuietTime,
/// owner 2026-12-04): a notice back within 10 minutes of the last one going
/// away shows without alerting, and each day's new run out still alerts.
protocol NoticeQuietTime: AnyObject {
    /// A notice goes up where none shows: true when it alerts.
    func post() -> Bool
    /// The notice that showed went away.
    func remove()
}

/// The view model's reaction to a contract status or guard change, kept
/// apart from SwiftUI so it can be driven deterministically. It is handed
/// the disconnect path only so a test can prove it is never taken: out of
/// balance holds traffic in the tunnel until the user disconnects.
///
/// Near the end of the data, episodes come and go. Each new notice asks the
/// quiet time, and one it says is back too soon goes out as an update: in
/// place, without alerting.
final class InsufficientBalanceContractReaction {
    private var tracker = InsufficientBalanceNoticeTracker()
    private let disconnect: () -> Void
    private let notice: (InsufficientBalanceNoticeAction) -> Void
    private let quietTime: NoticeQuietTime

    init(
        disconnect: @escaping () -> Void,
        notice: @escaping (InsufficientBalanceNoticeAction) -> Void,
        quietTime: NoticeQuietTime
    ) {
        self.disconnect = disconnect
        self.notice = notice
        self.quietTime = quietTime
    }

    func update(
        insufficientBalance: Bool,
        isSupporter: Bool,
        isPolling: Bool,
        dataLimit: Bool,
        traffic: RefusedTraffic,
        connectionStatus: ConnectionStatus?
    ) {
        var action = tracker.update(
            insufficientBalance: insufficientBalance,
            isSupporter: isSupporter,
            isPolling: isPolling,
            dataLimit: dataLimit,
            traffic: traffic
        )
        switch action {
        case let .post(dataLimit, traffic):
            if !quietTime.post() {
                action = .update(dataLimit: dataLimit, traffic: traffic)
            }
        case .remove:
            quietTime.remove()
        case .none, .update:
            break
        }
        if action != .none {
            notice(action)
        }
    }

    /// Ends any episode (sign out, account switch) and withdraws its notice.
    func reset() {
        update(
            insufficientBalance: false,
            isSupporter: false,
            isPolling: false,
            dataLimit: false,
            traffic: .none,
            connectionStatus: nil
        )
    }
}

// MARK: start connect vs already connected

/// What a connect entry point asks for. A start brings up a connection the
/// user does not have. Already connected keeps or adjusts one the user never
/// left: a location change or reconnect while a connect is requested, the
/// system restarting the tunnel (on demand after a network change, sleep,
/// boot, a provider restart), the app relaunching into its saved connect
/// location, or reconnecting after the Mac App Store purchase flow dropped it.
enum ConnectAttempt: Equatable {
    case start
    case alreadyConnected
}

enum ConnectAttemptDecision: Equatable {
    case connect
    // do not start the tunnel; show the upgrade path
    case upgrade
}

/// Nothing requested (or not yet known) means a connect would be a start.
func connectAttempt(connectionStatus: ConnectionStatus?) -> ConnectAttempt {
    connectionStatus == nil || connectionStatus == .disconnected ? .start : .alreadyConnected
}

/// A start is judged on a balance fetched at most this long ago. An older one
/// is fetched again first: a balance from before a purchase, a top up or a
/// refill must not send a funded account to upgrade.
let startConnectBalanceMaxAge: TimeInterval = 60
/// The fetch before a start is bounded; a slow or failed fetch does not block
/// (the server refuses the contract anyway, and a held connection tells the
/// user).
let startConnectBalanceFetchTimeout: TimeInterval = 5

/// Nothing left on the account: none available and none held in open
/// contracts (which return what they do not use). Pro is never exhausted,
/// and an unknown balance never is.
func accountBalanceExhausted(_ balance: WidgetBalanceSnapshot?) -> Bool {
    guard let balance else {
        return false
    }
    return !balance.isPro && balance.balanceByteCount <= 0 && balance.openTransferByteCount <= 0
}

/// The balance if it was fetched within `startConnectBalanceMaxAge` of `now`.
/// One stamped after `now` (the clock moved back) is not trusted either.
func freshStartConnectBalance(_ balance: WidgetBalanceSnapshot?, now: Date) -> WidgetBalanceSnapshot? {
    guard let balance else {
        return nil
    }
    let age = now.timeIntervalSince(balance.updatedAt)
    return 0 <= age && age <= startConnectBalanceMaxAge ? balance : nil
}

/// The gate inputs a start is decided on, other than the account balance.
/// The contract status reports insufficient balance only while a connection
/// is requested (the SDK resets it with every destination change, the user's
/// disconnect included), so a start from the disconnected state is decided by
/// the account balance.
struct StartConnectGuards: Equatable {
    var contractInsufficientBalance: Bool = false
    var isSupporter: Bool = false
    var isPollingSubscriptionBalance: Bool = false
}

/// The decision over a balance already known to be fresh, or nil when there
/// is none (never fetched, or the fetch failed): an unknown balance never
/// blocks. Only a start is ever refused.
func startConnectDecision(
    _ attempt: ConnectAttempt,
    guards: StartConnectGuards,
    balance: WidgetBalanceSnapshot?
) -> ConnectAttemptDecision {
    guard attempt == .start else {
        return .connect
    }
    let gateActive = insufficientBalanceGateActive(
        insufficientBalance: guards.contractInsufficientBalance || accountBalanceExhausted(balance),
        plan: guards.isSupporter || balance?.isPro == true ? .supporter : .none,
        isPollingSubscriptionBalance: guards.isPollingSubscriptionBalance
    )
    return gateActive ? .upgrade : .connect
}

/// The decision when it does not need a fetch: an existing connection, a
/// supporter, a running poll, a contract that already reports insufficient
/// balance, or a fresh cached balance. Nil means fetch the balance first and
/// decide with `startConnectDecision`.
func immediateStartConnectDecision(
    _ attempt: ConnectAttempt,
    guards: StartConnectGuards,
    cachedBalance: WidgetBalanceSnapshot?,
    now: Date
) -> ConnectAttemptDecision? {
    let balanceDecides = attempt == .start
        && !guards.isSupporter
        && !guards.isPollingSubscriptionBalance
        && !guards.contractInsufficientBalance
    guard balanceDecides else {
        return startConnectDecision(attempt, guards: guards, balance: nil)
    }
    guard let balance = freshStartConnectBalance(cachedBalance, now: now) else {
        return nil
    }
    return startConnectDecision(attempt, guards: guards, balance: balance)
}

/// The whole start connect decision: the cached balance when fresh, otherwise
/// the result of `fetchBalance` (nil when it fails or times out).
func resolveStartConnect(
    _ attempt: ConnectAttempt,
    guards: StartConnectGuards,
    cachedBalance: WidgetBalanceSnapshot?,
    now: Date,
    fetchBalance: () async -> WidgetBalanceSnapshot?
) async -> ConnectAttemptDecision {
    if let decision = immediateStartConnectDecision(attempt, guards: guards, cachedBalance: cachedBalance, now: now) {
        return decision
    }
    return startConnectDecision(attempt, guards: guards, balance: await fetchBalance())
}

/// The quick connect toggle (the Control Center control, the widget), which
/// runs in the widget extension without the SDK and so cannot fetch: turning
/// it on with no tunnel up is a start decided on the App Group balance when
/// fresh, and allowed when it is not. With the tunnel up (or coming up) it is
/// already connected, and off always proceeds.
func quickConnectDecision(
    on: Bool,
    tunnelActive: Bool,
    cachedBalance: WidgetBalanceSnapshot?,
    now: Date
) -> ConnectAttemptDecision {
    guard on else {
        return .connect
    }
    return immediateStartConnectDecision(
        tunnelActive ? .alreadyConnected : .start,
        guards: StartConnectGuards(),
        cachedBalance: cachedBalance,
        now: now
    ) ?? .connect
}
