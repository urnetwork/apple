//
//  VPNReconciliationSupport.swift
//  URnetwork
//
//  Small, platform-independent pieces of VPN reconciliation. Keeping these
//  decisions separate from NetworkExtension makes the stall and retry paths
//  deterministic and directly testable.
//

import Foundation
import URnetworkSdk

/// A sign-out's VPN cleanup: the running tunnels' providers are told first, so
/// an extension can close its device and log out before its profile goes,
/// then every profile is removed. The notice is best effort and only logged
/// when it fails or runs out its deadline (a stopped profile's session
/// throws; a busy extension answers late), as the other provider messages
/// are; the completion carries the removal's outcome alone. A notice failure
/// once reached the sign-out's admission fence and kept every sign-in from
/// starting until the app was relaunched (found with the App Store review
/// rejection of iOS 2026.11.19). Both callbacks are admitted once on the main
/// actor, as in VPNManager.
@MainActor
func performVPNLogoutCleanup(
    notifyProviders: (@escaping (Error?) -> Void) -> Void,
    removeProfiles: @escaping (@escaping (Error?) -> Void) -> Void,
    completion: @escaping (Error?) -> Void
) {
    var providersCompleted = false
    var removalCompleted = false
    notifyProviders { providerError in
        guard !providersCompleted else { return }
        providersCompleted = true
        if let providerError {
            print("[logout] provider logout notice not delivered: \(providerError.localizedDescription)")
        }
        removeProfiles { removalError in
            guard !removalCompleted else { return }
            removalCompleted = true
            completion(removalError)
        }
    }
}

/// Whether a sign-out's logout notice goes to a tunnel in this state: only a
/// running one, whose extension has a device to close, as the other provider
/// messages decide (ProvidePowerStore, TunnelDiagnosticsFlush). A stopped or
/// disabled profile's session refuses the message.
func vpnLogoutNoticeReaches(_ connectionState: VPNTunnelConnectionState) -> Bool {
    switch connectionState {
    case .connected, .connecting, .reasserting:
        return true
    case .invalid, .disconnected, .disconnecting:
        return false
    }
}

struct VPNDesiredState {
    var provideEnabled = false
    var connectEnabled = false
    var routeLocal = true
    var providePaused = false
    /// The system stopped the VPN and the user has not connected since
    /// (VPNSystemStop): nothing keeps the tunnel wanted.
    var systemStopped = false
    /**
     * The user's connect waits on the sdk's start gate, which reads a stale
     * balance for up to 5 s (VPNManager.connectGateHold; owner 2026-12-18,
     * "Fix all closable"). Until it answers, the traffic is held: a tunnel
     * that captures already holds it, one up only to provide is asked to
     * (TunnelConnectHoldRequest), and with no tunnel up one is started only to
     * hold it (`holdOnly`). Not the device's state: kept across reads of it,
     * and ended by the answer or the connect itself.
     */
    var connectHold = false

    /// Whether the tunnel runs: the device's rule (deviceShouldRun), or a
    /// connect hold.
    var shouldRun: Bool {
        connectHold || deviceShouldRun
    }

    /// The sdk's rule for every app (VpnServiceRequired): provide, a connect
    /// or the kill switch, and none of them after a system stop until the
    /// user connects again (owner 2026-12-17, "System stop always wins").
    /// The device's state alone: no connect hold.
    var deviceShouldRun: Bool {
        #if os(macOS)
        // the app provides while the VPN is off and hands the provider to the
        // tunnel when it connects (AppProviderHost, apple#174), so providing
        // alone does not keep the tunnel up
        SdkVpnServiceRequired(false, connectEnabled, routeLocal, systemStopped)
        #else
        // the extension is iOS's only background runtime: providing needs it
        SdkVpnServiceRequired(provideEnabled, connectEnabled, routeLocal, systemStopped)
        #endif
    }

    /// The tunnel runs only to hold a connect the start gate is deciding: it
    /// is started as a hold start (TunnelIntentStore.connectHoldOptionKey),
    /// with no device, and a refused connect stops it. The kill switch and
    /// (on iOS) providing keep a session up already, which holds in place.
    var holdOnly: Bool {
        connectHold && !deviceShouldRun
    }

    /// Whether the tunnel takes the device's traffic: a connection, or the
    /// kill switch (route local off), as the sdk decides it for the tunnel's
    /// routes (DeviceLocal.TunnelCapturesTraffic), or a connect hold. A tunnel
    /// up only to provide takes none, and is restarted as before. After a
    /// system stop the kill switch holds nothing until the user connects.
    var capturesTraffic: Bool {
        connectHold || deviceCapturesTraffic
    }

    /// capturesTraffic without the connect hold: what the running session
    /// takes by itself.
    var deviceCapturesTraffic: Bool {
        !systemStopped && (connectEnabled || !routeLocal)
    }
}

/// What the connect view model tells the vpn manager of a connect and the
/// sdk's start gate (ConnectViewModel.admitConnect;
/// VPNManager.connectGateHold).
enum ConnectGateHoldEvent: Equatable {
    /// The gate admitted the connect at once.
    case admittedAtOnce
    /// The gate reads a stale balance first: the traffic is held meanwhile.
    case waiting
    /// The gate answered the waiting connect: admitted, or refused (blocked,
    /// or the wait ended: a disconnect, a sign out).
    case answered(admitted: Bool)
}

