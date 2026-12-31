//
//  VPNManager.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/20.
//

import Foundation
@preconcurrency import NetworkExtension
import URnetworkSdk
import Network
import Combine
#if os(iOS)
import BackgroundTasks
#endif

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

//enum TunnelRequestStatus {
//    case started
//    case stopped
//    case none
//}

private let TunnelLogoutProviderMessage = Data("logout".utf8)

private final class VPNAppPathTransitionDetector: @unchecked Sendable {
    private let lock = NSLock()
    private var wasObserved = false
    private var wasSatisfied = false
    private var signature: String?

    func record(isSatisfied: Bool, signature newSignature: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        let materiallyChanged = wasObserved && isSatisfied && (
            !wasSatisfied || signature != newSignature
        )
        wasObserved = true
        wasSatisfied = isSatisfied
        if isSatisfied {
            signature = newSignature
        }
        return materiallyChanged
    }
}

#if os(iOS)
final class VPNBackgroundTaskFinisher: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false
    private let task: BGTask

    init(task: BGTask) {
        self.task = task
    }

    var isFinished: Bool {
        lock.lock()
        defer { lock.unlock() }
        return finished
    }

    func finish(success: Bool) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        lock.unlock()

        DispatchQueue.main.async { [task] in
            task.setTaskCompleted(success: success)
        }
    }
}
#endif

private struct VPNManagerOperationError: LocalizedError {
    let operation: String
    let underlyingError: Error

    var errorDescription: String? {
        "[VPNManager][\(operation)] \(underlyingError.localizedDescription)"
    }
}

private func makeVPNManagerError(_ description: String, code: Int = 0) -> NSError {
    NSError(
        domain: "VPNManager",
        code: code,
        userInfo: [NSLocalizedDescriptionKey: description]
    )
}

private final class VPNUpdateWaiter {
    private let lock = NSLock()
    private var didResume = false
    private let continuation: CheckedContinuation<Result<Void, Error>, Never>

    init(_ continuation: CheckedContinuation<Result<Void, Error>, Never>) {
        self.continuation = continuation
    }

    func resume(_ result: Result<Void, Error>) {
        lock.lock()
        guard !didResume else {
            lock.unlock()
            return
        }
        didResume = true
        lock.unlock()

        continuation.resume(returning: result)
    }
}

// The tunnel seed may read only a device-owned client and its immutable
// instance, not a shared API slot or a captured pre-construction credential.
protocol VPNClientAuthSource: AnyObject {
    func getClientJwt() -> String
    func getInstanceId() -> SdkId?
}

extension SdkDeviceRemote: VPNClientAuthSource {}

@MainActor
class VPNManager: ObservableObject {
    
    var device: SdkDeviceRemote
    @Published private(set) var lastError: Error?

    #if os(macOS)
    /// The app's own provider (AppProviderHost), which runs while the tunnel
    /// does not: told whether the tunnel is wanted, given the rpc session, and
    /// asked for the identity the tunnel profile carries.
    weak var appProviderHost: AppProviderHost? {
        didSet {
            appProviderHost?.setTunnelWanted(desiredState.deviceShouldRun)
            appProviderHost?.setRpcSession(rpcSessions.session)
        }
    }
    #endif
    
//    var tunnelRequestStatus: TunnelRequestStatus = .none
    
    // the device's route local, offline, connect, provide and provide paused
    // listeners, added off the main actor, which close with it
    private let follow: VPNDeviceFollow

//    var deviceRemoteSub: SdkSubProtocol?

    private var tunnelSub: SdkSubProtocol?

    // SDK state listeners can arrive in a burst for one logical transition.
    // Keep their payloads locally and reconcile only the final "tunnel should
    // run" bit. A pause-only or connect<->provide handoff while the tunnel is
    // already required must not rewrite preferences or restart the extension.
    private var desiredState = VPNDesiredState()
    private var lastAppliedShouldRun: Bool?
    private var activeShouldRun: Bool?
    private var pendingShouldRun: Bool?
    private var pendingForce = false
    private var pendingIndex = 0
    private var pendingReset = false
    private var reconcileScheduled = false
    private var reconcileScheduleGeneration: UInt64 = 0
    private var reconcileInFlight = false
    private var reconcileWaiters: [((Error?) -> Void)] = []
    private var isClosed = false
    private var applicationIsActive = true
    private var applicationBecameActiveAt = Date()
    private var backgroundHealthLeaseUntil: Date?
    private var backgroundHealthLeaseGeneration: UInt64 = 0
    private var explicitHealthLeaseCount = 0
    private var idleTimerDisabled = false

    // Retain the live manager objects so their NEVPNConnection status updates
    // can be observed. The desired-state cache is not a health signal.
    private var observedVpnManagers: [NETunnelProviderManager] = []
    /// The last connection state the widgets were reloaded for, so the
    /// several transitions one connect delivers cost one reload.
    private var lastWidgetReloadState: VPNTunnelConnectionState?
    private var vpnStatusObservers: [NSObjectProtocol] = []
    // the pace of the starts the app makes on its own while the VPN is
    // wanted (sdk TunnelStartBackoff): a tunnel that stops as it starts is
    // started again less and less often, and never disconnected for the
    // user. On TestFlight 2026.12.13 an extension over its memory limit at
    // every startup was started again about 5 s after each stop, 88 times in
    // 12 minutes
    private let startBackoff: SdkTunnelStartBackoff? = SdkNewTunnelStartBackoffWithDefaults()
    /// The tunnel keeps stopping as it starts (sdk TunnelStartBackoff
    /// .Failing): the connect screen says so. The VPN stays on, the app
    /// starts it again at the slower pace, and Reconnect starts it now.
    @Published private(set) var tunnelStartFailing = false
    private var healthAuditWork: DispatchWorkItem?
    private var healthAuditDeadline: Date?

    // per-session rpc transport (client/server self-signed material + listen port)
    private var rpcRemoteChangeSub: SdkSubProtocol?
    /// No rpc session has come up since the app last came to the front: the
    /// one it has may have died while the app was suspended
    /// (vpnAdoptionNeedsRpcSync).
    private var rpcSessionPredatesActivation = false
    private var rpcConnectTimeoutWork: DispatchWorkItem?
    // the session in use and how it is saved; its keychain calls run on the
    // keychain queue (TunnelKeychain)
    private let rpcSessions: RpcSessionKeeper
    // every delay, timeout and bound; defaults in VPNManagerSettings
    private let settings: VPNManagerSettings
    // when the current unhealthy-but-recovering episode was first seen, and
    // in which tunnel instance, so recoveryPatience bounds the whole episode
    // across health waits but never carries into another instance
    private var tunnelRecoveringSince: (tunnelInstance: Int, since: Date)?
    // when the health check last reconnected a tunnel that holds the traffic
    // in place (vpnInPlaceReconnectSchedule), across the tunnel instances the
    // live audits' adoptions make; nil once the tunnel is healthy or stopped
    private var lastInPlaceReconnectAt: Date?
    // the running tunnel that holds the traffic rejected this app's rpc sync
    // (a version or instance mismatch): starts keep it as it is, holding,
    // until the user disconnects or it stops holding
    // (vpnRunningTunnelDecision)
    private var syncRejectedTunnelHeld = false
    // the running tunnel is this app's hold start (VPNDesiredState.holdOnly,
    // TunnelIntentStore.connectHoldOptionKey): no session runs in it, so it is
    // never adopted; an admitted connect starts the session in place over it
    // (vpnRunningTunnelDecision), a refused one stops it
    private var holdStartRunning = false
    // the running session asked to hold a connect in place
    // (TunnelConnectHoldRequest): released when the connect does not come
    private var inSessionHoldManager: NETunnelProviderManager?
    // ends an admitted connect's hold if the device never reports the connect
    // (VPNManagerSettings.connectHoldAdmitGrace)
    private var connectHoldGraceWork: DispatchWorkItem?
    // the connect hold made the tunnel run (VPNDesiredState.holdOnly): its
    // end reconciles forced, since shouldRun reads the same for the connect
    // that follows and an unforced reconcile would not start its session
    private var connectHoldMadeTunnelRun = false

//    private var tunnelStarted: Bool = false
    private var tunnelInstance: Int = 0
    
    var contractStatusSub: SdkSubProtocol?
    
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "network.ur.app.pathMonitor")
    
    
    /// Follows `device` from what `follow` read and added off the main
    /// actor (VPNDeviceFollow.start): the manager makes no call on the
    /// device here. The reports the listeners made since the reads apply
    /// over them.
    init(
        device: SdkDeviceRemote,
        follow: VPNDeviceFollow,
        started: VPNDeviceFollow.Started,
        settings: VPNManagerSettings = VPNManagerSettings()
    ) {
        print("[VPNManager]init")
        self.device = device
        self.settings = settings
        self.follow = follow
        #if os(macOS)
        // the app's provider serves the device rpc while the tunnel is down,
        // so the remote dials the session from launch, not from the first
        // connect: start set it on the device, and the same session goes to
        // the provider (appProviderHost)
        self.rpcSessions = RpcSessionKeeper(started.rpcSession)
        #else
        self.rpcSessions = RpcSessionKeeper()
        #endif
        
        // NWPathMonitor immediately emits its current path. Treat that first
        // value as a baseline; only an actual path transition should trigger a
        // health audit. The small transition detector also makes the callback
        // safe if Network ever invokes it on a replacement queue.
        let appPathTransitionDetector = VPNAppPathTransitionDetector()
        let appPathAuditDelay = settings.appPathAuditDelay
        self.monitor.pathUpdateHandler = { [weak self] path in
            let isSatisfied = path.status == .satisfied
            let interfaces = path.availableInterfaces
                .filter { path.usesInterfaceType($0.type) }
                .map { "\($0.name):\($0.type)" }
                .sorted()
                .joined(separator: ",")
            let gateways = path.gateways
                .map { "\($0)" }
                .sorted()
                .joined(separator: ",")
            let signature = "interfaces=\(interfaces)|gateways=\(gateways)"
            let pathMateriallyChanged = appPathTransitionDetector.record(
                isSatisfied: isSatisfied,
                signature: signature
            )

            guard pathMateriallyChanged else { return }
            DispatchQueue.main.async {
                self?.scheduleLiveHealthAudit(
                    after: appPathAuditDelay,
                    reason: "app-network-path"
                )
            }
        }
        self.monitor.start(queue: queue)

        // the device's state as start read it, with the reports its
        // listeners made since over it
        self.desiredState = follow.attach(self, started: started)
        followSystemStop()

        // Force one initial application: a newly created manager also installs
        // the per-session RPC material, even if an old tunnel is still up.
        requestVpnServiceUpdate(force: true, coalesceBurst: false)
    }

    /// Follows `device` from the main actor, reading it and adding the
    /// listeners in this turn: DeviceManager.setDevice's (tests). A device
    /// brought up off the main actor is followed with the designated init.
    convenience init(device: SdkDeviceRemote, settings: VPNManagerSettings = VPNManagerSettings()) {
        let follow = VPNDeviceFollow()
        let started = VPNDeviceFollow.start(device, listeners: follow.makeListeners())
        self.init(device: device, follow: follow, started: started, settings: settings)
    }

    /// A report of the device's listeners (VPNDeviceFollow): the state the
    /// tunnel follows changed, or the device went offline or online, which
    /// changes nothing but reconciles in the same main-queue turn.
    func deviceReported(_ update: (inout VPNDesiredState) -> Void) {
        update(&desiredState)
        followSystemStop()
        requestVpnServiceUpdate()
    }

    /// The system stop (VPNSystemStop) over the device's connect request: a
    /// connect after the stop's disconnect clears it. Until then the desired
    /// state wants no tunnel (VPNDesiredState.shouldRun).
    private func followSystemStop() {
        desiredState.systemStopped = VPNSystemStop.shared.connectChanged(desiredState.connectEnabled)
    }

    /**
     * A system stop the app just took (TunnelIntentAdoption): the stop path
     * runs now, forced, so it turns Connect On Demand off on the profile even
     * though the tunnel is already stopped. Without it iOS started the tunnel
     * again under the connect-any rule, with no destination (alert 243), and
     * a stopped tunnel counted as stopped whatever its On Demand. Connect On
     * Demand comes back with the user's next connect, whose start applies it.
     */
    private func stopForSystemStop(_ adopted: TunnelIntent?) {
        guard let adopted, adopted.isSystemStop else {
            return
        }
        print("[VPNManager] system stop: the tunnel stays stopped, Connect On Demand off")
        requestVpnServiceUpdate(force: true, coalesceBurst: false)
    }
    
    /**
     * Holds the user's traffic for a connect the sdk's start gate is deciding
     * (owner 2026-12-18, "Fix all closable"; connect CODESTYLE.md, "Capture
     * starts at Connect"). The gate reads a stale balance for up to 5 s before
     * it answers, and until now nothing started meanwhile: the traffic took
     * the ordinary route. `event` comes from the connect view model
     * (ConnectViewModel.admitConnect):
     * - waiting: the traffic is held until the answer. A session that captures
     *   (a connection, the kill switch) holds it already; one up only to
     *   provide (iOS) is asked to hold in place (TunnelConnectHoldRequest);
     *   with no tunnel up a hold start is started (VPNDesiredState.holdOnly),
     *   a capture plan with no device.
     * - admittedAtOnce: no wait, but a session up only to provide is asked to
     *   hold at once, so its capture does not wait on the sdk's connect round
     *   trips (which, under Auto providing, set the provide mode first).
     * - answered: admitted, the hold stays until the device reports the
     *   connect (deviceReported), which starts the session in place over a
     *   hold start; refused, the hold ends: a hold start is stopped and a
     *   session goes back to taking no traffic, as before the connect. That
     *   is not the user's Disconnect: no intent is recorded and the kill
     *   switch is not touched.
     */
    func connectGateHold(_ event: ConnectGateHoldEvent) {
        guard !isClosed else {
            return
        }
        switch event {
        case .admittedAtOnce:
            guard !desiredState.connectEnabled else {
                return
            }
            if holdRunningSession() {
                scheduleConnectHoldGrace()
            }
        case .waiting:
            print("[VPNManager] connect hold: the start gate reads the balance")
            desiredState.connectHold = true
            connectHoldMadeTunnelRun = connectHoldMadeTunnelRun || desiredState.holdOnly
            holdRunningSession()
            requestVpnServiceUpdate(coalesceBurst: false)
        case .answered(let admitted):
            if admitted && !desiredState.connectEnabled {
                // the connect command follows: held until the device reports
                // it, within the grace
                scheduleConnectHoldGrace()
                return
            }
            endConnectHold()
        }
    }

    /// Asks a running session that takes none of the traffic (up only to
    /// provide) to hold the connect in place; returns whether it asked.
    @discardableResult
    private func holdRunningSession() -> Bool {
        guard inSessionHoldManager == nil else {
            return true
        }
        let running = observedVpnManagers.first {
            vpnRunningSessionNeedsConnectHold(
                deviceShouldRun: desiredState.deviceShouldRun,
                deviceCapturesTraffic: desiredState.deviceCapturesTraffic,
                connectionState: Self.tunnelConnectionState($0.connection.status)
            )
        }
        guard let running else {
            return false
        }
        inSessionHoldManager = running
        sendInPlaceMessage(
            TunnelConnectHoldRequest(hold: true).encode(),
            to: running,
            operation: "connectHold.hold"
        ) { reply in
            print("[VPNManager][connectHold.hold] reply=\(reply?.rawValue ?? "none")")
        }
        return true
    }

    private func scheduleConnectHoldGrace() {
        connectHoldGraceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.connectHoldGraceWork = nil
            print("[VPNManager] connect hold: no connect within the grace")
            self.endConnectHold()
        }
        connectHoldGraceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.connectHoldAdmitGrace, execute: work)
    }

    /// The device reports the connect a hold was for: the hold ends, the
    /// session the device runs holds from here. Returns whether the reconcile
    /// that follows is forced (endConnectHold).
    private func endConnectHoldIfConnected() -> Bool {
        guard desiredState.connectEnabled,
              desiredState.connectHold || inSessionHoldManager != nil
                || connectHoldGraceWork != nil || connectHoldMadeTunnelRun else {
            return false
        }
        return endConnectHold(reconcile: false)
    }

    /// Ends a connect hold. A session asked to hold is released unless the
    /// connect came (its device holds then, and ends the hold itself); a hold
    /// start is stopped by the reconcile (shouldRun false), or, with the
    /// connect, has its session started in place. Returns whether that
    /// reconcile is forced: whenever the hold made the tunnel run, since the
    /// connect's shouldRun reads the same as the hold's (a hold start runs, or
    /// none could be made: no profile yet, a failed start).
    @discardableResult
    private func endConnectHold(reconcile: Bool = true) -> Bool {
        connectHoldGraceWork?.cancel()
        connectHoldGraceWork = nil
        let held = desiredState.connectHold
        let force = holdStartRunning || connectHoldMadeTunnelRun
        connectHoldMadeTunnelRun = false
        desiredState.connectHold = false
        if let manager = inSessionHoldManager {
            inSessionHoldManager = nil
            if !desiredState.connectEnabled {
                sendInPlaceMessage(
                    TunnelConnectHoldRequest(hold: false).encode(),
                    to: manager,
                    operation: "connectHold.release"
                ) { reply in
                    print("[VPNManager][connectHold.release] reply=\(reply?.rawValue ?? "none")")
                }
            }
        }
        if held {
            print("[VPNManager] connect hold ended connect=\(desiredState.connectEnabled) holdStart=\(holdStartRunning)")
        }
        if reconcile && (held || force) {
            requestVpnServiceUpdate(force: force, coalesceBurst: false)
        }
        return force
    }

    #if os(iOS)
    func scheduleBackgroundUpdate() {
       let request = BGAppRefreshTaskRequest(identifier: "network.ur.update-tunnel")
       request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)

       do {
          try BGTaskScheduler.shared.submit(request)
       } catch {
          print("Could not schedule background update: \(error)")
       }
    }
    
    func handleBackgroundUpdate(
        task: BGTask,
        finisher: VPNBackgroundTaskFinisher? = nil
    ) {
        let finisher = finisher ?? VPNBackgroundTaskFinisher(task: task)
        guard !finisher.isFinished else { return }
        backgroundHealthLeaseGeneration &+= 1
        let leaseGeneration = backgroundHealthLeaseGeneration
        backgroundHealthLeaseUntil = Date().addingTimeInterval(
            settings.backgroundHealthLease
        )
        task.expirationHandler = { [weak self] in
            finisher.finish(success: false)
            DispatchQueue.main.async {
                self?.endBackgroundHealthLease(
                    generation: leaseGeneration
                )
            }
        }

        scheduleBackgroundUpdate()
        refreshDesiredStateFromDevice()
        let expectedTunnelStarted = desiredState.shouldRun
        requestVpnServiceUpdate(force: true, coalesceBurst: false) { [weak self] error in
            guard let self else {
                finisher.finish(success: false)
                return
            }
            guard error == nil else {
                self.endBackgroundHealthLease(generation: leaseGeneration)
                finisher.finish(success: false)
                return
            }

            Task { @MainActor [weak self] in
                guard let self else {
                    finisher.finish(success: false)
                    return
                }
                let remainingLease = max(
                    0,
                    self.backgroundHealthLeaseUntil?.timeIntervalSinceNow ?? 0
                )
                guard remainingLease > 0 else {
                    self.endBackgroundHealthLease(
                        generation: leaseGeneration
                    )
                    finisher.finish(success: false)
                    return
                }

                let result = await self.waitForTunnelState(
                    started: expectedTunnelStarted,
                    timeout: remainingLease
                )
                self.endBackgroundHealthLease(generation: leaseGeneration)
                if case .success = result {
                    finisher.finish(success: true)
                } else {
                    finisher.finish(success: false)
                }
            }
        }
    }

    private func endBackgroundHealthLease(generation: UInt64) {
        guard generation == backgroundHealthLeaseGeneration else { return }
        backgroundHealthLeaseUntil = nil
    }
    #endif
    
    
    
