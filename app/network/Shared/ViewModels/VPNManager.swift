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
import Security
import CryptoKit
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
            appProviderHost?.setTunnelWanted(desiredState.shouldRun)
            appProviderHost?.setRpcSession(currentRpcSession)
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
    private var healthAuditWork: DispatchWorkItem?
    private var healthAuditDeadline: Date?

    // per-session rpc transport (client/server self-signed material + listen port)
    private var rpcRemoteChangeSub: SdkSubProtocol?
    private var rpcConnectTimeoutWork: DispatchWorkItem?
    private var currentRpcSession: RpcSession?
    private var currentRpcSessionState: RpcSessionPersistenceState?
    // every delay, timeout and bound; defaults in VPNManagerSettings
    private let settings: VPNManagerSettings
    // when the current unhealthy-but-recovering episode was first seen, and
    // in which tunnel instance, so recoveryPatience bounds the whole episode
    // across health waits but never carries into another instance
    private var tunnelRecoveringSince: (tunnelInstance: Int, since: Date)?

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
        if let rpcSession = started.rpcSession {
            self.currentRpcSession = rpcSession.session
            self.currentRpcSessionState = rpcSession.state
        }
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
        requestVpnServiceUpdate()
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
    
    func updateVpnService() {
        refreshDesiredStateFromDevice()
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
        TunnelIntentAdoption.adoptPending(
            localState: device.getNetworkSpace()?.getAsyncLocalState()?.getLocalState(),
            device: device
        )
        desiredState = VPNDesiredState(
            provideEnabled: device.getProvideEnabled(),
            connectEnabled: device.getConnectEnabled(),
            routeLocal: device.getRouteLocal(),
            providePaused: device.getProvidePaused()
        )
    }

    func applicationDidBecomeActive() {
        applicationIsActive = true
        applicationBecameActiveAt = Date()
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

        // This is the only side effect of providePaused. It does not require a
        // NetworkExtension preferences transaction or an extension restart.
        setIdleTimerDisabled(desiredState.shouldRun && !desiredState.providePaused)

        if let completion {
            reconcileWaiters.append(completion)
        }

        let shouldRun = desiredState.shouldRun
        #if os(macOS)
        // the app's provider gives the client up as soon as the tunnel is
        // wanted, before the tunnel asks for it
        appProviderHost?.setTunnelWanted(shouldRun)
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
            return observedVpnManagers.allSatisfy {
                vpnTunnelConnectionIsStopped(
                    Self.tunnelConnectionState($0.connection.status)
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
        if TunnelIntentAdoption.adoptPending(
            localState: device.getNetworkSpace()?.getAsyncLocalState()?.getLocalState(),
            device: device
        ) != nil {
            refreshDesiredStateFromDevice()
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
            VPNProfileSystem.loadAllFromPreferences { managers, error in
                if let error {
                    resolve(.failure(error))
                } else {
                    resolve(.success(managers ?? []))
                }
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
        if now >= deadline {
            let recovering = expectedStarted && snapshot.recoveryInProgress &&
                (tunnelRecoveringSince.map { now.timeIntervalSince($0.since) < settings.recoveryPatience } ?? false)
            if !recovering {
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

        DispatchQueue.main.asyncAfter(
            deadline: .now() + self.settings.healthPollInterval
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
                deadline: deadline
            )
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
              let rpcServerPem = configuration["rpc_server_pem"] as? String,
              let rpcClientPem = configuration["rpc_client_pem"] as? String,
              let networkSpaceJson = configuration["network_space"] as? String,
              let instanceId = configuration["instance_id"] as? String else {
            return nil
        }
        return VPNTunnelConfigurationIdentity(
            rpcListenHostPort: rpcListenHostPort,
            rpcServerPem: rpcServerPem,
            rpcClientPem: rpcClientPem,
            networkSpaceJson: networkSpaceJson,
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
            VPNProfileSystem.loadAllFromPreferences { managers, error in
                if let error {
                    resolve(.failure(error))
                } else {
                    resolve(.success(managers ?? []))
                }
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
                rpcServerPem: rpcSession.serverPem,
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

    // Keep the profile snapshot current as a fallback for upgrades from builds
    // without the shared Keychain handoff. Saving preferences does not restart
    // the active packet tunnel; it only changes what a later OS relaunch reads.
    static func persistRefreshedTunnelJwt(
        _ byJwt: String,
        instanceId: String
    ) {
        guard SharedTunnelJwtStore.save(
            byJwt: byJwt,
            instanceId: instanceId
        ) else {
            print("[VPNManager]failed to persist refreshed shared tunnel JWT")
            return
        }

        updateTunnelProfileJwt(instanceId: instanceId)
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
        guard SharedTunnelJwtStore.seedIfMissing(
            byJwt: byJwt,
            instanceId: instanceId
        ) != nil else {
            print("[VPNManager]failed to seed shared tunnel JWT")
            return
        }
        updateTunnelProfileJwt(instanceId: instanceId)
    }

    private static func updateTunnelProfileJwt(
        instanceId: String,
        attempt: Int = 0,
        settings: VPNManagerSettings = VPNManagerSettings()
    ) {
        guard let byJwt = SharedTunnelJwtStore.load(
            expectedInstanceId: instanceId
        ) else {
            print("[VPNManager]no exact-instance JWT available for profile refresh")
            return
        }
        performVPNOperation(
            operation: "jwtRefresh.loadAllFromPreferences",
            timeout: settings.bootstrapLookupTimeout
        ) { resolve in
            VPNProfileSystem.loadAllFromPreferences { managers, error in
                if let error {
                    resolve(.failure(error))
                } else {
                    resolve(.success(managers ?? []))
                }
            }
        } completion: { (result: Result<[NETunnelProviderManager], Error>) in
            guard case .success(let managers) = result else {
                if case .failure(let error) = result {
                    print("[VPNManager]could not load profiles for JWT refresh: \(error.localizedDescription)")
                }
                return
            }

            for manager in managers {
                guard let tunnelProtocol =
                        manager.protocolConfiguration as? NETunnelProviderProtocol,
                      tunnelProtocol.providerBundleIdentifier == TunnelProviderIdentity.bundleIdentifier,
                      var configuration = tunnelProtocol.providerConfiguration,
                      configuration["instance_id"] as? String == instanceId,
                      configuration["by_jwt"] as? String != byJwt,
                      // Superseded rotations must never overwrite a newer one.
                      SharedTunnelJwtStore.load(
                        expectedInstanceId: instanceId
                      ) == byJwt else {
                    continue
                }

                configuration["by_jwt"] = byJwt
                tunnelProtocol.providerConfiguration = configuration
                manager.protocolConfiguration = tunnelProtocol
                performVPNOperation(
                    operation: "jwtRefresh.saveToPreferences",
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
                        print("[VPNManager]could not update profile JWT: \(error.localizedDescription)")
                    }
                    // A stale save can finish after a newer rotation. Re-read
                    // the immutable Keychain history after every completion
                    // and converge the profile again if ordering changed.
                    if SharedTunnelJwtStore.load(
                        expectedInstanceId: instanceId
                    ) != byJwt, attempt < settings.profileJwtConvergeAttempts {
                        updateTunnelProfileJwt(
                            instanceId: instanceId,
                            attempt: attempt + 1,
                            settings: settings
                        )
                    }
                }
            }
        }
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
            rpcServerPem: rpcSession.serverPem,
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
            installed.rpcServerPem == desired.rpcServerPem &&
            installed.rpcClientPem == desired.rpcClientPem
        return "rpc=\(rpcMatches) network=\(installed.networkSpaceJson == desired.networkSpaceJson) instance=\(installed.instanceId == desired.instanceId)"
    }

    // prepareRpcSession returns the rpc session to use for this start: the
    // in-flight session if one is pending (so internal retries are stable), the
    // last known good session if present, or fresh mTLS material on a random
    // listen port.
    private func prepareRpcSession() -> RpcSession? {
        if let session = self.currentRpcSession {
            return session
        }
        guard let prepared = Self.loadOrCreateRpcSession() else {
            return nil
        }
        self.currentRpcSession = prepared.session
        self.currentRpcSessionState = prepared.state
        return prepared.session
    }

    /// The last session saved, else fresh mTLS material on a random listen
    /// port, saved as pending; nil when the storage is unavailable or the
    /// material cannot be made. It reads and writes only the keychain, so it
    /// runs off the main actor too (VPNDeviceFollow.start), where the key
    /// generation costs nothing visible.
    nonisolated static func loadOrCreateRpcSession() -> (session: RpcSession, state: RpcSessionPersistenceState)? {
        switch RpcSessionStore.loadResult() {
        case .confirmed(let session):
            return (session: session, state: .confirmed)
        case .pending(let session):
            return (session: session, state: .pending)
        case .missing:
            break
        case .corrupt(let reason):
            print("[VPNManager]discarding corrupt RPC session: \(reason)")
            RpcSessionStore.clear()
        case .unavailable(let reason):
            print("[VPNManager]RPC session storage unavailable: \(reason)")
            return nil
        }

        var err: NSError?
        guard let keyMaterial = SdkGenerateDeviceRpcKeyMaterial(&err), err == nil else {
            return nil
        }
        // the getters return non-optional strings (Go string); validate non-empty
        let clientPem = keyMaterial.getClientPem()
        let clientCertPem = keyMaterial.getClientCertPem()
        let serverPem = keyMaterial.getServerPem()
        let serverCertPem = keyMaterial.getServerCertPem()
        guard !clientPem.isEmpty, !clientCertPem.isEmpty, !serverPem.isEmpty, !serverCertPem.isEmpty else {
            return nil
        }
        let session = RpcSession(
            clientPem: clientPem,
            clientCertPem: clientCertPem,
            serverPem: serverPem,
            serverCertPem: serverCertPem,
            host: "127.0.0.1",
            port: Int.random(in: 12000...12100)
        )
        guard RpcSessionStore.save(session, state: .pending) else {
            print("[VPNManager]failed to persist pending RPC session")
            return nil
        }
        return (session: session, state: .pending)
    }

    // applyRpcSession resets the app device's rpc transport to dial the
    // extension's listener with this session, then arms an observer: on a
    // successful rpc connection the session is persisted as last known good.
    // Only fresh (never-connected) material is put on a connect deadline; a
    // session that already connected before is kept and reused, so repeated
    // restarts (e.g. switching locations) never discard known-good material.
    private func applyRpcSession(_ session: RpcSession, device: SdkDeviceRemote, tunnelInstance: Int) {
        self.rpcRemoteChangeSub?.close()
        self.rpcConnectTimeoutWork?.cancel()
        #if os(macOS)
        // the app's provider serves the same session, so the remote reaches
        // whichever device runs the client
        appProviderHost?.setRpcSession(session)
        #endif

        let confirmSession = { [weak self] in
            guard let self, tunnelInstance == self.tunnelInstance else { return }
            self.rpcConnectTimeoutWork?.cancel()
            self.rpcConnectTimeoutWork = nil
            guard self.currentRpcSessionState != .confirmed else { return }
            guard RpcSessionStore.save(session, state: .confirmed) else {
                print("[VPNManager]failed to persist confirmed RPC session")
                return
            }
            self.currentRpcSessionState = .confirmed
        }

        // Register before changing the transport: AddRemoteChangeListener is
        // edge-triggered and does not replay an already-connected state.
        self.rpcRemoteChangeSub = device.add(RemoteChangeListener { [weak self] remoteConnected in
            DispatchQueue.main.async {
                guard let self = self, tunnelInstance == self.tunnelInstance else { return }
                print("[VPNManager][rpc] connected=\(remoteConnected)")
                if remoteConnected {
                    confirmSession()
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
        if device.getConnected() {
            confirmSession()
        }

        // Confirmed material remains reusable across transient tunnel restarts.
        // Pending material gets a bounded chance to authenticate, including
        // after an app crash between profile save and the connected callback.
        guard self.currentRpcSessionState != .confirmed else { return }
        guard healthChecksMayRun else {
            print("[VPNManager][rpc] pending credential timeout deferred while inactive")
            return
        }

        let timeoutWork = DispatchWorkItem { [weak self] in
            guard let self = self, tunnelInstance == self.tunnelInstance else { return }
            if device.getConnected() {
                confirmSession()
                return
            }
            RpcSessionStore.clearPending(session)
            self.currentRpcSession = nil
            self.currentRpcSessionState = nil
            self.requestVpnServiceUpdate(force: true, coalesceBurst: false)
        }
        self.rpcConnectTimeoutWork = timeoutWork
        DispatchQueue.main.asyncAfter(deadline: .now() + self.settings.rpcConnectTimeout, execute: timeoutWork)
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

                let device = self.device

                let n = managers.count
                let rpcSession = self.prepareRpcSession()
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
                if let adoptionIndex = vpnRunningTunnelAdoptionIndex(
                    reset: reset,
                    candidates: adoptionCandidates,
                    desiredIdentity: desiredIdentity
                ),
                   let rpcSession {
                    let adoptedManager = managers[adoptionIndex]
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
                            device.sync()
                            self.finishAcceptedTunnelTransition(
                                expectedStarted: true,
                                operation: "start.adopt.health",
                                manager: adoptedManager,
                                device: device,
                                index: adoptionIndex,
                                reset: reset,
                                shouldRun: shouldRun,
                                managerCount: n,
                                tunnelInstance: tunnelInstance,
                                inspectRpcSyncError: true,
                                completion: completion
                            )
                        }
                    }
                    return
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

                    // Seed the shared restart credential before installing the
                    // profile. The extension independently validates the
                    // instance and keeps this value current after its own JWT
                    // rotations.
                    if !SharedTunnelJwtStore.save(
                        byJwt: byJwt,
                        instanceId: instanceId
                    ) {
                        print("[VPNManager]could not seed shared tunnel JWT")
                    }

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

                    guard let rpcSession = rpcSession ?? self.prepareRpcSession() else {
                        self.failVpnUpdate(
                            makeVPNManagerError("Failed to generate rpc key material", code: 9),
                            operation: "start.buildProviderConfiguration",
                            tunnelInstance: tunnelInstance,
                            completion: completion
                        )
                        return
                    }

                    tunnelProtocol.providerConfiguration = [
                        "by_jwt": byJwt,
                        // self-signed server cert + private key the extension presents
                        "rpc_server_pem": rpcSession.serverPem,
                        // client cert (public only) the extension pins for mTLS;
                        // the client private key stays in the app
                        "rpc_client_pem": rpcSession.clientCertPem,
                        // host:port the extension listens on and the app dials
                        "rpc_listen_hostport": rpcSession.hostPort,
                        "network_space": networkSpaceJson,
                        "instance_id": instanceId,
                    ]
                    #if os(macOS)
                    // the identity the app's provider presents while the VPN
                    // is off, so the tunnel's client presents the same keys
                    // (sdk client_identity.go); none yet keeps the tunnel's own
                    if let identityJson = self.appProviderHost?.clientIdentityJson, !identityJson.isEmpty {
                        tunnelProtocol.providerConfiguration?[AppProviderHost.clientIdentityConfigurationKey] = identityJson
                    }
                    #endif
                    #if DIRECT_DOWNLOAD
                    // the SYSTEM extension runs as root and cannot read the
                    // shared intent in the App Group; the profile carries it
                    // (this path only runs when the app wants the tunnel up)
                    if let configuration = tunnelProtocol.providerConfiguration,
                       let intent = TunnelIntentStore.providerConfigurationEntry(for: configuration) {
                        tunnelProtocol.providerConfiguration?[TunnelIntentStore.providerConfigurationKey] = intent
                    }
                    #endif

                    tunnelManager.protocolConfiguration = tunnelProtocol

                    tunnelManager.localizedDescription = "URnetwork [\(networkSpace.getHostName()) \(networkSpace.getEnvName())]"
                    Self.applyAutomaticRecoveryPolicy(to: tunnelManager)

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

                                    do {
                                        try VPNProfileSystem.startVPNTunnel(tunnelManager)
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
                // for a Settings disconnect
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
        // forget the rpc transport material so the next login regenerates it
        RpcSessionStore.clear()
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
            VPNProfileSystem.loadAllFromPreferences { managers, error in
                if let error {
                    resolve(.failure(error))
                } else {
                    resolve(.success(managers ?? []))
                }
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
            VPNProfileSystem.loadAllFromPreferences { managers, error in
                if let error {
                    resolve(.failure(error))
                } else {
                    resolve(.success(managers ?? []))
                }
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
        // the rpc session start set on the device (VPNManager
        // .loadOrCreateRpcSession)
        let rpcSession: (session: RpcSession, state: RpcSessionPersistenceState)?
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
    /// app's provider serves while the tunnel is down. Runs on any thread.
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
        // connect, since the app's provider serves it while the tunnel is down
        let rpcSession = VPNManager.loadOrCreateRpcSession()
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

// RpcSession is the per-vpn-session rpc transport material: the self-signed
// client cert (pinned by the app), the server cert+key (presented by the
// extension), and the loopback host/port the extension listens on.
// The PEM values are opaque strings produced by the SDK; the app stores and
// forwards them verbatim and never manipulates the material itself.
struct RpcSession: Codable, Equatable {
    let clientPem: String       // client cert + private key (app presents; stays in app)
    let clientCertPem: String   // client cert only (public; sent to the extension to pin)
    let serverPem: String       // server cert + private key (sent to the extension to present)
    let serverCertPem: String   // server cert only (public; the app pins)
    let host: String
    let port: Int

    var hostPort: String { "\(host):\(port)" }

    var validationError: String? {
        guard !clientPem.isEmpty else { return "client PEM is empty" }
        guard !clientCertPem.isEmpty else { return "client certificate PEM is empty" }
        guard !serverPem.isEmpty else { return "server PEM is empty" }
        guard !serverCertPem.isEmpty else { return "server certificate PEM is empty" }
        guard host == "127.0.0.1" else { return "RPC host is not IPv4 loopback" }
        guard (1...65_535).contains(port) else { return "RPC port is out of range" }
        return nil
    }
}

enum RpcSessionPersistenceState: String, Codable {
    case pending
    case confirmed
}

struct RpcSessionEnvelope: Codable, Equatable {
    static let currentVersion = 1

    let version: Int
    let state: RpcSessionPersistenceState
    let session: RpcSession

    init(
        state: RpcSessionPersistenceState,
        session: RpcSession,
        version: Int = currentVersion
    ) {
        self.version = version
        self.state = state
        self.session = session
    }
}

enum RpcSessionStoreLoadResult: Equatable {
    case missing
    case pending(RpcSession)
    case confirmed(RpcSession)
    case corrupt(String)
    case unavailable(String)

    var session: RpcSession? {
        switch self {
        case .pending(let session), .confirmed(let session):
            return session
        case .missing, .corrupt, .unavailable:
            return nil
        }
    }
}

// RpcSessionStore keeps private RPC identity material in the data-protection
// keychain. The versioned envelope distinguishes a transaction written before
// the tunnel starts (pending) from material that completed an authenticated RPC
// sync (confirmed). A one-time migration imports the former UserDefaults value
// as confirmed because that legacy store was written only after connection.
enum RpcSessionStore {
    private static let legacyDefaultsKey = "network.ur.rpcSessionLastGood"
    private static let keychainService = "network.ur.rpc-session"
    private static let keychainAccount = "device-rpc-session"

    static func decode(_ data: Data) -> RpcSessionStoreLoadResult {
        do {
            let envelope = try JSONDecoder().decode(RpcSessionEnvelope.self, from: data)
            guard envelope.version == RpcSessionEnvelope.currentVersion else {
                return .corrupt("unsupported version \(envelope.version)")
            }
            if let validationError = envelope.session.validationError {
                return .corrupt("invalid session: \(validationError)")
            }
            switch envelope.state {
            case .pending:
                return .pending(envelope.session)
            case .confirmed:
                return .confirmed(envelope.session)
            }
        } catch {
            return .corrupt("decode failed: \(error.localizedDescription)")
        }
    }

    static func encode(
        _ session: RpcSession,
        state: RpcSessionPersistenceState
    ) -> Data? {
        guard session.validationError == nil else { return nil }
        return try? JSONEncoder().encode(
            RpcSessionEnvelope(state: state, session: session)
        )
    }

    static func loadResult() -> RpcSessionStoreLoadResult {
        switch readKeychainData(account: keychainAccount) {
        case .success(.some(let data)):
            return decode(data)
        case .success(.none):
            return migrateLegacySession()
        case .failure(let error):
            return .unavailable(error.localizedDescription)
        }
    }

    @discardableResult
    static func save(
        _ session: RpcSession,
        state: RpcSessionPersistenceState
    ) -> Bool {
        guard let data = encode(session, state: state) else {
            return false
        }
        switch writeKeychainData(data, account: keychainAccount) {
        case .success:
            return true
        case .failure(let error):
            print("[RpcSessionStore]keychain write failed: \(error.localizedDescription)")
            return false
        }
    }

    static func clearPending(_ session: RpcSession) {
        guard case .pending(let storedSession) = loadResult(),
              storedSession == session else {
            return
        }
        clear()
    }

    static func clear() {
        let query = keychainIdentityQuery(account: keychainAccount)
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            print("[RpcSessionStore]keychain delete failed: \(status)")
        }
        UserDefaults.standard.removeObject(forKey: legacyDefaultsKey)
    }

    private static func migrateLegacySession() -> RpcSessionStoreLoadResult {
        guard let data = UserDefaults.standard.data(forKey: legacyDefaultsKey) else {
            return .missing
        }
        let session: RpcSession
        do {
            session = try JSONDecoder().decode(RpcSession.self, from: data)
        } catch {
            return .corrupt("legacy decode failed: \(error.localizedDescription)")
        }
        if let validationError = session.validationError {
            return .corrupt("invalid legacy session: \(validationError)")
        }
        guard save(session, state: .confirmed) else {
            return .unavailable("failed to migrate legacy RPC session")
        }
        UserDefaults.standard.removeObject(forKey: legacyDefaultsKey)
        return .confirmed(session)
    }

    #if DEBUG
    static func testingLoadResult(account: String) -> RpcSessionStoreLoadResult {
        switch readKeychainData(account: account) {
        case .success(.some(let data)):
            return decode(data)
        case .success(.none):
            return .missing
        case .failure(let error):
            return .unavailable(error.localizedDescription)
        }
    }

    @discardableResult
    static func testingSave(
        _ session: RpcSession,
        state: RpcSessionPersistenceState,
        account: String
    ) -> Bool {
        guard let data = encode(session, state: state) else { return false }
        if case .success = writeKeychainData(data, account: account) {
            return true
        }
        return false
    }

    static func testingClear(account: String) {
        _ = SecItemDelete(
            keychainIdentityQuery(account: account) as CFDictionary
        )
    }
    #endif

    private static func keychainIdentityQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
        ]
    }

    private static func readKeychainData(account: String) -> Result<Data?, Error> {
        var query = keychainIdentityQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else {
                return .failure(makeKeychainError(errSecDecode))
            }
            return .success(data)
        case errSecItemNotFound:
            return .success(nil)
        default:
            return .failure(makeKeychainError(status))
        }
    }

    private static func writeKeychainData(
        _ data: Data,
        account: String
    ) -> Result<Void, Error> {
        let query = keychainIdentityQuery(account: account)
        let update: [String: Any] = [
            kSecValueData as String: data,
        ]
        let updateStatus = SecItemUpdate(
            query as CFDictionary,
            update as CFDictionary
        )
        if updateStatus == errSecSuccess {
            return .success(())
        }
        guard updateStatus == errSecItemNotFound else {
            return .failure(makeKeychainError(updateStatus))
        }

        var add = query
        for (key, value) in update {
            add[key] = value
        }
        add[kSecAttrAccessible as String] =
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            return .failure(makeKeychainError(addStatus))
        }
        return .success(())
    }

    private static func makeKeychainError(_ status: OSStatus) -> NSError {
        NSError(
            domain: NSOSStatusErrorDomain,
            code: Int(status),
            userInfo: [
                NSLocalizedDescriptionKey:
                    SecCopyErrorMessageString(status, nil) as String? ??
                    "Keychain error \(status)",
            ]
        )
    }
}

// The Network Extension can be relaunched by the OS without the app. A token
// captured in providerConfiguration therefore cannot be the sole durable
// credential: SDK rotation in either process would leave that snapshot stale.
// This envelope is shared only between network.ur and network.ur.extension via
// their dedicated Keychain access group, and is accepted only for the exact
// DeviceLocal instance encoded in the installed tunnel profile.
struct SharedTunnelJwtEnvelope: Codable, Equatable {
    static let currentVersion = 2

    let version: Int
    let instanceId: String
    let byJwt: String
    let issuedAt: Int64?
    let expiresAt: Int64?

    init(
        instanceId: String,
        byJwt: String,
        version: Int = currentVersion,
        issuedAt: Int64? = nil,
        expiresAt: Int64? = nil
    ) {
        self.version = version
        self.instanceId = instanceId
        self.byJwt = byJwt
        self.issuedAt = issuedAt
        self.expiresAt = expiresAt
    }
}

private struct LegacySharedTunnelJwtEnvelope: Codable {
    let version: Int
    let instanceId: String
    let byJwt: String
}

struct SharedTunnelJwtCandidate: Equatable {
    let account: String
    let instanceId: String
    let byJwt: String
    let issuedAt: Int64?
    let expiresAt: Int64?
}

enum SharedTunnelJwtStore {
    private static let service = "network.ur.shared-tunnel-jwt"
    private static let accountPrefix = "v2-"
    private static let accessGroupInfoKey = "URSharedKeychainAccessGroup"
    private static let retainedTokensPerInstance = 3

    static func encode(byJwt: String, instanceId: String) -> Data? {
        guard !byJwt.isEmpty, !instanceId.isEmpty else { return nil }
        let claims = jwtDates(byJwt)
        return try? JSONEncoder().encode(
            SharedTunnelJwtEnvelope(
                instanceId: instanceId,
                byJwt: byJwt,
                issuedAt: claims.issuedAt,
                expiresAt: claims.expiresAt
            )
        )
    }

    static func decode(_ data: Data, expectedInstanceId: String) -> String? {
        candidate(
            data: data,
            account: "decode",
            expectedInstanceId: expectedInstanceId
        )?.byJwt
    }

    @discardableResult
    static func save(byJwt: String, instanceId: String) -> Bool {
        guard let data = encode(byJwt: byJwt, instanceId: instanceId),
              let account = account(byJwt: byJwt, instanceId: instanceId),
              var query = keychainIdentityQuery(account: account) else {
            return false
        }
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] =
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else {
            print("[SharedTunnelJwtStore]keychain add failed: \(status)")
            return false
        }
        prune(expectedInstanceId: instanceId)
        return true
    }

    static func load(expectedInstanceId: String) -> String? {
        freshest(
            loadCandidates(expectedInstanceId: expectedInstanceId)
        )?.byJwt
    }

    // Every token is an immutable item. If app and extension refresh at the
    // same time, a delayed write can add an older token but cannot overwrite
    // the newer one; readers deterministically select by JWT iat/exp.
    static func seedIfMissing(byJwt: String, instanceId: String) -> String? {
        guard save(byJwt: byJwt, instanceId: instanceId) else { return nil }
        return load(expectedInstanceId: instanceId)
    }

    static func clear() {
        guard let query = keychainIdentityQuery() else { return }
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            print("[SharedTunnelJwtStore]keychain delete failed: \(status)")
        }
    }

    static func remove(expectedInstanceId: String) {
        for candidate in loadCandidates(expectedInstanceId: expectedInstanceId) {
            guard let query = keychainIdentityQuery(account: candidate.account) else {
                continue
            }
            _ = SecItemDelete(query as CFDictionary)
        }
    }

    static func freshest(
        _ candidates: [SharedTunnelJwtCandidate],
        now: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> SharedTunnelJwtCandidate? {
        candidates.max { lhs, rhs in
            isPreferred(rhs, over: lhs, now: now)
        }
    }

    private static func isPreferred(
        _ lhs: SharedTunnelJwtCandidate,
        over rhs: SharedTunnelJwtCandidate,
        now: Int64
    ) -> Bool {
        let lhsExpired = lhs.expiresAt.map { $0 <= now } ?? false
        let rhsExpired = rhs.expiresAt.map { $0 <= now } ?? false
        if lhsExpired != rhsExpired { return !lhsExpired }

        let lhsIssuedAt = lhs.issuedAt ?? Int64.min
        let rhsIssuedAt = rhs.issuedAt ?? Int64.min
        if lhsIssuedAt != rhsIssuedAt { return lhsIssuedAt > rhsIssuedAt }

        let lhsExpiresAt = lhs.expiresAt ?? Int64.min
        let rhsExpiresAt = rhs.expiresAt ?? Int64.min
        if lhsExpiresAt != rhsExpiresAt { return lhsExpiresAt > rhsExpiresAt }

        // Tokens minted in the same second can have identical time claims.
        // The digest-backed account gives every process the same tie-breaker.
        return lhs.account > rhs.account
    }

    private static func candidate(
        data: Data,
        account: String,
        expectedInstanceId: String
    ) -> SharedTunnelJwtCandidate? {
        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(
            SharedTunnelJwtEnvelope.self,
            from: data
        ), envelope.version == SharedTunnelJwtEnvelope.currentVersion,
           envelope.instanceId == expectedInstanceId,
           !envelope.byJwt.isEmpty {
            return SharedTunnelJwtCandidate(
                account: account,
                instanceId: envelope.instanceId,
                byJwt: envelope.byJwt,
                issuedAt: envelope.issuedAt,
                expiresAt: envelope.expiresAt
            )
        }

        // One-time compatibility with the v1 single-slot item. New saves are
        // always v2 and therefore cannot be overwritten by this legacy slot.
        if let legacy = try? decoder.decode(
            LegacySharedTunnelJwtEnvelope.self,
            from: data
        ), legacy.version == 1,
           legacy.instanceId == expectedInstanceId,
           !legacy.byJwt.isEmpty {
            let claims = jwtDates(legacy.byJwt)
            return SharedTunnelJwtCandidate(
                account: account,
                instanceId: legacy.instanceId,
                byJwt: legacy.byJwt,
                issuedAt: claims.issuedAt,
                expiresAt: claims.expiresAt
            )
        }
        return nil
    }

    private static func loadCandidates(
        expectedInstanceId: String
    ) -> [SharedTunnelJwtCandidate] {
        guard var query = keychainIdentityQuery() else { return [] }
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return [] }

        let items: [[String: Any]]
        if let array = result as? [[String: Any]] {
            items = array
        } else if let item = result as? [String: Any] {
            items = [item]
        } else {
            return []
        }
        return items.compactMap { item in
            guard let data = item[kSecValueData as String] as? Data,
                  let account = item[kSecAttrAccount as String] as? String else {
                return nil
            }
            return candidate(
                data: data,
                account: account,
                expectedInstanceId: expectedInstanceId
            )
        }
    }

    private static func prune(expectedInstanceId: String) {
        let candidates = loadCandidates(expectedInstanceId: expectedInstanceId)
        guard candidates.count > retainedTokensPerInstance else { return }
        let keep = Set(
            candidates.sorted {
                isPreferred($0, over: $1, now: Int64(Date().timeIntervalSince1970))
            }.prefix(retainedTokensPerInstance).map(\.account)
        )
        for candidate in candidates where !keep.contains(candidate.account) {
            guard let query = keychainIdentityQuery(account: candidate.account) else {
                continue
            }
            _ = SecItemDelete(query as CFDictionary)
        }
    }

    private static func jwtDates(
        _ jwt: String
    ) -> (issuedAt: Int64?, expiresAt: Int64?) {
        let components = jwt.split(separator: ".", omittingEmptySubsequences: false)
        guard components.count >= 2 else { return (nil, nil) }
        var payload = String(components[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = payload.count % 4
        if remainder != 0 {
            payload += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: payload),
              let object = try? JSONSerialization.jsonObject(with: data),
              let claims = object as? [String: Any] else {
            return (nil, nil)
        }
        func int64(_ value: Any?) -> Int64? {
            if let number = value as? NSNumber { return number.int64Value }
            if let string = value as? String { return Int64(string) }
            return nil
        }
        return (int64(claims["iat"]), int64(claims["exp"]))
    }

    private static func account(byJwt: String, instanceId: String) -> String? {
        guard !byJwt.isEmpty, !instanceId.isEmpty else { return nil }
        func digest(_ value: String) -> String {
            SHA256.hash(data: Data(value.utf8)).map {
                String(format: "%02x", $0)
            }.joined()
        }
        return accountPrefix + digest(instanceId) + "-" + digest(byJwt)
    }

    private static func keychainIdentityQuery(
        account: String? = nil
    ) -> [String: Any]? {
        guard let accessGroup = Bundle.main.object(
            forInfoDictionaryKey: accessGroupInfoKey
        ) as? String, !accessGroup.isEmpty else {
            return nil
        }
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccessGroup as String: accessGroup,
        ]
        if let account {
            query[kSecAttrAccount as String] = account
        }
        return query
    }
}