/// What the vpn manager does with a running session while a connect is held
/// (VPNManager.holdRunningSession): ask it to hold in place
/// (TunnelConnectHoldRequest) only when it takes none of the traffic by
/// itself, which is a session up only to provide (iOS). One that captures
/// (a connection, the kill switch) holds already.
func vpnRunningSessionNeedsConnectHold(
    deviceShouldRun: Bool,
    deviceCapturesTraffic: Bool,
    connectionState: VPNTunnelConnectionState?
) -> Bool {
    guard deviceShouldRun, !deviceCapturesTraffic, let connectionState else {
        return false
    }
    return connectionState == .connected || connectionState == .reasserting
}

/// Whether adopting a running tunnel asks the sdk for a new rpc session
/// (DeviceRemote.Sync). On a live session that closes it and dials again: the
/// extension serves a new one, every listener is added again and every value
/// sent again. A reconcile adopts the tunnel each time its health is checked
/// and no provider is found yet, so the session the app already has is kept.
/// With none the sync ends the sdk's wait between dials, and one that the
/// extension replaced, or from before the app came back to the front, which
/// may have died while the app was suspended, is made again.
func vpnAdoptionNeedsRpcSync(
    rpcConnected: Bool,
    sessionReplaced: Bool,
    sessionPredatesActivation: Bool
) -> Bool {
    !rpcConnected || sessionReplaced || sessionPredatesActivation
}

/// Whether a stopped profile is stopped as the app wants it: after a system
/// stop, only with Connect On Demand off, or iOS starts the tunnel again under
/// its connect-any rule (owner 2026-12-17, "System stop always wins"; alert
/// 243). A profile the app's own stop left is already off; one a stop from
/// Settings or Control Center left keeps On Demand, and the app's stop path
/// turns it off.
func vpnStoppedProfileMatches(systemStopped: Bool, onDemandEnabled: Bool) -> Bool {
    !(systemStopped && onDemandEnabled)
}

/**
 * Whether a tunnel in this state holds the device's traffic (connect
 * CODESTYLE.md, "Connected apps hold traffic until a provider is available";
 * owner rule 2026-12-16). It holds the traffic while NetworkExtension reports
 * it up, connected or reasserting, so its routes are in place, and the app
 * wants it to take the traffic.
 *
 * The app never stops a tunnel that holds the traffic to recover or
 * reconfigure it: a stop takes the routes, and the traffic leaves on the
 * ordinary route until the next start has applied its settings (seconds:
 * process launch, sign-in, settings). It recovers and reconfigures such a
 * tunnel in place instead (vpnRunningTunnelDecision, the health check's
 * in-place reconnect). Only the user's disconnect stops it.
 *
 * No NetworkExtension setting does this for the app. `includeAllNetworks`
 * drops traffic while the profile is enabled and its tunnel is not up, and
 * `enforceRoutes` puts the tunnel's routes over the sockets apps scope to an
 * interface while it runs. Both take the app's own API calls into the tunnel,
 * past the physical-interface binding that keeps them out (ApiEgress.swift;
 * CODESTYLE, "Operator services are excluded from the tunnel"), and
 * `includeAllNetworks` would also block a dead tunnel's traffic with the kill
 * switch off. Neither is set (test-kill-switch-notice_test.go).
 *
 * Connecting holds too (owner 2026-12-16): a connect's start applies its
 * routes at its beginning, before its device or any network work
 * (PacketTunnelProvider.applyEarlyCaptureIfIntended), so a connecting tunnel
 * may have taken the traffic already, and its start is never stopped under it.
 * A connecting tunnel is reconnected in place and otherwise left to finish
 * (vpnTunnelStartInFlight). Disconnecting, disconnected and invalid are not
 * running: the kill switch decides those.
 */
func vpnTunnelHoldsTraffic(
    connectionState: VPNTunnelConnectionState,
    capturesTraffic: Bool
) -> Bool {
    guard capturesTraffic else {
        return false
    }
    switch connectionState {
    case .connected, .reasserting, .connecting:
        return true
    case .invalid, .disconnected, .disconnecting:
        return false
    }
}

/// A tunnel whose start is still running: NetworkExtension waits on that
/// start's completion, so nothing is reconfigured or restarted under it, in
/// place or not.
func vpnTunnelStartInFlight(_ connectionState: VPNTunnelConnectionState) -> Bool {
    connectionState == .connecting
}