//    deinit {
//        print("VPN Manager deinit")
//        
//        self.close()
//    }
    
    /// Ends the manager. Its subs on the device close on `queue`, off the
    /// main actor: the device's teardown queue, ahead of the device
    /// (DeviceManager.retireFollowedDevice).
    func close(closingOn queue: DispatchQueue = .global(qos: .userInitiated)) {
        guard !isClosed else {
            return
        }
        isClosed = true
        self.tunnelInstance += 1
        applicationIsActive = false
        backgroundHealthLeaseGeneration &+= 1
        backgroundHealthLeaseUntil = nil
        cancelLiveHealthAudit()
        tunnelRecoveringSince = nil
        self.monitor.cancel()
        self.monitor.pathUpdateHandler = nil
        self.setIdleTimerDisabled(false)

        for observer in vpnStatusObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        vpnStatusObservers = []
        observedVpnManagers = []

        connectHoldGraceWork?.cancel()
        connectHoldGraceWork = nil
        reconcileScheduled = false
        reconcileScheduleGeneration &+= 1
        reconcileInFlight = false
        activeShouldRun = nil
        pendingShouldRun = nil
        pendingForce = false
        pendingIndex = 0
        pendingReset = false
        let waiters = reconcileWaiters
        reconcileWaiters = []
        let cancellationError = makeVPNManagerError("VPN manager closed", code: 7)
        for waiter in waiters {
            waiter(cancellationError)
        }
        
        // a DeviceRemote sub's close takes the device's state lock, which a
        // command holds through its rpc to the extension: the device's
        // listeners close off the main actor (VPNDeviceFollow)
        follow.close(also: [tunnelSub, contractStatusSub, rpcRemoteChangeSub], on: queue)
        self.tunnelSub = nil
        self.contractStatusSub = nil
        self.rpcRemoteChangeSub = nil
        self.rpcConnectTimeoutWork?.cancel()
        self.rpcConnectTimeoutWork = nil
    }
    
    
    private func getPasswordReference() -> Data? {
        // Retrieve the password reference from the keychain
        return nil
    }
    
    
//    private func updateTunnel() {
//        let tunnelStarted = self.device.getTunnelStarted()
//        print("[VPNManager][tunnel]started=\(tunnelStarted)")
//    }
    