/// What a start does with the profiles it loaded (VPNManager.startVpnTunnel).
enum VPNRunningTunnelDecision: Equatable {
    /// Adopt the running tunnel at this index, which serves this app's
    /// session, without restarting it.
    case adopt(Int)
    /// The running tunnel at this index holds the traffic and is this device's
    /// (its instance), but its profile carries another rpc session or network
    /// space. The app hands it this session in place
    /// (TunnelRpcSessionRequest), saves the new configuration in its profile
    /// without stopping it, and adopts it. The running device keeps the
    /// network space it started with until its next start.
    case reconfigureInPlace(Int)
    /// The running tunnel at this index holds the traffic for another device
    /// session: another sign-in's instance, or a profile whose session cannot
    /// be read. The app hands it this device's whole provider configuration
    /// (TunnelSessionRestartRequest), and the extension starts that session in
    /// place over the old one, its routes kept; then the app saves the
    /// configuration in the profile without stopping it, and adopts it.
    case restartSessionInPlace(Int)
    /// The running tunnel at this index holds the traffic and nothing can be
    /// done to it now: the app has no session to reach it with (no rpc
    /// material or network space), its start is still running with another
    /// configuration, or it rejected this app's rpc sync. The start fails and
    /// leaves it running and holding; a later reconcile decides again, and the
    /// user's disconnect stops it.
    case keep(Int)
    /// The running tunnel at this index is this app's hold start
    /// (VPNManager.holdStartRunning): it is kept as it is, holding the
    /// traffic, while the start gate decides the connect, or while its own
    /// start is still in flight. Not a failure.
    case keepHold(Int)
    /// Configure and start the profile at the start's index, stopping it
    /// first if it runs.
    case restart
}

/**
 * The start's decision (owner 2026-12-16, "Restarts the app starts on its own
 * keep traffic held"; vpnTunnelHoldsTraffic). A tunnel that holds the traffic
 * is never stopped here: only the user's disconnect (the stop path) or
 * quitting the app does that.
 * - A running tunnel that serves this app's session is adopted, as before.
 * - A reset (the app's recovery or a retry after an error) used to skip
 *   adoption and restart the profile in place. A tunnel that holds the
 *   traffic is adopted instead; the health check recovers it in place.
 * - Held for this device under another rpc session or network space:
 *   reconfigured in place.
 * - Held for another device session (another sign-in's instance, or an
 *   unreadable profile) while the user is connected (`connectEnabled`): that
 *   session is replaced in place (restartSessionInPlace). The new session
 *   captures from its first plan because the app recorded the user's connect
 *   for it. Held by the kill switch alone, it is kept instead: the new
 *   device would not know the kill switch until the app's first sync, and its
 *   first plan would take the routes away.
 * - `syncRejected`: the held tunnel rejected this app's rpc sync (a device rpc
 *   version or instance mismatch: an extension older than the app, which
 *   cannot be upgraded in place). It is kept, holding, until the user
 *   disconnects; it used to be stopped and replaced.
 * - A connecting tunnel's start is never touched under it: adopted when it is
 *   this app's session, otherwise kept until it has started.
 * - `heldStart`: the tunnel that holds the traffic is this app's hold start
 *   (owner 2026-12-18): no session runs in it. It is kept while the start
 *   gate decides (`holdOnly`) or its start is in flight, and once the connect
 *   is admitted the session starts in place over it (restartSessionInPlace),
 *   never an adoption, which would watch a session that is not there.
 * A tunnel that does not hold the traffic (not up, or up only to provide) is
 * restarted as before.
 */
func vpnRunningTunnelDecision(
    reset: Bool,
    syncRejected: Bool,
    capturesTraffic: Bool,
    connectEnabled: Bool = true,
    heldStart: Bool = false,
    holdOnly: Bool = false,
    candidates: [(
        connectionState: VPNTunnelConnectionState,
        identity: VPNTunnelConfigurationIdentity?
    )],
    desiredIdentity: VPNTunnelConfigurationIdentity?
) -> VPNRunningTunnelDecision {
    // at most one tunnel runs at a time; connected, then reasserting, then
    // connecting
    func rank(_ state: VPNTunnelConnectionState) -> Int {
        switch state {
        case .connected: return 3
        case .reasserting: return 2
        case .connecting: return 1
        case .invalid, .disconnected, .disconnecting: return 0
        }
    }
    var holdingIndex: Int?
    for (index, candidate) in candidates.enumerated()
    where vpnTunnelHoldsTraffic(connectionState: candidate.connectionState, capturesTraffic: capturesTraffic) {
        if holdingIndex.map({ rank(candidates[$0].connectionState) < rank(candidate.connectionState) }) ?? true {
            holdingIndex = index
        }
    }
    if heldStart, let holdingIndex {
        // this app's hold start (owner 2026-12-18): it runs no session, so
        // it is never adopted. Kept while the gate decides, or while its start
        // is in flight; once the connect is admitted its session starts in
        // place over it, its routes kept
        if holdOnly || desiredIdentity == nil
            || vpnTunnelStartInFlight(candidates[holdingIndex].connectionState) {
            return .keepHold(holdingIndex)
        }
        return .restartSessionInPlace(holdingIndex)
    }
    if syncRejected, let holdingIndex {
        return .keep(holdingIndex)
    }
    if !syncRejected, let index = vpnRunningTunnelAdoptionIndex(
        reset: reset,
        candidates: candidates,
        desiredIdentity: desiredIdentity
    ) {
        return .adopt(index)
    }
    guard let holdingIndex else {
        return .restart
    }
    let holding = candidates[holdingIndex]
    if let desiredIdentity, vpnTunnelConfigurationMatchesForAdoption(
        installedIdentity: holding.identity,
        desiredIdentity: desiredIdentity
    ) {
        return .adopt(holdingIndex)
    }
    guard let desiredIdentity, !vpnTunnelStartInFlight(holding.connectionState) else {
        return .keep(holdingIndex)
    }
    if let installedIdentity = holding.identity,
       !installedIdentity.instanceId.isEmpty,
       installedIdentity.instanceId == desiredIdentity.instanceId {
        return .reconfigureInPlace(holdingIndex)
    }
    guard connectEnabled else {
        return .keep(holdingIndex)
    }
    return .restartSessionInPlace(holdingIndex)
}

/// What the health check does with a tunnel still unhealthy at its deadline.
enum VPNUnhealthyTunnelAction: Equatable {
    /// It is recovering by itself (vpnTunnelRecoveryInProgress) within the
    /// patience: wait.
    case keepWaiting
    /// It holds the traffic: reconnect it inside the running extension
    /// (TunnelReconnectRequest), paced by vpnInPlaceReconnectSchedule, and
    /// keep watching. Never a stop.
    case reconnectInPlace
    /// It does not hold the traffic (not up, or up only to provide): the
    /// profile's recovery (VPNTunnelRecoveryAction), which restarts it.
    case recover
}

/// The health check's action at its deadline (VPNManager
/// .waitForRecoverableTunnelHealth). Until 2026-12-16 every unhealthy tunnel
/// past its grace went to the profile's recovery, which stops the tunnel and
/// starts it again; a tunnel that holds the traffic is now reconnected in place
/// instead (owner rule 2026-12-16, vpnTunnelHoldsTraffic).
func vpnUnhealthyTunnelAction(
    expectedStarted: Bool,
    recovering: Bool,
    holdsTraffic: Bool
) -> VPNUnhealthyTunnelAction {
    if recovering {
        return .keepWaiting
    }
    if expectedStarted && holdsTraffic {
        return .reconnectInPlace
    }
    return .recover
}

/**
 * When the health check reconnects an unhealthy tunnel that holds the traffic
 * in place: at once the first time in an episode, then at most once per
 * interval, since a reconnect starts the connection's window over. `next` is
 * when the check decides again; the tunnel is watched until then.
 */
func vpnInPlaceReconnectSchedule(
    lastReconnectAt: Date?,
    now: Date,
    interval: TimeInterval
) -> (reconnectNow: Bool, next: Date) {
    guard let lastReconnectAt,
          now < lastReconnectAt.addingTimeInterval(interval) else {
        return (true, now.addingTimeInterval(interval))
    }
    return (false, lastReconnectAt.addingTimeInterval(interval))
}

enum VPNTunnelRecoveryAction: Equatable {
    // Restart the existing profile without removing it. Removing and then
    // recreating a profile can require fresh system authorization and can
    // strand the app without any usable VPN configuration if that save is
    // delayed or its callback never arrives.
    case restartCurrentProfileInPlace
    case tryNextProfile(Int)
    case reportFailure
}

enum VPNForegroundRetryAction: Equatable {
    case none
    case forceReconcile
}

enum VPNTunnelConnectionState: Equatable {
    case invalid
    case disconnected
    case connecting
    case connected
    case reasserting
    case disconnecting
}

/// The containing app's VPN timing and bounds: health audits, recovery,
/// preference operations and profile cleanup. Each default lives here;
/// VPNManager owns one instance and passes it to the helpers below, so a test
/// or caller can run with its own values.
struct VPNManagerSettings: Equatable {
    // Every value is in seconds unless it says otherwise.