//    private func updateContractStatus() {
//        if let contractStatus = self.device.getContractStatus() {
//            print("[VPNManager][contract]insufficent=\(contractStatus.insufficientBalance) nopermission=\(contractStatus.noPermission) premium=\(contractStatus.premium)")
//        } else {
//            print("[VPNManager][contract]no contract status")
//        }
//    }
    
    /// The user's Reconnect: starts the tunnel now, whatever the backoff's
    /// wait.
    func updateVpnService() {
        refreshDesiredStateFromDevice()
        startBackoff?.reset()
        requestVpnServiceUpdate(force: true, coalesceBurst: false)
    }

    func updateVpnServiceAndWait(timeout: TimeInterval = 30) async -> Result<Void, Error> {
        // App Intents run without an active scene but still own bounded process
        // execution. Keep recovery polls and pending-RPC validation alive for
        // the duration of this explicit wait.
        explicitHealthLeaseCount += 1
        defer {
            explicitHealthLeaseCount = max(0, explicitHealthLeaseCount - 1)
        }

        // the tunnel is the packet router: it must run whenever the device is
        // connected, providing (any mode — including Network, which relays for
        // same-network peers), or routing remotely
        refreshDesiredStateFromDevice()
        let expectedTunnelStarted = desiredState.shouldRun
        // a connect or disconnect the user asked for (App Intents): now,
        // whatever the backoff's wait
        startBackoff?.reset()

        let updateResult: Result<Void, Error> = await withCheckedContinuation { continuation in
            let waiter = VPNUpdateWaiter(continuation)

            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
                waiter.resume(.failure(makeVPNManagerError("Timed out updating VPN service", code: 5)))
            }

            requestVpnServiceUpdate(force: true, coalesceBurst: false) { error in
                if let error {
                    waiter.resume(.failure(error))
                } else {
                    waiter.resume(.success(()))
                }
            }
        }

        if case .failure = updateResult {
            return updateResult
        }

        return await waitForTunnelState(started: expectedTunnelStarted, timeout: timeout)
    }

    private func waitForTunnelState(started: Bool, timeout: TimeInterval) async -> Result<Void, Error> {
        let deadline = Date().addingTimeInterval(timeout)

        while Date() < deadline {
            if liveTunnelStateMatches(expectedStarted: started) {
                return .success(())
            }

            if let lastError {
                return .failure(lastError)
            }

            try? await Task.sleep(nanoseconds: 250_000_000)
        }

        if let lastError {
            return .failure(lastError)
        }

        let operation = started ? "start" : "stop"
        return .failure(makeVPNManagerError("Timed out waiting for VPN tunnel to \(operation)", code: 6))
    }

    private func refreshDesiredStateFromDevice() {
        // a connect or disconnect made outside the app (Control Center, the
        // widget, Settings) since the app last decided wins over the app's
        // saved state; apply it to the device before deriving what to run
        let adopted = TunnelIntentAdoption.adoptPending(
            localState: device.getNetworkSpace()?.getAsyncLocalState()?.getLocalState(),
            device: device
        )
        // a connect hold is not the device's state: it is kept
        let connectHold = desiredState.connectHold
        desiredState = VPNDesiredState(
            provideEnabled: device.getProvideEnabled(),
            connectEnabled: device.getConnectEnabled(),
            routeLocal: device.getRouteLocal(),
            providePaused: device.getProvidePaused()
        )
        desiredState.connectHold = connectHold
        followSystemStop()
        stopForSystemStop(adopted)
    }

    func applicationDidBecomeActive() {
        applicationIsActive = true
        applicationBecameActiveAt = Date()
        rpcSessionPredatesActivation = true
        let action = vpnForegroundRetryAction(
            isClosed: isClosed,
            reconcileInFlight: reconcileInFlight,
            hasError: lastError != nil
        )
        guard action != .none else {
            return
        }

        #if DEBUG
        print("[VPNManager] application active retry=\(action)")
        #endif

        // Scene activation is the safe boundary after iOS authorization UI.
        // Queue a failed retry even if the timed-out generation is completing
        // this same main-queue turn; serialized reconciliation prevents overlap.
        refreshDesiredStateFromDevice()
        requestVpnServiceUpdate(
            force: action == .forceReconcile,
            coalesceBurst: false
        )
    }

    func applicationDidBecomeInactive() {
        applicationIsActive = false
        cancelLiveHealthAudit()
        // Main-queue timers resume with an expired deadline after suspension.
        // Preserve pending credentials and let the forced foreground reconcile
        // re-arm their connection timeout against a live process.
        rpcConnectTimeoutWork?.cancel()
        rpcConnectTimeoutWork = nil
    }

    private var healthChecksMayRun: Bool {
        if applicationIsActive || explicitHealthLeaseCount > 0 {
            return true
        }
        return backgroundHealthLeaseUntil.map { Date() < $0 } ?? false
    }

    private func requestVpnServiceUpdate(
        force: Bool = false,
        coalesceBurst: Bool = true,
        completion: ((Error?) -> Void)? = nil
    ) {
        guard !isClosed else {
            completion?(makeVPNManagerError("VPN manager closed", code: 7))
            return
        }

        // the device reports the connect a hold was for: the hold ends, and
        // the reconcile is forced when the hold made the tunnel run, so a hold
        // start's session starts in place (endConnectHold)
        let endedHoldForces = endConnectHoldIfConnected()
        let force = force || endedHoldForces
        let coalesceBurst = coalesceBurst && !endedHoldForces

        // This is the only side effect of providePaused. It does not require a
        // NetworkExtension preferences transaction or an extension restart.
        setIdleTimerDisabled(desiredState.shouldRun && !desiredState.providePaused)

        if let completion {
            reconcileWaiters.append(completion)
        }

        let shouldRun = desiredState.shouldRun
        // the user's connect or disconnect starts the backoff over
        startBackoff?.setWanted(shouldRun)
        publishTunnelStartFailing()
        #if os(macOS)
        // the app's provider gives the client up as soon as the tunnel is
        // wanted, before the tunnel asks for it; a hold start runs no session
        // and takes no client, so a connect the gate is deciding does not
        // hand it over
        appProviderHost?.setTunnelWanted(desiredState.deviceShouldRun)
        #endif
        if reconcileInFlight, activeShouldRun == shouldRun, !force {
            // A listener echoed the state already being applied. If an opposite
            // state was queued earlier in this same burst, the newest state wins.
            if !pendingForce {
                pendingShouldRun = nil
                pendingIndex = 0
                pendingReset = false
            }
            return
        }

        let replacesDifferentState = pendingShouldRun != nil && pendingShouldRun != shouldRun
        if !pendingForce || replacesDifferentState || force {
            pendingIndex = 0
            pendingReset = false
        }
        pendingShouldRun = shouldRun
        pendingForce = pendingForce || force
        scheduleVpnReconcile(
            delay: coalesceBurst ? settings.stateBurstCoalesceDelay : 0
        )
    }

    private func requestVpnRecovery(
        shouldRun: Bool,
        index: Int,
        reset: Bool
    ) {
        guard !isClosed else {
            return
        }
        guard desiredState.shouldRun == shouldRun else {
            // State changed while the health check was pending. The latest
            // desired state wins over recovery of the obsolete one.
            requestVpnServiceUpdate(coalesceBurst: false)
            return
        }

        pendingShouldRun = shouldRun
        pendingForce = true
        pendingIndex = index
        pendingReset = reset
        scheduleVpnReconcile()
    }

    private func scheduleVpnReconcile(delay: TimeInterval = 0) {
        guard !reconcileInFlight, !isClosed else {
            return
        }

        if reconcileScheduled {
            // A user-initiated update can expedite a listener debounce. A
            // second listener update simply replaces the desired state and
            // shares the already scheduled deadline.
            guard delay == 0 else {
                return
            }
        }

        reconcileScheduleGeneration &+= 1
        let generation = reconcileScheduleGeneration
        reconcileScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self,
                  generation == self.reconcileScheduleGeneration else {
                return
            }
            self.runNextVpnReconcile()
        }
    }

    private func runNextVpnReconcile() {
        reconcileScheduled = false
        guard !isClosed, !reconcileInFlight, let shouldRun = pendingShouldRun else {
            return
        }

        let force = pendingForce
        let index = pendingIndex
        let reset = pendingReset
        pendingShouldRun = nil
        pendingForce = false
        pendingIndex = 0
        pendingReset = false

        if !force, lastAppliedShouldRun == shouldRun {
            finishVpnReconcile(error: nil)
            return
        }

        if shouldRun, let startBackoff {
            let delayMillis = startBackoff.startDelayMillis(Self.nowUnixMilli())
            if 0 < delayMillis {
                // the tunnel stopped as it started: this start waits out the
                // backoff, held as the next reconcile. The VPN stays wanted;
                // a newer request re-reads the wait, and the user's own
                // start (Reconnect, a connect) resets it
                pendingShouldRun = shouldRun
                pendingForce = force
                pendingIndex = index
                pendingReset = reset
                print("[VPNManager][backoff] start in \(delayMillis) ms failures=\(startBackoff.failureCount(Self.nowUnixMilli()))")
                publishTunnelStartFailing()
                scheduleVpnReconcile(delay: TimeInterval(delayMillis) / 1000)
                return
            }
        }

        reconcileInFlight = true
        activeShouldRun = shouldRun

        #if os(iOS)
        scheduleBackgroundUpdate()
        #endif

        updateVpnServiceWithReset(index: index, reset: reset, shouldRun: shouldRun) { [weak self] error in
            DispatchQueue.main.async {
                guard let self, !self.isClosed else {
                    return
                }
                if error == nil {
                    self.lastAppliedShouldRun = shouldRun
                } else {
                    // A failed forced recovery must not leave the previous
                    // value looking applied; foreground/network changes need
                    // to be able to retry it.
                    self.lastAppliedShouldRun = nil
                }
                self.reconcileInFlight = false
                self.activeShouldRun = nil

                if self.pendingShouldRun != nil {
                    // An error for an obsolete state must not fail a waiter for
                    // the newer state; apply the latest request first.
                    self.scheduleVpnReconcile()
                } else {
                    self.finishVpnReconcile(error: error)
                }
            }
        }
    }
    
    private func finishVpnReconcile(error: Error?) {
        let waiters = reconcileWaiters
        reconcileWaiters = []
        for waiter in waiters {
            waiter(error)
        }
    }

    private func updateVpnServiceWithReset(
        index: Int,
        reset: Bool,
        shouldRun: Bool,
        completion: ((Error?) -> Void)? = nil
    ) {

        #if DEBUG
        print("[VPNManager] reconcile shouldRun=\(shouldRun) reset=\(reset) index=\(index)")
        #endif

        if shouldRun {
            #if DEBUG
            print("[VPNManager]start")
            #endif

            self.startVpnTunnel(
                index: index,
                reset: reset,
                shouldRun: shouldRun,
                completion: completion
            )
            
        } else {
            #if DEBUG
            print("[VPNManager]stop")
            #endif

            #if os(macOS)
            if let appProviderHost {
                // the identity a running tunnel presents is adopted first, when
                // the app's provider keeps none yet
                appProviderHost.beforeTunnelStop { [weak self] in
                    self?.stopVpnTunnel(
                        index: index,
                        reset: reset,
                        shouldRun: shouldRun,
                        completion: completion
                    )
                }
                return
            }
            #endif
            self.stopVpnTunnel(
                index: index,
                reset: reset,
                shouldRun: shouldRun,
                completion: completion
            )
        }
    }
    
    private func setIdleTimerDisabled(_ disabled: Bool) {
        guard idleTimerDisabled != disabled else {
            return
        }
        idleTimerDisabled = disabled

        // see https://developer.apple.com/documentation/uikit/uiapplication/isidletimerdisabled
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = disabled
        #elseif canImport(AppKit)
        ProcessInfo.processInfo.automaticTerminationSupportEnabled = !disabled
        #endif
    }

    /// Out of balance a tunnel with no provider is not restarted. Updated on
    /// every health reading, on the main queue like the rest of the health state.
    private var outOfBalanceHold = VPNOutOfBalanceHold()

    private struct TunnelHealthSnapshot {
        let connectionState: VPNTunnelConnectionState
        let rpcConnected: Bool
        let sdkTunnelStarted: Bool
        let requiresProvider: Bool
        let providerCount: Int
        var windowTargetSize = 0
        var windowFailed = false
        var outOfBalanceHeld = false
        // the platform holds the device off for its network's client limit
        // (ClientLimitStatus): like out of balance, an empty provider window
        // is what the account is meant to have, and a restart would only dial
        // the platform again under a new device, through its hold, and let
        // traffic out while the tunnel is down
        var clientLimitHeld = false

        func satisfies(expectedStarted: Bool) -> Bool {
            vpnTunnelHealthIsSatisfied(
                expectedStarted: expectedStarted,
                connectionState: connectionState,
                rpcConnected: rpcConnected,
                sdkTunnelStarted: sdkTunnelStarted,
                requiresProvider: requiresProvider,
                providerCount: providerCount,
                outOfBalanceHeld: outOfBalanceHeld || clientLimitHeld
            )
        }

        var recoveryInProgress: Bool {
            vpnTunnelRecoveryInProgress(
                connectionState: connectionState,
                rpcConnected: rpcConnected,
                sdkTunnelStarted: sdkTunnelStarted,
                requiresProvider: requiresProvider,
                windowTargetSize: windowTargetSize,
                windowFailed: windowFailed
            )
        }

        var description: String {
            "status=\(connectionState) rpc=\(rpcConnected) sdkStarted=\(sdkTunnelStarted) requiresProvider=\(requiresProvider) providers=\(providerCount) target=\(windowTargetSize) failed=\(windowFailed) outOfBalance=\(outOfBalanceHeld) clientLimit=\(clientLimitHeld)"
        }
    }

    private func tunnelHealthSnapshot(
        manager: NETunnelProviderManager,
        device: SdkDeviceRemote,
        expectedStarted: Bool
    ) -> TunnelHealthSnapshot {
        let connectionState = Self.tunnelConnectionState(
            manager.connection.status
        )
        guard expectedStarted else {
            // Once NetworkExtension says the provider is stopped there is no
            // live RPC process to consult. Last-known SDK state is irrelevant.
            return TunnelHealthSnapshot(
                connectionState: connectionState,
                rpcConnected: false,
                sdkTunnelStarted: false,
                requiresProvider: false,
                providerCount: 0
            )
        }

        // Do not read cached SDK tunnel/window values until the RPC transport
        // itself is live. DeviceRemote intentionally retains last-known values
        // across disconnects for UI continuity. While it is live the getters
        // answer at once from the device's last reports, which the remote
        // follows for the tunnel, the connect location, the contract and
        // window status and the client limit hold (sdk
        // device_remote_getter_read.go): no read here waits on the extension.
        let rpcConnected = device.getConnected()
        guard rpcConnected else {
            return TunnelHealthSnapshot(
                connectionState: connectionState,
                rpcConnected: false,
                sdkTunnelStarted: false,
                requiresProvider: false,
                providerCount: 0
            )
        }

        let sdkTunnelStarted = device.getTunnelStarted()
        let requiresProvider = device.getConnectLocation() != nil
        // The contract status before the window status (VPNOutOfBalanceHold).
        let contractStatus = requiresProvider ? device.getContractStatus() : nil
        let windowStatus = requiresProvider ? device.getWindowStatus() : nil
        if !requiresProvider {
            // the user's disconnect: the next connect is another session
            outOfBalanceHold = VPNOutOfBalanceHold()
        } else if let contractStatus, let windowStatus, device.getConnected() {
            outOfBalanceHold.observe(
                insufficientBalance: contractStatus.insufficientBalance,
                noPermission: contractStatus.noPermission,
                connectionGeneration: windowStatus.connectionGeneration,
                providerCount: Int(windowStatus.providerStateAdded)
            )
        }
        // the hold is the extension's last report over the live rpc. Checked
        // again after the read, as the balance read is: with the rpc gone,
        // DeviceRemote answers its last readout, which can be a hold already
        // over, and only one from a live link may keep the audit off the
        // tunnel
        let clientLimitHeld = requiresProvider
            && device.getClientLimitStatus()?.status == SdkClientLimitStatusExceeded
            && device.getConnected()
        return TunnelHealthSnapshot(
            connectionState: connectionState,
            rpcConnected: true,
            sdkTunnelStarted: sdkTunnelStarted,
            requiresProvider: requiresProvider,
            providerCount: Int(windowStatus?.providerStateAdded ?? 0),
            windowTargetSize: Int(windowStatus?.targetSize ?? 0),
            windowFailed: windowStatus?.failed ?? false,
            outOfBalanceHeld: outOfBalanceHold.held,
            clientLimitHeld: clientLimitHeld
        )
    }

    private static func automaticRecoveryPolicyIsCurrent(
        _ manager: NETunnelProviderManager
    ) -> Bool {
        guard manager.isEnabled,
              manager.isOnDemandEnabled,
              let tunnelProtocol =
                manager.protocolConfiguration as? NETunnelProviderProtocol,
              !tunnelProtocol.disconnectOnSleep else {
            return false
        }
        return manager.onDemandRules?.contains { rule in
            guard let connectRule = rule as? NEOnDemandRuleConnect else {
                return false
            }
            return connectRule.interfaceTypeMatch == .any
        } ?? false
    }

    private static func applyAutomaticRecoveryPolicy(
        to manager: NETunnelProviderManager
    ) {
        manager.isEnabled = true
        let connectRule = NEOnDemandRuleConnect()
        connectRule.interfaceTypeMatch = .any
        manager.onDemandRules = [connectRule]
        manager.isOnDemandEnabled = true

        if let tunnelProtocol =
                manager.protocolConfiguration as? NETunnelProviderProtocol {
            tunnelProtocol.disconnectOnSleep = false
            manager.protocolConfiguration = tunnelProtocol
        }
    }

    /// A hold start's profile (startHoldStart): enabled, with Connect On Demand
    /// off and no rules, so the system never starts a hold again by itself; the
    /// session started in place over it applies the automatic recovery policy
    /// when it is saved (reconfigureHeldTunnelInPlace).
    private static func applyHoldStartPolicy(
        to manager: NETunnelProviderManager
    ) {
        manager.isEnabled = true
        manager.isOnDemandEnabled = false
        manager.onDemandRules = nil
        if let tunnelProtocol =
                manager.protocolConfiguration as? NETunnelProviderProtocol {
            tunnelProtocol.disconnectOnSleep = false
            manager.protocolConfiguration = tunnelProtocol
        }
    }

    /// Connect On Demand as the auto-connect offer reads it (Reengagement):
    /// a profile carries the automatic recovery policy. Every start and
    /// adoption applies it while the tunnel should run.
    var connectOnDemandIsOn: Bool {
        observedVpnManagers.contains { Self.automaticRecoveryPolicyIsCurrent($0) }
    }

    /**
     * The auto-connect offer's Turn on, after the user's tap: the automatic
     * recovery policy, applied and saved as a start applies it. It goes
     * through the serialized reconcile, whose start adopts the running
     * tunnel and ensures the policy on its profile
     * (ensureAutomaticRecoveryPolicy), so it never races a disconnect's save.
     * Only while the tunnel should run: it never starts a tunnel the user
     * stopped, and never stops one.
     */
    func turnOnConnectOnDemand() {
        guard !isClosed, desiredState.shouldRun else {
            return
        }
        requestVpnServiceUpdate(force: true, coalesceBurst: false)
    }

    private func liveTunnelStateMatches(expectedStarted: Bool) -> Bool {
        if !expectedStarted {
            let systemStopped = desiredState.systemStopped
            return observedVpnManagers.allSatisfy {
                vpnTunnelConnectionIsStopped(
                    Self.tunnelConnectionState($0.connection.status)
                ) && vpnStoppedProfileMatches(
                    systemStopped: systemStopped,
                    onDemandEnabled: $0.isOnDemandEnabled
                )
            }
        }
        return observedVpnManagers.contains { manager in
            Self.automaticRecoveryPolicyIsCurrent(manager) &&
                tunnelHealthSnapshot(
                    manager: manager,
                    device: device,
                    expectedStarted: true
                ).satisfies(expectedStarted: true)
        }
    }

    private func trackVpnManagers(_ managers: [NETunnelProviderManager]) {
        for observer in vpnStatusObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        vpnStatusObservers = []
        observedVpnManagers = managers

        for manager in managers {
            let connection = manager.connection
            let observer = NotificationCenter.default.addObserver(
                forName: .NEVPNStatusDidChange,
                object: connection,
                queue: .main
            ) { [weak self, weak connection] _ in
                guard let connection else { return }
                Task { @MainActor [weak self] in
                    self?.vpnStatusDidChange(connection)
                }
            }
            vpnStatusObservers.append(observer)
        }
    }

    private func vpnStatusDidChange(_ connection: NEVPNConnection) {
        guard !isClosed,
              let manager = observedVpnManagers.first(where: {
                  $0.connection === connection
              }) else {
            return
        }

        let state = Self.tunnelConnectionState(connection.status)
        // the run the backoff judges: connected opens its stable uptime, a
        // stop ends it (a repeat of either changes nothing)
        switch state {
        case .connected:
            startBackoff?.connected(Self.nowUnixMilli())
        case .disconnected, .invalid:
            startBackoff?.stopped(Self.nowUnixMilli())
        case .connecting, .reasserting, .disconnecting:
            break
        }
        publishTunnelStartFailing()
        if holdStartRunning, !desiredState.holdOnly, state == .connected {
            // a hold start whose connect was answered while it started: its
            // session starts in place now that it is up, or a refused one
            // stops (vpnRunningTunnelDecision)
            requestVpnServiceUpdate(force: true, coalesceBurst: false)
        }
        // the quick connect control and the widgets read NEVPNStatus when
        // rendered but are not told when it changes; every transition seen
        // here re-renders them -- but only when the state they DRAW changed.
        // One connect delivers connecting, connected and sometimes
        // reasserting, and the widgets render those identically, so reloading
        // per transition spent several of a budget of tens per day on one tap.
        if state != lastWidgetReloadState {
            lastWidgetReloadState = state
            WidgetRefresh.reloadAll()
        }
        // a toggle made from Control Center while the app is running arrives
        // here as a status change; fold the shared intent in before the
        // desired state is compared to it (only a pending outside intent
        // costs the device round trips of a full refresh)
        let adopted = TunnelIntentAdoption.adoptPending(
            localState: device.getNetworkSpace()?.getAsyncLocalState()?.getLocalState(),
            device: device
        )
        if adopted != nil {
            refreshDesiredStateFromDevice()
            // a stop from Settings or Control Center: Connect On Demand off
            stopForSystemStop(adopted)
        }
        let shouldRun = desiredState.shouldRun
        let snapshot = tunnelHealthSnapshot(
            manager: manager,
            device: device,
            expectedStarted: shouldRun
        )
        print("[VPNManager][status] \(snapshot.description) desired=\(shouldRun)")

        if liveTunnelStateMatches(expectedStarted: shouldRun) {
            cancelLiveHealthAudit()
            return
        }
        guard applicationIsActive,
              let delay = vpnTunnelHealthAuditDelay(
                shouldRun: shouldRun,
                reconcileInFlight: reconcileInFlight,
                connectionState: state,
                isHealthy: snapshot.satisfies(expectedStarted: shouldRun),
                settings: settings
              ) else {
            return
        }
        scheduleLiveHealthAudit(after: delay, reason: "vpn-status-\(state)")
    }

    private func scheduleLiveHealthAudit(
        after delay: TimeInterval,
        reason: String
    ) {
        guard !isClosed, applicationIsActive else { return }

        let deadline = Date().addingTimeInterval(delay)
        if let existingDeadline = healthAuditDeadline,
           existingDeadline <= deadline {
            return
        }
        healthAuditWork?.cancel()

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.healthAuditWork = nil
            self.healthAuditDeadline = nil
            guard !self.isClosed, self.applicationIsActive else { return }

            self.refreshDesiredStateFromDevice()
            let shouldRun = self.desiredState.shouldRun
            guard !self.liveTunnelStateMatches(
                expectedStarted: shouldRun
            ) else {
                return
            }
            guard !self.reconcileInFlight else {
                // The active transition owns its own bounded health check.
                return
            }

            print("[VPNManager][health] audit failed reason=\(reason) desired=\(shouldRun); reconciling live state")
            self.requestVpnServiceUpdate(force: true, coalesceBurst: false)
        }
        healthAuditWork = work
        healthAuditDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelLiveHealthAudit() {
        healthAuditWork?.cancel()
        healthAuditWork = nil
        healthAuditDeadline = nil
    }

    private func loadAllVpnManagers(
        operation: String,
        completion: @escaping (Result<[NETunnelProviderManager], Error>) -> Void
    ) {
        performVPNOperation(
            operation: operation,
            timeout: settings.preferencesOperationTimeout
        ) { resolve in
            // the process's one set of profile objects, refreshed in place:
            // a whole read per start and stop made new connection objects
            // that NetworkExtension never lets go (VPNProfileSet)
            VPNProfileSet.shared.load { result in
                resolve(result)
            }
        } completion: { (result: Result<[NETunnelProviderManager], Error>) in
            if case .success(let managers) = result {
                self.trackVpnManagers(managers)
            }
            completion(result)
        }
    }

    private func saveVpnManager(
        _ manager: NETunnelProviderManager,
        operation: String,
        lateCompletion: ((Error?) -> Void)? = nil,
        completion: @escaping (Error?) -> Void
    ) {
        performVPNOperation(
            operation: operation,
            timeout: settings.preferencesOperationTimeout,
            lateCompletion: { result in
                if case .failure(let error) = result {
                    lateCompletion?(error)
                } else {
                    lateCompletion?(nil)
                }
            }
        ) { resolve in
            VPNProfileSystem.saveToPreferences(manager) { error in
                if let error {
                    resolve(.failure(error))
                } else {
                    resolve(.success(()))
                }
            }
        } completion: { (result: Result<Void, Error>) in
            if case .failure(let error) = result {
                completion(error)
            } else {
                completion(nil)
            }
        }
    }

    private func ensureAutomaticRecoveryPolicy(
        _ manager: NETunnelProviderManager,
        operation: String,
        completion: @escaping (Error?) -> Void
    ) {
        guard !Self.automaticRecoveryPolicyIsCurrent(manager) else {
            completion(nil)
            return
        }

        Self.applyAutomaticRecoveryPolicy(to: manager)
        saveVpnManager(
            manager,
            operation: operation,
            lateCompletion: { [weak self] error in
                DispatchQueue.main.async {
                    self?.reconcileAfterLatePreferenceWrite(
                        operation: operation,
                        error: error
                    )
                }
            },
            completion: completion
        )
    }

    private func reconcileAfterLatePreferenceWrite(
        operation: String,
        error: Error?
    ) {
        guard vpnLatePreferenceWriteNeedsReconcile(
            isClosed: isClosed,
            error: error
        ) else {
            if let error {
                print(
                    "[VPNManager][\(operation)] late preference callback failed: \(error.localizedDescription)"
                )
            }
            return
        }

        // The authorization dialog can outlive the operation deadline. The
        // system still commits a successful late save, but the timed-out
        // reconcile has already returned. Re-apply the latest desired state;
        // this also corrects a stale late start after the user switched off.
        print("[VPNManager][\(operation)] late preference save completed; reconciling current state")
        requestVpnServiceUpdate(force: true, coalesceBurst: false)
    }

    private func loadVpnManager(
        _ manager: NETunnelProviderManager,
        operation: String,
        completion: @escaping (Error?) -> Void
    ) {
        performVPNOperation(
            operation: operation,
            timeout: settings.preferencesOperationTimeout
        ) { resolve in
            VPNProfileSystem.loadFromPreferences(manager) { error in
                if let error {
                    resolve(.failure(error))
                } else {
                    resolve(.success(()))
                }
            }
        } completion: { (result: Result<Void, Error>) in
            if case .failure(let error) = result {
                completion(error)
            } else {
                completion(nil)
            }
        }
    }

    private func removeVpnManager(
        _ manager: NETunnelProviderManager,
        operation: String,
        completion: @escaping (Error?) -> Void
    ) {
        performVPNOperation(
            operation: operation,
            timeout: settings.preferencesOperationTimeout
        ) { resolve in
            VPNProfileSystem.removeFromPreferences(manager) { error in
                if let error {
                    resolve(.failure(error))
                } else {
                    resolve(.success(()))
                }
            }
        } completion: { (result: Result<Void, Error>) in
            if case .failure(let error) = result {
                completion(error)
            } else {
                completion(nil)
            }
        }
    }

    private func finishAcceptedTunnelTransition(
        expectedStarted: Bool,
        operation: String,
        manager: NETunnelProviderManager,
        device: SdkDeviceRemote,
        index: Int,
        reset: Bool,
        shouldRun: Bool,
        managerCount: Int,
        tunnelInstance: Int,
        inspectRpcSyncError: Bool = false,
        completion: ((Error?) -> Void)?
    ) {
        clearVpnError()
        let recoveryAction = vpnTunnelRecoveryAction(
            index: index,
            reset: reset,
            managerCount: managerCount
        )

        if recoveryAction == .reportFailure {
            waitForTerminalTunnelHealth(
                expectedStarted: expectedStarted,
                operation: operation,
                manager: manager,
                device: device,
                shouldRun: shouldRun,
                tunnelInstance: tunnelInstance,
                deadline: Date().addingTimeInterval(self.settings.tunnelCheckTimeout),
                completion: completion
            )
            return
        }

        // The first attempt remains fast: return as soon as NetworkExtension
        // accepts it, then independently validate NetworkExtension + RPC + SDK
        // backend health. A reset's final attempt is handled above and cannot
        // silently succeed.
        completion?(nil)
        let healthTimeout = inspectRpcSyncError
            ? settings.transitionalAuditDelay
            : settings.tunnelCheckTimeout
        waitForRecoverableTunnelHealth(
            expectedStarted: expectedStarted,
            operation: operation,
            manager: manager,
            device: device,
            index: index,
            shouldRun: shouldRun,
            recoveryAction: recoveryAction,
            tunnelInstance: tunnelInstance,
            inspectRpcSyncError: inspectRpcSyncError,
            deadline: Date().addingTimeInterval(healthTimeout)
        )
    }

    private func waitForRecoverableTunnelHealth(
        expectedStarted: Bool,
        operation: String,
        manager: NETunnelProviderManager,
        device: SdkDeviceRemote,
        index: Int,
        shouldRun: Bool,
        recoveryAction: VPNTunnelRecoveryAction,
        tunnelInstance: Int,
        inspectRpcSyncError: Bool,
        deadline: Date
    ) {
        guard tunnelInstance == self.tunnelInstance else { return }
        guard desiredState.shouldRun == shouldRun else {
            requestVpnServiceUpdate(coalesceBurst: false)
            return
        }
        // Outside a live BGAppRefresh lease, abandon non-terminal validation
        // while the containing app is inactive. Foreground activation starts a
        // fresh live-state reconcile, avoiding an expired sleep-era deadline
        // from immediately restarting a healthy provider before RPC reconnects.
        // That reconcile also starts a fresh recovery episode: what was
        // observed before the app went inactive says nothing about now.
        guard healthChecksMayRun || reconcileInFlight else {
            tunnelRecoveringSince = nil
            return
        }

        let syncError = inspectRpcSyncError ? device.getSyncError() : ""
        if expectedStarted, !syncError.isEmpty {
            print("[VPNManager]running tunnel RPC adoption rejected: \(syncError)")
            if vpnTunnelHoldsTraffic(
                connectionState: Self.tunnelConnectionState(manager.connection.status),
                capturesTraffic: desiredState.capturesTraffic
            ) {
                // an extension older than this app (or another device's)
                // cannot serve it, and cannot be upgraded in place. Until
                // 2026-12-16 it was stopped and replaced, with the traffic in
                // the clear until the new start; now it keeps holding the
                // traffic until the user disconnects (owner 2026-12-16)
                syncRejectedTunnelHeld = true
                reportVpnError(
                    makeVPNManagerError("The running VPN cannot serve this app: \(syncError); it holds the traffic until you disconnect", code: 21),
                    operation: "start.adopt.syncRejected",
                    tunnelInstance: tunnelInstance
                )
                return
            }
            requestVpnRecovery(
                shouldRun: shouldRun,
                index: index,
                reset: true
            )
            return
        }
        let snapshot = tunnelHealthSnapshot(
            manager: manager,
            device: device,
            expectedStarted: expectedStarted
        )
        if snapshot.satisfies(expectedStarted: expectedStarted) {
            tunnelRecoveringSince = nil
            lastInPlaceReconnectAt = nil
            if !expectedStarted {
                TunnelIntentStore.endAppInitiatedStop()
            }
            return
        }
        let now = Date()
        if tunnelRecoveringSince?.tunnelInstance != tunnelInstance {
            tunnelRecoveringSince = nil
        }
        // A tunnel that is recovering by itself (the extension answers and its
        // window is forming without having given up) is not restarted at the
        // grace deadline: a restart redoes that work from nothing and drops
        // every app's traffic meanwhile. recoveryPatience bounds the episode.
        if expectedStarted, snapshot.recoveryInProgress, tunnelRecoveringSince == nil {
            tunnelRecoveringSince = (tunnelInstance, now)
            print("[VPNManager][\(operation)] tunnel recovering on its own: \(snapshot.description)")
        }
        var nextDeadline = deadline
        if now >= deadline {
            let recovering = expectedStarted && snapshot.recoveryInProgress &&
                (tunnelRecoveringSince.map { now.timeIntervalSince($0.since) < settings.recoveryPatience } ?? false)
            let action = vpnUnhealthyTunnelAction(
                expectedStarted: expectedStarted,
                recovering: recovering,
                holdsTraffic: vpnTunnelHoldsTraffic(
                    connectionState: snapshot.connectionState,
                    capturesTraffic: desiredState.capturesTraffic
                )
            )
            switch action {
            case .keepWaiting:
                break
            case .reconnectInPlace:
                // never stopped while it holds the traffic (owner rule
                // 2026-12-16): a stop sent the traffic out in the clear
                // until the next start. Reconnected inside the running
                // extension instead, and watched again
                tunnelRecoveringSince = nil
                nextDeadline = reconnectHeldTunnelInPlace(
                    manager: manager,
                    snapshot: snapshot,
                    operation: operation,
                    now: now
                )
            case .recover:
                tunnelRecoveringSince = nil
                print("[VPNManager][\(operation)] unhealthy after grace: \(snapshot.description)")
                requestVpnRecovery(
                    action: recoveryAction,
                    shouldRun: shouldRun,
                    index: index
                )
                return
            }
        }

        let pollDelay = vpnHealthPollDelay(
            rpcConnected: snapshot.rpcConnected,
            now: now,
            deadline: nextDeadline,
            settings: settings
        )
        DispatchQueue.main.asyncAfter(
            deadline: .now() + pollDelay
        ) { [weak self] in
            self?.waitForRecoverableTunnelHealth(
                expectedStarted: expectedStarted,
                operation: operation,
                manager: manager,
                device: device,
                index: index,
                shouldRun: shouldRun,
                recoveryAction: recoveryAction,
                tunnelInstance: tunnelInstance,
                inspectRpcSyncError: inspectRpcSyncError,
                deadline: nextDeadline
            )
        }
    }

    /**
     * The health check's recovery of an unhealthy tunnel that holds the
     * traffic (vpnTunnelHoldsTraffic): a reconnect inside the running
     * extension (TunnelReconnectRequest, PacketTunnelProvider
     * .reconnectInPlace), at once and then at most once per
     * reconnectInPlaceInterval (vpnInPlaceReconnectSchedule), never a stop.
     * The tunnel's routes stay in place, so the traffic waits in the tunnel,
     * and the connect screen shows the sdk's connecting state meanwhile
     * ("Connecting to providers", "Finding providers…", "Connection degraded
     * — reconnecting"). An extension that does not answer is left as it is:
     * it still holds the traffic, the next check asks again, and the user's
     * Disconnect stops it. Returns when the check decides again.
     */
    private func reconnectHeldTunnelInPlace(
        manager: NETunnelProviderManager,
        snapshot: TunnelHealthSnapshot,
        operation: String,
        now: Date
    ) -> Date {
        let schedule = vpnInPlaceReconnectSchedule(
            lastReconnectAt: lastInPlaceReconnectAt,
            now: now,
            interval: settings.reconnectInPlaceInterval
        )
        guard schedule.reconnectNow else {
            return schedule.next
        }
        lastInPlaceReconnectAt = now
        print("[VPNManager][\(operation)] unhealthy after grace, holding the traffic; reconnecting in place: \(snapshot.description)")
        let request = TunnelReconnectRequest(rpcUnreachable: !snapshot.rpcConnected)
        sendInPlaceMessage(
            request.encode(),
            to: manager,
            operation: "health.reconnectInPlace"
        ) { reply in
            print("[VPNManager][health.reconnectInPlace] reply=\(reply?.rawValue ?? "none")")
        }
        return schedule.next
    }

    /// Sends one in-place provider message (TunnelInPlaceMessage.swift) to the
    /// running tunnel of `manager`, and hands its reply to `completion` once on
    /// the main queue: nil when the extension did not answer in time, could
    /// not be reached, or answered something else (an older extension echoes a
    /// message it does not know).
    private func sendInPlaceMessage(
        _ message: Data,
        to manager: NETunnelProviderManager,
        operation: String,
        timeout: TimeInterval? = nil,
        completion: @escaping (TunnelInPlaceReply?) -> Void
    ) {
        guard let session = manager.connection as? NETunnelProviderSession else {
            completion(nil)
            return
        }
        performVPNOperation(
            operation: operation,
            timeout: timeout ?? settings.inPlaceMessageTimeout
        ) { resolve in
            do {
                try session.sendProviderMessage(message) { response in
                    resolve(.success(response))
                }
            } catch {
                resolve(.failure(error))
            }
        } completion: { (result: Result<Data?, Error>) in
            switch result {
            case .success(let response):
                completion(TunnelInPlaceReply.decode(response))
            case .failure(let error):
                print("[VPNManager][\(operation)] \(error.localizedDescription)")
                completion(nil)
            }
        }
    }

    private func requestVpnRecovery(
        action: VPNTunnelRecoveryAction,
        shouldRun: Bool,
        index: Int
    ) {
        switch action {
        case .restartCurrentProfileInPlace:
            requestVpnRecovery(
                shouldRun: shouldRun,
                index: index,
                reset: true
            )
        case .tryNextProfile(let nextIndex):
            requestVpnRecovery(
                shouldRun: shouldRun,
                index: nextIndex,
                reset: false
            )
        case .reportFailure:
            break
        }
    }

    private func waitForTerminalTunnelHealth(
        expectedStarted: Bool,
        operation: String,
        manager: NETunnelProviderManager,
        device: SdkDeviceRemote,
        shouldRun: Bool,
        tunnelInstance: Int,
        deadline: Date,
        completion: ((Error?) -> Void)?
    ) {
        guard tunnelInstance == self.tunnelInstance else {
            completion?(makeVPNManagerError("VPN operation superseded", code: 10))
            return
        }
        guard desiredState.shouldRun == shouldRun else {
            // Finish the obsolete transition so the queued desired state can
            // run immediately.
            completion?(nil)
            return
        }

        // An ordinary app suspension is not evidence that the provider is
        // unhealthy. Keep this terminal retry pending until foreground RPC can
        // reconnect. A launched BGAppRefreshTask owns a short lease and may
        // continue the same bounded validation while the app is inactive.
        if expectedStarted, !healthChecksMayRun {
            let tunnelCheckTimeout = settings.tunnelCheckTimeout
            DispatchQueue.main.asyncAfter(
                deadline: .now() + self.settings.healthPollInterval
            ) { [weak self] in
                self?.waitForTerminalTunnelHealth(
                    expectedStarted: expectedStarted,
                    operation: operation,
                    manager: manager,
                    device: device,
                    shouldRun: shouldRun,
                    tunnelInstance: tunnelInstance,
                    deadline: Date().addingTimeInterval(tunnelCheckTimeout),
                    completion: completion
                )
            }
            return
        }

        // A timer scheduled immediately before suspension can run after the
        // foreground callback. Always grant the RPC/backend stack one complete
        // health window following the latest activation.
        let effectiveDeadline: Date
        if expectedStarted, applicationIsActive {
            effectiveDeadline = max(
                deadline,
                applicationBecameActiveAt.addingTimeInterval(
                    self.settings.tunnelCheckTimeout
                )
            )
        } else {
            effectiveDeadline = deadline
        }
        let snapshot = tunnelHealthSnapshot(
            manager: manager,
            device: device,
            expectedStarted: expectedStarted
        )
        if snapshot.satisfies(expectedStarted: expectedStarted) {
            clearVpnError()
            if !expectedStarted {
                TunnelIntentStore.endAppInitiatedStop()
            }
            completion?(nil)
            return
        }
        if Date() >= effectiveDeadline {
            let expectedState = expectedStarted ? "start" : "stop"
            let error = makeVPNManagerError(
                "VPN tunnel failed to \(expectedState) after profile reset (\(snapshot.description))",
                code: 11
            )
            completion?(
                reportVpnError(
                    error,
                    operation: operation,
                    tunnelInstance: tunnelInstance
                ) ?? error
            )
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + self.settings.healthPollInterval) { [weak self] in
            self?.waitForTerminalTunnelHealth(
                expectedStarted: expectedStarted,
                operation: operation,
                manager: manager,
                device: device,
                shouldRun: shouldRun,
                tunnelInstance: tunnelInstance,
                deadline: effectiveDeadline,
                completion: completion
            )
        }
    }

    private static func nowUnixMilli() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1000).rounded())
    }

    /// The connect screen's notice, as the backoff decides it.
    private func publishTunnelStartFailing() {
        let failing = startBackoff?.failing(Self.nowUnixMilli()) ?? false
        guard tunnelStartFailing != failing else {
            return
        }
        tunnelStartFailing = failing
        print("[VPNManager][backoff] tunnel keeps stopping as it starts: \(failing)")
    }

    private static func tunnelConnectionState(_ status: NEVPNStatus) -> VPNTunnelConnectionState {
        switch status {
        case .invalid:
            return .invalid
        case .disconnected:
            return .disconnected
        case .connecting:
            return .connecting
        case .connected:
            return .connected
        case .reasserting:
            return .reasserting
        case .disconnecting:
            return .disconnecting
        @unknown default:
            return .invalid
        }
    }

    private func prepareTunnelManagerForConfiguration(
        _ tunnelManager: NETunnelProviderManager,
        profileExists: Bool,
        tunnelInstance: Int,
        completion: @escaping (Error?) -> Void
    ) {
        let connectionState = Self.tunnelConnectionState(
            tunnelManager.connection.status
        )
        let needsStop = vpnTunnelNeedsStopBeforeConfiguration(
            profileExists: profileExists,
            connectionState: connectionState
        )

        let finishPreparation = { [weak self] in
            guard needsStop else {
                completion(nil)
                return
            }
            guard let self else {
                completion(makeVPNManagerError("VPN manager released", code: 7))
                return
            }
            guard tunnelInstance == self.tunnelInstance else {
                completion(makeVPNManagerError("VPN operation superseded", code: 10))
                return
            }
            // a restart in place, not a user disconnect: the extension must
            // not record this stop as a shared disconnect intent
            TunnelIntentStore.markAppInitiatedStop()
            VPNProfileSystem.stopVPNTunnel(tunnelManager)
            self.waitForTunnelManagerToStop(
                tunnelManager,
                tunnelInstance: tunnelInstance,
                deadline: Date().addingTimeInterval(self.settings.tunnelCheckTimeout),
                completion: completion
            )
        }

        guard profileExists, tunnelManager.isOnDemandEnabled else {
            finishPreparation()
            return
        }

        // A connect-any on-demand rule is required for recovery, but it can
        // race any deliberate configuration/restart by starting the old profile
        // before or immediately after stopVPNTunnel(). Disable it transactionally
        // first; the rebuilt configuration below restores the full policy.
        //
        // The stop below opens a window with no routes, so a tunnel that holds
        // the traffic never gets here to be recovered or reconfigured
        // (vpnRunningTunnelDecision, owner rule 2026-12-16). What still does:
        // a tunnel that is connecting, stopping or up only to provide, one of
        // another instance (another sign-in), and one that rejected this app's
        // rpc sync (replaceRejectedTunnel).
        tunnelManager.isOnDemandEnabled = false
        let operation = "start.prepareExistingProfile.disableOnDemand"
        saveVpnManager(
            tunnelManager,
            operation: operation,
            lateCompletion: { [weak self] error in
                DispatchQueue.main.async {
                    self?.reconcileAfterLatePreferenceWrite(
                        operation: operation,
                        error: error
                    )
                }
            }
        ) { error in
            if let error {
                completion(error)
                return
            }
            finishPreparation()
        }
    }

    private func waitForTunnelManagerToStop(
        _ tunnelManager: NETunnelProviderManager,
        tunnelInstance: Int,
        deadline: Date,
        completion: @escaping (Error?) -> Void
    ) {
        guard tunnelInstance == self.tunnelInstance else {
            completion(makeVPNManagerError("VPN operation superseded", code: 10))
            return
        }
        let connectionState = Self.tunnelConnectionState(
            tunnelManager.connection.status
        )
        if vpnTunnelConnectionIsStopped(connectionState) {
            completion(nil)
            return
        }
        if Date() >= deadline {
            completion(
                makeVPNManagerError(
                    "Timed out waiting for the existing VPN profile to stop before restart",
                    code: 16
                )
            )
            return
        }

        DispatchQueue.main.asyncAfter(
            deadline: .now() + self.settings.healthPollInterval
        ) { [weak self] in
            self?.waitForTunnelManagerToStop(
                tunnelManager,
                tunnelInstance: tunnelInstance,
                deadline: deadline,
                completion: completion
            )
        }
    }

    private static func installedTunnelIdentity(
        _ manager: NETunnelProviderManager
    ) -> VPNTunnelConfigurationIdentity? {
        guard let tunnelProtocol =
                manager.protocolConfiguration as? NETunnelProviderProtocol,
              tunnelProtocol.providerBundleIdentifier == TunnelProviderIdentity.bundleIdentifier,
              let configuration = tunnelProtocol.providerConfiguration,
              let rpcListenHostPort =
                configuration["rpc_listen_hostport"] as? String,
              let rpcServerPemSha256 = TunnelProfileSecrets.rpcServerPemSha256(profile: configuration),
              let rpcClientPem = configuration["rpc_client_pem"] as? String,
              let networkSpaceSha256 = TunnelProfileSecrets.networkSpaceSha256(profile: configuration),
              let instanceId = configuration["instance_id"] as? String else {
            return nil
        }
        return VPNTunnelConfigurationIdentity(
            rpcListenHostPort: rpcListenHostPort,
            rpcServerPemSha256: rpcServerPemSha256,
            rpcClientPem: rpcClientPem,
            networkSpaceJson: "",
            networkSpaceSha256: networkSpaceSha256,
            instanceId: instanceId
        )
    }

    // Cold-launch bootstrap runs before DeviceRemote exists. Authenticate an
    // active profile with the persisted RPC session + network configuration,
    // then return the provider-owned instance so the new remote is constructed
    // with the only identity the SDK will accept.
    static func loadActiveTunnelBootstrapInstanceId(
        networkSpaceJson: String,
        rpcSession: RpcSession,
        settings: VPNManagerSettings = VPNManagerSettings(),
        completion: @escaping (String?) -> Void
    ) {
        performVPNOperation(
            operation: "bootstrap.loadAllFromPreferences",
            timeout: settings.bootstrapLookupTimeout
        ) { resolve in
            VPNProfileSet.shared.load { result in
                resolve(result)
            }
        } completion: { (result: Result<[NETunnelProviderManager], Error>) in
            guard case .success(let managers) = result else {
                if case .failure(let error) = result {
                    print("[VPNManager]active tunnel bootstrap unavailable: \(error.localizedDescription)")
                }
                completion(nil)
                return
            }

            let desiredIdentity = VPNTunnelConfigurationIdentity(
                rpcListenHostPort: rpcSession.hostPort,
                rpcServerPemSha256: TunnelProfileSecrets.sha256(rpcSession.serverPem),
                rpcClientPem: rpcSession.clientCertPem,
                networkSpaceJson: networkSpaceJson,
                instanceId: ""
            )
            let candidates = managers.map {
                (
                    connectionState: Self.tunnelConnectionState(
                        $0.connection.status
                    ),
                    identity: Self.installedTunnelIdentity($0)
                )
            }
            completion(
                vpnRunningTunnelBootstrapIdentity(
                    candidates: candidates,
                    desiredIdentity: desiredIdentity
                )?.instanceId
            )
        }
    }

    // Keep the restart credential the extension starts from current: the
    // shared history (SharedTunnelJwtStore), and the sign-in token kept with
    // the profile's secrets (TunnelProfileSecretStore), which the profile
    // carried until 2026-12-17 (TunnelProfileSecrets.swift). Neither restarts
    // the active packet tunnel; they only change what a later start reads.
    // The keychain writes run on the keychain queue (TunnelKeychain).
    static func persistRefreshedTunnelJwt(
        _ byJwt: String,
        instanceId: String
    ) {
        TunnelKeychain.perform({
            SharedTunnelJwtStore.save(byJwt: byJwt, instanceId: instanceId)
        }) { saved in
            guard saved else {
                print("[VPNManager]failed to persist refreshed shared tunnel JWT")
                return
            }
            updateTunnelSecretsJwt(instanceId: instanceId)
        }
    }

    // Upgrade migration only. If the running extension has already written a
    // token for this exact DeviceLocal, that value is authoritative and must
    // not be replaced by an older app-container snapshot during cold launch.
    static func seedCurrentTunnelJwtIfMissing(
        device: VPNClientAuthSource,
        seed: @MainActor (String, String) -> Void = { byJwt, instanceId in
            seedCurrentTunnelJwtIfMissing(byJwt, instanceId: instanceId)
        }
    ) {
        let clientJwt = device.getClientJwt()
        guard !clientJwt.isEmpty,
              let instanceId = device.getInstanceId()?.string(),
              !instanceId.isEmpty else {
            return
        }
        // The injected sink keeps regression tests away from Keychain and
        // NetworkExtension preferences; normal callers use the existing sink.
        seed(clientJwt, instanceId)
    }

    static func seedCurrentTunnelJwtIfMissing(
        _ byJwt: String,
        instanceId: String
    ) {
        TunnelKeychain.perform({
            SharedTunnelJwtStore.seedIfMissing(byJwt: byJwt, instanceId: instanceId) != nil
        }) { seeded in
            guard seeded else {
                print("[VPNManager]failed to seed shared tunnel JWT")
                return
            }
            updateTunnelSecretsJwt(instanceId: instanceId)
        }
    }

    /// Points the secrets kept for `instanceId` at the freshest shared
    /// credential, on the keychain queue, where one read and one write follow
    /// each other with no other keychain call between them: a superseded
    /// rotation cannot overwrite a newer one. The direct-download app keeps no
    /// secrets (its system extension does, and keeps its own rotations).
    private static func updateTunnelSecretsJwt(instanceId: String) {
        #if !DIRECT_DOWNLOAD
        TunnelKeychain.enqueue {
            guard let byJwt = SharedTunnelJwtStore.load(expectedInstanceId: instanceId) else {
                print("[VPNManager]no exact-instance JWT available for the tunnel secrets")
                return
            }
            TunnelProfileSecretStore.saveByJwt(byJwt, instanceId: instanceId)
        }
        #endif
    }

    private func desiredTunnelIdentity(
        device: SdkDeviceRemote,
        rpcSession: RpcSession
    ) -> VPNTunnelConfigurationIdentity? {
        guard let networkSpace = device.getNetworkSpace() else {
            return nil
        }
        var error: NSError?
        let networkSpaceJson = networkSpace.toJson(&error)
        guard error == nil, !networkSpaceJson.isEmpty else {
            return nil
        }
        let instanceId = device.getInstanceId()?.string() ?? ""
        return VPNTunnelConfigurationIdentity(
            rpcListenHostPort: rpcSession.hostPort,
            rpcServerPemSha256: TunnelProfileSecrets.sha256(rpcSession.serverPem),
            rpcClientPem: rpcSession.clientCertPem,
            networkSpaceJson: networkSpaceJson,
            instanceId: instanceId
        )
    }

    private func tunnelIdentityMatchSummary(
        installed: VPNTunnelConfigurationIdentity?,
        desired: VPNTunnelConfigurationIdentity?
    ) -> String {
        guard let installed else {
            return "installed=missing"
        }
        guard let desired else {
            return "desired=missing"
        }
        let rpcMatches =
            installed.rpcListenHostPort == desired.rpcListenHostPort &&
            installed.rpcServerPemSha256 == desired.rpcServerPemSha256 &&
            installed.rpcClientPem == desired.rpcClientPem
        return "rpc=\(rpcMatches) network=\(installed.networkSpaceSha256 == desired.networkSpaceSha256) instance=\(installed.instanceId == desired.instanceId)"
    }

    // applyRpcSession resets the app device's rpc transport to dial the
    // extension's listener with this session, then arms an observer: on a
    // successful rpc connection the session is persisted as last known good.
    // Only fresh (never-connected) material is put on a connect deadline; a
    // session that already connected before is kept and reused, so repeated
    // restarts (e.g. switching locations) never discard known-good material.
    // The session's keychain writes run on the keychain queue, and its state
    // here follows them as they land (RpcSessionKeeper).
    private func applyRpcSession(_ session: RpcSession, device: SdkDeviceRemote, tunnelInstance: Int) {
        self.rpcRemoteChangeSub?.close()
        self.rpcConnectTimeoutWork?.cancel()
        #if os(macOS)
        // the app's provider serves the same session, so the remote reaches
        // whichever device runs the client
        appProviderHost?.setRpcSession(session)
        #endif

        // `unconfirmed` runs when the confirmed write fails
        let confirmSession: (_ unconfirmed: (@MainActor () -> Void)?) -> Void = { [weak self] unconfirmed in
            guard let self, tunnelInstance == self.tunnelInstance else { return }
            self.rpcConnectTimeoutWork?.cancel()
            self.rpcConnectTimeoutWork = nil
            self.rpcSessions.confirm(session, unconfirmed: unconfirmed)
        }

        // Confirmed material remains reusable across transient tunnel restarts.
        // Pending material gets a bounded chance to authenticate, including
        // after an app crash between profile save and the connected callback.
        let armPendingTimeout = { [weak self] in
            guard let self, tunnelInstance == self.tunnelInstance else { return }
            guard self.rpcSessions.state != .confirmed else { return }
            guard self.healthChecksMayRun else {
                print("[VPNManager][rpc] pending credential timeout deferred while inactive")
                return
            }

            let timeoutWork = DispatchWorkItem { [weak self] in
                guard let self = self, tunnelInstance == self.tunnelInstance else { return }
                // confirmed meanwhile by a write still on its way when this
                // was armed: a confirmed session has no deadline
                guard self.rpcSessions.state != .confirmed else { return }
                if device.getConnected() {
                    confirmSession(nil)
                    return
                }
                self.rpcSessions.discardPending(session)
                self.requestVpnServiceUpdate(force: true, coalesceBurst: false)
            }
            self.rpcConnectTimeoutWork?.cancel()
            self.rpcConnectTimeoutWork = timeoutWork
            DispatchQueue.main.asyncAfter(deadline: .now() + self.settings.rpcConnectTimeout, execute: timeoutWork)
        }

        // Register before changing the transport: AddRemoteChangeListener is
        // edge-triggered and does not replay an already-connected state.
        self.rpcRemoteChangeSub = device.add(RemoteChangeListener { [weak self] remoteConnected in
            DispatchQueue.main.async {
                guard let self = self, tunnelInstance == self.tunnelInstance else { return }
                print("[VPNManager][rpc] connected=\(remoteConnected)")
                if remoteConnected {
                    self.rpcSessionPredatesActivation = false
                    confirmSession(nil)
                    // RPC is necessary but not sufficient: give the provider
                    // window a moment to become ready, then verify all layers.
                    self.scheduleLiveHealthAudit(
                        after: self.settings.rpcConnectedAuditDelay,
                        reason: "rpc-connected-backend-check"
                    )
                } else {
                    // Confirmed credentials do not get the pending-session
                    // timeout below. A separate bounded audit is therefore
                    // required when a previously live RPC transport disappears.
                    self.scheduleLiveHealthAudit(
                        after: self.settings.connectedBackendAuditDelay,
                        reason: "rpc-disconnected"
                    )
                }
            }
        })

        do {
            try device.setRpcServer(session.clientPem, serverCertPem: session.serverCertPem, hostPort: session.hostPort)
        } catch {
            print("[VPNManager]setRpcServer failed: \(error.localizedDescription)")
        }

        // Close the listener-registration race with a level check. Swift's SDK
        // importer exposes DeviceRemote.GetRemoteConnected as getConnected().
        // Connected, the session is confirmed, and the pending timeout is armed
        // only if that write fails, as when the write was made here.
        if device.getConnected() {
            confirmSession(armPendingTimeout)
        } else {
            armPendingTimeout()
        }
    }

    private func clearVpnError() {
        lastError = nil
    }

    @discardableResult
    private func reportVpnError(_ error: Error, operation: String, tunnelInstance: Int) -> Error? {
        guard tunnelInstance == self.tunnelInstance else { return nil }

        let wrappedError = VPNManagerOperationError(operation: operation, underlyingError: error)
        lastError = wrappedError
        setIdleTimerDisabled(false)
        print(wrappedError.localizedDescription)
        return wrappedError
    }

    private func failVpnUpdate(
        _ error: Error,
        operation: String,
        tunnelInstance: Int,
        completion: ((Error?) -> Void)?
    ) {
        completion?(reportVpnError(error, operation: operation, tunnelInstance: tunnelInstance) ?? error)
    }

    private func retryStartOrReport(
        _ error: Error,
        operation: String,
        index: Int,
        reset: Bool,
        shouldRun: Bool,
        managerCount: Int,
        tunnelInstance: Int,
        completion: ((Error?) -> Void)?
    ) {
        guard tunnelInstance == self.tunnelInstance else { return }

        guard vpnOperationMayRetryImmediately(after: error) else {
            completion?(
                reportVpnError(
                    error,
                    operation: operation,
                    tunnelInstance: tunnelInstance
                ) ?? error
            )
            return
        }

        if !reset {
            print("[VPNManager][\(operation)] \(error.localizedDescription); retrying after reset")
            updateVpnServiceWithReset(
                index: index,
                reset: true,
                shouldRun: shouldRun,
                completion: completion
            )
        } else if index + 1 < managerCount {
            print("[VPNManager][\(operation)] \(error.localizedDescription); trying next VPN profile")
            updateVpnServiceWithReset(
                index: index + 1,
                reset: false,
                shouldRun: shouldRun,
                completion: completion
            )
        } else {
            completion?(reportVpnError(error, operation: operation, tunnelInstance: tunnelInstance) ?? error)
        }
    }

    private func retryStopOrReport(
        _ error: Error,
        operation: String,
        index: Int,
        reset: Bool,
        shouldRun: Bool,
        managerCount: Int,
        tunnelInstance: Int,
        completion: ((Error?) -> Void)?
    ) {
        guard tunnelInstance == self.tunnelInstance else { return }

        guard vpnOperationMayRetryImmediately(after: error) else {
            completion?(
                reportVpnError(
                    error,
                    operation: operation,
                    tunnelInstance: tunnelInstance
                ) ?? error
            )
            return
        }

        if !reset {
            print("[VPNManager][\(operation)] \(error.localizedDescription); retrying after reset")
            updateVpnServiceWithReset(
                index: index,
                reset: true,
                shouldRun: shouldRun,
                completion: completion
            )
        } else if index + 1 < managerCount {
            print("[VPNManager][\(operation)] \(error.localizedDescription); trying next VPN profile")
            updateVpnServiceWithReset(
                index: index + 1,
                reset: false,
                shouldRun: shouldRun,
                completion: completion
            )
        } else {
            completion?(reportVpnError(error, operation: operation, tunnelInstance: tunnelInstance) ?? error)
        }
    }
    
    
    private func startVpnTunnel(
        index: Int,
        reset: Bool,
        shouldRun: Bool,
        completion: ((Error?) -> Void)? = nil
    ) {
//        if tunnelStarted {
//            return
//        }
//        tunnelStarted = true
        self.tunnelInstance += 1
        let tunnelInstance = self.tunnelInstance
        
        // Load all configurations first. Every preferences callback is
        // deadline-bounded so authorization UI or a wedged system daemon
        // cannot pin the serialized reconciler forever.
        loadAllVpnManagers(operation: "start.loadAllFromPreferences") { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self, tunnelInstance == self.tunnelInstance else { return }
                guard case .success(let managers) = result else {
                    let error: Error
                    if case .failure(let resultError) = result {
                        error = resultError
                    } else {
                        error = makeVPNManagerError("Failed to load VPN profiles", code: 12)
                    }
                    self.failVpnUpdate(
                        error,
                        operation: "start.loadAllFromPreferences",
                        tunnelInstance: tunnelInstance,
                        completion: completion
                    )
                    return
                }

                // the rpc session this start uses: the current one, else the
                // last one saved or fresh material, read or made on the keychain
                // queue and landing while this start is still the manager's
                // (RpcSessionKeeper.prepare)
                self.rpcSessions.prepare(isCurrent: { [weak self] in
                    self?.tunnelInstance == tunnelInstance
                }) { [weak self] rpcSession in
                    self?.startVpnTunnel(
                        managers: managers,
                        rpcSession: rpcSession,
                        index: index,
                        reset: reset,
                        shouldRun: shouldRun,
                        tunnelInstance: tunnelInstance,
                        completion: completion
                    )
                }
            }
        }
    }

    /// The start once its profiles are loaded and its rpc session is read or
    /// made (nil when none could be: the profile's configuration tries once
    /// more): adopts a running tunnel that already serves the session, else
    /// configures, saves and starts a profile.
    private func startVpnTunnel(
        managers: [NETunnelProviderManager],
        rpcSession: RpcSession?,
        index: Int,
        reset: Bool,
        shouldRun: Bool,
        tunnelInstance: Int,
        completion: ((Error?) -> Void)?
    ) {
        let device = self.device

        let n = managers.count
        let desiredIdentity = rpcSession.flatMap {
            self.desiredTunnelIdentity(device: device, rpcSession: $0)
        }
        let adoptionCandidates = managers.map {
            (
                connectionState: Self.tunnelConnectionState(
                    $0.connection.status
                ),
                identity: Self.installedTunnelIdentity($0)
            )
        }
        // a tunnel that holds the traffic is never stopped to recover or
        // reconfigure it (owner 2026-12-16, vpnRunningTunnelDecision)
        if !adoptionCandidates.contains(where: {
            vpnTunnelHoldsTraffic(connectionState: $0.connectionState, capturesTraffic: desiredState.capturesTraffic)
        }) {
            // the rejected tunnel no longer holds the traffic
            syncRejectedTunnelHeld = false
        }
        // a hold start (owner 2026-12-18): this start's tunnel runs only to
        // hold a connect the start gate is deciding (VPNDesiredState.holdOnly)
        let holdStart = desiredState.holdOnly
        if holdStartRunning && !adoptionCandidates.contains(where: {
            vpnTunnelHoldsTraffic(connectionState: $0.connectionState, capturesTraffic: true)
        }) {
            // the hold start is not up any more
            holdStartRunning = false
        }
        let decision = vpnRunningTunnelDecision(
            reset: reset,
            syncRejected: syncRejectedTunnelHeld,
            capturesTraffic: desiredState.capturesTraffic,
            connectEnabled: desiredState.connectEnabled,
            heldStart: holdStartRunning,
            holdOnly: holdStart,
            candidates: adoptionCandidates,
            desiredIdentity: desiredIdentity
        )
        switch decision {
        case .adopt(let adoptionIndex):
            if let rpcSession {
                // a reset that adopts a tunnel holding the traffic is the
                // app's recovery of it, which the health check does in place:
                // its wait is an ordinary adoption's
                let holdsTraffic = vpnTunnelHoldsTraffic(
                    connectionState: adoptionCandidates[adoptionIndex].connectionState,
                    capturesTraffic: desiredState.capturesTraffic
                )
                adoptRunningTunnel(
                    managers[adoptionIndex],
                    index: adoptionIndex,
                    rpcSession: rpcSession,
                    reset: reset,
                    transitionReset: reset && !holdsTraffic,
                    sessionReplaced: false,
                    shouldRun: shouldRun,
                    managerCount: n,
                    tunnelInstance: tunnelInstance,
                    completion: completion
                )
                return
            }
        case .reconfigureInPlace(let heldIndex):
            if let rpcSession, let desiredIdentity {
                reconfigureHeldTunnelInPlace(
                    managers[heldIndex],
                    index: heldIndex,
                    rpcSession: rpcSession,
                    installedIdentity: adoptionCandidates[heldIndex].identity,
                    desiredIdentity: desiredIdentity,
                    restartSession: false,
                    reset: reset,
                    shouldRun: shouldRun,
                    managerCount: n,
                    tunnelInstance: tunnelInstance,
                    completion: completion
                )
                return
            }
        case .restartSessionInPlace(let heldIndex):
            if let rpcSession, let desiredIdentity {
                reconfigureHeldTunnelInPlace(
                    managers[heldIndex],
                    index: heldIndex,
                    rpcSession: rpcSession,
                    installedIdentity: adoptionCandidates[heldIndex].identity,
                    desiredIdentity: desiredIdentity,
                    restartSession: true,
                    reset: reset,
                    shouldRun: shouldRun,
                    managerCount: n,
                    tunnelInstance: tunnelInstance,
                    completion: completion
                )
                return
            }
        case .keepHold(let heldIndex):
            // the hold start holds the traffic while the gate decides, or its
            // start is in flight; a connect admitted meanwhile starts its
            // session once it is up (vpnStatusDidChange)
            print("[VPNManager]keeping the connect hold start profile=\(heldIndex)")
            clearVpnError()
            completion?(nil)
            return
        case .keep(let heldIndex):
            print("[VPNManager]keeping running tunnel profile=\(heldIndex): it holds the traffic, and nothing can be done to it now (starting, rejected, or no session)")
            failVpnUpdate(
                makeVPNManagerError("The running tunnel is kept as it is, holding the traffic", code: 18),
                operation: "start.keepHeldTunnel",
                tunnelInstance: tunnelInstance,
                completion: completion
            )
            return
        case .restart:
            break
        }

        #if DEBUG
        let candidateSummary = managers.indices.map {
            let state = adoptionCandidates[$0].connectionState
            let identitySummary = self.tunnelIdentityMatchSummary(
                installed: adoptionCandidates[$0].identity,
                desired: desiredIdentity
            )
            return "\($0):\(state):\(identitySummary)"
        }.joined(separator: ",")
        print("[VPNManager]no running tunnel adoption reset=\(reset) profiles=\(n) [\(candidateSummary)]")
        #endif

        if holdStart && index >= n {
            // no profile yet: saving one asks the user to allow the VPN, a
            // prompt a connect the gate may refuse must not raise. Nothing is
            // held; the admitted connect installs the profile as before
            print("[VPNManager]connect hold: no VPN profile installed yet, nothing to hold with")
            clearVpnError()
            completion?(nil)
            return
        }

        let tunnelManager: NETunnelProviderManager
        if index < n {
            tunnelManager = managers[index]
        } else {
            do {
                tunnelManager = try VPNProfileSystem.makeManager()
            } catch {
                self.failVpnUpdate(
                    error,
                    operation: "start.makeManager",
                    tunnelInstance: tunnelInstance,
                    completion: completion
                )
                return
            }
        }
        if index >= n {
            self.trackVpnManagers(managers + [tunnelManager])
        }

        let startTunnel = {
            guard tunnelInstance == self.tunnelInstance else { return }

            guard let networkSpace = device.getNetworkSpace() else {
                self.failVpnUpdate(
                    makeVPNManagerError("Missing network space", code: 1),
                    operation: "start.buildProviderConfiguration",
                    tunnelInstance: tunnelInstance,
                    completion: completion
                )
                return
            }

            var err: NSError?
            let networkSpaceJson = networkSpace.toJson(&err)
            if let err {
                self.failVpnUpdate(
                    err,
                    operation: "start.networkSpaceToJson",
                    tunnelInstance: tunnelInstance,
                    completion: completion
                )
                return
            }
            guard !networkSpaceJson.isEmpty else {
                self.failVpnUpdate(
                    makeVPNManagerError("Network space JSON is empty", code: 2),
                    operation: "start.buildProviderConfiguration",
                    tunnelInstance: tunnelInstance,
                    completion: completion
                )
                return
            }
            let byJwt = device.getClientJwt()
            guard !byJwt.isEmpty else {
                self.failVpnUpdate(
                    makeVPNManagerError("Missing by_jwt", code: 3),
                    operation: "start.buildProviderConfiguration",
                    tunnelInstance: tunnelInstance,
                    completion: completion
                )
                return
            }
            guard let instanceId = device.getInstanceId()?.string(), !instanceId.isEmpty else {
                self.failVpnUpdate(
                    makeVPNManagerError("Missing instance_id", code: 4),
                    operation: "start.buildProviderConfiguration",
                    tunnelInstance: tunnelInstance,
                    completion: completion
                )
                return
            }

            // configures, saves and starts the profile with the start's rpc
            // session: nil when none could be read or made (RpcSessionKeeper)
            let installProfile = { (rpcSession: RpcSession?) in
                guard tunnelInstance == self.tunnelInstance else { return }

                let tunnelProtocol = NETunnelProviderProtocol()
                tunnelProtocol.serverAddress = networkSpace.getHostName()
                tunnelProtocol.providerBundleIdentifier = TunnelProviderIdentity.bundleIdentifier
                tunnelProtocol.disconnectOnSleep = false
                tunnelProtocol.excludeLocalNetworks = true
                if #available(iOS 16.4, macOS 13.3, *) {
                    tunnelProtocol.excludeCellularServices = true
                    tunnelProtocol.excludeAPNs = true
                }
                if #available(iOS 17.4, macOS 14.4, *) {
                    tunnelProtocol.excludeDeviceCommunication = true
                }

                guard let rpcSession else {
                    self.failVpnUpdate(
                        makeVPNManagerError("Failed to generate rpc key material", code: 9),
                        operation: "start.buildProviderConfiguration",
                        tunnelInstance: tunnelInstance,
                        completion: completion
                    )
                    return
                }

                let providerConfiguration = self.tunnelProviderConfiguration(
                    byJwt: byJwt,
                    rpcSession: rpcSession,
                    networkSpaceJson: networkSpaceJson,
                    instanceId: instanceId
                )
                tunnelProtocol.providerConfiguration = providerConfiguration.profile

                tunnelManager.protocolConfiguration = tunnelProtocol

                tunnelManager.localizedDescription = "URnetwork [\(networkSpace.getHostName()) \(networkSpace.getEnvName())]"
                if holdStart {
                    // enabled, with Connect On Demand off: a hold the app does
                    // not come back for is never started again by the system
                    Self.applyHoldStartPolicy(to: tunnelManager)
                } else {
                    Self.applyAutomaticRecoveryPolicy(to: tunnelManager)
                }

                // the secrets the profile does not carry, kept before it is
                // saved (TunnelProfileSecrets.swift)
                self.keepTunnelSecrets(providerConfiguration.secrets) { kept in
                    guard tunnelInstance == self.tunnelInstance else { return }
                    guard kept else {
                        self.failVpnUpdate(
                            makeVPNManagerError("Could not keep the tunnel's credentials in the keychain", code: 22),
                            operation: "start.keepTunnelSecrets",
                            tunnelInstance: tunnelInstance,
                            completion: completion
                        )
                        return
                    }

                    self.saveVpnManager(
                        tunnelManager,
                        operation: "start.saveToPreferences",
                        lateCompletion: { [weak self] error in
                            DispatchQueue.main.async {
                                self?.reconcileAfterLatePreferenceWrite(
                                    operation: "start.saveToPreferences",
                                    error: error
                                )
                            }
                        }
                    ) { [weak self] error in
                        DispatchQueue.main.async {
                            if error == nil, index >= n {
                                // a profile saved for the first time, from an
                                // object the shared set does not hold
                                VPNProfileSet.shared.invalidate()
                            }
                            guard let self = self, tunnelInstance == self.tunnelInstance else { return }
                            if let error {
                                self.retryStartOrReport(
                                    error,
                                    operation: "start.saveToPreferences",
                                    index: index,
                                    reset: reset,
                                    shouldRun: shouldRun,
                                    managerCount: n,
                                    tunnelInstance: tunnelInstance,
                                    completion: completion
                                )
                                return
                            }

                            self.loadVpnManager(
                                tunnelManager,
                                operation: "start.loadFromPreferences"
                            ) { [weak self] error in
                                DispatchQueue.main.async {
                                    guard let self = self, tunnelInstance == self.tunnelInstance else { return }
                                    if let error {
                                        self.retryStartOrReport(
                                            error,
                                            operation: "start.loadFromPreferences",
                                            index: index,
                                            reset: reset,
                                            shouldRun: shouldRun,
                                            managerCount: n,
                                            tunnelInstance: tunnelInstance,
                                            completion: completion
                                        )
                                        return
                                    }

                                    if holdStart {
                                        self.startHoldStart(
                                            tunnelManager,
                                            secrets: providerConfiguration.secrets,
                                            index: index,
                                            reset: reset,
                                            shouldRun: shouldRun,
                                            managerCount: n,
                                            tunnelInstance: tunnelInstance,
                                            completion: completion
                                        )
                                        return
                                    }
                                    do {
                                        try VPNProfileSystem.startVPNTunnel(
                                            tunnelManager,
                                            handover: Self.tunnelStartHandover(providerConfiguration.secrets)
                                        )
                                        self.holdStartRunning = false
                                        self.startBackoff?.started(Self.nowUnixMilli())
                                        self.clearVpnError()
                                        // point the app's rpc transport at the extension's listener
                                        // (pinning the matching client cert) and watch for a
                                        // successful connection
                                        self.applyRpcSession(rpcSession, device: device, tunnelInstance: tunnelInstance)
                                        device.sync()
                                        self.finishAcceptedTunnelTransition(
                                            expectedStarted: true,
                                            operation: "start.health",
                                            manager: tunnelManager,
                                            device: device,
                                            index: index,
                                            reset: reset,
                                            shouldRun: shouldRun,
                                            managerCount: n,
                                            tunnelInstance: tunnelInstance,
                                            completion: completion
                                        )
                                    } catch {
                                        self.retryStartOrReport(
                                            error,
                                            operation: "start.startVPNTunnel",
                                            index: index,
                                            reset: reset,
                                            shouldRun: shouldRun,
                                            managerCount: n,
                                            tunnelInstance: tunnelInstance,
                                            completion: completion
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Seed the shared restart credential before installing the
            // profile. The extension independently validates the
            // instance and keeps this value current after its own JWT
            // rotations. The write runs on the keychain queue
            // (TunnelKeychain), and the profile is installed once it
            // lands, with the rpc session read or made there once more
            // when none could be for this start (RpcSessionKeeper).
            TunnelKeychain.perform({
                SharedTunnelJwtStore.save(byJwt: byJwt, instanceId: instanceId)
            }) { seeded in
                guard tunnelInstance == self.tunnelInstance else { return }
                if !seeded {
                    print("[VPNManager]could not seed shared tunnel JWT")
                }
                if let rpcSession {
                    installProfile(rpcSession)
                    return
                }
                self.rpcSessions.prepare(isCurrent: {
                    tunnelInstance == self.tunnelInstance
                }) { preparedRpcSession in
                    installProfile(preparedRpcSession)
                }
            }
        }

        self.prepareTunnelManagerForConfiguration(
            tunnelManager,
            profileExists: index < n,
            tunnelInstance: tunnelInstance
        ) { [weak self] error in
            DispatchQueue.main.async {
                guard let self = self,
                      tunnelInstance == self.tunnelInstance else {
                    return
                }
                if let error {
                    self.retryStartOrReport(
                        error,
                        operation: "start.prepareExistingProfile",
                        index: index,
                        reset: reset,
                        shouldRun: shouldRun,
                        managerCount: n,
                        tunnelInstance: tunnelInstance,
                        completion: completion
                    )
                    return
                }
                startTunnel()
            }
        }
    }

    /**
     * Starts the profile as a hold start (TunnelIntentStore
     * .connectHoldOptionKey; owner 2026-12-18): a capture plan with no device
     * while the start gate decides the user's connect
     * (PacketTunnelProvider.startHeldForConnect). It is not a session: no
     * backoff run (the backoff judges sessions), no rpc session applied and
     * no health watched, since nothing in it answers. A connect admitted
     * meanwhile starts the session in place over it once it is up
     * (vpnStatusDidChange, vpnRunningTunnelDecision); a refused one stops it.
     */
    private func startHoldStart(
        _ tunnelManager: NETunnelProviderManager,
        secrets: TunnelProfileSecrets,
        index: Int,
        reset: Bool,
        shouldRun: Bool,
        managerCount n: Int,
        tunnelInstance: Int,
        completion: ((Error?) -> Void)?
    ) {
        guard desiredState.shouldRun else {
            // the gate refused while the profile was prepared: nothing to
            // hold, and no tunnel brought up only to come down (the stop the
            // refusal asked for follows)
            clearVpnError()
            completion?(nil)
            return
        }
        do {
            try VPNProfileSystem.startVPNTunnel(
                tunnelManager,
                handover: Self.tunnelStartHandover(secrets)
                    .merging(TunnelIntentStore.connectHoldStartOptions()) { handover, _ in handover }
            )
        } catch {
            retryStartOrReport(
                error,
                operation: "start.holdStart",
                index: index,
                reset: reset,
                shouldRun: shouldRun,
                managerCount: n,
                tunnelInstance: tunnelInstance,
                completion: completion
            )
            return
        }
        holdStartRunning = true
        clearVpnError()
        print("[VPNManager]connect hold start: capturing while the start gate decides")
        completion?(nil)
        if !desiredState.holdOnly {
            // the gate answered while this started: its session, or its stop
            requestVpnServiceUpdate(force: true, coalesceBurst: false)
        }
    }

    /// Adopts the running tunnel of `adoptedManager`, which serves this app's
    /// rpc session: its automatic recovery policy ensured, the session applied
    /// and, when it needs it, synced (vpnAdoptionNeedsRpcSync), and its health
    /// watched. `reset` is the start's, for its retries; `transitionReset`
    /// decides the health wait's recovery (finishAcceptedTunnelTransition);
    /// `sessionReplaced`, the extension was just handed another rpc session
    /// or started its own over.
    private func adoptRunningTunnel(
        _ adoptedManager: NETunnelProviderManager,
        index adoptionIndex: Int,
        rpcSession: RpcSession,
        reset: Bool,
        transitionReset: Bool,
        sessionReplaced: Bool,
        shouldRun: Bool,
        managerCount n: Int,
        tunnelInstance: Int,
        completion: ((Error?) -> Void)?
    ) {
        let device = self.device
        self.ensureAutomaticRecoveryPolicy(
            adoptedManager,
            operation: "start.adopt.enableAutomaticRecovery"
        ) { [weak self] error in
            DispatchQueue.main.async {
                guard let self,
                      tunnelInstance == self.tunnelInstance else {
                    return
                }
                if let error {
                    self.retryStartOrReport(
                        error,
                        operation: "start.adopt.enableAutomaticRecovery",
                        index: adoptionIndex,
                        reset: reset,
                        shouldRun: shouldRun,
                        managerCount: n,
                        tunnelInstance: tunnelInstance,
                        completion: completion
                    )
                    return
                }

                #if DEBUG
                print("[VPNManager]adopt running tunnel profile=\(adoptionIndex) count=\(n)")
                #endif
                self.applyRpcSession(
                    rpcSession,
                    device: device,
                    tunnelInstance: tunnelInstance
                )
                // a live session is kept: synced, it closed and came back,
                // and its return checks the tunnel's health again, which with
                // no provider yet led back here, about once a second
                if vpnAdoptionNeedsRpcSync(
                    rpcConnected: device.getConnected(),
                    sessionReplaced: sessionReplaced,
                    sessionPredatesActivation: self.rpcSessionPredatesActivation
                ) {
                    self.rpcSessionPredatesActivation = false
                    device.sync()
                }
                self.finishAcceptedTunnelTransition(
                    expectedStarted: true,
                    operation: "start.adopt.health",
                    manager: adoptedManager,
                    device: device,
                    index: adoptionIndex,
                    reset: transitionReset,
                    shouldRun: shouldRun,
                    managerCount: n,
                    tunnelInstance: tunnelInstance,
                    inspectRpcSyncError: true,
                    completion: completion
                )
            }
        }
    }

    /**
     * Reconfigures a running tunnel that holds the traffic without stopping it
     * (owner 2026-12-16, "Restarts the app starts on its own keep traffic
     * held"). Until 2026-12-16 the start stopped it, with Connect On Demand
     * turned off first, and installed the new configuration: the traffic left
     * in the clear until the new start had applied its settings.
     *
     * - The same device (VPNRunningTunnelDecision.reconfigureInPlace): the
     *   extension is handed this app's rpc session when the profile's differs
     *   (TunnelRpcSessionRequest) and must take it. One that has no session
     *   to take it (it logged out) gets the session restart below instead.
     * - Another device session (`restartSession`,
     *   VPNRunningTunnelDecision.restartSessionInPlace: another sign-in's
     *   tunnel): the extension is handed this device's whole provider
     *   configuration (TunnelSessionRestartRequest) and starts that session in
     *   place over the old one, with its routes kept.
     *
     * Then the new configuration and the automatic recovery policy are saved
     * in the running profile, which NetworkExtension applies at the tunnel's
     * next start, not by stopping it, and the tunnel is adopted. Saved after
     * the extension took the session, so a profile never names a session its
     * running extension does not serve. A failure at any step fails the start
     * and leaves the tunnel running and holding the traffic; a later reconcile
     * tries again, and the user's disconnect stops it.
     */
    private func reconfigureHeldTunnelInPlace(
        _ tunnelManager: NETunnelProviderManager,
        index heldIndex: Int,
        rpcSession: RpcSession,
        installedIdentity: VPNTunnelConfigurationIdentity?,
        desiredIdentity: VPNTunnelConfigurationIdentity,
        restartSession: Bool,
        reset: Bool,
        shouldRun: Bool,
        managerCount n: Int,
        tunnelInstance: Int,
        completion: ((Error?) -> Void)?
    ) {
        let device = self.device
        let byJwt = device.getClientJwt()
        guard !byJwt.isEmpty,
              let tunnelProtocol = tunnelManager.protocolConfiguration as? NETunnelProviderProtocol else {
            failVpnUpdate(
                makeVPNManagerError("The running tunnel's profile cannot be reconfigured in place", code: 19),
                operation: "start.reconfigureInPlace",
                tunnelInstance: tunnelInstance,
                completion: completion
            )
            return
        }
        let providerConfiguration = tunnelProviderConfiguration(
            byJwt: byJwt,
            rpcSession: rpcSession,
            networkSpaceJson: desiredIdentity.networkSpaceJson,
            instanceId: desiredIdentity.instanceId
        )
        print("[VPNManager]reconfigure running tunnel in place profile=\(heldIndex) session=\(restartSession) \(tunnelIdentityMatchSummary(installed: installedIdentity, desired: desiredIdentity))")

        let saveAndAdopt = { [weak self] in
            guard let manager = self, tunnelInstance == manager.tunnelInstance else { return }
            tunnelProtocol.providerConfiguration = providerConfiguration.profile
            tunnelManager.protocolConfiguration = tunnelProtocol
            Self.applyAutomaticRecoveryPolicy(to: tunnelManager)
            // the restart credential the extension reads at a later start,
            // seeded as an install seeds it
            let instanceId = desiredIdentity.instanceId
            TunnelKeychain.perform({
                SharedTunnelJwtStore.save(byJwt: byJwt, instanceId: instanceId)
            }) { [weak self] seeded in
                guard let self, tunnelInstance == self.tunnelInstance else { return }
                if !seeded {
                    print("[VPNManager]could not seed shared tunnel JWT")
                }
                // the secrets the profile does not carry, kept before it is
                // saved (TunnelProfileSecrets.swift)
                self.keepTunnelSecrets(providerConfiguration.secrets) { [weak self] kept in
                    guard let self, tunnelInstance == self.tunnelInstance else { return }
                    guard kept else {
                        self.failVpnUpdate(
                            makeVPNManagerError("Could not keep the tunnel's credentials in the keychain", code: 22),
                            operation: "start.reconfigureInPlace.keepTunnelSecrets",
                            tunnelInstance: tunnelInstance,
                            completion: completion
                        )
                        return
                    }

                    self.saveVpnManager(
                        tunnelManager,
                        operation: "start.reconfigureInPlace.saveToPreferences",
                        lateCompletion: { [weak self] error in
                            DispatchQueue.main.async {
                                self?.reconcileAfterLatePreferenceWrite(
                                    operation: "start.reconfigureInPlace.saveToPreferences",
                                    error: error
                                )
                            }
                        }
                    ) { [weak self] error in
                        DispatchQueue.main.async {
                            guard let self, tunnelInstance == self.tunnelInstance else { return }
                            if let error {
                                self.failVpnUpdate(
                                    error,
                                    operation: "start.reconfigureInPlace.saveToPreferences",
                                    tunnelInstance: tunnelInstance,
                                    completion: completion
                                )
                                return
                            }
                            self.adoptRunningTunnel(
                                tunnelManager,
                                index: heldIndex,
                                rpcSession: rpcSession,
                                reset: reset,
                                transitionReset: false,
                                sessionReplaced: true,
                                shouldRun: shouldRun,
                                managerCount: n,
                                tunnelInstance: tunnelInstance,
                                completion: completion
                            )
                        }
                    }
                }
            }
        }

        let keepHeld = { [weak self] (operation: String, reply: TunnelInPlaceReply?) in
            guard let self, tunnelInstance == self.tunnelInstance else { return }
            self.failVpnUpdate(
                makeVPNManagerError(
                    "The running tunnel did not take the change (\(reply?.rawValue ?? "no reply")); it is kept as it is, holding the traffic",
                    code: 20
                ),
                operation: operation,
                tunnelInstance: tunnelInstance,
                completion: completion
            )
        }

        // the whole session, over the old one, in the running extension
        let restartSessionThenSave = { [weak self] in
            guard let self, tunnelInstance == self.tunnelInstance else { return }
            let request = TunnelSessionRestartRequest(
                // what a start reads, the secrets with it: a message to the
                // running extension, which NetworkExtension does not keep
                providerConfiguration: providerConfiguration.start.compactMapValues { $0 as? String }
            )
            // the new session reads the restart credential as a start does
            let instanceId = desiredIdentity.instanceId
            TunnelKeychain.perform({
                SharedTunnelJwtStore.save(byJwt: byJwt, instanceId: instanceId)
            }) { [weak self] _ in
                guard let self, tunnelInstance == self.tunnelInstance else { return }
                self.sendInPlaceMessage(
                    request.encode(),
                    to: tunnelManager,
                    operation: "start.reconfigureInPlace.sessionRestart",
                    timeout: self.settings.sessionRestartMessageTimeout
                ) { reply in
                    guard reply == .restarted else {
                        keepHeld("start.reconfigureInPlace.sessionRestart", reply)
                        return
                    }
                    // a hold start runs its session now
                    self.holdStartRunning = false
                    saveAndAdopt()
                }
            }
        }

        if restartSession {
            restartSessionThenSave()
            return
        }
        let rpcSessionChanged = installedIdentity.map {
            $0.rpcListenHostPort != desiredIdentity.rpcListenHostPort ||
                $0.rpcServerPemSha256 != desiredIdentity.rpcServerPemSha256 ||
                $0.rpcClientPem != desiredIdentity.rpcClientPem
        } ?? true
        guard rpcSessionChanged else {
            saveAndAdopt()
            return
        }
        let request = TunnelRpcSessionRequest(
            instanceId: desiredIdentity.instanceId,
            serverPem: rpcSession.serverPem,
            clientCertPem: rpcSession.clientCertPem,
            hostPort: rpcSession.hostPort
        )
        sendInPlaceMessage(
            request.encode(),
            to: tunnelManager,
            operation: "start.reconfigureInPlace.rpcSession"
        ) { [weak self] reply in
            guard let self, tunnelInstance == self.tunnelInstance else { return }
            switch reply {
            case .rekeyed:
                saveAndAdopt()
            case .noSession where self.desiredState.connectEnabled:
                // it logged out of its session: the whole session, in place
                // (only for a connect, which the new session captures for:
                // vpnRunningTunnelDecision)
                restartSessionThenSave()
            default:
                keepHeld("start.reconfigureInPlace.rpcSession", reply)
            }
        }
    }

    /// The provider configuration of this app's session, which the extension
    /// reads at each start (PacketTunnelProvider
    /// .startTunnelHoldingClientLease): a new profile's, and a running one's
    /// reconfigured in place (reconfigureHeldTunnelInPlace). Split in two
    /// (TunnelProfileSecrets.swift): the profile carries nothing secret, since
    /// macOS keeps profiles in a file every local user can read, and the
    /// secrets (the sign-in token, the rpc server's key, the provider's
    /// identity) are kept before the profile is saved (keepTunnelSecrets).
    private func tunnelProviderConfiguration(
        byJwt: String,
        rpcSession: RpcSession,
        networkSpaceJson: String,
        instanceId: String
    ) -> TunnelProviderConfiguration {
        var clientIdentityJson: String?
        #if os(macOS)
        // the identity the app's provider presents while the VPN
        // is off, so the tunnel's client presents the same keys
        // (sdk client_identity.go); none yet keeps the tunnel's own
        if let identityJson = self.appProviderHost?.clientIdentityJson, !identityJson.isEmpty {
            clientIdentityJson = identityJson
        }
        #endif
        let secrets = TunnelProfileSecrets(
            instanceId: instanceId,
            byJwt: byJwt,
            // self-signed server cert + private key the extension presents
            rpcServerPem: rpcSession.serverPem,
            clientIdentityJson: clientIdentityJson,
            networkSpaceJson: networkSpaceJson
        )
        var profile: [String: Any] = [
            // the server cert + key and the network space by their digests,
            // which tell sessions apart
            TunnelProfileSecrets.rpcServerPemSha256Key: secrets.rpcServerPemSha256,
            TunnelProfileSecrets.networkSpaceSha256Key: secrets.networkSpaceSha256,
            // client cert (public only) the extension pins for mTLS;
            // the client private key stays in the app
            "rpc_client_pem": rpcSession.clientCertPem,
            // host:port the extension listens on and the app dials
            "rpc_listen_hostport": rpcSession.hostPort,
            "instance_id": instanceId,
        ]
        // the account the controls record their intents for, read from the
        // sign-in token here, since the profile does not carry it
        if let owner = TunnelIntentOwner.make(
            instanceId: instanceId,
            clientJwt: byJwt,
            networkSpaceJson: networkSpaceJson
        ), let ownerEntry = owner.providerConfigurationEntry() {
            profile[TunnelIntentOwner.providerConfigurationKey] = ownerEntry
        }
        #if DIRECT_DOWNLOAD
        // the SYSTEM extension runs as root and cannot read the
        // shared intent in the App Group; the profile carries it
        // (this path only runs when the app wants the tunnel up)
        if let intent = TunnelIntentStore.providerConfigurationEntry(for: profile) {
            profile[TunnelIntentStore.providerConfigurationKey] = intent
        }
        #endif
        return TunnelProviderConfiguration(profile: profile, secrets: secrets)
    }

    /// Keeps `secrets` before a profile without them is saved, in the keychain
    /// the extension reads them from at a start: on the keychain queue
    /// (TunnelProfileSecretStore), then `then` on the main actor with whether
    /// they were kept. A profile is never saved with them instead. The
    /// direct-download app keeps nothing here: it hands them to its system
    /// extension in the start options and the in-place session restart, and
    /// the system extension keeps them.
    private func keepTunnelSecrets(
        _ secrets: TunnelProfileSecrets,
        then apply: @escaping @MainActor (Bool) -> Void
    ) {
        #if DIRECT_DOWNLOAD
        apply(true)
        #else
        TunnelKeychain.perform({
            TunnelProfileSecretStore.save(secrets)
        }, then: apply)
        #endif
    }

    /// The start options that hand the session's secrets to the tunnel. Only
    /// the direct-download system extension needs them, which reads no user
    /// keychain and keeps them for the starts the system makes without the
    /// app; the app extension reads them from the keychain.
    private static func tunnelStartHandover(_ secrets: TunnelProfileSecrets) -> [String: NSObject] {
        #if DIRECT_DOWNLOAD
        return secrets.startOptions()
        #else
        return [:]
        #endif
    }

    /// Takes the secrets out of every installed profile of this app, once
    /// they are kept (TunnelProfileSecrets.swift): profiles saved by a build
    /// before 2026-12-17 carry the sign-in token, the rpc server's key and the
    /// provider's identity in a file every local user can read. Each profile's
    /// secrets are kept first, unless its instance has some already, which
    /// this build kept for the app's current session; a profile whose secrets
    /// could not be kept is left as it is, and the next launch tries again.
    /// The direct-download system extension keeps the secrets of a profile it
    /// starts from, and the app hands them over again at its next start.
    /// Saving a profile does not restart its running tunnel.
    static func removeProfileSecrets(
        settings: VPNManagerSettings = VPNManagerSettings()
    ) {
        performVPNOperation(
            operation: "profileSecrets.loadAllFromPreferences",
            timeout: settings.bootstrapLookupTimeout
        ) { resolve in
            VPNProfileSet.shared.load { result in
                resolve(result)
            }
        } completion: { (result: Result<[NETunnelProviderManager], Error>) in
            guard case .success(let managers) = result else {
                if case .failure(let error) = result {
                    print("[VPNManager]could not load profiles to remove their secrets: \(error.localizedDescription)")
                }
                return
            }
            for manager in managers {
                guard let tunnelProtocol =
                        manager.protocolConfiguration as? NETunnelProviderProtocol,
                      tunnelProtocol.providerBundleIdentifier == TunnelProviderIdentity.bundleIdentifier,
                      let configuration = tunnelProtocol.providerConfiguration,
                      TunnelProfileSecrets.carriesSecrets(configuration) else {
                    continue
                }
                let removeSecrets: @MainActor (Bool) -> Void = { kept in
                    guard kept else {
                        print("[VPNManager]could not keep a profile's secrets; the profile keeps them until the next launch")
                        return
                    }
                    // the profile as it is now: a start may have saved a new
                    // one, without secrets, meanwhile
                    guard let tunnelProtocol =
                            manager.protocolConfiguration as? NETunnelProviderProtocol,
                          let configuration = tunnelProtocol.providerConfiguration,
                          TunnelProfileSecrets.carriesSecrets(configuration) else {
                        return
                    }
                    var profile = TunnelProfileSecrets.profileConfiguration(configuration)
                    if profile[TunnelIntentOwner.providerConfigurationKey] == nil,
                       let owner = TunnelIntentOwner.fromProviderConfiguration(configuration),
                       let ownerEntry = owner.providerConfigurationEntry() {
                        profile[TunnelIntentOwner.providerConfigurationKey] = ownerEntry
                    }
                    tunnelProtocol.providerConfiguration = profile
                    manager.protocolConfiguration = tunnelProtocol
                    performVPNOperation(
                        operation: "profileSecrets.saveToPreferences",
                        timeout: settings.tunnelCheckTimeout
                    ) { resolve in
                        VPNProfileSystem.saveToPreferences(manager) { error in
                            if let error {
                                resolve(.failure(error))
                            } else {
                                resolve(.success(()))
                            }
                        }
                    } completion: { (saveResult: Result<Void, Error>) in
                        if case .failure(let error) = saveResult {
                            print("[VPNManager]could not remove a profile's secrets: \(error.localizedDescription)")
                        } else {
                            print("[VPNManager]removed a profile's secrets")
                        }
                    }
                }
                #if DIRECT_DOWNLOAD
                removeSecrets(true)
                #else
                guard let secrets = TunnelProfileSecrets.from(configuration: configuration) else {
                    // incomplete: nothing a start could use, so nothing to keep
                    removeSecrets(true)
                    continue
                }
                TunnelKeychain.perform({
                    TunnelProfileSecretStore.saveIfMissing(secrets)
                }, then: removeSecrets)
                #endif
            }
        }
    }

    private func stopVpnTunnel(
        index: Int,
        reset: Bool,
        shouldRun: Bool,
        completion: ((Error?) -> Void)? = nil
    ) {
        self.tunnelInstance += 1
        let tunnelInstance = self.tunnelInstance
        // the next connect is another session
        lastInPlaceReconnectAt = nil
        syncRejectedTunnelHeld = false
        // a hold start stops with it
        holdStartRunning = false

        loadAllVpnManagers(operation: "stop.loadAllFromPreferences") { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self, tunnelInstance == self.tunnelInstance else { return }
                guard case .success(let managers) = result else {
                    let error: Error
                    if case .failure(let resultError) = result {
                        error = resultError
                    } else {
                        error = makeVPNManagerError("Failed to load VPN profiles", code: 12)
                    }
                    self.failVpnUpdate(
                        error,
                        operation: "stop.loadAllFromPreferences",
                        tunnelInstance: tunnelInstance,
                        completion: completion
                    )
                    return
                }

                let device = self.device

                guard index < managers.count else {
                    self.clearVpnError()
                    completion?(nil)
                    return
                }
                let n = managers.count
                let tunnelManager = managers[index]

                // the app's own stop (the in-app intent is recorded by the
                // connect view model): tell the extension not to mistake it
                // for a Settings disconnect. Set for a tunnel that is down
                // too, which Connect On Demand can start until the profile is
                // saved below; the mark ends once the tunnel reads as stopped
                TunnelIntentStore.markAppInitiatedStop()
                tunnelManager.isEnabled = false
                tunnelManager.isOnDemandEnabled = false
                tunnelManager.onDemandRules = nil

                self.saveVpnManager(
                    tunnelManager,
                    operation: "stop.saveToPreferences",
                    lateCompletion: { [weak self] error in
                        DispatchQueue.main.async {
                            self?.reconcileAfterLatePreferenceWrite(
                                operation: "stop.saveToPreferences",
                                error: error
                            )
                        }
                    }
                ) { [weak self] error in
                    DispatchQueue.main.async {
                        guard let self = self, tunnelInstance == self.tunnelInstance else { return }
                        if let error {
                            self.retryStopOrReport(
                                error,
                                operation: "stop.saveToPreferences",
                                index: index,
                                reset: reset,
                                shouldRun: shouldRun,
                                managerCount: n,
                                tunnelInstance: tunnelInstance,
                                completion: completion
                            )
                            return
                        }

                        VPNProfileSystem.stopVPNTunnel(tunnelManager)

                        // A normal stop or health retry must retain the
                        // installed profile. Removing it here makes the next
                        // connect require system authorization and, if the
                        // following save stalls, leaves the app with no tunnel
                        // configuration at all. Explicit quit/logout cleanup
                        // remains the only profile-removal path.
                        self.finishAcceptedTunnelTransition(
                            expectedStarted: false,
                            operation: "stop.health",
                            manager: tunnelManager,
                            device: device,
                            index: index,
                            reset: reset,
                            shouldRun: shouldRun,
                            managerCount: n,
                            tunnelInstance: tunnelInstance,
                            completion: completion
                        )
                    }
                }
            }
        }
    }
    
    
    func stopVpnTunnelOnQuit(completion: @escaping (Error?) -> Void) {
        // remove all vpn profiles
        cancelCurrentVpnReconcile(
            error: makeVPNManagerError("VPN update cancelled while quitting", code: 13)
        )
        self.tunnelInstance += 1
        VPNManager.removeAllVpnProfiles(settings: settings, completion: completion)
    }

    func stopVpnTunnelOnLogout(completion: @escaping (Error?) -> Void) {
        cancelCurrentVpnReconcile(
            error: makeVPNManagerError("VPN update cancelled while logging out", code: 14)
        )
        self.tunnelInstance += 1
        VPNManager.clearTunnelLocalStateAndRemoveAllVpnProfiles(
            settings: settings,
            completion: completion
        )
    }

    private func cancelCurrentVpnReconcile(error: Error) {
        reconcileScheduled = false
        reconcileScheduleGeneration &+= 1
        reconcileInFlight = false
        activeShouldRun = nil
        pendingShouldRun = nil
        pendingForce = false
        pendingIndex = 0
        pendingReset = false
        lastAppliedShouldRun = nil
        finishVpnReconcile(error: error)
    }

    func stopVpnTunnelOnQuitAndWait() async -> Error? {
        await withCheckedContinuation { continuation in
            stopVpnTunnelOnQuit { error in
                continuation.resume(returning: error)
            }
        }
    }

    static func removeAllVpnProfiles(
        settings: VPNManagerSettings = VPNManagerSettings(),
        completion: @escaping (Error?) -> Void
    ) {
        removeAllVpnProfilesWithIndex(index: 0, settings: settings, completion: completion)
    }

    static func clearTunnelLocalStateAndRemoveAllVpnProfiles(
        settings: VPNManagerSettings = VPNManagerSettings(),
        completion: @escaping (Error?) -> Void
    ) {
        // forget the rpc transport material so the next login regenerates it:
        // on the keychain queue, ahead of every keychain call the next
        // sign-in makes (TunnelKeychain)
        TunnelKeychain.enqueue { RpcSessionStore.clear() }
        // the widgets must not keep showing the signed-out account's
        // location, providers and balance
        WidgetSnapshotStore.clear()
        performVPNLogoutCleanup(
            notifyProviders: { sendLogoutMessageToTunnelProviders(settings: settings, completion: $0) },
            removeProfiles: { removeAllVpnProfiles(settings: settings, completion: $0) }
        ) { error in
            // the removal's outcome; the provider notice is best effort
            WidgetRefresh.reloadAll()
            completion(error)
        }
    }

    /// Tells each running tunnel's extension the account signed out, so it
    /// closes its device and logs out its local state before the profile
    /// goes. Only running sessions get it (vpnLogoutNoticeReaches): a stopped
    /// profile's session throws, and its extension has nothing to close. Best
    /// effort, within the notice deadline; performVPNLogoutCleanup only logs
    /// a failure.
    private static func sendLogoutMessageToTunnelProviders(
        settings: VPNManagerSettings,
        completion: @escaping (Error?) -> Void
    ) {
        performVPNOperation(
            operation: "logout.loadAllFromPreferences",
            timeout: settings.preferencesOperationTimeout
        ) { resolve in
            VPNProfileSet.shared.load { result in
                resolve(result)
            }
        } completion: { (result: Result<[NETunnelProviderManager], Error>) in
            DispatchQueue.main.async {
                guard case .success(let managers) = result else {
                    if case .failure(let error) = result { completion(error) }
                    return
                }
                guard !managers.isEmpty else {
                    completion(nil)
                    return
                }

                let group = DispatchGroup()
                var sentMessage = false
                var providerError: Error?

                for manager in managers {
                    guard let session = manager.connection as? NETunnelProviderSession,
                          vpnLogoutNoticeReaches(VPNManager.tunnelConnectionState(session.status)) else {
                        continue
                    }

                    group.enter()
                    sentMessage = true
                    performVPNOperation(
                        operation: "logout.sendProviderMessage",
                        timeout: settings.providerLogoutMessageTimeout
                    ) { resolve in
                        do {
                            try session.sendProviderMessage(TunnelLogoutProviderMessage) { response in
                                resolve(.success(response))
                            }
                        } catch {
                            resolve(.failure(error))
                        }
                    } completion: { (result: Result<Data?, Error>) in
                        DispatchQueue.main.async {
                            if case .failure(let error) = result, providerError == nil {
                                providerError = error
                            }
                            group.leave()
                        }
                    }
                }

                guard sentMessage else {
                    completion(nil)
                    return
                }

                group.notify(queue: .main) {
                    completion(providerError)
                }
            }
        }
    }

    private static func removeAllVpnProfilesWithIndex(
        index: Int,
        settings: VPNManagerSettings,
        completion: @escaping (Error?) -> Void
    ) {
        guard vpnProfileRemovalMayContinue(attempt: index, limit: settings.maximumProfilesToRemove) else {
            completion(
                makeVPNManagerError(
                    "Stopped after \(settings.maximumProfilesToRemove) VPN profile removals without reaching an empty preference set",
                    code: 15
                )
            )
            return
        }

        performVPNOperation(
            operation: "removeAll.loadAllFromPreferences",
            timeout: settings.preferencesOperationTimeout
        ) { resolve in
            VPNProfileSet.shared.load { result in
                resolve(result)
            }
        } completion: { (result: Result<[NETunnelProviderManager], Error>) in
            DispatchQueue.main.async {
                guard case .success(let managers) = result else {
                    let error: Error
                    if case .failure(let resultError) = result {
                        error = resultError
                    } else {
                        error = makeVPNManagerError("Failed to load VPN profiles", code: 12)
                    }
                    completion(error)
                    return
                }

                guard !managers.isEmpty else {
                    completion(nil)
                    return
                }

                let tunnelManager = managers[0]
                performVPNOperation(
                    operation: "removeAll.removeFromPreferences",
                    timeout: settings.preferencesOperationTimeout
                ) { resolve in
                    VPNProfileSystem.removeFromPreferences(tunnelManager) { error in
                        if let error {
                            resolve(.failure(error))
                        } else {
                            resolve(.success(()))
                        }
                    }
                } completion: { (removeResult: Result<Void, Error>) in
                    DispatchQueue.main.async {
                        if case .failure(let error) = removeResult {
                            completion(error)
                            return
                        }
                        VPNProfileSet.shared.forget(tunnelManager)
                        VPNManager.removeAllVpnProfilesWithIndex(
                            index: index + 1,
                            settings: settings,
                            completion: completion
                        )
                    }
                }
            }
        }
    }
}

/**
 * A vpn manager's following of its device, started off the main actor at
 * the device's bring-up (DeviceManager.bringUpDevice, on its device work
 * queue): the state the tunnel follows is read, then the listeners are
 * added, so every report is newer than the reads. A report that reaches the
 * main actor before the manager exists is held, and the manager applies it
 * over the reads (attach). Each of these calls takes the sdk DeviceRemote's
 * state lock, which a command holds through its rpc to the extension, and
 * once the rpc is up each is an rpc of its own: made in the manager's init on
 * the main actor, they froze it at launch. The listeners close off the main
 * actor too (close).
 */
@MainActor
final class VPNDeviceFollow {
    /// The listeners, made on the main actor so their reports return to it,
    /// and added by `start` wherever it runs. Unchecked: sdk listener objects
    /// the sdk calls from its own threads, unchanged after they are made.
    struct Listeners: @unchecked Sendable {
        fileprivate let routeLocal: RouteLocalChangeListener
        fileprivate let offline: OfflineChangeListener
        fileprivate let connect: ConnectChangeListener
        fileprivate let providePaused: ProvidePausedChangeListener
        fileprivate let provide: ProvideChangeListener
    }

    /// What `start` read and added. Unchecked: sdk subs, closed once.
    struct Started: @unchecked Sendable {
        let desiredState: VPNDesiredState
        fileprivate let subs: [SdkSubProtocol]
        #if os(macOS)
        // the rpc session start set on the device (RpcSessionStore
        // .loadOrCreate)
        let rpcSession: RpcSessionStore.Prepared?
        #endif

        /// Closes the listeners on `queue`: a bring-up retired before its
        /// device was published.
        func close(on queue: DispatchQueue) {
            closeOnDeviceWorkQueue(queue, subs)
        }
    }

    private weak var manager: VPNManager?
    private var pendingUpdates: [(inout VPNDesiredState) -> Void] = []
    private var subs: [SdkSubProtocol] = []
    private var closed = false

    func makeListeners() -> Listeners {
        Listeners(
            routeLocal: RouteLocalChangeListener { [weak self] routeLocal in
                DispatchQueue.main.async {
                    self?.report { $0.routeLocal = routeLocal }
                }
            },
            // offline changes do not alter whether the packet tunnel is
            // needed; the reconcile folds a concurrent real state change into
            // the same main-queue turn
            offline: OfflineChangeListener { [weak self] _, _ in
                DispatchQueue.main.async {
                    self?.report { _ in }
                }
            },
            connect: ConnectChangeListener { [weak self] connectEnabled in
                DispatchQueue.main.async {
                    self?.report { $0.connectEnabled = connectEnabled }
                }
            },
            providePaused: ProvidePausedChangeListener { [weak self] providePaused in
                DispatchQueue.main.async {
                    self?.report { $0.providePaused = providePaused }
                }
            },
            provide: ProvideChangeListener { [weak self] provideEnabled in
                DispatchQueue.main.async {
                    self?.report { $0.provideEnabled = provideEnabled }
                }
            }
        )
    }

    /// Reads the state the tunnel follows from `device`, then adds
    /// `listeners`; on macOS also sets the device's rpc session, which the
    /// app's provider serves while the tunnel is down. Runs off the main
    /// actor (on the main actor for the tests' setDevice only): it waits on
    /// the device's state lock and, on macOS, on the keychain queue.
    nonisolated static func start(_ device: SdkDeviceRemote, listeners: Listeners) -> Started {
        let desiredState = VPNDesiredState(
            provideEnabled: device.getProvideEnabled(),
            connectEnabled: device.getConnectEnabled(),
            routeLocal: device.getRouteLocal(),
            providePaused: device.getProvidePaused()
        )
        let subs = [
            device.add(listeners.routeLocal),
            device.add(listeners.offline),
            device.add(listeners.connect),
            device.add(listeners.providePaused),
            device.add(listeners.provide),
        ].compactMap { $0 }
        #if os(macOS)
        // the remote dials the session from launch, not from the first
        // connect, since the app's provider serves it while the tunnel is
        // down: read or made on the keychain queue, after the keychain calls
        // queued before (a sign-out's clear)
        let rpcSession = TunnelKeychain.performAndWait { RpcSessionStore.loadOrCreate() }
        if let rpcSession {
            do {
                try device.setRpcServer(
                    rpcSession.session.clientPem,
                    serverCertPem: rpcSession.session.serverCertPem,
                    hostPort: rpcSession.session.hostPort
                )
            } catch {
                print("[VPNManager]setRpcServer failed: \(error.localizedDescription)")
            }
        }
        return Started(desiredState: desiredState, subs: subs, rpcSession: rpcSession)
        #else
        return Started(desiredState: desiredState, subs: subs)
        #endif
    }

    /// `manager` follows the device from now on: the returned state is the
    /// reads with the reports held since applied over them, in order.
    func attach(_ manager: VPNManager, started: Started) -> VPNDesiredState {
        var desiredState = started.desiredState
        guard !closed else {
            closeOnDeviceWorkQueue(DispatchQueue.global(qos: .userInitiated), started.subs)
            return desiredState
        }
        self.manager = manager
        subs = started.subs
        for update in pendingUpdates {
            update(&desiredState)
        }
        pendingUpdates = []
        return desiredState
    }

    private func report(_ update: @escaping (inout VPNDesiredState) -> Void) {
        guard !closed else {
            return
        }
        if let manager {
            manager.deviceReported(update)
        } else {
            pendingUpdates.append(update)
        }
    }

    /// Stops following: the listeners, and `also` (the manager's other device
    /// subs), close on `queue`, and the reports still on their way are
    /// dropped.
    func close(
        also otherSubs: [SdkSubProtocol?] = [],
        on queue: DispatchQueue = .global(qos: .userInitiated)
    ) {
        closed = true
        pendingUpdates = []
        manager = nil
        let closingSubs: [SdkSubProtocol?] = subs.map { Optional($0) } + otherSubs
        closeOnDeviceWorkQueue(queue, closingSubs)
        subs = []
    }
}


private class RouteLocalChangeListener: NSObject, SdkRouteLocalChangeListenerProtocol {
    
    private let c: (_ routeLocal: Bool) -> Void

    init(c: @escaping (_ routeLocal: Bool) -> Void) {
        self.c = c
    }
    
    func routeLocalChanged(_ routeLocal: Bool) {
        c(routeLocal)
    }
}

private class OfflineChangeListener: NSObject, SdkOfflineChangeListenerProtocol {
    
    private let c: (_ offline: Bool, _ vpnInterfaceWhileOffline: Bool) -> Void

    init(c: @escaping (_ offline: Bool, _ vpnInterfaceWhileOffline: Bool) -> Void) {
        self.c = c
    }
    
    func offlineChanged(_ offline: Bool, vpnInterfaceWhileOffline: Bool) {
        c(offline, vpnInterfaceWhileOffline)
    }
}

private class ConnectChangeListener: NSObject, SdkConnectChangeListenerProtocol {
    
    private let c: (_ connectEnabled: Bool) -> Void

    init(c: @escaping (_ connectEnabled: Bool) -> Void) {
        self.c = c
    }
    
    func connectChanged(_ connectEnabled: Bool) {
        c(connectEnabled)
    }
}

private class RemoteChangeListener: NSObject, SdkRemoteChangeListenerProtocol {
    
    private let c: (_ remoteConnected: Bool) -> Void

    init(c: @escaping (_ remoteConnected: Bool) -> Void) {
        self.c = c
    }
    
    func remoteChanged(_ remoteConnected: Bool) {
        c(remoteConnected)
    }
}

private class ProvideChangeListener: NSObject, SdkProvideChangeListenerProtocol {
    
    private let c: (_ provideEnabled: Bool) -> Void

    init(c: @escaping (_ provideEnabled: Bool) -> Void) {
        self.c = c
    }
    
    func provideChanged(_ provideEnabled: Bool) {
        c(provideEnabled)
    }
}

private class ProvidePausedChangeListener: NSObject, SdkProvidePausedChangeListenerProtocol {
    
    private let c: (_ providePaused: Bool) -> Void

    init(c: @escaping (_ providePaused: Bool) -> Void) {
        self.c = c
    }
    
    func providePausedChanged(_ providePaused: Bool) {
        c(providePaused)
    }
}