    /// A desired tunnel found disconnected is repaired after this; 0 repairs
    /// it in the same turn.
    var disconnectedAuditDelay: TimeInterval = 0
    /// A desired tunnel found disconnecting is checked again after this, once
    /// the stop it is in has had time to finish.
    var disconnectingAuditDelay: TimeInterval = 1
    /// A connected tunnel whose RPC or provider window is not ready yet.
    var connectedBackendAuditDelay: TimeInterval = 3
    /// Connecting or reasserting tunnels get this long to settle.
    var transitionalAuditDelay: TimeInterval = 5
    /// An app-visible network path change is audited after this.
    var appPathAuditDelay: TimeInterval = 1
    /// Once the RPC connects, the provider window gets this long before every
    /// layer is verified.
    var rpcConnectedAuditDelay: TimeInterval = 1
    /// The health window after a start, and after adopting a running tunnel
    /// whose RPC sync has not been checked (transitionalAuditDelay).
    var tunnelCheckTimeout: TimeInterval = 10
    /// How long a connect the start gate admitted keeps its hold
    /// (VPNDesiredState.connectHold, TunnelConnectHoldRequest) for the
    /// device to report the connect: the sdk's connect round trips to the
    /// extension can each wait for their rpc timeout. A connect that never
    /// comes (its command was dropped by a sign out) lets the hold go then.
    var connectHoldAdmitGrace: TimeInterval = 30
    /// How often a health wait reads the tunnel again. Short, because a wait
    /// ends on the first healthy read. Must be positive: 0 would poll on every
    /// main-queue turn.
    var healthPollInterval: TimeInterval = 0.250
    /// The same once the RPC is up, for the health check no caller waits on
    /// (vpnHealthPollDelay): each read of it then asks the extension for five
    /// values, while its window forms and for as long as no provider is
    /// found. Must be positive, as above.
    var linkedHealthPollInterval: TimeInterval = 1
    /// How long the app keeps waiting on a tunnel that is recovering on its
    /// own (`vpnTunnelRecoveryInProgress`) before recovering it anyway. A
    /// window that never formed latches `failed` after its own silent rebuild
    /// (two 45 s outcome deadlines); one that lost its exits mid-session never
    /// latches, so this bound still recovers an extension that answers but
    /// stopped recovering. 0 recovers at the grace deadline. A tunnel that
    /// holds the traffic is recovered in place (`reconnectInPlaceInterval`),
    /// any other is restarted. An account out of balance is never recovered
    /// for this (VPNOutOfBalanceHold).
    var recoveryPatience: TimeInterval = 120
    /// The shortest time between two in-place reconnects of a tunnel that
    /// holds the traffic and stays unhealthy (vpnInPlaceReconnectSchedule):
    /// each one starts the connection's window over, so the window gets this
    /// long to form before the next. The tunnel is never stopped for this
    /// (vpnTunnelHoldsTraffic). 0 reconnects at every grace deadline.
    var reconnectInPlaceInterval: TimeInterval = 30
    /// The provider message's reply deadline for an in-place reconnect or
    /// rpc session; an extension that does not answer is left as it is.
    var inPlaceMessageTimeout: TimeInterval = 5
    /// The reply deadline for an in-place session restart, which answers once
    /// the new session has signed in and started (its sign-in wait is
    /// reported at 15 s and never abandoned); past it the tunnel is left as
    /// it is, holding, and a later reconcile decides again.
    var sessionRestartMessageTimeout: TimeInterval = 60
    /// Listener bursts within this coalesce into one reconcile; 0 reconciles
    /// every event.
    var stateBurstCoalesceDelay: TimeInterval = 0.020
    /// Cold-launch bootstrap and JWT refresh give up on the profile lookup
    /// after this, so a slow preferences daemon cannot hold launch.
    var bootstrapLookupTimeout: TimeInterval = 2
    /// A background refresh task may keep validating the tunnel's health for
    /// this long, inside the system's refresh budget.
    var backgroundHealthLease: TimeInterval = 25
    /// A new RPC session that has not connected by this is dropped and the
    /// tunnel reconciled again.
    var rpcConnectTimeout: TimeInterval = 15
    /// A preferences load, save or remove that has not called back by this is
    /// reported as timed out (performVPNOperation).
    var preferencesOperationTimeout: TimeInterval = 30
    /// Logout waits this long on each tunnel provider's reply, so an
    /// unresponsive extension cannot hold the sign-out.
    var providerLogoutMessageTimeout: TimeInterval = 2
    /// Removing every profile stops after this many removals (a count) even
    /// when the preference set never reads empty.
    var maximumProfilesToRemove = 32
}

/// Whether the session is out of balance, kept across the readings that cannot
/// tell (owner decisions 2026-10-02 and 2026-11-02; the same rule as linux's
/// TunnelWatchdog.hpp and windows' DeadTunnelVerdict.h). While it holds, an empty
/// provider window is what the account is meant to have, and the app must not
/// recover the tunnel over it: neither a restart nor an in-place reconnect can
/// bring the balance back. (A tunnel that holds the traffic is no longer stopped
/// to recover it at all, vpnTunnelHoldsTraffic: a stop sent the traffic out in
/// the clear until the next start.) The user is told (the view model's
/// InsufficientBalanceContractReaction) and disconnects themselves.
///
/// The SDK's status only says that the last result on this destination was not a
/// refusal, and it reads the same for a grant and for nothing yet: a refusal
/// raises it, a granted contract clears it, a result about something else leaves
/// it, and a new destination resets it with the connection it replaces. So it is
/// raised by the first refusal and kept until the platform has said contracts go
/// through: the status cleared in the generation that was refused, or, past a
/// reset, that destination's window admitting a provider. A no-permission result
/// says nothing. Holding a funded account costs it a tunnel left as it is, told
/// and with a working Disconnect; a wrong restart costs a leak.
///
/// Read the contract status first, so a destination change between the two reads
/// can never pair a status it reset with the generation before it.
struct VPNOutOfBalanceHold: Equatable {
    private(set) var held = false
    private var refusedGeneration: Int64 = 0

    mutating func observe(
        insufficientBalance: Bool,
        noPermission: Bool,
        connectionGeneration: Int64,
        providerCount: Int
    ) {
        if insufficientBalance {
            refusedGeneration = connectionGeneration
            held = true
            return
        }
        guard held, !noPermission else {
            return
        }
        if connectionGeneration <= refusedGeneration || 0 < providerCount {
            held = false
        }
    }
}

/// NetworkExtension status is the process-level source of truth, while the RPC
/// and SDK values prove that the containing app can actually reach a started,
/// usable tunnel. Cached SDK state alone must never make a dead provider look
/// healthy.
///
/// Out of balance the tunnel is healthy with no provider: the extension answers,
/// its SDK tunnel runs, and it holds the traffic. An extension with no provider
/// reports reasserting, so that counts here too. The other readings still decide:
/// an extension that stopped answering is restarted whatever the balance.
///
/// `outOfBalanceHeld` also carries the platform's client limit hold (the
/// VPNManager snapshot's clientLimitHeld): the platform holds the device off for
/// its network's concurrent client limit, so forming a window cannot work either,
/// and a restart would bring up a new device that dials the platform at once,
/// past the hold, every recovery deadline: a retry storm against the limit, with
/// traffic out of the tunnel while it runs. The user is told what to do instead
/// (ClientLimitNotice).
func vpnTunnelHealthIsSatisfied(
    expectedStarted: Bool,
    connectionState: VPNTunnelConnectionState,
    rpcConnected: Bool,
    sdkTunnelStarted: Bool,
    requiresProvider: Bool,
    providerCount: Int,
    outOfBalanceHeld: Bool = false
) -> Bool {
    guard expectedStarted else {
        return vpnTunnelConnectionIsStopped(connectionState)
    }
    if outOfBalanceHeld,
       connectionState == .connected || connectionState == .reasserting,
       rpcConnected,
       sdkTunnelStarted {
        return true
    }
    guard connectionState == .connected,
          rpcConnected,
          sdkTunnelStarted else {
        return false
    }
    return !requiresProvider || providerCount > 0
}

/// Whether a started tunnel that is not healthy yet is still recovering by
/// itself: the extension answers, its SDK tunnel runs, and its window is
/// forming without having given up. A restart then only repeats that work --
/// sign-in and window formation from nothing -- and drops every app's traffic
/// while the tunnel comes back, so it is never faster than waiting. The window
/// reports `failed` when forming stops working, which hands the decision back
/// to a restart, unless the account is out of balance: forming cannot work then,
/// and the tunnel reads healthy instead (vpnTunnelHealthIsSatisfied).
func vpnTunnelRecoveryInProgress(
    connectionState: VPNTunnelConnectionState,
    rpcConnected: Bool,
    sdkTunnelStarted: Bool,
    requiresProvider: Bool,
    windowTargetSize: Int,
    windowFailed: Bool
) -> Bool {
    switch connectionState {
    case .connected, .reasserting:
        return rpcConnected && sdkTunnelStarted && requiresProvider &&
            windowTargetSize > 0 && !windowFailed
    case .invalid, .disconnected, .connecting, .disconnecting:
        return false
    }
}

/// How long until the health check after a start reads the tunnel again.
/// Before the RPC is up a read asks the extension nothing. Once it is, the
/// reads are `linkedHealthPollInterval` apart, except that one always lands on
/// `deadline`, where the check decides on recovery.
func vpnHealthPollDelay(
    rpcConnected: Bool,
    now: Date,
    deadline: Date,
    settings: VPNManagerSettings
) -> TimeInterval {
    guard rpcConnected else {
        return settings.healthPollInterval
    }
    let remaining = deadline.timeIntervalSince(now)
    return 0 < remaining
        ? min(settings.linkedHealthPollInterval, remaining)
        : settings.linkedHealthPollInterval
}

/// Returns when a live status change deserves a health audit. Transitional
/// states get time to settle; a fully disconnected desired tunnel is repaired
/// immediately. A deliberate stop is also enforced if an active profile
/// remains behind.
func vpnTunnelHealthAuditDelay(
    shouldRun: Bool,
    reconcileInFlight: Bool,
    connectionState: VPNTunnelConnectionState,
    isHealthy: Bool,
    settings: VPNManagerSettings
) -> TimeInterval? {
    guard !reconcileInFlight else {
        return nil
    }
    if !shouldRun {
        return vpnTunnelConnectionIsStopped(connectionState)
            ? nil
            : settings.disconnectedAuditDelay
    }
    guard !isHealthy else {
        return nil
    }
    switch connectionState {
    case .invalid, .disconnected:
        return settings.disconnectedAuditDelay
    case .disconnecting:
        return settings.disconnectingAuditDelay
    case .connected:
        return settings.connectedBackendAuditDelay
    case .connecting, .reasserting:
        return settings.transitionalAuditDelay
    }
}

struct VPNTunnelConfigurationIdentity: Equatable {
    let rpcListenHostPort: String
    // the digest of the server cert + key the extension presents: the profile
    // carries no key (TunnelProfileSecrets.swift)
    let rpcServerPemSha256: String
    let rpcClientPem: String
    // the network space a profile is made from: empty for an installed
    // profile, which carries only its digest (TunnelProfileSecrets.swift)
    let networkSpaceJson: String
    // what sessions are told apart by
    let networkSpaceSha256: String
    // DeviceRemote and DeviceLocal must use the same instance ID: the SDK
    // rejects an RPC sync before applying state when they differ. Cold-launch
    // bootstrap recovers the provider-owned value before DeviceRemote exists;
    // normal adoption therefore requires exact equality.
    let instanceId: String

    /// `networkSpaceSha256`: an installed profile's digest; nil digests
    /// `networkSpaceJson`.
    init(
        rpcListenHostPort: String,
        rpcServerPemSha256: String,
        rpcClientPem: String,
        networkSpaceJson: String,
        networkSpaceSha256: String? = nil,
        instanceId: String
    ) {
        self.rpcListenHostPort = rpcListenHostPort
        self.rpcServerPemSha256 = rpcServerPemSha256
        self.rpcClientPem = rpcClientPem
        self.networkSpaceJson = networkSpaceJson
        self.networkSpaceSha256 = networkSpaceSha256 ?? TunnelProfileSecrets.sha256(networkSpaceJson)
        self.instanceId = instanceId
    }
}

func vpnTunnelConfigurationMatchesForAdoption(
    installedIdentity: VPNTunnelConfigurationIdentity?,
    desiredIdentity: VPNTunnelConfigurationIdentity?
) -> Bool {
    guard vpnTunnelConfigurationMatchesForBootstrap(
        installedIdentity: installedIdentity,
        desiredIdentity: desiredIdentity
    ), let installedIdentity, let desiredIdentity else {
        return false
    }
    return installedIdentity.instanceId == desiredIdentity.instanceId
}

// A cold app process must discover the instance owned by an already-running
// packet tunnel before it constructs DeviceRemote. At that point an instance
// comparison is intentionally impossible; authenticate the candidate with the
// persisted RPC transport and network configuration, then adopt its instance.
func vpnTunnelConfigurationMatchesForBootstrap(
    installedIdentity: VPNTunnelConfigurationIdentity?,
    desiredIdentity: VPNTunnelConfigurationIdentity?
) -> Bool {
    guard let installedIdentity, let desiredIdentity else {
        return false
    }
    return installedIdentity.rpcListenHostPort ==
            desiredIdentity.rpcListenHostPort &&
        installedIdentity.rpcServerPemSha256 == desiredIdentity.rpcServerPemSha256 &&
        installedIdentity.rpcClientPem == desiredIdentity.rpcClientPem &&
        installedIdentity.networkSpaceSha256 == desiredIdentity.networkSpaceSha256
}

private func vpnTunnelAdoptionPriority(
    _ connectionState: VPNTunnelConnectionState
) -> Int? {
    // Connecting/reasserting profiles are adopted only long enough for the
    // caller's bounded health check. They are candidates, not healthy tunnels.
    switch connectionState {
    case .connected:
        return 3
    case .reasserting:
        return 2
    case .connecting:
        return 1
    case .invalid, .disconnected, .disconnecting:
        return nil
    }
}

func vpnShouldAdoptRunningTunnel(
    reset: Bool,
    connectionState: VPNTunnelConnectionState,
    installedIdentity: VPNTunnelConfigurationIdentity?,
    desiredIdentity: VPNTunnelConfigurationIdentity?
) -> Bool {
    guard !reset,
          vpnTunnelConfigurationMatchesForAdoption(
            installedIdentity: installedIdentity,
            desiredIdentity: desiredIdentity
          ) else {
        return false
    }

    switch connectionState {
    case .connecting, .connected, .reasserting:
        return true
    case .invalid, .disconnected, .disconnecting:
        return false
    }
}

func vpnRunningTunnelAdoptionIndex(
    reset: Bool,
    candidates: [(
        connectionState: VPNTunnelConnectionState,
        identity: VPNTunnelConfigurationIdentity?
    )],
    desiredIdentity: VPNTunnelConfigurationIdentity?
) -> Int? {
    guard !reset else {
        return nil
    }

    var selectedIndex: Int?
    var selectedPriority = 0
    for (index, candidate) in candidates.enumerated() {
        guard let priority = vpnTunnelAdoptionPriority(candidate.connectionState),
              priority > selectedPriority,
              vpnShouldAdoptRunningTunnel(
                reset: false,
                connectionState: candidate.connectionState,
                installedIdentity: candidate.identity,
                desiredIdentity: desiredIdentity
              ) else {
            continue
        }
        selectedIndex = index
        selectedPriority = priority
    }
    return selectedIndex
}

func vpnRunningTunnelBootstrapIdentity(
    candidates: [(
        connectionState: VPNTunnelConnectionState,
        identity: VPNTunnelConfigurationIdentity?
    )],
    desiredIdentity: VPNTunnelConfigurationIdentity?
) -> VPNTunnelConfigurationIdentity? {
    var selectedIdentity: VPNTunnelConfigurationIdentity?
    var selectedPriority = 0
    for candidate in candidates {
        guard let priority = vpnTunnelAdoptionPriority(candidate.connectionState),
              priority > selectedPriority,
              vpnTunnelConfigurationMatchesForBootstrap(
                installedIdentity: candidate.identity,
                desiredIdentity: desiredIdentity
              ) else {
            continue
        }
        selectedIdentity = candidate.identity
        selectedPriority = priority
    }
    return selectedIdentity
}

func vpnForegroundRetryAction(
    isClosed: Bool,
    reconcileInFlight: Bool,
    hasError: Bool
) -> VPNForegroundRetryAction {
    if isClosed {
        return .none
    }
    if hasError {
        // Queue a forced retry even if the previous request is just finishing.
        // The serialized reconciler will run it after the active generation.
        return .forceReconcile
    }
    if reconcileInFlight {
        return .none
    }
    // Foregrounding is a health boundary, not merely another desired-state
    // notification. Bypass the desired-state cache so NetworkExtension's live
    // connection status and RPC/backend readiness are inspected.
    return .forceReconcile
}

func vpnTunnelRecoveryAction(
    index: Int,
    reset: Bool,
    managerCount: Int
) -> VPNTunnelRecoveryAction {
    if !reset {
        return .restartCurrentProfileInPlace
    }
    if index + 1 < managerCount {
        return .tryNextProfile(index + 1)
    }
    return .reportFailure
}

func vpnTunnelConnectionIsStopped(
    _ connectionState: VPNTunnelConnectionState
) -> Bool {
    switch connectionState {
    case .invalid, .disconnected:
        return true
    case .connecting, .connected, .reasserting, .disconnecting:
        return false
    }
}

func vpnTunnelNeedsStopBeforeConfiguration(
    profileExists: Bool,
    connectionState: VPNTunnelConnectionState
) -> Bool {
    guard profileExists else {
        return false
    }
    // A recovery is always prepared as a restart, but an already stopped
    // profile does not need another stop request. Likewise, an active profile
    // whose identity did not qualify for adoption must be stopped before its
    // configuration is replaced; startVPNTunnel() does not restart an already
    // running extension with newly saved providerConfiguration.
    return !vpnTunnelConnectionIsStopped(connectionState)
}

func vpnProfileRemovalMayContinue(attempt: Int, limit: Int) -> Bool {
    attempt < limit
}

struct VPNOperationTimeoutError: LocalizedError {
    let operation: String
    let timeout: TimeInterval

    var errorDescription: String? {
        "Timed out after \(timeout)s waiting for \(operation)"
    }
}

func vpnOperationMayRetryImmediately(after error: Error) -> Bool {
    // A deadline only stops our wait; it cannot cancel the underlying
    // NetworkExtension preferences transaction. Starting a reset/save while
    // that transaction still owns system authorization can race it and create
    // or remove the wrong profile. Foreground activation provides the safe
    // retry boundary after the user resolves authorization.
    !(error is VPNOperationTimeoutError)
}

func vpnLatePreferenceWriteNeedsReconcile(
    isClosed: Bool,
    error: Error?
) -> Bool {
    !isClosed && error == nil
}

/// Resolves an asynchronous system operation exactly once. NetworkExtension
/// preference callbacks can be delayed by system authorization UI and, in
/// practice, may never arrive if that UI is dismissed. The deadline keeps the
/// serialized VPN reconciler from remaining permanently in-flight. Its primary
/// completion remains exactly-once; an optional late completion observes the
/// first real callback after a timeout so a successful delayed preference
/// write can reconcile the current desired state.
final class VPNOperationDeadline<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private let operation: String
    private let timeout: TimeInterval
    private let callbackQueue: DispatchQueue
    private let completion: (Result<Value, Error>) -> Void
    private let lateCompletion: ((Result<Value, Error>) -> Void)?
    private var timeoutWork: DispatchWorkItem?
    private var resolved = false
    private var didTimeout = false
    private var deliveredLateCompletion = false

    init(
        operation: String,
        timeout: TimeInterval,
        callbackQueue: DispatchQueue = .main,
        lateCompletion: ((Result<Value, Error>) -> Void)? = nil,
        completion: @escaping (Result<Value, Error>) -> Void
    ) {
        self.operation = operation
        self.timeout = timeout
        self.callbackQueue = callbackQueue
        self.lateCompletion = lateCompletion
        self.completion = completion
    }

    func arm() {
        let timeoutWork = DispatchWorkItem { [self] in
            resolveTimeout(
                .failure(
                    VPNOperationTimeoutError(
                        operation: operation,
                        timeout: timeout
                    )
                )
            )
        }

        lock.lock()
        guard !resolved, self.timeoutWork == nil else {
            lock.unlock()
            return
        }
        self.timeoutWork = timeoutWork
        lock.unlock()

        callbackQueue.asyncAfter(deadline: .now() + timeout, execute: timeoutWork)
    }

    func resolve(_ result: Result<Value, Error>) {
        lock.lock()
        if resolved {
            let shouldDeliverLate =
                didTimeout && !deliveredLateCompletion && lateCompletion != nil
            if shouldDeliverLate {
                deliveredLateCompletion = true
            }
            lock.unlock()
            if shouldDeliverLate, let lateCompletion {
                callbackQueue.async {
                    lateCompletion(result)
                }
            }
            return
        }
        resolved = true
        let timeoutWork = self.timeoutWork
        self.timeoutWork = nil
        lock.unlock()

        timeoutWork?.cancel()
        callbackQueue.async { [completion] in
            completion(result)
        }
    }

    private func resolveTimeout(_ result: Result<Value, Error>) {
        lock.lock()
        guard !resolved else {
            lock.unlock()
            return
        }
        resolved = true
        didTimeout = true
        self.timeoutWork = nil
        lock.unlock()

        callbackQueue.async { [completion] in
            completion(result)
        }
    }
}

@discardableResult
func performVPNOperation<Value>(
    operation: String,
    timeout: TimeInterval,
    callbackQueue: DispatchQueue = .main,
    lateCompletion: ((Result<Value, Error>) -> Void)? = nil,
    start: (@escaping (Result<Value, Error>) -> Void) -> Void,
    completion: @escaping (Result<Value, Error>) -> Void
) -> VPNOperationDeadline<Value> {
    let deadline = VPNOperationDeadline<Value>(
        operation: operation,
        timeout: timeout,
        callbackQueue: callbackQueue,
        lateCompletion: lateCompletion,
        completion: completion
    )
    deadline.arm()
    start { result in
        deadline.resolve(result)
    }
    return deadline
}
