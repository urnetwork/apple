//
//  GlobalStore.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/01.
//

import Foundation
import URnetworkSdk
import Combine
import Network
#if os(iOS)
import BackgroundTasks
#endif

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct PerformanceProfilePropagationPlan {
    let persist: Bool
    let applyLive: Bool

    init(hasLiveDevice: Bool) {
        // Persistence owns user intent and is independent of the short-lived
        // DeviceRemote presentation lifecycle.
        persist = true
        applyLive = hasLiveDevice
    }
}

struct DeviceSettingWritePolicy {
    static func shouldPropagate(isLoadingFromDevice: Bool) -> Bool {
        !isLoadingFromDevice
    }
}

/// Which network space the app binds to on launch.
///
/// The SDK persists the active space across launches, so the app must READ that
/// back rather than re-deriving it from the bundled key. The bundled space is
/// forced active only in the two cases where there is nothing to honour: it was
/// just created (first install, or a migration to a newer bundle), or no active
/// space is recorded at all. Any other launch keeps whatever the user chose.
///
/// Parity source: android's `MainApplication.kt`
///     `if (!bundleNetworkSpaceExists || networkSpaceManager?.activeNetworkSpace == null)`
/// This is a pure function so the boolean itself is testable -- the iOS side of
/// it diverged from android unnoticed precisely because it was inlined.
struct NetworkSpaceSelection {
    static func shouldActivateBundled(bundledSpaceExisted: Bool, hasActiveSpace: Bool) -> Bool {
        !bundledSpaceExisted || !hasActiveSpace
    }
}

/// The launch sequence that prepares the bundled network space and answers
/// which space the app binds to. It runs against a freshly opened
/// `SdkNetworkSpaceManager` and holds no `SdkNetworkSpace` before the legacy
/// key has been migrated, so the order is the contract:
///
///   1. `migrateNetworkSpace(ur.network/main -> bringyour.com/main)`. The
///      operator stays bringyour.com; builds before that decision bundled the
///      official space under key host ur.network with bringyour.com as the
///      migration host, so an existing install's credentials and settings sit
///      under `network_spaces/ur.network/main`. The SDK moves that state to the
///      official key once; it answers false on a fresh install and on every
///      later launch (the destination key already exists), so this is
///      idempotent and nothing is lost if the destination already holds state.
///      It MUST run before `updateNetworkSpace` creates the bundled key, or the
///      migration finds the destination taken and the install is signed out.
///   2. Create or refresh the bundled space under the official key.
///   3. `NetworkSpaceSelection` decides whether the bundled space is forced
///      active; otherwise the persisted active space (the user's choice) wins.
struct NetworkSpaceStartup {
    static var legacyBundledKey: SdkNetworkSpaceKey? {
        URnetworkSdk.SdkNewNetworkSpaceKey(NetworkConfig.legacyOfficialHostName, NetworkConfig.officialEnvName)
    }

    static var bundledKey: SdkNetworkSpaceKey? {
        URnetworkSdk.SdkNewNetworkSpaceKey(NetworkConfig.officialHostName, NetworkConfig.officialEnvName)
    }

    @discardableResult
    static func migrateLegacyBundledNetworkSpace(_ networkSpaceManager: SdkNetworkSpaceManager) -> Bool {
        networkSpaceManager.migrateNetworkSpace(legacyBundledKey, to: bundledKey)
    }

    /// Returns the space the app binds to, or nil when the manager cannot
    /// produce one at all.
    static func prepareBundledNetworkSpace(_ networkSpaceManager: SdkNetworkSpaceManager) -> SdkNetworkSpace? {
        migrateLegacyBundledNetworkSpace(networkSpaceManager)

        let networkSpaceKey = bundledKey

        // Sampled BEFORE updateNetworkSpace, which creates the bundled space when it
        // is missing -- asking afterwards would always answer "it existed".
        // Mirrors the sample android takes in MainApplication.kt.
        let bundledSpaceExisted = networkSpaceManager.getNetworkSpace(networkSpaceKey) != nil

        // Refreshing the bundled values on every launch is intentional: it migrates a
        // space created by an older bundle up to this build's constants, exactly as
        // android does. What must NOT be derived from the bundled key is which space
        // the app then binds to.
        let bundledNetworkSpace = networkSpaceManager.updateNetworkSpace(networkSpaceKey, callback: NetworkSpaceUpdateCallback(
            c: { networkSpaceValues in
                networkSpaceValues.envSecret = NetworkConfig.envSecret
                networkSpaceValues.bundled = true
                networkSpaceValues.netExposeServerIps = NetworkConfig.netExposeServerIps
                networkSpaceValues.netExposeServerHostNames = NetworkConfig.netExposeServerHostNames
                networkSpaceValues.linkHostName = NetworkConfig.officialLinkHostName
                networkSpaceValues.migrationHostName = ""
                networkSpaceValues.store = NetworkConfig.store
                networkSpaceValues.wallet = NetworkConfig.wallet
                networkSpaceValues.ssoGoogle = NetworkConfig.ssoGoogle
            }
        ))

        // Parity with android's MainApplication.kt -- force the bundled space active
        // ONLY when it was just created or when nothing is active yet.
        //
        // Without this the app bound the bundled key on every launch and never read
        // the space the SDK had persisted, so a user who had selected a different
        // network space lost both their session and their API host on every restart:
        // `asyncLocalState` derives from `self.networkSpace`, so the startup jwt read
        // went to the BUNDLED space's per-host state directory while the credentials
        // sat unread under the selected space's, and the bundled space's values were
        // re-stamped over the selected API URL.
        if NetworkSpaceSelection.shouldActivateBundled(
            bundledSpaceExisted: bundledSpaceExisted,
            hasActiveSpace: networkSpaceManager.getActiveNetworkSpace() != nil
        ), let bundledNetworkSpace {
            networkSpaceManager.setActiveNetworkSpace(bundledNetworkSpace)
        }

        // The fallback is load-bearing, not decorative: if the persisted network space
        // state is corrupt or unreadable the active lookup returns nil, and without it
        // the app would come up bound to no space at all -- no api, no auth, no way
        // back.
        return networkSpaceManager.getActiveNetworkSpace()
            ?? networkSpaceManager.getNetworkSpace(networkSpaceKey)
    }
}

// Only device-auth callbacks cross this seam. The normal source is the actual
// SDK remote; tests retain the same registered callbacks without starting RPC.
protocol DeviceAuthCallbackSource: AnyObject {
    func authCallbackInstanceId() -> String?
    func observeAuthRefresh(_ callback: @escaping @Sendable (String?) -> Void) -> () -> Void
    /// `callback` gets the logout's cause (Device.GetAuthLogoutCause), read
    /// as the SDK fires the listener.
    func observeAuthLogout(_ callback: @escaping @Sendable (_ cause: String) -> Void) -> () -> Void
    /// `callback` gets the cause (Api.GetAccountSignInRequiredCause) when the
    /// account's sign-in is rejected while this device stays signed in on a
    /// client credential of another session (Api.AccountSignInRequired),
    /// read as the SDK fires the listener.
    func observeAccountSignInRequired(_ callback: @escaping @Sendable (_ cause: String) -> Void) -> () -> Void
}

extension SdkDeviceRemote: DeviceAuthCallbackSource {
    func authCallbackInstanceId() -> String? { getInstanceId()?.string() }

    func observeAuthRefresh(_ callback: @escaping @Sendable (String?) -> Void) -> () -> Void {
        let subscription = add(JwtRefreshListener(c: callback))
        return { subscription?.close() }
    }

    func observeAuthLogout(_ callback: @escaping @Sendable (_ cause: String) -> Void) -> () -> Void {
        // the device sets the cause before its listeners run and a new sign-in
        // clears it, so it is read here, on the SDK's thread, before any hop
        let subscription = add(AuthLogoutListener(c: { [weak self] in
            callback(self?.getAuthLogoutCause() ?? "")
        }))
        return { subscription?.close() }
    }

    func observeAccountSignInRequired(_ callback: @escaping @Sendable (_ cause: String) -> Void) -> () -> Void {
        // the account credential is the device's api's (its network space's),
        // which reports the rejection; the device keeps its own client
        // credential. The api sets the cause before its listeners run and a
        // new sign-in clears it, so it is read here, on the SDK's thread,
        // before any hop
        guard let api = getApi() else {
            return {}
        }
        // Swift imports the SDK's addAccountSignInRequiredListener selector as addAccountSign.
        let subscription = api.addAccountSign(AccountSignInRequiredListener(c: { [weak api] in
            callback(api?.getAccountSignInRequiredCause() ?? "")
        }))
        return { subscription?.close() }
    }
}

// Only the provider extender status and setting cross this seam (EXTENDER.md
// N2, N7), with the lag.dev measurements setting that rides on the role
// (lag.dev/PLAN.md C4) and the router port mapping setting (EXTENDER.md S10).
// The normal source is the SDK remote; tests keep the registered callback and
// record the writes without starting RPC.
protocol ExtenderProvideSource: AnyObject {
    func readExtenderProvideStatus() -> ExtenderProvideStatusModel
    func readProvideExtender() -> Bool
    func writeProvideExtender(_ provideExtender: Bool)
    func readMeasurementsEnabled() -> Bool
    func writeMeasurementsEnabled(_ measurementsEnabled: Bool)
    func readProvideExtenderPortMapping() -> Bool
    func writeProvideExtenderPortMapping(_ portMapping: Bool)
    func observeExtenderProvideStatus(
        _ callback: @escaping @Sendable (ExtenderProvideStatusModel) -> Void
    ) -> () -> Void
}

extension SdkDeviceRemote: ExtenderProvideSource {
    func readExtenderProvideStatus() -> ExtenderProvideStatusModel {
        getExtenderProvideStatus().map { ExtenderProvideStatusModel($0) } ?? .unsupported
    }

    func readProvideExtender() -> Bool {
        getProvideExtender()
    }

    func writeProvideExtender(_ provideExtender: Bool) {
        setProvideExtender(provideExtender)
    }

    func readMeasurementsEnabled() -> Bool {
        getMeasurementsEnabled()
    }

    func writeMeasurementsEnabled(_ measurementsEnabled: Bool) {
        setMeasurementsEnabled(measurementsEnabled)
    }

    func readProvideExtenderPortMapping() -> Bool {
        getProvideExtenderPortMapping()
    }

    func writeProvideExtenderPortMapping(_ portMapping: Bool) {
        setProvideExtenderPortMapping(portMapping)
    }

    func observeExtenderProvideStatus(
        _ callback: @escaping @Sendable (ExtenderProvideStatusModel) -> Void
    ) -> () -> Void {
        // the sdk hands a listener the unsupported status, never nil
        let subscription = add(ExtenderProvideStatusChangeListener { status in
            guard let status else { return }
            callback(ExtenderProvideStatusModel(status))
        })
        return { subscription?.close() }
    }
}

typealias DeviceAuthCallbackWork = @MainActor @Sendable () -> Void
typealias DeviceAuthCallbackDispatch = @Sendable (@escaping DeviceAuthCallbackWork) -> Void

// Side effects remain the existing implementations. Injected sinks let the
// callback admission tests avoid Keychain and NetworkExtension preferences.
struct DeviceAuthCallbackEffects {
    let persistRefresh: @MainActor (String, String) -> Void
    let logout: @MainActor (DeviceManager) -> Void

    static var live: DeviceAuthCallbackEffects {
        DeviceAuthCallbackEffects(
            persistRefresh: { jwt, instanceId in
                VPNManager.persistRefreshedTunnelJwt(jwt, instanceId: instanceId)
            },
            logout: { manager in manager.logout() }
        )
    }
}

// Reference identity names one registration, even when device/token bytes are
// reused. Only the main actor reads or changes the manager's current owner.
private final class DeviceAuthCallbackOwner: Sendable {}

// One registration of the provider extender status listener, as above.
private final class ExtenderProvideCallbackOwner: Sendable {}

/// Storage or device preparation can be retried without ending the saved session.
enum StoredAuthenticationStartupState {
    case loading
    case retryableFailure
    case settled
}

/// One startup attempt owns its bootstrap completion, even for equal credentials.
@MainActor
private final class StoredAuthenticationStartupOwner {
    var completed = false
}

/// One accepted registration retains its resources across the API suspension.
@MainActor
private final class NetworkClientAuthenticationOwner {
    let networkSpace: SdkNetworkSpace
    let localState: SdkLocalState
    let api: SdkApi

    init(networkSpace: SdkNetworkSpace, localState: SdkLocalState, api: SdkApi) {
        self.networkSpace = networkSpace
        self.localState = localState
        self.api = api
    }
}

/// Global profile cleanup excludes new auth until its original local cleanup
/// joins, and, when the profile removal failed, until that removal's one
/// retry answers. Every step is bounded, so the exclusion always ends.
@MainActor
private final class DeviceLogoutOwner {
    let networkSpace: SdkNetworkSpace?
    let api: SdkApi?
    let localState: SdkAsyncLocalState?
    let device: SdkDeviceRemote?
    let vpnManager: VPNManager?
    var serverSignOutCompleted = false
    var profilesCompleted = false
    var profilesSucceeded = false
    var localStateCompleted = false
    var profileRetryStarted = false
    var profileRetryCompleted = false
    /// runs once a sign-in can start again
    var finished: (() -> Void)?

    init(manager: DeviceManager) {
        networkSpace = manager.networkSpace
        api = manager.api
        localState = manager.asyncLocalState
        device = manager.device
        vpnManager = manager.vpnManager
    }
}

/// Only external cleanup is replaceable; owner admission and finalization stay live.
///
/// The server half of a sign-out, and of a sign-in abandoned after the server
/// created its client, runs while the API still holds the network credential
/// (setByJwt(nil) clears it). The server does not deactivate a client when its
/// session is revoked, so a client left behind counts toward the network's
/// active top-level clients until the idle reap. Each server effect returns
/// whether it started; one that started calls its completion once, on the main
/// queue, by `serverCleanupBound` at the latest. The defaults start nothing, so
/// an injected set keeps the local-only order.
struct DeviceLogoutEffects {
    let clearTunnelCredential: @MainActor () -> Void
    let removeProfiles: @MainActor (VPNManager?, @escaping (Error?) -> Void) -> Void
    let clearLocalState: @MainActor (SdkAsyncLocalState, SdkCommitCallbackProtocol) -> Void
    // the sdk's sign-out: removes this device's client, revokes the session
    var signOutSession: @MainActor (SdkApi?, TimeInterval, @escaping () -> Void) -> Bool = { _, _, _ in false }
    // removes the client an abandoned sign-in created
    var removeAbandonedClient: @MainActor (SdkApi, SdkId, TimeInterval, @escaping () -> Void) -> Bool = { _, _, _, _ in false }
    // past the sdk's own 2 s bound, so an unanswered call cannot hold the local half
    var serverCleanupBound: TimeInterval = 4

    static var live: DeviceLogoutEffects {
        DeviceLogoutEffects(
            // on the keychain queue, ahead of every keychain call the next
            // sign-in makes (TunnelKeychain)
            clearTunnelCredential: {
                TunnelKeychain.enqueue {
                    SharedTunnelJwtStore.clear()
                    TunnelProfileSecretStore.clear()
                }
            },
            removeProfiles: { manager, completion in
                if let manager {
                    manager.stopVpnTunnelOnLogout(completion: completion)
                } else {
                    VPNManager.clearTunnelLocalStateAndRemoveAllVpnProfiles(completion: completion)
                }
            },
            clearLocalState: { state, callback in state.logout(callback) },
            signOutSession: { api, bound, completion in
                guard let api else { return false }
                api.signOut(ServerCleanupCallback(bound: bound, completion: completion))
                return true
            },
            removeAbandonedClient: { api, clientId, bound, completion in
                let args = SdkRemoveNetworkClientArgs()
                args.clientId = clientId
                api.removeNetworkClient(args, callback: ServerCleanupCallback(bound: bound, completion: completion))
                return true
            }
        )
    }
}

/// One server cleanup's answer, delivered once on the main queue: the sdk's
/// result, or the bound when the sdk never answers (offline, or a recovered
/// panic), so the local half of a sign-out always runs.
final class ServerCleanupCallback: NSObject, SdkSessionSignOutCallbackProtocol, SdkRemoveNetworkClientCallbackProtocol {
    // read and written only on the main queue
    private var completed = false
    private let completion: () -> Void

    init(bound: TimeInterval, completion: @escaping () -> Void) {
        self.completion = completion
        super.init()
        DispatchQueue.main.asyncAfter(deadline: .now() + bound) { self.complete() }
    }

    func result(_ p0: SdkSessionSignOutResult?, p1: Error?) {
        if let p1 {
            print("[logout] server sign-out: \(p1.localizedDescription)")
        } else if let p0 {
            print("[logout] server sign-out: revocation confirmed \(p0.revocationConfirmed), credential cleared \(p0.credentialCleared)")
        }
        DispatchQueue.main.async { self.complete() }
    }

    func result(_ result: SdkRemoveNetworkClientResult?, err: Error?) {
        if let message = err?.localizedDescription ?? result?.error?.message {
            print("[authenticateNetworkClient] abandoned client not removed: \(message)")
        }
        DispatchQueue.main.async { self.complete() }
    }

    private func complete() {
        guard !completed else { return }
        completed = true
        completion()
    }
}

@MainActor
class DeviceManager: ObservableObject {
    
    let domain = "GlobalStore"
    let startupMode: AppStartupMode
    /// the changes of the space's extenders, which outlive the screens that
    /// make them
    let extenderChanges = ExtenderChanges()
    private(set) var startupInitializationInvocationCount = 0
    private(set) var vpnManagerInitializationInvocationCount = 0
    
    @Published private(set) var networkSpace: SdkNetworkSpace? {
        didSet {
            retireDeviceAuthCallbacks()
            retireStoredAuthenticationStartup()
            networkClientAuthenticationOwner = nil
            retireNetworkLoginRequests()
            // a read of the replaced space's stored jwt still in flight shows
            // nothing (updateParsedJwt)
            storedJwtRevision += 1
//            setApi(networkSpace?.getApi())
            // updateParsedJwt()
            // each space owns its own api: report this app's device type and
            // version with its calls (Account > Sessions shows them), before
            // a device is built on the space
            AppClientInfo.apply(to: networkSpace?.getApi())
            // the performance profile follows the space's advanced provider
            // settings
            followAdvancedProviderSettings()
        }
    }

    @Published private(set) var networkSpaceManager: SdkNetworkSpaceManager?
    
    var api: SdkApi? {
        get {
            return self.networkSpace?.getApi()
        }
    }
    
    // set only by setDevice, which follows it on the main actor
    // (followDevice), and by publishDevice, with what bringUpDevice read and
    // added off the main actor
    @Published private(set) var device: SdkDeviceRemote? = nil

    /// The sdk work of the startup and of each device's bring-up, run in the
    /// order it was queued, never on the main actor (DeviceBringUp). A
    /// DeviceRemote call takes the device's state lock, which the device's
    /// sync and every command hold through their rpc to the tunnel extension,
    /// and once the rpc is up a read, a write or a listener is an rpc of its
    /// own.
    let deviceWorkQueue: DispatchQueue
    // the followed device's own queues (DeviceQueues)
    private var deviceQueues = DeviceQueues()
    // the bring-up in flight, and the followed device's: a sign-out retires
    // both, and nothing of theirs lands in the local state it wipes
    // (DeviceBringUpRetirement)
    private var bringUpInFlight: DeviceBringUpRetirement?
    private var deviceRetirement: DeviceBringUpRetirement?
    // the reports of the followed device's listeners (DeviceFollow)
    private var deviceFollow: DeviceFollow?
    // the followed device's listener subs, closed on its teardown queue
    private var deviceListenerSubs: [SdkSubProtocol?] = []
    // the published device's instance id, which its jwt refreshes carry to
    // the tunnel's shared credential (bringUpDevice)
    private var deviceAuthInstanceId: String?
    
    @Published private(set) var vpnManager: VPNManager? = nil {
        didSet {
            guard let vpnManager else { return }
            if applicationIsActive {
                vpnManager.applicationDidBecomeActive()
            } else {
                vpnManager.applicationDidBecomeInactive()
            }
        }
    }
    private var applicationIsActive = false
    private var isLoggingOut = false
    private var networkClientAuthenticationOwner: NetworkClientAuthenticationOwner?
    @Published private(set) var networkLoginOrigin = NetworkLoginOrigin()
    private var pendingNetworkLoginRequest: NetworkLoginRequest?
    private var acceptedNetworkLoginRequest: NetworkLoginRequest?
    private var logoutOwner: DeviceLogoutOwner?
    private let logoutEffects: DeviceLogoutEffects
    /// Runs as a logout of a device begins, whoever started it (the app's
    /// Sign out, the account deletion, the server), before anything is torn
    /// down: the connect view model stops connecting that device
    /// (signOutStarted). A logout with no device has nothing to stop, and
    /// no device change would end the sign out.
    var logoutStarted: (@MainActor (SdkDeviceRemote) -> Void)?
    /// Runs as any logout begins, before `logoutStarted` and also with no
    /// device: what the phone keeps for the person who leaves goes, as its
    /// push token does.
    var accountLeaves: (@MainActor () -> Void)?

    /// Why the server signed this app out, when the device's logout gave a
    /// cause that has a notice: the sign-in screen shows it once, until the
    /// user dismisses it. A new login clears it.
    @Published private(set) var signedOutNotice: SignedOutNotice? = nil

    /// The account's sign-in needs signing in again while this device stays
    /// signed in and connected (the device's api reported
    /// AccountSignInRequired): the main screens show it until the user
    /// dismisses it, or until the next sign-in or sign-out clears it.
    @Published private(set) var accountSignInNotice: AccountSignInNotice? = nil

    /// The sign-up that just signed in lost its password at its code: the main
    /// screens say that a new one has to be set, until the user dismisses it
    /// or signs out.
    @Published private(set) var signUpPasswordRetired = false

    private var deviceAuthCallbackOwner: DeviceAuthCallbackOwner?
    private let authCallbackDispatch: DeviceAuthCallbackDispatch
    private let authCallbackEffects: DeviceAuthCallbackEffects
    private let extenderProvideCallbackDispatch: DeviceAuthCallbackDispatch
    private var storedAuthenticationStartupOwner: StoredAuthenticationStartupOwner?
    @Published private(set) var storedAuthenticationStartupState: StoredAuthenticationStartupState = .loading

    func applicationDidBecomeActive() {
        applicationIsActive = true
        vpnManager?.applicationDidBecomeActive()
    }

    func applicationDidBecomeInactive() {
        applicationIsActive = false
        vpnManager?.applicationDidBecomeInactive()
    }

    #if os(iOS)
    func handleBackgroundUpdate(task: BGTask) {
        let finisher = VPNBackgroundTaskFinisher(task: task)
        task.expirationHandler = {
            finisher.finish(success: false)
        }

        Task { @MainActor [weak self] in
            let managerDeadline = Date().addingTimeInterval(10)
            while !finisher.isFinished, Date() < managerDeadline {
                guard let self else {
                    finisher.finish(success: false)
                    return
                }
                if let vpnManager = self.vpnManager {
                    vpnManager.handleBackgroundUpdate(
                        task: task,
                        finisher: finisher
                    )
                    return
                }
                if self.deviceInitialized {
                    // Initialization completed without an authenticated device,
                    // so there is no tunnel state this refresh can reconcile.
                    finisher.finish(success: true)
                    return
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            finisher.finish(success: false)
        }
    }
    #endif
    
    
    #if os(macOS)
    /// The app's own provider, which runs while the VPN is off (apple#174).
    /// Only the main app's manager has one (NetworkApp); intents and previews
    /// build managers that do not provide.
    var appProviderHost: AppProviderHost? {
        didSet {
            appProviderHost?.setProvideControlMode(provideControlMode)
            appProviderHost?.setClient(device: device, networkSpace: networkSpace)
            vpnManager?.appProviderHost = appProviderHost
        }
    }
    #endif

    @Published var provideControlMode: ProvideControlMode = ProvideControlMode.Never {
        didSet {
            #if os(macOS)
            // the device's own load too: the app's provider follows the mode
            // the device has, whoever set it
            appProviderHost?.setProvideControlMode(provideControlMode)
            #endif
            guard DeviceSettingWritePolicy.shouldPropagate(
                isLoadingFromDevice: isLoadingFromDevice
            ) else { return }
            handleProvideControlModeUpdate(provideControlMode)
        }
    }
    
    // the kill switch is route local off; the settings toggle and a Mac App
    // Store purchase (ConnectViewModel.killSwitchOn) read it. The device's load
    // sets it from the saved setting, which the device already has
    @Published var routeLocal: Bool = true {
        didSet {
            guard !isLoadingFromDevice else { return }
            setRouteLocalInternal(routeLocal)
        }
    }

    private func setRouteLocalInternal(_ value: Bool) {
        writeSetting(
            "route local",
            localState: { try $0.setRouteLocal(value) },
            device: { $0.setRouteLocal(value) }
        )
    }

    @Published var blockerEnabled: Bool = false {
        didSet {
            guard !isLoadingFromDevice else { return }
            setBlockerEnabledInternal(blockerEnabled)
        }
    }

    // the extension device persists the toggle to local settings and restores
    // it at creation; the app-side local state mirror (shared storage) keeps
    // the toggle seeded when the extension device is not reachable
    private func setBlockerEnabledInternal(_ value: Bool) {
        writeSetting(
            "blocker enabled",
            localState: { try $0.setBlockerEnabled(value) },
            device: { $0.setBlockerEnabled(value) }
        )
    }

    /// A setting's write: to the app's local state mirror in this turn, then
    /// to the device on its write queue, in the order the writes were made. A
    /// DeviceRemote write is an rpc under the device's state lock once the
    /// rpc is up, and a toggle froze the main actor for as long. The mirror's
    /// write is a small file and stays here: queued behind a slow device
    /// write, it could land after a sign-out wiped the mirror and the next
    /// account signed in, and become that account's setting (the sdk drops a
    /// late write only while no one is signed in).
    private func writeSetting(
        _ setting: String,
        localState writeLocalState: ((SdkLocalState) throws -> Void)? = nil,
        device writeDevice: (@Sendable (SdkDeviceRemote) -> Void)? = nil
    ) {
        if let writeLocalState, let localState = asyncLocalState?.getLocalState() {
            do {
                try writeLocalState(localState)
            } catch {
                print("error setting \(setting): \(error)")
            }
        }
        if let writeDevice, let device {
            let work = DeviceWorkValue(value: device)
            deviceQueues.writes.async {
                writeDevice(work.value)
            }
        }
    }
    
    @Published var allowProvidingCell: Bool = false {
        didSet {
            guard DeviceSettingWritePolicy.shouldPropagate(
                isLoadingFromDevice: isLoadingFromDevice
            ) else { return }
            updateAllowProvidingCell(allowProvidingCell)
        }
    }
    
    /// The provider extender role as the device reports it (EXTENDER.md N2,
    /// N7): what the Extender rows draw and, through `enabled`, whether the
    /// extender statistics show (O8). Unsupported until a device reports, and
    /// again when the device goes.
    @Published private(set) var extenderProvideStatus: ExtenderProvideStatusModel = .unsupported

    /// The provider extender setting (N4), the Extender switch's position. A
    /// toggle writes it through the device at once; every pushed status reads
    /// it back from the device under the echo guard, and a device process out
    /// of contact answers the queued value, so the switch never snaps back
    /// during a daemon restart (N2). On before any read, as the sdk's default.
    @Published var provideExtender: Bool = true {
        didSet {
            guard DeviceSettingWritePolicy.shouldPropagate(
                isLoadingFromDevice: isLoadingFromDevice
            ) else { return }
            handleProvideExtenderUpdate(provideExtender)
        }
    }

    /// The lag.dev measurements setting (lag.dev/PLAN.md C4, decision 18), the
    /// speed tests switch under the Extender row: whether the role serves the
    /// measurement API. Read and written as the provider extender setting is,
    /// through the device, which stores it and applies it at once, and only
    /// while the role is supported. On before any read, as the sdk's default.
    @Published var measurementsEnabled: Bool = true {
        didSet {
            guard DeviceSettingWritePolicy.shouldPropagate(
                isLoadingFromDevice: isLoadingFromDevice
            ) else { return }
            handleMeasurementsEnabledUpdate(measurementsEnabled)
        }
    }

    /// The router port mapping setting (EXTENDER.md S10), the switch under the
    /// speed tests switch: whether the role asks the router, by UPnP, NAT-PMP
    /// or PCP, to forward its ports to this device, which opens them on the
    /// router. Read and written as the provider extender setting is, through
    /// the device, which stores it and applies it at once, and only while the
    /// role is supported. Off before any read, as the sdk's default for every
    /// app (owner, 2026-11-11).
    @Published var extenderPortMapping: Bool = false {
        didSet {
            guard DeviceSettingWritePolicy.shouldPropagate(
                isLoadingFromDevice: isLoadingFromDevice
            ) else { return }
            handleExtenderPortMappingUpdate(extenderPortMapping)
        }
    }

    /// The Extender row's local repaint after a toggle, standing until the
    /// next pushed status replaces it (N7).
    @Published private(set) var extenderProvideGuess: ExtenderProvideDisplay? = nil

    /// What the Extender rows draw: the toggle's guess until the next status
    /// arrives, else the reading of the status.
    var extenderProvideDisplay: ExtenderProvideDisplay {
        extenderProvideGuess ?? ExtenderProvideDisplay.of(status: extenderProvideStatus)
    }

    /// The line under the router port mapping switch (EXTENDER.md S10): the
    /// reading of the role's port mapping in the last status, and none while
    /// either switch is off, so turning one off clears it at once rather than
    /// leaving the last status's line until the next arrives.
    var extenderPortMappingLine: String? {
        guard provideExtender, extenderPortMapping else {
            return nil
        }
        return ExtenderPortMappingLine.of(status: extenderProvideStatus)
    }

    @Published private(set) var provideEnabled: Bool = false
    @Published private(set) var providePaused: Bool = false

    // the LIVE effective provide mode from the device (Public / FriendsAndFamily /
    // Network / None). Network provide is always kept active, so `provideEnabled`
    // (= the provider exists) no longer distinguishes public providing — this does.
    // ProvideMode is a bit set: compare per-case, never with ranges.
    @Published private(set) var currentProvideMode: Int = SdkProvideModeNone

    // true when the device is currently providing to the PUBLIC network — the
    // signal for the provide-settings indicator light
    var providingPublicly: Bool {
        currentProvideMode == SdkProvideModePublic
    }

    // whether the provider currently holds a Network-mode provide key — i.e. this
    // device is providing to same-network peers.
    @Published private(set) var providerHasNetworkKey: Bool = false
    // this device's editable network name (what peers see), from the network client
    // record. Empty until loaded.
    @Published private(set) var deviceName: String = ""

    // true when the device is providing to same-network peers and can accept a peer
    // connection — drives the connect screen's "discoverable as {name}" line.
    // Provide paused deliberately does NOT gate this: pause stops public provide
    // but keeps the Network mode announced and verifiable, so a paused device is
    // still connectable by its network peers.
    var providerDiscoverable: Bool {
        provideEnabled && providerHasNetworkKey
    }

    private var providerNetworkKeySub: SdkSubProtocol?
    // the space's advanced provider settings, which the performance profile
    // is built with (followAdvancedProviderSettings)
    private var advancedProviderSettingsSub: SdkSubProtocol?

    private var isLoadingFromDevice = false

    // the profile was saved after the device being brought up may have read it
    // (DeviceBringUp.run): the publish applies the saved one (publishDevice)
    private var isPerformanceProfileNewerThanBringUp = false

    private func withDeviceStateLoad(_ load: () -> Void) {
        let wasLoadingFromDevice = isLoadingFromDevice
        isLoadingFromDevice = true
        load()
        isLoadingFromDevice = wasLoadingFromDevice
    }
    
    @Published var selectedWindowType: WindowType = .auto {
        didSet {
            guard !isLoadingFromDevice else { return }
            
            // a mode Fixed IP does not apply in turns it off; the sdk says
            // which (CanUseFixedIp: Auto, Web and Streaming all keep it)
            if !SdkCanUseFixedIp(selectedWindowType.rawValue) && fixedIpSize != false {
                self.fixedIpSize = false
                // this will trigger propagatePerformanceProfileToDevice
                return
            }
            
            propagatePerformanceProfileToDevice()
        }
    }

    @Published var fixedIpSize: Bool = false {
        didSet {
            guard !isLoadingFromDevice else { return }
            propagatePerformanceProfileToDevice()
        }
    }
    
    @Published var allowDirect: Bool = false {
        didSet {
            guard !isLoadingFromDevice else { return }
            propagatePerformanceProfileToDevice()
        }
    }

    /// The post-quantum encryption of the profile the app connects with, for
    /// the location list. Read only: the Advanced editor's switch and
    /// turnOffPostQuantum change the sdk's saved value, and the profile built
    /// with it brings it here. The sdk's default
    /// (SdkDefaultPostQuantumEncryption: on) until the device answers, and for
    /// a device that holds no profile.
    @Published private(set) var postQuantumEncryption: Bool = SdkDefaultPostQuantumEncryption.boolValue

    /// The no post-quantum exits notice's Turn off post-quantum: the sdk's
    /// saved value, as the Advanced editor's switch changes it. The profile is
    /// built again as for each change of the advanced settings
    /// (followAdvancedProviderSettings).
    func turnOffPostQuantum() {
        writeSetting("post-quantum encryption", localState: { localState in
            try localState.setPostQuantumEncryption(false)
        })
    }

    /// The profile of the drawer's options with the advanced settings, which
    /// the sdk builds and saves to the app's storage in one step
    /// (LocalState.SaveConnectOptionsPerformanceProfile), so a change of the
    /// advanced settings made meanwhile is never saved over:
    /// always a profile, even for window type auto, so the orthogonal settings
    /// (allow direct, and the saved post-quantum encryption) persist and apply
    /// in every mode; Web and Streaming keep the fewest to the most providers,
    /// or one exit with Fixed IP. With no advanced setting chosen it is the
    /// profile the app built itself before (2 to 4, 1 with Fixed IP).
    private func savePerformanceProfile(
        localState: SdkLocalState,
        windowType: WindowType,
        isFixedSize: Bool,
        allowDirect: Bool
    ) -> SdkPerformanceProfile? {
        let sdkWindowType: String
        switch windowType {
        case .auto:
            sdkWindowType = SdkWindowTypeAuto
        case .quality:
            sdkWindowType = SdkWindowTypeQuality
        case .speed:
            sdkWindowType = SdkWindowTypeSpeed
        }
        do {
            return try localState.saveConnectOptionsPerformanceProfile(
                sdkWindowType,
                fixedIp: isFixedSize,
                allowDirect: allowDirect
            )
        } catch {
            print("error saving the performance profile: \(error)")
            return nil
        }
    }
    
    /// Propagates UI state to storage and device (one direction only). The
    /// sdk builds the profile from the space's local state and saves it there;
    /// without one there is no profile to save and no device to apply it to.
    /// The save is independent of the device: a user choice made while the app
    /// is recreating its DeviceRemote must not be discarded just because that
    /// short-lived presentation gap has no device yet.
    private func propagatePerformanceProfileToDevice() {
        guard let localState = asyncLocalState?.getLocalState(),
              let profile = savePerformanceProfile(
                localState: localState,
                windowType: selectedWindowType,
                isFixedSize: fixedIpSize,
                allowDirect: allowDirect
              ) else {
            return
        }
        isPerformanceProfileNewerThanBringUp = true
        if postQuantumEncryption != profile.postQuantumEncryption {
            postQuantumEncryption = profile.postQuantumEncryption
        }
        // saved above; the live device, when there is one, on its write queue
        guard PerformanceProfilePropagationPlan(hasLiveDevice: device != nil).applyLive else {
            return
        }
        let performanceProfile = DeviceWorkValue(value: profile)
        writeSetting("performance profile", device: { device in
            device.setPerformanceProfile(performanceProfile.value)
        })
    }
    
    /// Follows the advanced provider settings of the space's local state: the
    /// Advanced editor changes them, and the profile is built again with
    /// them and set (the sdk applies a profile equal to the device's as no
    /// change). Its listener is a signal only, on the writer's thread.
    private func followAdvancedProviderSettings() {
        advancedProviderSettingsSub?.close()
        advancedProviderSettingsSub = nil
        guard let localState = networkSpace?.getAsyncLocalState()?.getLocalState() else {
            return
        }
        advancedProviderSettingsSub = localState.add(AdvancedProviderSettingsListener { [weak self] in
            DispatchQueue.main.async {
                self?.advancedProviderSettingsChanged()
            }
        })
    }

    private func advancedProviderSettingsChanged() {
        guard !isLoadingFromDevice else {
            return
        }
        propagatePerformanceProfileToDevice()
    }

    /// Loads performance profile from device into UI (called only during init)
    private func loadPerformanceProfileFromDevice(_ device: SdkDeviceRemote) {
        applyPerformanceProfile(device.getPerformanceProfile())
    }

    /// Shows a performance profile the device answered, without writing it
    /// back (publishDevice reads it off the main actor).
    private func applyPerformanceProfile(_ performanceProfile: SdkPerformanceProfile?) {
        // Set flag to prevent didSet from triggering propagation
        let wasLoadingFromDevice = isLoadingFromDevice
        isLoadingFromDevice = true
        defer { isLoadingFromDevice = wasLoadingFromDevice }

        // no profile is the sdk's default profile: auto, direct off and
        // post-quantum on (SdkDefaultPerformanceProfile)
        if performanceProfile?.windowType == SdkWindowTypeQuality {
            self.selectedWindowType = .quality
        } else if performanceProfile?.windowType == SdkWindowTypeSpeed {
            self.selectedWindowType = .speed
        } else {
            self.selectedWindowType = .auto
        }

        self.allowDirect = performanceProfile?.allowDirect ?? false
        self.postQuantumEncryption = performanceProfile?.postQuantumEncryption ?? SdkDefaultPostQuantumEncryption.boolValue

        // the drawer's Fixed IP, as the sdk reads a profile
        self.fixedIpSize = SdkIsFixedIpPerformanceProfile(performanceProfile)
    }
    
    /**
     * The plan state, as the sdk decides it (SubscriptionProTracker): the
     * stored jwt's `pro` claim until a balance loads, then the server's
     * answer (subscriptionBalanceLoaded). The claim goes stale on an upgrade
     * and a lapse until the stored jwt renews, and a jwt refresh renews only
     * the client token: taking Pro from the claim kept an upgraded network
     * showing free, its purchase unconfirmed, and refreshing the jwt on every
     * balance poll (support inbox 8211).
     */
    @Published private(set) var isPro: Bool = false
    private func setIsPro(_ value: Bool) {
        if self.isPro != value {
            self.isPro = value
        }
    }

    /**
     * The plan cards' plan, as the sdk decides it
     * (SubscriptionProTracker.GetShownPlan): the server's answer once a
     * balance has loaded; before that Pro by the stored jwt's claim, else not
     * known yet, while the first read is on its way (.loading) and once a
     * read failed (.unreachable). Only the server says Free: a failed or
     * pending read showed Free with its Get Pro (support inbox 4074). isPro is
     * this plan being Pro.
     */
    @Published private(set) var shownPlan: ShownPlan = .loading
    private let proTracker: SdkSubscriptionProTracker? = SdkNewSubscriptionProTracker()

    /// Sets the cards' plan and, from it, isPro to the tracker's decision;
    /// called after each of the tracker's inputs. `fallback` stands in when
    /// there is no tracker.
    private func publishPlan(fallback: ShownPlan) {
        let plan = proTracker.map {
            ShownPlan.of(sdkPlan: $0.getShownPlan(), lastReadFailed: $0.getLastReadFailed())
        } ?? fallback
        if shownPlan != plan {
            shownPlan = plan
        }
        setIsPro(plan == .pro)
    }

    /**
     * A balance loaded; `serverIsPro` is whether it carries a current
     * subscription. Pro is the server's from here on. Returns whether to
     * refresh the jwt now: its claim disagrees and no refresh was asked for
     * this stored jwt yet (one per stored jwt).
     */
    func subscriptionBalanceLoaded(serverIsPro: Bool) -> Bool {
        let refreshJwt = proTracker?.balanceLoaded(serverIsPro) ?? false
        publishPlan(fallback: serverIsPro ? .pro : .free)
        return refreshJwt
    }

    /**
     * Takes a balance read that ended in an error or no result. The plan
     * stays the server's last answer; before one it stays Pro by the claim or
     * becomes .unreachable, which the plan cards show with a retry, never as
     * Free (support inbox 4074). No jwt refresh is asked for.
     */
    func subscriptionBalanceFailed() {
        _ = proTracker?.balanceFailed()
        publishPlan(fallback: shownPlan == .loading ? .unreachable : shownPlan)
    }
    
    private var closeDeviceJwtRefreshListener: (() -> Void)?
    private var closeDeviceAuthLogoutListener: (() -> Void)?
    private var closeDeviceAccountSignInRequiredListener: (() -> Void)?
    private var extenderProvideSource: ExtenderProvideSource?
    private var extenderProvideCallbackOwner: ExtenderProvideCallbackOwner?
    private var closeExtenderProvideStatusListener: (() -> Void)?
    // where the extender source's writes run: the device's write queue for a
    // device brought up off the main actor, nil (at once) for a source set up
    // on it (setupExtenderProvide)
    private var extenderProvideWriteQueue: DispatchQueue?

    private func updateAllowProvidingCell(_ allow: Bool) {
        #if os(iOS)
        let mode = allow ? SdkProvideNetworkModeAll : SdkProvideNetworkModeWiFi
        writeSetting(
            "provide network mode",
            localState: { try $0.setProvideNetworkMode(mode) },
            device: { $0.setProvideNetworkMode(mode) }
        )
        #endif
    }
    
    /// A sign-out's teardown (`device` nil), or a device followed on the main
    /// actor (tests; the startup's and the sign-in's devices are brought up
    /// off it, bringUpDevice). The device going away closes off the main
    /// actor (retireFollowedDevice).
    func setDevice(device: SdkDeviceRemote?) {
        guard device == nil || !isLoggingOut else {
            Self.closeOffMainActor(device)
            return
        }

        if self.device != device {

            retireFollowedDevice()
            self.device = device
            followDevice()

            if let device = device {
                print("set device hit: device exists: resetting vpn manager")

                withDeviceStateLoad {
                    if let provideControlMode = ProvideControlMode(rawValue: device.getProvideControlMode()) {
                        self.provideControlMode = provideControlMode
                    }

                    if let provideNetworkMode = ProvideNetworkMode(rawValue: device.getProvideNetworkMode()) {
                        self.allowProvidingCell = provideNetworkMode == .All
                    }
                }

                loadPerformanceProfileFromDevice(device)
                
                self.deviceInitialized = true
                if startupMode.allowsVPNProfileSystemAccess {
                    vpnManagerInitializationInvocationCount += 1
                    self.vpnManager = VPNManager(device: device)
                }
                #if os(macOS)
                self.vpnManager?.appProviderHost = appProviderHost
                appProviderHost?.setClient(device: device, networkSpace: networkSpace)
                #endif
            } else {
                withDeviceStateLoad {
                    self.provideControlMode = ProvideControlMode.Never
                    self.allowProvidingCell = false
                    // the kill switch and the blocker back to their defaults,
                    // both off: a sign-out wipes the settings, and the
                    // toggles showed the last account's until the next
                    // device's bring-up published its own, and for good
                    // after one that failed
                    self.routeLocal = true
                    self.blockerEnabled = false
                }
                self.deviceInitialized = false
                #if os(macOS)
                appProviderHost?.setClient(device: nil, networkSpace: nil)
                #endif
            }
            
        }
    }
    
    func clearDevice() {
        retireDeviceAuthCallbacks()
        setDevice(device: nil)
    }

    /// Stops following the device: its listeners retire and close, its vpn
    /// manager closes, and the device closes, one after another on the
    /// device's teardown queue, never on the main actor: the sdk's
    /// DeviceRemote.Close takes the device's state lock, which a connect or
    /// disconnect command still in the sdk keeps through its rpc to the
    /// extension, up to the 60 s rpc timeout, and it closes every controller
    /// still open on the device, each with an rpc of its own. The next device
    /// has queues of its own, so a call still waiting here never holds up its
    /// bring-up, writes or teardown.
    private func retireFollowedDevice() {
        let teardownQueue = deviceQueues.teardown
        cleanupDeviceListeners()
        self.vpnManager?.close(closingOn: teardownQueue)
        self.vpnManager = nil
        Self.closeOffMainActor(self.device, queue: teardownQueue)
        deviceRetirement?.retire()
        deviceRetirement = nil
        deviceQueues = DeviceQueues()
    }

    /// The device's listeners and the state they report, added and read on
    /// the main actor: setDevice's. With no device it only reads the jwt the
    /// manager shows again.
    private func followDevice() {
        setupDeviceListeners()
        updateParsedJwt()
    }

    /// Why a device's bring-up ended (bringUpDevice).
    enum DeviceBringUpEnd {
        // the manager's device now
        case published
        // the device could not be built or seeded; the manager is marked
        // initialized without one, as initDevice does
        case failed
        // retired before it was published (a logout, an accepted login,
        // another space): it closed, and nothing changed here
        case retired
    }

    /**
     * Builds the device for `clientJwt` on the device work queue, adds the
     * listeners the manager and its vpn manager follow it with and reads the
     * state they start from (DeviceBringUp), then publishes it on the main
     * actor while `admitted` still holds (publishDevice). The startup's and
     * the sign-in's devices come up this way; initDevice builds one on the
     * main actor (tests). `completion` runs on the main actor.
     */
    func bringUpDevice(
        clientJwt: String,
        activeTunnelInstanceId: SdkId? = nil,
        admitted: @escaping @MainActor () -> Bool,
        completion: @escaping @MainActor (DeviceBringUpEnd) -> Void
    ) {
        guard let (bringUp, follow) = prepareBringUp(
            clientJwt: clientJwt,
            activeTunnelInstanceId: activeTunnelInstanceId
        ) else {
            completion(.failed)
            return
        }
        // a later bring-up replaces one still in flight
        bringUpInFlight?.retire()
        bringUpInFlight = follow.retirement
        readOnDeviceWorkQueue(deviceWorkQueue, bringUp.run) { [weak self] outcome in
            if let self, self.bringUpInFlight === follow.retirement {
                self.bringUpInFlight = nil
            }
            guard let self, admitted(), !self.isLoggingOut, !follow.retirement.isRetired else {
                follow.retire()
                outcome.close()
                completion(.retired)
                return
            }
            completion(self.finishBringUp(outcome, follow: follow) ? .published : .failed)
        }
    }

    /// The bring-up of a device for `clientJwt`, with the main actor's side
    /// of it, or nil when none can start, as initDevice refuses one: while
    /// logging out, and without a space or its local state, which marks the
    /// manager initialized without a device.
    private func prepareBringUp(
        clientJwt: String,
        activeTunnelInstanceId: SdkId? = nil
    ) -> (DeviceBringUp, DeviceBringUpFollow)? {
        guard !isLoggingOut else {
            return nil
        }
        guard let networkSpace else {
            markInitializedWithoutDevice()
            return nil
        }
        guard let localState = asyncLocalState?.getLocalState() else {
            print("local state is nil")
            markInitializedWithoutDevice()
            return nil
        }
        // the bring-up reads every profile saved before this
        isPerformanceProfileNewerThanBringUp = false
        let follow = DeviceBringUpFollow(
            follow: DeviceFollow(),
            vpnFollow: startupMode.allowsVPNProfileSystemAccess ? VPNDeviceFollow() : nil,
            authOwner: DeviceAuthCallbackOwner(),
            extenderOwner: ExtenderProvideCallbackOwner(),
            queues: DeviceQueues(),
            retirement: DeviceBringUpRetirement()
        )
        let bringUp = DeviceBringUp(
            networkSpace: networkSpace,
            localState: localState,
            clientJwt: clientJwt,
            activeTunnelInstanceId: activeTunnelInstanceId,
            allowsVPNProfileSystemAccess: startupMode.allowsVPNProfileSystemAccess,
            queues: follow.queues,
            retirement: follow.retirement,
            listeners: makeDeviceListeners(follow: follow.follow, localState: localState),
            providerNetworkKeyListener: makeProviderNetworkKeyListener(follow: follow.follow),
            authListeners: makeDeviceAuthListeners(follow: follow.follow, owner: follow.authOwner),
            extenderProvideReported: makeExtenderProvideReport(follow: follow.follow, owner: follow.extenderOwner),
            vpnListeners: follow.vpnFollow?.makeListeners()
        )
        return (bringUp, follow)
    }

    /// Publishes a bring-up's device, or marks the manager initialized
    /// without one when it failed, as initDevice does. Returns whether it
    /// published.
    private func finishBringUp(_ outcome: DeviceBringUpOutcome, follow: DeviceBringUpFollow) -> Bool {
        switch outcome {
        case .failed(let reason):
            print(reason)
            follow.retire()
            markInitializedWithoutDevice()
            return false
        case .built(let built):
            publishDevice(built, follow: follow)
            return true
        }
    }

    /// bringUpDevice, awaited (the sign-in's).
    func bringUpDevice(
        clientJwt: String,
        admitted: @escaping @MainActor () -> Bool
    ) async -> DeviceBringUpEnd {
        await withCheckedContinuation { continuation in
            bringUpDevice(clientJwt: clientJwt, admitted: admitted) { end in
                continuation.resume(returning: end)
            }
        }
    }

    /// Publishes a device bringUpDevice built and followed off the main
    /// actor, as initDevice and setDevice published one, with no call on the
    /// device: its listeners were added and the state they report read off
    /// the main actor. The reports `follow` held meanwhile, newer than those
    /// reads, apply last, once everything else is published.
    private func publishDevice(_ built: DeviceBringUpResult, follow: DeviceBringUpFollow) {
        let device = built.device
        retireFollowedDevice()
        deviceQueues = follow.queues
        deviceRetirement = follow.retirement
        // the saved settings the device was seeded with, before the device
        // itself: whatever follows $device reads them
        withDeviceStateLoad {
            self.blockerEnabled = built.blockerEnabled
            // the kill switch toggle showed off after every launch, the saved
            // setting aside
            self.routeLocal = built.routeLocal
        }
        self.device = device

        // the listeners setupDeviceListeners adds, added by the bring-up
        deviceFollow = follow.follow
        deviceListenerSubs = built.listenerSubs
        providerNetworkKeySub = built.providerNetworkKeySub
        deviceAuthCallbackOwner = follow.authOwner
        deviceAuthInstanceId = built.instanceId
        closeDeviceJwtRefreshListener = built.closeAuthRefreshListener
        closeDeviceAuthLogoutListener = built.closeAuthLogoutListener
        closeDeviceAccountSignInRequiredListener = built.closeAccountSignInRequiredListener
        // the provider extender status and setting (N2, N7): its writes go
        // to the device on its write queue
        extenderProvideCallbackOwner = follow.extenderOwner
        extenderProvideSource = device
        extenderProvideWriteQueue = follow.queues.writes
        closeExtenderProvideStatusListener = built.closeExtenderProvideStatusListener
        applyExtenderProvideStatus(
            built.extenderProvide.status,
            provideExtender: built.extenderProvide.provideExtender,
            measurementsEnabled: built.extenderProvide.measurementsEnabled,
            extenderPortMapping: built.extenderProvide.extenderPortMapping
        )

        applyParsedJwt(built.parsedJwt, storedByJwt: built.storedByJwt)
        self.providePaused = built.providePaused
        self.provideEnabled = built.provideEnabled
        self.currentProvideMode = built.provideMode
        withDeviceStateLoad {
            if let provideControlMode = ProvideControlMode(rawValue: built.provideControlMode) {
                self.provideControlMode = provideControlMode
            }
            if let provideNetworkMode = ProvideNetworkMode(rawValue: built.provideNetworkMode) {
                self.allowProvidingCell = provideNetworkMode == .All
            }
        }
        if isPerformanceProfileNewerThanBringUp {
            // chosen while the device was brought up: the choice stays shown,
            // and the device takes it
            propagatePerformanceProfileToDevice()
        } else {
            applyPerformanceProfile(built.performanceProfile)
        }

        self.deviceInitialized = true
        if startupMode.allowsVPNProfileSystemAccess {
            // Populate the shared restart credential on every authenticated
            // cold launch, not only when this build observes the next JWT
            // rotation: for an upgraded installation the bootstrap has already
            // restored the running profile's exact instance into LocalState, so
            // this also closes the one-restart migration gap for a token
            // refreshed by an older build. It is the published device's own
            // client, never the shared API slot an admin login can own.
            if !built.tunnelClientJwt.isEmpty, let instanceId = built.instanceId, !instanceId.isEmpty {
                VPNManager.seedCurrentTunnelJwtIfMissing(built.tunnelClientJwt, instanceId: instanceId)
            }
            // the secrets a profile of an earlier build carries in a file
            // every local user can read, kept and taken out of it
            // (TunnelProfileSecrets.swift)
            VPNManager.removeProfileSecrets()
            if let vpnFollow = follow.vpnFollow, let vpnStarted = built.vpnStarted {
                vpnManagerInitializationInvocationCount += 1
                self.vpnManager = VPNManager(device: device, follow: vpnFollow, started: vpnStarted)
            }
        }
        #if os(macOS)
        self.vpnManager?.appProviderHost = appProviderHost
        appProviderHost?.setClient(device: device, networkSpace: networkSpace)
        #endif

        // this device's editable network name (what peers see), for the
        // discoverable line on the connect screen
        Task { [weak self] in await self?.fetchDeviceName(device) }

        // the reports held since the reads, over them
        follow.follow.publish()
    }

    @Published private(set) var deviceInitialized: Bool = false
    
    private func handleProvideExtenderUpdate(_ provideExtender: Bool) {
        // the switch exists only while the device reports the role supported,
        // and a setting the device cannot take is never written (N1)
        guard extenderProvideStatus.supported, extenderProvideSource != nil else {
            return
        }
        extenderProvideGuess = ExtenderProvideDisplay.guess(
            on: provideExtender,
            providing: provideEnabled
        )
        writeExtenderProvide { $0.writeProvideExtender(provideExtender) }
    }

    private func handleMeasurementsEnabledUpdate(_ measurementsEnabled: Bool) {
        // the switch shows beside the Extender row, so only while the device
        // reports the role supported; a setting it cannot take is never written
        guard extenderProvideStatus.supported else {
            return
        }
        writeExtenderProvide { $0.writeMeasurementsEnabled(measurementsEnabled) }
    }

    private func handleExtenderPortMappingUpdate(_ portMapping: Bool) {
        // the switch shows beside the Extender row, so only while the device
        // reports the role supported; a setting it cannot take is never written
        guard extenderProvideStatus.supported else {
            return
        }
        writeExtenderProvide { $0.writeProvideExtenderPortMapping(portMapping) }
    }

    /// A write to the extender source: on the device's write queue for a
    /// device brought up off the main actor (a DeviceRemote write is an rpc
    /// under its state lock), at once for a source set up on the main actor.
    private func writeExtenderProvide(_ write: @escaping @Sendable (ExtenderProvideSource) -> Void) {
        guard let source = extenderProvideSource else {
            return
        }
        guard let queue = extenderProvideWriteQueue else {
            write(source)
            return
        }
        let work = DeviceWorkValue(value: source)
        queue.async {
            write(work.value)
        }
    }

    /// One status from the source (N7), with the setting read beside it only
    /// while the status reports the role supported: a hidden row reads no
    /// setting, and the switch keeps its value meanwhile.
    private func applyExtenderProvideStatus(
        _ status: ExtenderProvideStatusModel,
        from source: ExtenderProvideSource
    ) {
        applyExtenderProvideStatus(
            status,
            provideExtender: status.supported ? source.readProvideExtender() : nil,
            measurementsEnabled: status.supported ? source.readMeasurementsEnabled() : nil,
            extenderPortMapping: status.supported ? source.readProvideExtenderPortMapping() : nil
        )
    }

    /// One pushed, seeded or reset provider extender status (N7). It replaces
    /// the toggle's guess, and the switch takes the setting when one was read,
    /// under the echo guard so the read is not written back.
    private func applyExtenderProvideStatus(
        _ status: ExtenderProvideStatusModel,
        provideExtender: Bool?,
        measurementsEnabled: Bool?,
        extenderPortMapping: Bool? = nil
    ) {
        if extenderProvideGuess != nil {
            extenderProvideGuess = nil
        }
        if extenderProvideStatus != status {
            extenderProvideStatus = status
        }
        if let provideExtender, self.provideExtender != provideExtender {
            withDeviceStateLoad {
                self.provideExtender = provideExtender
            }
        }
        if let measurementsEnabled, self.measurementsEnabled != measurementsEnabled {
            withDeviceStateLoad {
                self.measurementsEnabled = measurementsEnabled
            }
        }
        if let extenderPortMapping, self.extenderPortMapping != extenderPortMapping {
            withDeviceStateLoad {
                self.extenderPortMapping = extenderPortMapping
            }
        }
    }

    private func handleProvideControlModeUpdate(_ mode: ProvideControlMode) {
        if asyncLocalState?.getLocalState() == nil {
            print("[\(domain)] No local state found when updating provide control mode")
        }
        let rawValue = mode.rawValue
        writeSetting(
            "provide control mode",
            localState: { try $0.setProvideControlMode(rawValue) },
            device: { $0.setProvideControlMode(rawValue) }
        )
    }
    
    
    // The initial device name defaults to the human device name — never
    // "New device". On iOS/iPadOS it is the retail model name ("iPhone 16 Pro
    // Max"); on macOS it is the user's computer name ("Brien's MacBook Pro",
    // the System Settings > General > About > Name), falling back to the model.
    // Users can still rename their device (a separate, server-side
    // device_name); this is only the default a brand-new device registers with.
    var deviceDescription: String {
        #if os(macOS)
        let computerName = Host.current().localizedName
        if let computerName, !computerName.isEmpty {
            return computerName
        }
        return Self.deviceModelName()
        #else
        return Self.deviceModelName()
        #endif
    }

    // the retail model name (e.g. "iPhone 16 Pro Max", "MacBook Pro (16-inch,
    // Nov 2023)") resolved from the hardware identifier via the bundled
    // `DeviceModelNames` catalog; unknown/newer identifiers fall back to the
    // raw identifier, which still names the device.
    static func deviceModelName() -> String {
        let identifier = hardwareModelIdentifier()
        return DeviceModelNames.name(forIdentifier: identifier) ?? identifier
    }
    
    init(
        startupMode: AppStartupMode = HardwareNoVPNLaunchContract.current,
        automaticallyInitialize: Bool = true,
        scheduleStartupInitialization: @MainActor (DeviceManager) -> Void = { manager in
            manager.scheduleNetworkSpaceInitialization()
        },
        authCallbackDispatch: @escaping DeviceAuthCallbackDispatch = { work in
            DispatchQueue.main.async { work() }
        },
        authCallbackEffects: DeviceAuthCallbackEffects = .live,
        extenderProvideCallbackDispatch: @escaping DeviceAuthCallbackDispatch = { work in
            DispatchQueue.main.async { work() }
        },
        logoutEffects: DeviceLogoutEffects = .live,
        deviceWorkQueue: DispatchQueue = DispatchQueue(label: "network.ur.device-manager", qos: .userInitiated)
    ) {
        self.startupMode = startupMode
        self.deviceWorkQueue = deviceWorkQueue
        self.authCallbackDispatch = authCallbackDispatch
        self.authCallbackEffects = authCallbackEffects
        self.extenderProvideCallbackDispatch = extenderProvideCallbackDispatch
        self.logoutEffects = logoutEffects

        // This constructor-only opt-out permits memory tests. NetworkApp
        // supplies it only when it hosts unit tests: both production and
        // hardwareNoVPN retain normal startup.
        guard automaticallyInitialize else { return }
        let initializationScheduled = AppStartupInitializationGate.performIfAllowed(
            mode: startupMode
        ) {
            self.startupInitializationInvocationCount += 1
            scheduleStartupInitialization(self)
        }
        if !initializationScheduled {
            // Test-only startup owns a dedicated UI and must not leave
            // background handlers waiting for production initialization.
            self.deviceInitialized = true
            self.storedAuthenticationStartupState = .settled
        }
    }
    
    /**
     * used in app intents
     */
    func waitForDeviceInitialization() async {
        do {
            try await waitUntilDeviceInitialized()
        } catch {
            print("[\(domain)] Timed out waiting for device initialization: \(error)")
        }
    }
    
    var asyncLocalState: SdkAsyncLocalState? {
        return networkSpace?.getAsyncLocalState()
    }
    
    @Published private(set) var parsedJwt: SdkByJwt?

    // advanced as each read of the stored jwt starts, as each jwt is shown
    // and as the space changes: a read shows what it read only when nothing
    // newer was read or shown since it started, in this space
    // (updateParsedJwt)
    private var storedJwtRevision = 0

    /// Shows the stored jwt again: read from the local state's files on the
    /// device work queue (StoredJwtRead), shown on the main actor
    /// (applyParsedJwt). The local state reads it under its auth lock, which
    /// a write holds through its sync to disk (a jwt refresh, a sign-in, a
    /// sign-out's wipe): on the main actor the read waited for that sync. A
    /// read that a newer read, a published device's own read (publishDevice)
    /// or another space overtook shows nothing, so a sign-out's read of the
    /// wiped state never loses to one started before it. Without a local
    /// state there is nothing to read: no jwt, at once.
    private func updateParsedJwt() {
        storedJwtRevision += 1
        guard let localState = networkSpace?.getAsyncLocalState()?.getLocalState() else {
            parsedJwt = nil
            proTracker?.reset()
            // no session: no plan, and no Pro carried over from the last one
            publishPlan(fallback: .loading)
            return
        }
        let revision = storedJwtRevision
        let read = DeviceWorkValue(value: localState)
        readOnDeviceWorkQueue(deviceWorkQueue, { StoredJwtRead.read(read.value) }) { [weak self] stored in
            guard let self, self.storedJwtRevision == revision else { return }
            self.applyParsedJwt(stored.parsedJwt, storedByJwt: stored.storedByJwt)
        }
    }

    /// Shows the stored jwt, `parsedJwt` nil when it does not parse, read off
    /// the main actor by the bring-up (DeviceBringUp.run) or a read of its
    /// own (updateParsedJwt). The reads still in flight show nothing after
    /// it.
    private func applyParsedJwt(_ parsedJwt: SdkByJwt?, storedByJwt: String) {
        storedJwtRevision += 1
        self.parsedJwt = parsedJwt
        guard let parsedJwt else {
            proTracker?.reset()
            publishPlan(fallback: .loading)
            return
        }
        // the claim counts only until a balance loads: the stored jwt a
        // refresh leaves as it was never moves Pro back (isPro)
        proTracker?.setJwt(storedByJwt)
        // a claim of free is not known yet: it stays free after a
        // purchase until the stored jwt renews
        publishPlan(fallback: parsedJwt.pro ? .pro : .loading)
    }
    
    func setCanShowRatingDialog(_ value: Bool) {
        writeSetting(
            "can show rating dialog",
            localState: { try $0.setCanShowRatingDialog(value) },
            device: { $0.setCanShowRatingDialog(value) }
        )
    }

    func setCanRefer(_ value: Bool) {
        writeSetting(
            "can refer",
            localState: { try $0.setCanRefer(value) },
            device: { $0.setCanRefer(value) }
        )
    }

    func setProvideControlMode(_ value: ProvideControlMode) {
        let rawValue = value.rawValue
        writeSetting(
            "provide while disconnected",
            localState: { try $0.setProvideControlMode(rawValue) },
            device: { $0.setProvideControlMode(rawValue) }
        )
    }

    func setVpnInterfaceWhileOffline(_ value: Bool) {
        writeSetting(
            "vpn interface while offline",
            localState: { try $0.setVpnInterfaceWhileOffline(value) },
            device: { $0.setVpnInterfaceWhileOffline(value) }
        )
    }

    /// Asks the device for a fresh jwt now, off the main actor (the app's
    /// return to the foreground, NetworkApp.refreshJwtOnForeground).
    func refreshJwt() {
        guard let device else {
            return
        }
        let work = DeviceWorkValue(value: device)
        deviceQueues.writes.async {
            do {
                try work.value.refreshToken(0)
            } catch {
                print("Error refreshing JWT on foreground: \(error)")
            }
        }
    }
    
    /// "Send feedback with logs": the extension uploads while the device rpc
    /// reaches it, else this process does (FeedbackLogUpload). Either one
    /// reads the log files from disk before it returns, so this runs off the
    /// main actor. `finished` gets how the upload ended, on the main actor.
    /// The app's log gets a line of the process that took it and one of how
    /// it ended, beside the feedback's id (the uploads mask the id, as they
    /// mask every id).
    func uploadLogs(feedbackId: String, finished: @escaping @MainActor (FeedbackLogUpload.Status) -> Void = { _ in }) {
        let steps = FeedbackLogUpload.Steps.live(device: device, api: api)
        Task.detached(priority: .utility) {
            let outcome = await FeedbackLogUpload.upload(feedbackId: feedbackId, steps: steps) { status in
                SdkLogAppInfo("feedback", "feedback_id=\(feedbackId) logs=\(status.logName)")
                Task { @MainActor in
                    finished(status)
                }
            }
            print("[FeedbackLogUpload]\(outcome)")
            switch outcome {
            case .extensionProcess:
                SdkLogAppInfo("feedback", "feedback_id=\(feedbackId) logs upload taken by the extension")
            case .appProcess:
                SdkLogAppInfo("feedback", "feedback_id=\(feedbackId) logs upload taken by the app")
            case .failed(let reason):
                // its status line, logs=failed, is already written
                SdkLogAppInfo("feedback", "feedback_id=\(feedbackId) logs upload not started: \(reason)")
            }
        }
    }
    
    
    /// The quit's teardown: the device closes, the vpn profiles go, and
    /// `completion` reports the profiles. The device closes off the main
    /// actor (closeOffMainActor), so the quit's answer and its cap, which
    /// run there, never wait on it (QuitSequence).
    func closeOnQuit(completion: @escaping (Error?) -> Void) {
        retireNetworkLoginRequests()
        networkClientAuthenticationOwner = nil
        retireStoredAuthenticationStartup()
        retireDeviceAuthCallbacks()
        #if os(macOS)
        // the provider's device closes off the main actor; the lease goes with
        // its close, or with the process
        appProviderHost?.close()
        #endif
        Self.closeOffMainActor(self.device)
        
        if let vpnManager = self.vpnManager {
            vpnManager.stopVpnTunnelOnQuit(completion: completion)
        } else {
            completion(nil)
        }
    }
    
}

extension DeviceManager {
    /// Producer admission happens before auth/network/browser work starts.
    func beginNetworkLoginRequest(origin: NetworkLoginOrigin) -> NetworkLoginRequest? {
        guard networkLoginRefusal(origin: origin) == nil, let networkSpace, let api else { return nil }
        let request = NetworkLoginRequest(origin: origin, networkSpace: networkSpace, api: api, manager: self)
        pendingNetworkLoginRequest = request
        return request
    }

    /// Why a sign-in from `origin` can't start now, or nil when it can: the
    /// sign-in screens say it rather than do nothing (NetworkLoginContext).
    func networkLoginRefusal(origin: NetworkLoginOrigin) -> NetworkLoginRefusal? {
        if isLoggingOut { return .signingOut }
        if networkLoginOrigin !== origin { return .retired }
        if networkSpace == nil || api == nil { return .unavailable }
        return nil
    }

    func isCurrentNetworkLoginRequest(_ request: NetworkLoginRequest) -> Bool {
        guard !isLoggingOut, networkSpace === request.networkSpace else { return false }
        if request.accepted { return acceptedNetworkLoginRequest === request }
        return networkLoginOrigin === request.origin && pendingNetworkLoginRequest === request
    }

    private func retireNetworkLoginRequests() {
        pendingNetworkLoginRequest = nil
        acceptedNetworkLoginRequest = nil
        networkLoginOrigin = NetworkLoginOrigin()
    }

    /**
     * Keeps a sign-in to the account beside this device, which stays signed in
     * and connected (AccountSignIn). The sdk takes it for the same person in
     * the same network alone, and writes it off the main actor.
     */
    func keepAccountSignIn(
        _ login: NetworkLogin,
        request: NetworkLoginRequest,
        keep: @escaping @Sendable (SdkNetworkSpace, String) -> String = { $0.keepAccountSign(in: $1) }
    ) async -> AccountSignInEnd {
        guard isCurrentNetworkLoginRequest(request), !request.registrationStarted else { return .retired }
        request.registrationStarted = true
        let space = DeviceWorkValue(value: request.networkSpace)
        let outcome = await Task.detached(priority: .userInitiated) { keep(space.value, login.jwt) }.value
        guard isCurrentNetworkLoginRequest(request) else { return .retired }
        let end = AccountSignInEnd(outcome: outcome)
        if end == .kept {
            accountSignInNotice = nil
            updateParsedJwt()
        }
        return end
    }

    /// Consume the exact outer request once before any admin install or UI effect.
    func authenticateNetworkClient(
        _ login: NetworkLogin,
        request: NetworkLoginRequest,
        requestClient: ((SdkApi, SdkAuthNetworkClientArgs, SdkAuthNetworkClientCallbackProtocol) -> Void)? = nil,
        initializeDevice: ((String, String) -> Bool)? = nil,
        accepted: (() -> Void)? = nil
    ) async -> Result<Void, Error> {
        guard isCurrentNetworkLoginRequest(request), !request.registrationStarted else {
            return .failure(CancellationError())
        }
        request.registrationStarted = true
        return await authenticateNetworkClient(login.jwt, newNetwork: login.newNetwork, requestClient: requestClient, initializeDevice: initializeDevice, outerRequest: request, accepted: accepted)
    }
    /// Closes `device` on `queue`, never on the caller's thread: the quit's
    /// and every sign-out's and sign-in's (setDevice). The sdk's
    /// DeviceRemote.Close takes the device's state lock, which a connect
    /// command inside an rpc to the tunnel extension holds for up to the
    /// 60 s rpc timeout.
    nonisolated static func closeOffMainActor(
        _ device: SdkDeviceRemote?,
        queue: DispatchQueue = .global(qos: .userInitiated)
    ) {
        guard let device else {
            return
        }
        let close = DeviceCloseWork(device: device)
        queue.async {
            close.run()
        }
    }
}

/// A device to close, handed to another queue. Unchecked: the device is a
/// gomobile proxy that may be called from any thread.
private struct DeviceCloseWork: @unchecked Sendable {
    let device: SdkDeviceRemote

    func run() {
        device.close()
    }
}

// MARK: Off the main actor

/// A value handed to a device queue. Unchecked: sdk objects are gomobile
/// proxies callable from any thread, and nothing changes the value after the
/// hand off.
private struct DeviceWorkValue<Value>: @unchecked Sendable {
    let value: Value
}

/// The followed device's own queues. One of its calls can wait in an rpc to
/// the tunnel extension for up to the sdk's 60 s: with queues of its own it
/// never holds up the next device's.
private struct DeviceQueues: Sendable {
    // its settings writes, jwt refresh and extender reads, in the order made
    let writes = DispatchQueue(label: "network.ur.device-writes", qos: .userInitiated)
    // its listeners, then the device, closing one after another
    let teardown = DispatchQueue(label: "network.ur.device-teardown", qos: .userInitiated)
}

/// `close`, made to run on `queue` whatever thread calls it: a listener's
/// close takes the DeviceRemote's state lock (DeviceBringUp).
private func closingOn(_ queue: DispatchQueue, _ close: @escaping () -> Void) -> () -> Void {
    let work = DeviceWorkValue(value: close)
    return {
        queue.async {
            work.value()
        }
    }
}

/**
 * Whether a device's bring-up may still write the local state it was seeded
 * from: a sign-out wipes that state, and the next sign-in owns it. An
 * instance id that landed after a wipe would leave the stored sign-in neither
 * empty nor usable, and the next launch would offer a retry instead of the
 * sign-in screen; provide keys that did would be the next account's. Set on
 * the main actor and checked on the device queues: unlessRetired holds the
 * lock through its short write, so once `retire` returns nothing more lands.
 * The setters the sdk fences itself, while no one is signed in, are left to
 * it.
 */
private final class DeviceBringUpRetirement: @unchecked Sendable {
    private let stateLock = NSLock()
    private var retired = false

    func retire() {
        stateLock.lock()
        defer { stateLock.unlock() }
        retired = true
    }

    var isRetired: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return retired
    }

    /// Runs `write` unless retired; returns whether it ran.
    @discardableResult
    func unlessRetired(_ write: () throws -> Void) rethrows -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard !retired else {
            return false
        }
        try write()
        return true
    }
}

/// The network space manager and the space the app binds to, made on the
/// device work queue (DeviceManager.initializeNetworkSpace). Unchecked: the
/// sdk objects are gomobile proxies callable from any thread, and no one else
/// holds them until the main actor binds them.
private struct NetworkSpacePreparation: @unchecked Sendable {
    let storagePath: String

    struct Prepared: @unchecked Sendable {
        let networkSpaceManager: SdkNetworkSpaceManager?
        let networkSpace: SdkNetworkSpace?

        /// Closes a manager the main actor did not bind, on `queue`.
        func close(on queue: DispatchQueue) {
            queue.async {
                self.networkSpaceManager?.close()
            }
        }
    }

    func run() -> Prepared {
        // The app process keeps its own extender directory for api dials but
        // opens the shared `.extenders` store read-only, so only the tunnel
        // extension ever writes it (EXTENDER.md K5). Set before the manager is
        // built, since a space opens its store at construction.
        URnetworkSdk.SdkSetExtenderStoreReadOnly(true)
        // the sign-in token and device keys stay out of backups (SdkStorageBackup)
        let backup = SdkStorageBackup.exclude(directoryPath: storagePath)
        if 0 < backup.failedCount {
            print("[DeviceManager]storage backup exclusion: \(backup.failedCount) items not marked, \(backup.markedCount) marked")
        }
        #if os(macOS)
        // the sign-in in this folder is sealed under a key in the app's own
        // Keychain group (LocalStateKeychainSealer)
        let networkSpaceManager = URnetworkSdk.SdkNewNetworkSpaceManagerWithLocalStateSealer(
            storagePath, true, LocalStateKeychainSealer.app()
        )
        #else
        let networkSpaceManager = URnetworkSdk.SdkNewNetworkSpaceManager(storagePath)
        #endif
        // Migration of the legacy bundled key, creation of the bundled space and
        // the choice of which space to bind, in that order (see
        // `NetworkSpaceStartup`). No space object is held before this returns.
        let networkSpace = networkSpaceManager.flatMap(NetworkSpaceStartup.prepareBundledNetworkSpace)
        return Prepared(networkSpaceManager: networkSpaceManager, networkSpace: networkSpace)
    }
}

/**
 * The listener reports of one device the manager follows, delivered on the
 * main actor. Until the device is published (DeviceManager.publishDevice)
 * they are held, in order, and apply after the state read with them: the
 * bring-up reads before it adds the listeners, so every report is newer
 * than the reads. Once the device is no longer followed (a replacement, a
 * sign-out, a bring-up retired before its publish) the reports are dropped,
 * those still on their way to the main actor too.
 */
@MainActor
private final class DeviceFollow {
    private var published = false
    private var retired = false
    private var pendingReports: [() -> Void] = []

    func deliver(_ report: @escaping () -> Void) {
        guard !retired else {
            return
        }
        if published {
            report()
        } else {
            pendingReports.append(report)
        }
    }

    /// The device is published: the held reports apply, then each later one
    /// as it arrives. A report that retires the follow (a logout) drops the
    /// rest.
    func publish() {
        guard !retired, !published else {
            return
        }
        published = true
        let reports = pendingReports
        pendingReports = []
        for report in reports {
            guard !retired else {
                break
            }
            report()
        }
    }

    func retire() {
        retired = true
        pendingReports = []
    }
}

/// The main actor's side of a bring-up (DeviceManager.prepareBringUp): the
/// follows its reports wait in, the owners its auth and extender reports
/// apply under, the device's own queues, and the fence its local state writes
/// stop at.
@MainActor
private struct DeviceBringUpFollow {
    let follow: DeviceFollow
    let vpnFollow: VPNDeviceFollow?
    let authOwner: DeviceAuthCallbackOwner
    let extenderOwner: ExtenderProvideCallbackOwner
    let queues: DeviceQueues
    let retirement: DeviceBringUpRetirement

    /// A bring-up that did not publish: the reports it held are dropped, and
    /// nothing of it writes its local state any more.
    func retire() {
        retirement.retire()
        follow.retire()
        vpnFollow?.close()
    }
}

/// The listeners the manager follows a device with (DeviceManager
/// .makeDeviceListeners), made on the main actor, which their reports return
/// to, and added wherever the bring-up runs. Unchecked: sdk listener objects,
/// which the sdk calls from its own threads, unchanged after they are made.
private struct DeviceListeners: @unchecked Sendable {
    let providePaused: ProvidePausedChangeListener
    let provide: ProvideChangeListener
    let canShowRatingDialog: CanShowRatingDialogChangeListener
    let canPromptIntroFunnel: CanPromptIntroFunnelChangeListener
    let allowForeground: AllowForegroundChangeListener
    let blockerEnabled: BlockerEnabledChangeListener
    let canRefer: CanReferChangeListener
    let provideMode: ProvideModeChangeListener
    let provideNetworkMode: ProvideNetworkModeChangeListener
    let vpnInterfaceWhileOffline: VpnInterfaceWhileOfflineChangeListener
    let defaultLocation: DefaultLocationChangeListener

    /// Adds the listeners to `device`; their subs close with
    /// cleanupDeviceListeners.
    func add(to device: SdkDeviceRemote) -> [SdkSubProtocol?] {
        [
            device.add(providePaused),
            device.add(provide),
            device.add(canShowRatingDialog),
            device.add(canPromptIntroFunnel),
            device.add(allowForeground),
            device.add(blockerEnabled),
            device.add(canRefer),
            device.add(provideMode),
            device.add(provideNetworkMode),
            device.add(vpnInterfaceWhileOffline),
            device.add(defaultLocation),
        ]
    }
}

/// The auth listeners' callbacks of a device brought up off the main actor
/// (DeviceManager.makeDeviceAuthListeners), registered through the
/// DeviceAuthCallbackSource seam as setupDeviceAuthListeners registers them.
private struct DeviceAuthListeners: Sendable {
    let refreshed: @Sendable (String?) -> Void
    let loggedOut: @Sendable (String) -> Void
    let accountSignInRequired: @Sendable (String) -> Void
}

/// A provider extender status with the settings read beside it, only while
/// it reports the role supported (EXTENDER.md N7): a hidden row reads no
/// setting. Read off the main actor, by the bring-up and by its listener on
/// the device work queue. Unchecked: plain values once read.
private struct ExtenderProvideRead: @unchecked Sendable {
    let status: ExtenderProvideStatusModel
    let provideExtender: Bool?
    let measurementsEnabled: Bool?
    let extenderPortMapping: Bool?

    init(_ status: ExtenderProvideStatusModel, from source: ExtenderProvideSource) {
        self.status = status
        provideExtender = status.supported ? source.readProvideExtender() : nil
        measurementsEnabled = status.supported ? source.readMeasurementsEnabled() : nil
        extenderPortMapping = status.supported ? source.readProvideExtenderPortMapping() : nil
    }
}

/**
 * A device's bring-up off the main actor (DeviceManager.bringUpDevice), on
 * the device work queue: the device is built on its space, seeded from the
 * app's local state, given the listeners the manager and its vpn manager
 * follow it with, and the state they start from is read, all before the
 * main actor publishes it (DeviceManager.publishDevice). initDevice runs the
 * same on the main actor, for the tests.
 *
 * Every device call here takes the sdk DeviceRemote's state lock, which the
 * device's sync and every command hold through their rpc to the tunnel
 * extension, and once the rpc is up a read, a write or a listener is an rpc
 * of its own. Made on the main actor at launch, they froze it: App Store
 * Connect diagnostics (hang 6b9cb54c4e1d, 51 logs, builds 2025.5.29 to
 * 2026.3.23) show "Extended Launch Runloop Hang"s of 1 s to 7.4 s with the
 * main thread parked in the Go runtime (runtime.asmcgocall into
 * pthread_cond_wait), each build's length tracking its DeviceRemote's
 * reconnect timing.
 *
 * The order is the one initDevice and setDevice kept on the main actor: the
 * local state reads, the construction, the seeding, then the reads the
 * published state starts from and, after them, the listeners, so every
 * report is newer than the reads (DeviceFollow). The provider's
 * Network-mode key listener alone comes before the keys load, to report the
 * initial ones. Unchecked: gomobile proxies callable from any thread, and
 * listeners and callbacks that hop to the main actor themselves.
 */
private struct DeviceBringUp: @unchecked Sendable {
    let networkSpace: SdkNetworkSpace
    let localState: SdkLocalState
    let clientJwt: String
    // the running tunnel's instance, kept in the local state before the
    // device is built for it; nil when no tunnel runs
    let activeTunnelInstanceId: SdkId?
    // the tunnel's shared state, its rpc session and the vpn manager: off for
    // the hardware ui acceptance startup (AppStartupMode)
    let allowsVPNProfileSystemAccess: Bool
    let queues: DeviceQueues
    let retirement: DeviceBringUpRetirement
    let listeners: DeviceListeners
    let providerNetworkKeyListener: ProvideSecretKeysListener
    let authListeners: DeviceAuthListeners
    let extenderProvideReported: @MainActor @Sendable (ExtenderProvideRead) -> Void
    let vpnListeners: VPNDeviceFollow.Listeners?

    func run() -> DeviceBringUpOutcome {
        let routeLocal = localState.getRouteLocal()
        let blockerEnabled = localState.getBlockerEnabled()
        let canShowRatingDialog = localState.getCanShowRatingDialog()
        let canPromptIntroFunnel = localState.getCanPromptIntroFunnel()
        let allowForeground = localState.getAllowForeground()

        let provideControlModeStr = localState.getProvideControlMode()
        let provideControlMode = ProvideControlMode(rawValue: provideControlModeStr)

        let provideNetworkModeStr = localState.getProvideNetworkMode()
        let provideNetworkMode = ProvideNetworkMode(rawValue: provideNetworkModeStr)

        let provideMode = provideControlMode == ProvideControlMode.Always ? SdkProvideModePublic : localState.getProvideMode()
        let canRefer = localState.getCanRefer()
        let vpnInterfaceWhileOffline = localState.getVpnInterfaceWhileOffline()

        if let activeTunnelInstanceId {
            guard Self.restoreActiveTunnelInstanceId(
                activeTunnelInstanceId,
                localState: localState,
                retirement: retirement
            ) else {
                return .failed("[DeviceManager] stage=active-instance result=retired")
            }
        }

        var instanceId: SdkId?
        do {
            let snapshot = try localState.getAuthStateSnapshot()
            instanceId = snapshot.getInstanceId()
            if instanceId == nil {
                let newInstanceId = SdkNewId()
                instanceId = newInstanceId
                guard try retirement.unlessRetired({ try localState.setInstanceId(newInstanceId) }) else {
                    return .failed("[DeviceManager] stage=auth-observation result=retired")
                }
            }
        } catch {
            return .failed("[DeviceManager] stage=auth-observation result=failed")
        }
        // signed out, or replaced, meanwhile: no device on its credential
        guard !retirement.isRetired else {
            return .failed("[DeviceManager] stage=construction result=retired")
        }

        // the split rules into the sdk's one model before the device reads
        // them (sdk split_tunnel_migration.go): idempotent, and it never
        // changes what a rule means. Apple's rules already are the model, so
        // there is nothing to import; a failure leaves the rules as stored
        do {
            try localState.migrateSplitTunnelRules(SplitTunnelPlatform.capabilities(), legacyBypassAppIds: nil)
        } catch {
            print("[DeviceManager] split tunnel rule migration failed: \(error.localizedDescription)")
        }

        var newDeviceError: NSError?

        let newDevice = SdkNewDeviceRemoteWithDefaults(
            networkSpace,
            clientJwt,
            instanceId,
            &newDeviceError
        )

        if let error = newDeviceError {
            newDevice?.close()
            return .failed("Error occurred: \(error.localizedDescription)")
        }
        guard let device = newDevice else {
            return .failed("[DeviceManager] stage=construction result=no-device")
        }
        print("Device created successfully")

        // Shared intent is admitted only after the SDK has accepted this
        // device-owned client. Failed checked reads never queue a nil location
        // into the extension and erase its surviving destination.
        if allowsVPNProfileSystemAccess {
            TunnelIntentAdoption.adoptPending(localState: localState, device: device)
        }
        let connectLocation: SdkConnectLocation?
        let defaultLocation: SdkConnectLocation?
        do {
            connectLocation = try localState.readConnectLocation().getLocation()
            defaultLocation = try localState.readDefaultLocation().getLocation()
        } catch {
            device.close()
            return .failed("[DeviceManager] stage=destination-observation result=failed")
        }

        // the device's own client and instance: publishDevice seeds the
        // tunnel's shared restart credential with them, and its jwt
        // refreshes are saved for the instance
        let tunnelClientJwt = allowsVPNProfileSystemAccess ? device.getClientJwt() : ""
        let deviceInstanceId = device.getInstanceId()?.string()

        // point the rpc transport at the last known good session (if any) so the
        // device can connect to an already-running extension immediately, instead
        // of the default 127.0.0.1:12025 ws until the vpn is (re)started. Read on
        // the keychain queue, after the keychain calls queued before (a
        // sign-out's clear)
        if allowsVPNProfileSystemAccess,
           let rpcSession = TunnelKeychain.performAndWait({ RpcSessionStore.loadResult() }).session {
            do {
                try device.setRpcServer(rpcSession.clientPem, serverCertPem: rpcSession.serverCertPem, hostPort: rpcSession.hostPort)
            } catch {
                print("[DeviceManager]setRpcServer failed: \(error.localizedDescription)")
            }
        }

        // watch the provider's Network-mode key so the connect screen can show
        // whether this device is discoverable as a peer. Registered before the
        // load/init below so it receives the initial keys.
        let providerNetworkKeySub = device.add(providerNetworkKeyListener)

        if let providerSecretKeys = localState.getProvideSecretKeys() {
            device.loadProvideSecretKeys(providerSecretKeys)
        } else {
            // the keys the device generates are saved once, off the main actor
            let saveListener = ProvideSecretKeysSaveListener(
                localState: localState,
                queue: queues.writes,
                retirement: retirement
            )
            saveListener.sub = device.add(saveListener)
            device.initProvideSecretKeys()
        }

        // note the network extension controls listening for connectivity and provide paused
        // ignore `providePaused`
        device.setRouteLocal(routeLocal)
        device.setProvideMode(provideMode)
        device.setCanShowRatingDialog(canShowRatingDialog)
        device.setCanPromptIntroFunnel(canPromptIntroFunnel)
        device.setAllowForeground(allowForeground)
        device.setProvideControlMode(provideControlMode?.rawValue ?? ProvideControlMode.Never.rawValue)
        device.setProvideNetworkMode(provideNetworkMode?.rawValue ?? ProvideNetworkMode.WiFi.rawValue)
        device.setCanRefer(canRefer)
        device.setVpnInterfaceWhileOffline(vpnInterfaceWhileOffline)
        device.setBlockerEnabled(blockerEnabled)

        // read as the device takes it, so a change saved while the device was
        // built is in it
        if let performanceProfile = localState.getPerformanceProfile() {
            device.setPerformanceProfile(performanceProfile)
        }

        // only set the location if the current location is not already equivalent
        // this avoid resetting the connection
        if let remoteLocation = device.getConnectLocation() {
            if !remoteLocation.equals(connectLocation) {
                device.setConnectLocation(connectLocation)
            }
        } else {
            device.setConnectLocation(connectLocation)
        }

        // default location is used to persist non-connected location on app restart
        if (defaultLocation != nil) {
            device.setDefaultLocation(defaultLocation)
        }

        // transport settings: the device (in the extension) persists and
        // restores its own policy, but the app and the extension do not share
        // storage, so an edit made while the tunnel was down would be lost on
        // relaunch. The app local state mirrors every edit
        // (TransportSettingsStore.apply); seed the remote from that mirror so
        // the edit is queued and applied on the next connect. Nothing stored
        // means never edited: leave the extension's persisted/default policy.
        if let transportSettings = localState.getTransportSettings() {
            device.setTransportSettings(transportSettings)
        }
        if let providerTransportSettings = localState.getProviderTransportSettings() {
            device.setProviderTransportSettings(providerTransportSettings)
        }

        // the split rules ("block action overrides") need no seed here: the
        // sdk's DeviceRemote queues the app's saved copy itself at
        // construction and saves every whole list it learns (sdk
        // device_remote_saved_settings.go), and the split rule screens write
        // one rule at a time, so an edit made while the tunnel is down joins
        // the extension's rules instead of replacing them

        // the dns resolver settings cross the same way, mirrored by
        // DnsSettingsStore. The editor opens on whatever the device reports, so
        // without the seed a tunnel-down launch shows the blank
        // never-configured form over the resolver the extension has on disk,
        // and applying an edit from that blank base replaces it on the next
        // connect. Nothing stored means never mirrored -- leave the
        // extension's resolver alone; settings with everything turned off are
        // a real value and are seeded as one. Before the publish for the same
        // reason as the rules.
        if let dnsResolverSettings = localState.getDnsResolverSettings() {
            device.setDnsResolverSettings(dnsResolverSettings)
        }

        // the state the manager starts from, read before its listeners are
        // added: every report is newer (DeviceFollow)
        let publishedProvideControlMode = device.getProvideControlMode()
        let publishedProvideNetworkMode = device.getProvideNetworkMode()
        let publishedPerformanceProfile = device.getPerformanceProfile()
        let provideEnabled = device.getProvideEnabled()
        let providePaused = device.getProvidePaused()
        let publishedProvideMode = device.getProvideMode()
        // the provider extender status and setting (N2, N7)
        let extenderProvide = ExtenderProvideRead(device.readExtenderProvideStatus(), from: device)

        let listenerSubs = listeners.add(to: device)
        let closeAuthRefreshListener = closingOn(queues.teardown, device.observeAuthRefresh(authListeners.refreshed))
        let closeAuthLogoutListener = closingOn(queues.teardown, device.observeAuthLogout(authListeners.loggedOut))
        let closeAccountSignInRequiredListener = closingOn(
            queues.teardown,
            device.observeAccountSignInRequired(authListeners.accountSignInRequired)
        )
        // a reported status's settings are read on the device's write queue,
        // never on the main actor, which the report then goes to
        let writeQueue = queues.writes
        let extenderProvideReported = self.extenderProvideReported
        let source = DeviceWorkValue(value: device)
        let closeExtenderProvideStatusListener = closingOn(
            queues.teardown,
            device.observeExtenderProvideStatus { status in
                writeQueue.async {
                    let read = ExtenderProvideRead(status, from: source.value)
                    DispatchQueue.main.async {
                        extenderProvideReported(read)
                    }
                }
            }
        )

        // the vpn manager's reads, then its listeners (VPNDeviceFollow)
        let vpnStarted = vpnListeners.map { VPNDeviceFollow.start(device, listeners: $0) }

        // the jwt the manager shows, read from the local state's files here
        // rather than at the publish on the main actor
        let parsedJwt = try? localState.parseByJwt()
        let storedByJwt = localState.getByJwt()

        return .built(DeviceBringUpResult(
            device: device,
            routeLocal: routeLocal,
            blockerEnabled: blockerEnabled,
            tunnelClientJwt: tunnelClientJwt,
            instanceId: deviceInstanceId,
            parsedJwt: parsedJwt,
            storedByJwt: storedByJwt,
            provideControlMode: publishedProvideControlMode,
            provideNetworkMode: publishedProvideNetworkMode,
            performanceProfile: publishedPerformanceProfile,
            provideEnabled: provideEnabled,
            providePaused: providePaused,
            provideMode: publishedProvideMode,
            extenderProvide: extenderProvide,
            providerNetworkKeySub: providerNetworkKeySub,
            listenerSubs: listenerSubs,
            closeAuthRefreshListener: closeAuthRefreshListener,
            closeAuthLogoutListener: closeAuthLogoutListener,
            closeAccountSignInRequiredListener: closeAccountSignInRequiredListener,
            closeExtenderProvideStatusListener: closeExtenderProvideStatusListener,
            vpnStarted: vpnStarted,
            queues: queues
        ))
    }
}

extension DeviceBringUp {
    /// Keeps the running tunnel's instance in `localState`, so the device is
    /// built for it. The write syncs to disk: the bring-up makes it off the
    /// main actor, and only the tests' seam (initDevice) on it. Returns false
    /// when `retirement` ended the bring-up first, which then writes nothing.
    @discardableResult
    static func restoreActiveTunnelInstanceId(
        _ instanceId: SdkId,
        localState: SdkLocalState,
        retirement: DeviceBringUpRetirement? = nil
    ) -> Bool {
        do {
            if let retirement {
                guard try retirement.unlessRetired({ try localState.setInstanceId(instanceId) }) else {
                    return false
                }
            } else {
                try localState.setInstanceId(instanceId)
            }
            print("[DeviceManager]restored instance_id from active tunnel")
        } catch {
            print("[DeviceManager]failed to persist active tunnel instance_id: \(error.localizedDescription)")
        }
        return true
    }
}

/// How a bring-up ended (DeviceBringUp.run).
private enum DeviceBringUpOutcome: @unchecked Sendable {
    // why, printed when the main actor marks the manager without a device;
    // a device built by then is closed
    case failed(String)
    case built(DeviceBringUpResult)

    /// Closes what a bring-up retired before its publish built.
    func close() {
        guard case .built(let built) = self else {
            return
        }
        built.close()
    }
}

/// A device brought up off the main actor, with the state read from it and
/// the closes of the listeners added to it, which DeviceManager
/// .publishDevice publishes. Unchecked: gomobile proxies callable from any
/// thread, which no one else holds until they are published or closed.
private struct DeviceBringUpResult: @unchecked Sendable {
    let device: SdkDeviceRemote
    // the saved settings the device was seeded with, shown as they are
    let routeLocal: Bool
    let blockerEnabled: Bool
    // the device's own client and instance (DeviceBringUp.run)
    let tunnelClientJwt: String
    let instanceId: String?
    // the stored jwt, parsed and as stored, read off the main actor
    let parsedJwt: SdkByJwt?
    let storedByJwt: String
    // read before the listeners were added (DeviceFollow)
    let provideControlMode: String
    let provideNetworkMode: String
    let performanceProfile: SdkPerformanceProfile?
    let provideEnabled: Bool
    let providePaused: Bool
    let provideMode: Int
    let extenderProvide: ExtenderProvideRead
    let providerNetworkKeySub: SdkSubProtocol?
    let listenerSubs: [SdkSubProtocol?]
    // each closes its listener on the device's teardown queue, whatever calls
    // it
    let closeAuthRefreshListener: () -> Void
    let closeAuthLogoutListener: () -> Void
    let closeAccountSignInRequiredListener: () -> Void
    let closeExtenderProvideStatusListener: () -> Void
    let vpnStarted: VPNDeviceFollow.Started?
    let queues: DeviceQueues

    /// Closes the listeners, then the device, on its teardown queue: a
    /// bring-up retired before its publish.
    func close() {
        closeAuthRefreshListener()
        closeAuthLogoutListener()
        closeAccountSignInRequiredListener()
        closeExtenderProvideStatusListener()
        vpnStarted?.close(on: queues.teardown)
        closeOnDeviceWorkQueue(queues.teardown, listenerSubs + [providerNetworkKeySub])
        DeviceManager.closeOffMainActor(device, queue: queues.teardown)
    }
}

/// Saves the provider keys a new device generated to its space's local
/// state, once, then closes, on `queue`: never on the main actor, where the
/// close waits on the DeviceRemote's state lock. A retired bring-up or device
/// saves nothing (DeviceBringUpRetirement). Unchecked: `sub` is set once, right
/// after the listener is added and before the device makes its keys, and read
/// on `queue` after that.
private final class ProvideSecretKeysSaveListener: NSObject, SdkProvideSecretKeysListenerProtocol, @unchecked Sendable {
    private let localState: SdkLocalState
    private let queue: DispatchQueue
    private let retirement: DeviceBringUpRetirement
    var sub: SdkSubProtocol?

    init(localState: SdkLocalState, queue: DispatchQueue, retirement: DeviceBringUpRetirement) {
        self.localState = localState
        self.queue = queue
        self.retirement = retirement
    }

    func provideSecretKeysChanged(_ provideSecretKeysList: SdkProvideSecretKeyList?) {
        let keys = DeviceWorkValue(value: provideSecretKeysList)
        queue.async {
            _ = try? self.retirement.unlessRetired {
                try self.localState.setProvideSecretKeys(keys.value)
            }
            self.sub?.close()
            self.sub = nil
        }
    }
}

private class NetworkSpaceUpdateCallback: NSObject, URnetworkSdk.SdkNetworkSpaceUpdateProtocol {
    var c: (URnetworkSdk.SdkNetworkSpaceValues) -> Void

    init(c: @escaping (URnetworkSdk.SdkNetworkSpaceValues) -> Void) {
        self.c = c
    }

    func update(_ values: URnetworkSdk.SdkNetworkSpaceValues?) {
        if let values {
            c(values)
        }
    }
}

// MARK: Device initialized utils
extension DeviceManager {
    func waitUntilDeviceInitialized(timeout: TimeInterval = 30) async throws {
        if deviceInitialized { return }

        try await withTimeout(timeout) {
            for await initialized in self.$deviceInitialized.values {
                if initialized {
                    return
                }
            }
        }
    }
    
    func waitUntilDeviceUninitialized(timeout: TimeInterval = 30) async throws {
        if !deviceInitialized { return }

        try await withTimeout(timeout) {
            for await initialized in self.$deviceInitialized.values {
                if !initialized {
                    return
                }
            }
        }
    }
    
    private func withTimeout<T>(_ seconds: TimeInterval, operation: @escaping () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * Double(NSEC_PER_SEC)))
                throw DeviceManagerError.timeout
            }
            
            let result = try await group.next()!
            group.cancelAll()
            return result
        }
    }
    
    enum DeviceManagerError: Error {
        case timeout
    }
}

// MARK: Network space handlers
extension DeviceManager {
    private func markInitializedWithoutDevice() {
        if self.device != nil {
            self.clearDevice()
        } else {
            cleanupDeviceListeners()
            self.vpnManager?.close()
            self.vpnManager = nil
        }

        withDeviceStateLoad {
            self.provideControlMode = ProvideControlMode.Never
            self.allowProvidingCell = false
        }
        self.provideEnabled = false
        self.providePaused = false
        self.currentProvideMode = SdkProvideModeNone
        // A failed constructor during startup has not settled authentication.
        // Never emit even an intermediate completion to initialization waiters.
        self.deviceInitialized = storedAuthenticationStartupState == .settled
        self.updateParsedJwt()
    }

    /// A new login, logout or space owns authentication before any old callback.
    private func retireStoredAuthenticationStartup() {
        storedAuthenticationStartupOwner = nil
        storedAuthenticationStartupState = .settled
        // and whatever device was still being brought up for it
        bringUpInFlight?.retire()
    }

    private func failStoredAuthenticationStartup() {
        storedAuthenticationStartupOwner = nil
        storedAuthenticationStartupState = .retryableFailure
        deviceInitialized = false
    }

    /// The startup `owner` built its device (`initialized`) or failed to,
    /// unless a logout, a login or another space retired it meanwhile.
    private func finishStoredAuthenticationStartup(owner: StoredAuthenticationStartupOwner, initialized: Bool) {
        guard storedAuthenticationStartupOwner === owner else { return }
        if initialized {
            retireStoredAuthenticationStartup()
        } else {
            failStoredAuthenticationStartup()
        }
    }

    /// Retry the selected store, preparing the space again only if it was unavailable.
    func retryStoredAuthenticationStartup(
        dispatchPreparation: (@escaping @MainActor () -> Void) -> Void = { work in
            Task { @MainActor in work() }
        },
        prepareNetworkSpace: @escaping @MainActor (DeviceManager) -> Void = { $0.initializeNetworkSpace() }
    ) {
        guard storedAuthenticationStartupState == .retryableFailure else { return }
        storedAuthenticationStartupState = .loading
        if networkSpace == nil {
            scheduleNetworkSpaceInitialization(dispatch: dispatchPreparation, prepare: prepareNetworkSpace)
        } else {
            initializeStoredAuthentication()
        }
    }

    /// Own preparation before enqueueing it; a logout also retires work not yet started.
    func scheduleNetworkSpaceInitialization(
        dispatch: (@escaping @MainActor () -> Void) -> Void = { work in
            Task { @MainActor in work() }
        },
        prepare: @escaping @MainActor (DeviceManager) -> Void = { $0.initializeNetworkSpace() }
    ) {
        guard !isLoggingOut else { return }
        let owner = StoredAuthenticationStartupOwner()
        storedAuthenticationStartupOwner = owner
        storedAuthenticationStartupState = .loading
        deviceInitialized = false
        dispatch { [weak self] in
            guard let self, self.storedAuthenticationStartupOwner === owner,
                  !owner.completed else { return }
            owner.completed = true
            prepare(self)
        }
    }

    /// A store read without a client credential permits sign-in; unavailable storage preserves the session.
    /// Only bootstrap and construction are replaceable so tests can avoid native profiles/RPC.
    ///
    /// The stored authentication is read from the local state's files on the
    /// device work queue (StoredAuthenticationRead): the local state reads it
    /// under its auth lock, which a write holds through its sync to disk, and
    /// on the main actor the read waited for that sync at every launch. The
    /// startup decides on what it read on the main actor, and only while it
    /// still owns the sign-in in its space: a logout, an accepted login,
    /// another space or a newer startup retires it meanwhile, as they retired
    /// it before the read left the main actor. The startup stays loading
    /// until then.
    func initializeStoredAuthentication(
        loadActiveInstanceId: ((@escaping (String?) -> Void) -> Void)? = nil,
        initializeDevice: ((String, String) -> Bool)? = nil
    ) {
        guard !isLoggingOut else { return }
        let owner = StoredAuthenticationStartupOwner()
        storedAuthenticationStartupOwner = owner
        storedAuthenticationStartupState = .loading
        deviceInitialized = false
        guard let networkSpace, let localState = asyncLocalState?.getLocalState() else {
            failStoredAuthenticationStartup()
            return
        }

        let read = DeviceWorkValue(value: localState)
        readOnDeviceWorkQueue(deviceWorkQueue, { StoredAuthenticationRead.read(read.value) }) { [weak self] stored in
            guard let self, self.storedAuthenticationStartupOwner === owner,
                  self.networkSpace === networkSpace, !self.isLoggingOut else { return }
            switch stored {
            case .unavailable:
                // the saved session is kept, and the startup can be retried
                self.failStoredAuthenticationStartup()
            case .signIn:
                self.retireStoredAuthenticationStartup()
                self.markInitializedWithoutDevice()
            case .client(let clientJwt):
                self.initDeviceFromStoredAuthentication(
                    clientJwt: clientJwt,
                    deviceSpec: self.getDeviceSpecs(),
                    owner: owner,
                    networkSpace: networkSpace,
                    loadActiveInstanceId: loadActiveInstanceId,
                    initializeDevice: initializeDevice
                )
            }
        }
    }

    /// Opens the network space manager and prepares the bundled space on the
    /// device work queue (NetworkSpacePreparation), then binds them on the
    /// main actor and reads the stored authentication on the device work
    /// queue again (initializeStoredAuthentication). The manager's
    /// construction reads every space from storage and starts its api, and
    /// updating the bundled space closes the space it replaces, which joins
    /// that space's api workers and local state writes: on the main actor
    /// this was the first wait of every launch. A startup retired meanwhile
    /// (a quit, a logout, an accepted login or another space) binds nothing,
    /// as when it was retired before this ran, and the prepared manager
    /// closes on the queue.
    private func initializeNetworkSpace() {
        let owner = storedAuthenticationStartupOwner
        let documentsPath = FileManager.default.urls(for: .documentDirectory,
                                                   in: .userDomainMask)[0]
        let preparation = NetworkSpacePreparation(storagePath: documentsPath.path())
        let deviceWorkQueue = self.deviceWorkQueue
        readOnDeviceWorkQueue(deviceWorkQueue, preparation.run) { [weak self] prepared in
            guard let self, owner != nil, self.storedAuthenticationStartupOwner === owner,
                  !self.isLoggingOut else {
                prepared.close(on: deviceWorkQueue)
                return
            }
            self.networkSpaceManager = prepared.networkSpaceManager
            self.setActiveNetworkSpace(prepared.networkSpace)
            self.initializeStoredAuthentication()
        }
        
    }
    
}

// MARK: Network server selection
@MainActor
extension DeviceManager {

    // All accepted network-space assignments share the callback-retirement
    // boundary, including an unavailable space during initialization.
    func setActiveNetworkSpace(_ networkSpace: SdkNetworkSpace?) {
        self.networkSpace = networkSpace
    }

    var activeHostName: String {
        networkSpace?.getHostName() ?? NetworkConfig.officialHostName
    }

    var activeApiUrl: String {
        networkSpace?.getApiUrl() ?? ""
    }

    var activePlatformUrl: String {
        networkSpace?.getPlatformUrl() ?? ""
    }

    var configuredApiUrl: String {
        networkSpace?.getConfiguredApiUrl() ?? ""
    }

    var configuredPlatformUrl: String {
        networkSpace?.getConfiguredPlatformUrl() ?? ""
    }

    /// Switches the active network space to `hostName`, deriving api/connect
    /// urls unless explicit overrides are given. Mirrors Android's
    /// `NetworkServerSelector`/`updateNetworkSpace` flow - both platforms
    /// share the same underlying Go `NetworkSpaceManager`.
    func applyNetworkSpace(
        hostName: String,
        apiUrl: String,
        connectUrl: String
    ) -> Bool {
        guard let networkSpaceManager else {
            return false
        }

        let isOfficial = hostName == NetworkConfig.officialHostName
        let hasExplicitUrls = !apiUrl.isEmpty || !connectUrl.isEmpty
        let key = URnetworkSdk.SdkNewNetworkSpaceKey(hostName, NetworkConfig.officialEnvName)

        let updated = networkSpaceManager.updateNetworkSpace(key, callback: NetworkSpaceUpdateCallback(
            c: { values in
                values.envSecret = NetworkConfig.envSecret
                values.bundled = isOfficial && !hasExplicitUrls
                values.netExposeServerIps = NetworkConfig.netExposeServerIps
                values.netExposeServerHostNames = NetworkConfig.netExposeServerHostNames
                values.linkHostName = isOfficial ? NetworkConfig.officialLinkHostName : hostName
                values.migrationHostName = ""
                values.store = NetworkConfig.store
                values.wallet = NetworkConfig.wallet
                values.ssoGoogle = NetworkConfig.ssoGoogle
                values.apiUrl = apiUrl
                values.platformUrl = connectUrl
            }
        ))

        guard let updated else {
            return false
        }

        networkSpaceManager.setActiveNetworkSpace(updated)
        setActiveNetworkSpace(updated)
        return true
    }
}

// MARK: Device handlers
@MainActor
extension DeviceManager {
    private func initDeviceFromStoredAuthentication(
        clientJwt: String,
        deviceSpec: String,
        owner: StoredAuthenticationStartupOwner,
        networkSpace: SdkNetworkSpace,
        loadActiveInstanceId: ((@escaping (String?) -> Void) -> Void)?,
        initializeDevice: ((String, String) -> Bool)?
    ) {
        let finishInitialization = { [weak self] (activeInstanceId: String?) in
            guard let self, self.storedAuthenticationStartupOwner === owner,
                  self.networkSpace === networkSpace, !owner.completed else { return }
            owner.completed = true

            // the running tunnel's instance, kept in the local state before
            // the device is built: a write that syncs to disk, so made with
            // the bring-up off the main actor (DeviceBringUp.run)
            var activeTunnelInstanceId: SdkId?
            if let activeInstanceId {
                var parseError: NSError?
                let parsedInstanceId = SdkParseId(activeInstanceId, &parseError)
                if let parsedInstanceId, parseError == nil {
                    activeTunnelInstanceId = parsedInstanceId
                } else {
                    print("[DeviceManager]active tunnel has invalid instance_id: \(parseError?.localizedDescription ?? "unknown parse error")")
                }
            }

            guard let initializeDevice else {
                // built and followed off the main actor, and published only
                // while this startup still owns authentication in this space
                self.bringUpDevice(
                    clientJwt: clientJwt,
                    activeTunnelInstanceId: activeTunnelInstanceId,
                    admitted: { [weak self] in
                        guard let self else { return false }
                        return self.storedAuthenticationStartupOwner === owner
                            && self.networkSpace === networkSpace
                    }
                ) { [weak self] end in
                    guard end != .retired else { return }
                    self?.finishStoredAuthenticationStartup(owner: owner, initialized: end == .published)
                }
                return
            }
            // the tests' seam builds its device on the main actor, and keeps
            // the instance there too
            if let activeTunnelInstanceId,
               let localState = self.asyncLocalState?.getLocalState() {
                DeviceBringUp.restoreActiveTunnelInstanceId(activeTunnelInstanceId, localState: localState)
            }
            let initialized = initializeDevice(clientJwt, deviceSpec)
            self.finishStoredAuthenticationStartup(owner: owner, initialized: initialized)
        }

        if let loadActiveInstanceId {
            loadActiveInstanceId(finishInitialization)
            return
        }

        // Hardware UI acceptance exercises normal API/authentication startup,
        // but never consults an installed profile or the tunnel RPC bootstrap.
        guard startupMode.allowsVPNProfileSystemAccess else {
            finishInitialization(nil)
            return
        }

        var networkSpaceError: NSError?
        let networkSpaceJson = networkSpace.toJson(&networkSpaceError)
        guard networkSpaceError == nil, !networkSpaceJson.isEmpty else {
            finishInitialization(nil)
            return
        }

        // the last rpc session, which a running tunnel would serve: read on
        // the keychain queue (TunnelKeychain), and looked for only while this
        // startup still owns the sign-in in its space, as finishInitialization
        // requires
        TunnelKeychain.perform({ RpcSessionStore.loadResult() }) { [weak self] rpcLoadResult in
            guard let self, self.storedAuthenticationStartupOwner === owner,
                  self.networkSpace === networkSpace, !owner.completed else { return }
            guard let rpcSession = rpcLoadResult.session else {
                switch rpcLoadResult {
                case .corrupt(let reason):
                    print("[DeviceManager]RPC session is corrupt: \(reason)")
                case .unavailable(let reason):
                    print("[DeviceManager]RPC session storage unavailable: \(reason)")
                case .missing, .pending, .confirmed:
                    break
                }
                finishInitialization(nil)
                return
            }

            VPNManager.loadActiveTunnelBootstrapInstanceId(
                networkSpaceJson: networkSpaceJson,
                rpcSession: rpcSession,
                completion: finishInitialization
            )
        }
    }
    
    /// Builds, follows and publishes the device for `clientJwt` on the main
    /// actor, as bringUpDevice does off it: the startup's and the sign-in's
    /// devices come up with bringUpDevice, and this stays for the tests that
    /// drive a bring-up in one turn. Returns whether it published.
    func initDevice(
        clientJwt: String,
        deviceSpec: String
    ) -> Bool {
        guard let (bringUp, follow) = prepareBringUp(clientJwt: clientJwt) else {
            return false
        }
        return finishBringUp(bringUp.run(), follow: follow)
    }
    
    
    private func getAppVersion() -> String? {
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            print("App version: \(version)")
            return version
        }
        
        return nil
    }
    
    /// The device's listeners and the state they report, added and read on
    /// the main actor (followDevice). bringUpDevice adds and reads the same
    /// off the main actor.
    private func setupDeviceListeners() {
        guard let device = self.device else {
            return
        }

        print("setup device listeners")

        self.cleanupDeviceListeners()

        let follow = DeviceFollow()
        deviceFollow = follow
        deviceListenerSubs = makeDeviceListeners(
            follow: follow,
            localState: asyncLocalState?.getLocalState()
        ).add(to: device)
        // the reads below run in this turn, before any report reaches the
        // main actor: the reports apply as they arrive
        follow.publish()

        // the provider extender status and setting (N2, N7), beside the
        // provide listeners: the listener, then the seed
        setupExtenderProvide(source: device)

        setupDeviceAuthListeners(source: device)

        self.provideEnabled = device.getProvideEnabled()
        self.providePaused = device.getProvidePaused()
        self.currentProvideMode = device.getProvideMode()
    }

    /// The listeners the manager follows a device with. Their reports reach
    /// the main actor through `follow` (DeviceFollow); the settings they
    /// mirror are written to `localState`, the device's space's, on the sdk's
    /// thread.
    private func makeDeviceListeners(follow: DeviceFollow, localState: SdkLocalState?) -> DeviceListeners {
        DeviceListeners(
            providePaused: ProvidePausedChangeListener { [weak self] providePaused in
                DispatchQueue.main.async {
                    follow.deliver { [weak self] in
                        guard let self, self.providePaused != providePaused else { return }
                        self.providePaused = providePaused
                    }
                }
            },
            provide: ProvideChangeListener { [weak self] provideEnabled in
                DispatchQueue.main.async {
                    follow.deliver { [weak self] in
                        guard let self, self.provideEnabled != provideEnabled else { return }
                        self.provideEnabled = provideEnabled
                    }
                }
            },
            canShowRatingDialog: CanShowRatingDialogChangeListener { canShowRatingDialog in
                try? localState?.setCanShowRatingDialog(canShowRatingDialog)
            },
            canPromptIntroFunnel: CanPromptIntroFunnelChangeListener { canPromptIntroFunnel in
                try? localState?.setCanPromptIntroFunnel(canPromptIntroFunnel)
            },
            allowForeground: AllowForegroundChangeListener { allowForeground in
                try? localState?.setAllowForeground(allowForeground)
            },
            blockerEnabled: BlockerEnabledChangeListener { [weak self] blockerEnabled in
                DispatchQueue.main.async {
                    follow.deliver { [weak self] in
                        guard let self, self.blockerEnabled != blockerEnabled else { return }
                        self.withDeviceStateLoad {
                            self.blockerEnabled = blockerEnabled
                        }
                    }
                }
            },
            canRefer: CanReferChangeListener { canRefer in
                try? localState?.setCanRefer(canRefer)
            },
            provideMode: ProvideModeChangeListener { [weak self] provideMode in
                try? localState?.setProvideMode(provideMode)
                DispatchQueue.main.async {
                    follow.deliver { [weak self] in
                        guard let self, self.currentProvideMode != provideMode else { return }
                        self.currentProvideMode = provideMode
                    }
                }
            },
            provideNetworkMode: ProvideNetworkModeChangeListener { provideNetworkMode in
                guard let provideNetworkMode else {
                    return
                }
                try? localState?.setProvideNetworkMode(provideNetworkMode)
            },
            vpnInterfaceWhileOffline: VpnInterfaceWhileOfflineChangeListener { vpnInterfaceWhileOffline in
                try? localState?.setVpnInterfaceWhileOffline(vpnInterfaceWhileOffline)
            },
            defaultLocation: DefaultLocationChangeListener { location in
                try? localState?.setDefaultLocation(location)
            }
        )
    }

    /// The provider's Network-mode key listener: whether this device can be
    /// found as a peer (the connect screen's discoverable line). Added before
    /// the device loads its keys, so it reports the initial ones too.
    private func makeProviderNetworkKeyListener(follow: DeviceFollow) -> ProvideSecretKeysListener {
        // the listener class calls this on the main actor
        ProvideSecretKeysListener { [weak self] provideSecretKeysList in
            let hasNetworkKey = DeviceManager.provideSecretKeysContainNetwork(provideSecretKeysList)
            follow.deliver { [weak self] in
                self?.providerHasNetworkKey = hasNetworkKey
            }
        }
    }

    /// The auth listeners' callbacks of a device brought up off the main
    /// actor: setupDeviceAuthListeners's, delivered through `follow`, and
    /// applied only while `owner` is the manager's.
    private func makeDeviceAuthListeners(follow: DeviceFollow, owner: DeviceAuthCallbackOwner) -> DeviceAuthListeners {
        let dispatch = authCallbackDispatch
        return DeviceAuthListeners(
            refreshed: { [weak self] jwt in
                dispatch { [weak self] in
                    follow.deliver { [weak self] in
                        guard let self, self.deviceAuthCallbackOwner === owner else { return }
                        self.deliverAuthRefresh(jwt: jwt, instanceId: self.deviceAuthInstanceId)
                    }
                }
            },
            loggedOut: { [weak self] cause in
                dispatch { [weak self] in
                    follow.deliver { [weak self] in
                        guard let self, self.deviceAuthCallbackOwner === owner else { return }
                        self.deliverAuthLogout(cause: cause)
                    }
                }
            },
            accountSignInRequired: { [weak self] cause in
                dispatch { [weak self] in
                    follow.deliver { [weak self] in
                        guard let self, self.deviceAuthCallbackOwner === owner else { return }
                        self.deliverAccountSignInRequired(cause: cause)
                    }
                }
            }
        )
    }

    /// The provider extender status reports of a device brought up off the
    /// main actor, with the settings the bring-up's listener read beside them
    /// on the device work queue: setupExtenderProvide's, delivered through
    /// `follow`, and applied only while `owner` is the manager's.
    private func makeExtenderProvideReport(
        follow: DeviceFollow,
        owner: ExtenderProvideCallbackOwner
    ) -> @MainActor @Sendable (ExtenderProvideRead) -> Void {
        return { [weak self] read in
            follow.deliver { [weak self] in
                guard let self, self.extenderProvideCallbackOwner === owner else { return }
                self.applyExtenderProvideStatus(
                    read.status,
                    provideExtender: read.provideExtender,
                    measurementsEnabled: read.measurementsEnabled,
                    extenderPortMapping: read.extenderPortMapping
                )
            }
        }
    }

    // Registration and delivery are separate boundaries: removing an SDK
    // listener cannot recall work already queued on the main actor.
    func setupDeviceAuthListeners(source: DeviceAuthCallbackSource) {
        cleanupDeviceAuthListeners()
        let owner = DeviceAuthCallbackOwner()
        deviceAuthCallbackOwner = owner
        let instanceId = source.authCallbackInstanceId()
        let dispatch = authCallbackDispatch

        closeDeviceJwtRefreshListener = source.observeAuthRefresh { [weak self] jwt in
            dispatch { [weak self] in
                guard let self, self.deviceAuthCallbackOwner === owner else { return }
                self.deliverAuthRefresh(jwt: jwt, instanceId: instanceId)
            }
        }
        closeDeviceAuthLogoutListener = source.observeAuthLogout { [weak self] cause in
            dispatch { [weak self] in
                guard let self, self.deviceAuthCallbackOwner === owner else { return }
                self.deliverAuthLogout(cause: cause)
            }
        }
        closeDeviceAccountSignInRequiredListener = source.observeAccountSignInRequired { [weak self] cause in
            dispatch { [weak self] in
                guard let self, self.deviceAuthCallbackOwner === owner else { return }
                self.deliverAccountSignInRequired(cause: cause)
            }
        }
    }

    /// The device refreshed its jwt.
    private func deliverAuthRefresh(jwt: String?, instanceId: String?) {
        updateParsedJwt()
        #if os(macOS)
        // the provider's next start picks the newer credential; the
        // same client keeps running
        appProviderHost?.setClient(device: device, networkSpace: networkSpace)
        #endif
        guard startupMode.allowsVPNProfileSystemAccess else { return }
        guard let jwt, !jwt.isEmpty,
              let instanceId, !instanceId.isEmpty else { return }
        authCallbackEffects.persistRefresh(jwt, instanceId)
    }

    /// The device's sign-in ended, for `cause`.
    private func deliverAuthLogout(cause: String) {
        retireDeviceAuthCallbacks()
        // the sign-in screen says why, when the server said so
        signedOutNotice = SignedOutNotice(authLogoutCause: cause)
        authCallbackEffects.logout(self)
    }

    /// Only the account's credential is gone, for `cause`: the device stays
    /// signed in and connected, and the main screens say so.
    private func deliverAccountSignInRequired(cause: String) {
        accountSignInNotice = AccountSignInNotice(accountSignInRequiredCause: cause)
    }

    // An accepted explicit login owns auth before its replacement remote is
    // ready. A pending request or failed write must leave serving auth alone.
    @discardableResult
    func acceptNetworkLogin(_ commitAdmin: () throws -> Void) rethrows -> Bool {
        guard !isLoggingOut else { return false }
        try commitAdmin()
        retireNetworkLoginRequests()
        networkClientAuthenticationOwner = nil
        retireStoredAuthenticationStartup()
        retireDeviceAuthCallbacks()
        // a notice belongs to the signed-out stretch this login ends
        signedOutNotice = nil
        // and the account's sign-in the login replaces
        accountSignInNotice = nil
        return true
    }

    /// The sign-in screen showed the notice and the user dismissed it.
    func dismissSignedOutNotice() {
        signedOutNotice = nil
    }

    /// Whether the code that signs the person in ended the password from their
    /// sign-up (CreateNetworkVerifyView), or false once they dismissed what the
    /// main screens say of it.
    func setSignUpPasswordRetired(_ retired: Bool) {
        signUpPasswordRetired = retired
    }

    /// The main screens showed the account's sign-in notice and the user
    /// dismissed it. The SDK keeps the notice in the device's local state and
    /// reports it again after a restart until this ends it there
    /// (Api.DismissAccountSignInNotice), its storage write off the main actor.
    func dismissAccountSignInNotice() {
        accountSignInNotice = nil
        guard let api else { return }
        Task.detached(priority: .utility) {
            api.dismissAccountSignInNotice()
        }
    }

    func retireDeviceAuthCallbacks() {
        deviceAuthCallbackOwner = nil
    }

    // The provider extender status and setting of one device (EXTENDER.md
    // N7): the listener, then the seed, since the listener reports only
    // changes. As for the auth callbacks, registration and delivery are
    // separate boundaries: a status still queued from a replaced source is
    // dropped.
    func setupExtenderProvide(source: ExtenderProvideSource) {
        resetExtenderProvide()
        let owner = ExtenderProvideCallbackOwner()
        extenderProvideCallbackOwner = owner
        extenderProvideSource = source
        let dispatch = extenderProvideCallbackDispatch
        closeExtenderProvideStatusListener = source.observeExtenderProvideStatus { [weak self] status in
            dispatch { [weak self] in
                guard let self, self.extenderProvideCallbackOwner === owner,
                      let source = self.extenderProvideSource else { return }
                self.applyExtenderProvideStatus(status, from: source)
            }
        }
        applyExtenderProvideStatus(source.readExtenderProvideStatus(), from: source)
    }

    // The status and the setting reset with the device (N7) under the echo
    // guard, so nothing is written, and a toggle afterwards reaches no device.
    func resetExtenderProvide() {
        extenderProvideCallbackOwner = nil
        closeExtenderProvideStatusListener?()
        closeExtenderProvideStatusListener = nil
        extenderProvideSource = nil
        extenderProvideWriteQueue = nil
        applyExtenderProvideStatus(
            .unsupported,
            provideExtender: true,
            measurementsEnabled: true,
            extenderPortMapping: false
        )
    }

    private func cleanupDeviceAuthListeners() {
        retireDeviceAuthCallbacks()
        closeDeviceJwtRefreshListener?()
        closeDeviceJwtRefreshListener = nil
        closeDeviceAuthLogoutListener?()
        closeDeviceAuthLogoutListener = nil
        closeDeviceAccountSignInRequiredListener?()
        closeDeviceAccountSignInRequiredListener = nil
    }

    private func cleanupDeviceListeners() {
        cleanupDeviceAuthListeners()
        // the reports still on their way are the old device's
        deviceFollow?.retire()
        deviceFollow = nil
        deviceAuthInstanceId = nil
        // a DeviceRemote sub's close takes the device's state lock, which a
        // command holds through its rpc to the extension: they close on the
        // device's teardown queue
        closeOnDeviceWorkQueue(deviceQueues.teardown, deviceListenerSubs + [providerNetworkKeySub])
        deviceListenerSubs = []
        providerNetworkKeySub = nil
        providerHasNetworkKey = false
        deviceName = ""
        currentProvideMode = SdkProvideModeNone

        // the extender status and setting reset with the device (N7)
        resetExtenderProvide()
    }

    private static func provideSecretKeysContainNetwork(_ list: SdkProvideSecretKeyList?) -> Bool {
        guard let list = list else { return false }
        for i in 0..<list.len() {
            if let key = list.get(i), key.provideMode == SdkProvideModeNetwork {
                return true
            }
        }
        return false
    }

    private func fetchDeviceName(_ device: SdkDeviceRemote) async {
        guard let clientId = device.getClientId(), let api = self.api else { return }
        do {
            // self.api is the raw SdkApi, whose generated call is callback-based
            let result: SdkNetworkClientsResult = try await withCheckedThrowingContinuation { continuation in
                let callback = FetchNetworkClientsCallback { result, err in
                    if let err = err {
                        continuation.resume(throwing: err)
                        return
                    }
                    guard let result = result else {
                        continuation.resume(throwing: NSError(
                            domain: "DeviceManager",
                            code: 0,
                            userInfo: [NSLocalizedDescriptionKey: "empty network clients result"]
                        ))
                        return
                    }
                    continuation.resume(returning: result)
                }
                api.getNetworkClients(callback)
            }
            guard let clients = result.clients else { return }
            for i in 0..<clients.len() {
                guard let info = clients.get(i) else { continue }
                if info.clientId?.idStr == clientId.idStr {
                    self.deviceName = !info.deviceName.isEmpty ? info.deviceName : info.deviceDescription
                    break
                }
            }
        } catch {
            print("[\(domain)] Error fetching device name: \(error)")
        }
    }

}

private class FetchNetworkClientsCallback: SdkCallback<
    SdkNetworkClientsResult, SdkGetNetworkClientsCallbackProtocol
>, SdkGetNetworkClientsCallbackProtocol
{
    func result(_ result: SdkNetworkClientsResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

private class AuthNetworkClientCallback: SdkCallback<SdkAuthNetworkClientResult, SdkAuthNetworkClientCallbackProtocol>, SdkAuthNetworkClientCallbackProtocol {
    // Native deliveries are admitted once on the same queue that resumes the task.
    private var completed = false

    func result(_ result: SdkAuthNetworkClientResult?, err: Error?) {
        
        DispatchQueue.main.async {
            guard !self.completed else { return }
            self.completed = true
            self.handleResult(result, err: err)
        }
    }
}

/// A sign-in the server refused for the network's client limit: no client was
/// created. Its description says what to do, upgrade on a free plan or free a
/// slot on Pro (ClientLimitNotice), instead of the generic sign-in error.
struct NetworkClientLimitError: LocalizedError {
    let offersUpgrade: Bool

    var errorDescription: String? {
        ClientLimitNotice.body(offersUpgrade: offersUpgrade)
    }
}

// MARK: login/logout
@MainActor
extension DeviceManager {
    
    /**
     * Signs the network in. The post-login onboarding flow is for a network
     * that was just created (`newNetwork`), never for an existing account
     * signing in: the SDK reads a missing flag as "may prompt", so the flag is
     * written explicitly on every login, before the device reads it.
     */
    func authenticateNetworkClient(
        _ jwt: String,
        newNetwork: Bool = false,
        requestClient: ((SdkApi, SdkAuthNetworkClientArgs, SdkAuthNetworkClientCallbackProtocol) -> Void)? = nil,
        initializeDevice: ((String, String) -> Bool)? = nil,
        outerRequest: NetworkLoginRequest? = nil,
        accepted: (() -> Void)? = nil
    ) async -> Result<Void, Error> {
        guard !isLoggingOut else { return .failure(CancellationError()) }
        if let outerRequest, !isCurrentNetworkLoginRequest(outerRequest) { return .failure(CancellationError()) }
        guard let networkSpace, let localState = asyncLocalState?.getLocalState(), let api else {
            return .failure(NSError(domain: domain, code: 0, userInfo: [NSLocalizedDescriptionKey: "login: state is unavailable"]))
        }

        let owner = NetworkClientAuthenticationOwner(networkSpace: networkSpace, localState: localState, api: api)
        // the sign-in page shows no other network's new recovery phrase from
        // here on, whatever of this sign-in still fails
        SeedphraseChanges.shared.signedIn(byJwt: jwt)
        do {
            guard try acceptNetworkLogin({ try localState.setByJwt(jwt) }) else {
                return .failure(CancellationError())
            }
            networkClientAuthenticationOwner = owner
            if let outerRequest {
                outerRequest.accepted = true
                acceptedNetworkLoginRequest = outerRequest
            }
            try localState.setCanPromptIntroFunnel(newNetwork)
        } catch {
            return .failure(error)
        }
        api.setByJwt(jwt)
        accepted?()

        // the client the server created, until this sign-in commits it
        var createdClientId: SdkId?
        do {
            let deviceSpecs = getDeviceSpecs()
            let (clientJwt, clientId, isAdminRefused): (String, SdkId?, Bool) = try await withCheckedThrowingContinuation { continuation in
                let authArgs = SdkAuthNetworkClientArgs()
                authArgs.adminRefused = Self.mintsAdminRefused
                authArgs.deviceDescription = deviceDescription
                authArgs.deviceSpec = deviceSpecs
                Self.applyClientContext(to: authArgs)
                let callback = AuthNetworkClientCallback { result, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let resultError = result?.error {
                        // the sdk decides what a client limit refusal offers
                        // (ClientLimitStatus.prompt). The account's cap of
                        // active sessions is not one: neither an upgrade nor
                        // a device removal frees a session, so it has its own
                        // words. Every other refusal keeps the server's message
                        switch resultError.clientLimitPrompt {
                        case SdkClientLimitPromptUpgrade, SdkClientLimitPromptRemoveClient:
                            continuation.resume(throwing: NetworkClientLimitError(
                                offersUpgrade: resultError.clientLimitPrompt == SdkClientLimitPromptUpgrade
                            ))
                        default:
                            if resultError.code == SdkSessionErrorCodeLimitReached {
                                continuation.resume(throwing: SessionLimitReachedError())
                            } else {
                                continuation.resume(throwing: NSError(domain: "DeviceManager", code: -1, userInfo: [NSLocalizedDescriptionKey: resultError.message]))
                            }
                        }
                    } else if let clientJwt = result?.byClientJwt, !clientJwt.isEmpty {
                        continuation.resume(returning: (clientJwt, result?.clientId, result?.adminRefused == true))
                    } else {
                        continuation.resume(throwing: NSError(domain: "DeviceManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Auth network client returned no client JWT"]))
                    }
                }
                if let requestClient {
                    requestClient(api, authArgs, callback)
                } else {
                    api.authNetworkClient(authArgs, callback: callback)
                }
            }
            createdClientId = clientId

            guard ownsNetworkClientAuthentication(owner) else { throw CancellationError() }
            guard isAdminRefused || !Self.mintsAdminRefused else {
                throw NSError(domain: domain, code: -1, userInfo: [NSLocalizedDescriptionKey: "Auth network client returned a client that can administer the network"])
            }
            // Commit on this admitted actor turn. An async storage write would
            // outlive its admission and could overwrite a later login.
            try owner.localState.setByClientJwt(clientJwt)
            let initialized: Bool
            if let initializeDevice {
                initialized = initializeDevice(clientJwt, deviceSpecs)
            } else {
                // the device is built off the main actor and published only
                // while this sign-in still owns authentication: a logout or
                // another login meanwhile closes it, and the sign-in ends
                // canceled
                let end = await bringUpDevice(
                    clientJwt: clientJwt,
                    admitted: { [weak self] in
                        self?.ownsNetworkClientAuthentication(owner) ?? false
                    }
                )
                if end == .retired {
                    throw CancellationError()
                }
                initialized = end == .published
            }
            guard initialized else {
                throw NSError(domain: domain, code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to initialize device"])
            }
            networkClientAuthenticationOwner = nil
            return .success(())
        } catch {
            // before the rollback clears the network credential the removal needs
            if let createdClientId {
                await removeAbandonedNetworkClient(createdClientId, api: owner.api)
            }
            rollbackFailedNetworkClientAuthentication(owner)
            return .failure(error)
        }
    }

    /**
     * Removes the client of a sign-in abandoned after the server created it:
     * replaced, signed out during the request, or its device failed to start.
     * Nothing else names that client, so the device's sign-out cannot remove
     * it. Best effort, within the server cleanup bound.
     */
    private func removeAbandonedNetworkClient(_ clientId: SdkId, api: SdkApi) async {
        let effects = logoutEffects
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let started = effects.removeAbandonedClient(api, clientId, effects.serverCleanupBound) {
                continuation.resume()
            }
            if !started {
                continuation.resume()
            }
        }
    }

    private func ownsNetworkClientAuthentication(_ owner: NetworkClientAuthenticationOwner) -> Bool {
        !isLoggingOut && networkClientAuthenticationOwner === owner && networkSpace === owner.networkSpace
    }

    /**
     * Records that the post-signup introduction finished or was skipped. The
     * flag is written to the local state and pushed to the device
     * (writeSetting), so a rebuilt view or a later launch never prompts again
     * for this network.
     */
    func completeIntroFunnel() {
        writeSetting(
            "can prompt intro funnel",
            localState: { try $0.setCanPromptIntroFunnel(false) },
            device: { $0.setCanPromptIntroFunnel(false) }
        )
    }

    private func rollbackFailedNetworkClientAuthentication(_ owner: NetworkClientAuthenticationOwner) {
        guard ownsNetworkClientAuthentication(owner) else { return }
        networkClientAuthenticationOwner = nil
        owner.api.setByJwt(nil)
        do {
            // Keep both writes on the admitted main-actor turn; no queued rollback
            // may run after a replacement's synchronous admin install.
            try owner.localState.setByJwt(nil)
            try owner.localState.setByClientJwt(nil)
        } catch {
            print("[authenticateNetworkClient] failed to roll back authentication")
        }
    }

    class SdkCommitCallback: NSObject, SdkCommitCallbackProtocol {
        let completionHandler: (Bool) -> Void
        
        init(completionHandler: @escaping (Bool) -> Void) {
            self.completionHandler = completionHandler
            super.init()
        }
        
        func complete(_ success: Bool) {
            completionHandler(success)
        }
    }
    
    // Admission captures the original resources before observers can change space.
    func beginLogout() -> Bool {
        guard !isLoggingOut else { return false }
        let owner = DeviceLogoutOwner(manager: self)
        logoutOwner = owner
        isLoggingOut = true
        // from here nothing of this account's device is saved: the sign-out
        // wipes the local state (DeviceBringUpRetirement)
        deviceRetirement?.retire()
        networkClientAuthenticationOwner = nil
        retireNetworkLoginRequests()
        retireStoredAuthenticationStartup()
        retireDeviceAuthCallbacks()
        // the account's sign-in notice belongs to the sign-in this ends, and
        // so does what was said of its password
        accountSignInNotice = nil
        signUpPasswordRetired = false
        accountLeaves?()
        if let device = owner.device { logoutStarted?(device) }
        #if os(macOS)
        // the app's provider closes its device, lets the client go and wipes
        // its own storage, as the sign-out wipes the app's
        appProviderHost?.signOut()
        #endif
        return true
    }

    /// False while another sign-out is on its way. `finished` runs once this
    /// one is over and a sign-in can start again.
    @discardableResult
    func logout(finished: (() -> Void)? = nil) -> Bool {
        guard beginLogout(), let owner = logoutOwner else { return false }
        owner.finished = finished
        #if os(macOS)
        SheetDrafts.shared.clearAll()
        #endif
        // The server half first, while the API still holds the network
        // credential that setByJwt(nil) clears: the sdk removes this device's
        // client and revokes the session. Sign out has already disconnected
        // (ConnectViewModel.signOut); an unanswered sign-out ends at the bound.
        let dispatch = authCallbackDispatch
        let started = logoutEffects.signOutSession(owner.api, logoutEffects.serverCleanupBound) {
            dispatch { self.completeLogoutServerSignOut(owner) }
        }
        if !started {
            completeLogoutServerSignOut(owner)
        }
        return true
    }

    private func completeLogoutServerSignOut(_ owner: DeviceLogoutOwner) {
        guard logoutOwner === owner, !owner.serverSignOutCompleted else { return }
        owner.serverSignOutCompleted = true
        owner.api?.setByJwt(nil)
        guard startupMode.allowsVPNProfileSystemAccess else {
            completeLogoutProfiles(owner, error: nil)
            return
        }
        logoutEffects.clearTunnelCredential()
        let dispatch = authCallbackDispatch
        logoutEffects.removeProfiles(owner.vpnManager) { error in
            dispatch { self.completeLogoutProfiles(owner, error: error) }
        }
    }

    /// `error` is the profile removal's alone: the providers' logout notice is
    /// best effort (performVPNLogoutCleanup).
    private func completeLogoutProfiles(_ owner: DeviceLogoutOwner, error: Error?) {
        guard logoutOwner === owner, !owner.profilesCompleted else { return }
        owner.profilesCompleted = true
        owner.profilesSucceeded = error == nil
        if let error {
            // A deadline is not a join of OS work. Retain the admission fence
            // after failure, even while clearing the signed-out local account,
            // until the removal's retry answers (completeLogoutLocalState).
            print("[logout] profile cleanup unresolved, retried after the local cleanup: \(error.localizedDescription)")
        }
        owner.vpnManager?.close(closingOn: deviceQueues.teardown)
        if vpnManager === owner.vpnManager { vpnManager = nil }
        guard let localState = owner.localState else {
            completeLogoutLocalState(owner, success: true)
            return
        }
        let dispatch = authCallbackDispatch
        let callback = SdkCommitCallback { success in
            dispatch { self.completeLogoutLocalState(owner, success: success) }
        }
        logoutEffects.clearLocalState(localState, callback)
    }

    private func completeLogoutLocalState(_ owner: DeviceLogoutOwner, success: Bool) {
        guard logoutOwner === owner, !owner.localStateCompleted else { return }
        owner.localStateCompleted = true
        if !success { print("[logout] asyncLocalState logout failed") }
        if networkSpace === owner.networkSpace, device === owner.device { clearDevice() }
        guard owner.profilesSucceeded else {
            retryLogoutProfiles(owner)
            return
        }
        finishLogout(owner)
    }

    /**
     * The profile removal that failed or ran out its deadline, once more,
     * now that the local cleanup is done. The fence still holds, so no
     * sign-in can add a profile this removal could take. Its answer ends the
     * sign-out whatever it says: the removal is bounded by its own deadlines,
     * and a fence that waited for a join the system never gives kept every
     * sign-in from starting until the app was relaunched (found with the App
     * Store review rejection of iOS 2026.11.19). A sign-in tried meanwhile
     * says the sign-out is still finishing (NetworkLoginRefusal).
     */
    private func retryLogoutProfiles(_ owner: DeviceLogoutOwner) {
        guard logoutOwner === owner, !owner.profileRetryStarted else { return }
        owner.profileRetryStarted = true
        let dispatch = authCallbackDispatch
        // the owner's manager is closed by now: the retry has none to stop
        logoutEffects.removeProfiles(nil) { error in
            dispatch { self.completeLogoutProfileRetry(owner, error: error) }
        }
    }

    private func completeLogoutProfileRetry(_ owner: DeviceLogoutOwner, error: Error?) {
        guard logoutOwner === owner, owner.profileRetryStarted, !owner.profileRetryCompleted else { return }
        owner.profileRetryCompleted = true
        if let error {
            print("[logout] profile cleanup retry unresolved, sign-in admitted: \(error.localizedDescription)")
        }
        finishLogout(owner)
    }

    /// Ends the sign-out's admission fence: sign-in can start again.
    private func finishLogout(_ owner: DeviceLogoutOwner) {
        guard logoutOwner === owner else { return }
        logoutOwner = nil
        isLoggingOut = false
        owner.finished?()
    }

    // concise, human-readable spec shown in the peers list:
    // "<os> <retail model>", e.g. "18.5 iPhone 16 Pro Max",
    // "15.5 MacBook Pro (16-inch, Nov 2023)". `UIDevice.model` is just
    // "iPhone", and `UIDevice.name` has been the generic "iPhone" since
    // iOS 16 — the old spec read "iPhone iPhone". The retail name comes
    // from the hardware identifier via the bundled `DeviceModelNames`
    // table; unknown (newer) identifiers fall back to the identifier
    // itself ("iPhone19,1"), which still names the device

    /// Whether this app's client can't administer the network or the account:
    /// a Mac's credential is where the person's other programs may reach it, an
    /// agent's too. The account's own sign-in does that work.
    nonisolated static let mintsAdminRefused: Bool = {
        #if os(macOS)
        return true
        #else
        return false
        #endif
    }()

    /// The device's time zone (IANA) and locale (BCP 47) go with every
    /// auth-client call: the server places the campaign emails in the
    /// reader's day and writes them in their language. The locale is the
    /// first of the user's preferred languages, not `Locale.current`, which
    /// the app resolves from its own localizations (AppClientInfo
    /// .preferredLanguages); the SDK adds the whole list
    /// (AppClientInfo.applyMailLocale). The SDK's args gain the fields with
    /// the onboarding SDK rebuild; until the linked xcframework has them they
    /// are set through key-value coding only when the properties exist, so
    /// the app builds and runs against either framework.
    static func applyClientContext(to authArgs: SdkAuthNetworkClientArgs) {
        let locale = AppClientInfo.preferredLanguages.first ?? Locale.current.identifier(.bcp47)
        let context: [(selector: String, key: String, value: String)] = [
            ("setTimeZone:", "timeZone", TimeZone.current.identifier),
            ("setLocale:", "locale", locale),
        ]
        for entry in context where authArgs.responds(to: Selector(entry.selector)) {
            authArgs.setValue(entry.value, forKey: entry.key)
        }
    }

    private func getDeviceSpecs() -> String {
        var systemVersion = ""

        #if os(iOS)
        systemVersion = UIDevice.current.systemVersion
        #elseif os(macOS)
        let osVersion = ProcessInfo.processInfo.operatingSystemVersion
        systemVersion = "\(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion)"
        #endif

        let model = Self.deviceModelName()
        return "\(systemVersion) \(model)"
    }

    // the hardware model identifier: "iPhone17,2" on ios (utsname.machine),
    // "Mac15,7" on macos (sysctl hw.model, since utsname.machine is the
    // cpu arch there). On the simulator the machine reports the host arch;
    // use the simulator's model environment instead
    private static func hardwareModelIdentifier() -> String {
        #if os(macOS)
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        if 0 < size {
            var machine = [CChar](repeating: 0, count: size)
            sysctlbyname("hw.model", &machine, &size, nil, 0)
            return String(cString: machine)
        }
        return "Mac"
        #else
        if let simulatorModel = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return simulatorModel
        }
        var systemInfo = utsname()
        uname(&systemInfo)
        return withUnsafeBytes(of: &systemInfo.machine) { buffer in
            let bytes = buffer.prefix(while: { $0 != 0 })
            return String(decoding: bytes, as: UTF8.self)
        }
        #endif
    }
    
}


private class ProvideSecretKeysListener: NSObject, SdkProvideSecretKeysListenerProtocol {
    
    private let c: (_ provideSecretKeysList: SdkProvideSecretKeyList?) -> Void

    init(c: @escaping (_ provideSecretKeysList: SdkProvideSecretKeyList?) -> Void) {
        self.c = c
    }
    
    func provideSecretKeysChanged(_ provideSecretKeysList: SdkProvideSecretKeyList?) {
        
        DispatchQueue.main.async {
            self.c(provideSecretKeysList)
        }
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

private class BlockerEnabledChangeListener: NSObject, SdkBlockerEnabledChangeListenerProtocol {

    private let c: (_ blockerEnabled: Bool) -> Void

    init(c: @escaping (_ blockerEnabled: Bool) -> Void) {
        self.c = c
    }

    func blockerEnabledChanged(_ blockerEnabled: Bool) {
        c(blockerEnabled)
    }
}

private class CanShowRatingDialogChangeListener: NSObject, SdkCanShowRatingDialogChangeListenerProtocol {

    private let c: (_ canShowRatingDialog: Bool) -> Void

    init(c: @escaping (_ canShowRatingDialog: Bool) -> Void) {
        self.c = c
    }

    func canShowRatingDialogChanged(_ canShowRatingDialog: Bool) {
        c(canShowRatingDialog)
    }
}

private class CanPromptIntroFunnelChangeListener: NSObject, SdkCanPromptIntroFunnelChangeListenerProtocol {

    private let c: (_ canPromptIntroFunnel: Bool) -> Void

    init(c: @escaping (_ canPromptIntroFunnel: Bool) -> Void) {
        self.c = c
    }

    func canPromptIntroFunnelChanged(_ canPromptIntroFunnel: Bool) {
        c(canPromptIntroFunnel)
    }
}

private class AllowForegroundChangeListener: NSObject, SdkAllowForegroundChangeListenerProtocol {

    private let c: (_ allowForeground: Bool) -> Void

    init(c: @escaping (_ allowForeground: Bool) -> Void) {
        self.c = c
    }

    func allowForegroundChanged(_ allowForeground: Bool) {
        c(allowForeground)
    }
}

private class CanReferChangeListener: NSObject, SdkCanReferChangeListenerProtocol {

    private let c: (_ canRefer: Bool) -> Void

    init(c: @escaping (_ canRefer: Bool) -> Void) {
        self.c = c
    }

    func canReferChanged(_ canRefer: Bool) {
        c(canRefer)
    }
}

private class ProvideModeChangeListener: NSObject, SdkProvideModeChangeListenerProtocol {

    private let c: (_ provideMode: Int) -> Void

    init(c: @escaping (_ provideMode: Int) -> Void) {
        self.c = c
    }

    func provideModeChanged(_ provideMode: Int) {
        c(provideMode)
    }
}

private class ProvideNetworkModeChangeListener: NSObject, SdkProvideNetworkModeChangeListenerProtocol {

    private let c: (_ provideNetworkMode: String?) -> Void

    init(c: @escaping (_ provideNetworkMode: String?) -> Void) {
        self.c = c
    }

    func provideNetworkModeChanged(_ provideNetworkMode: String?) {
        c(provideNetworkMode)
    }
}

private class VpnInterfaceWhileOfflineChangeListener: NSObject, SdkVpnInterfaceWhileOfflineChangeListenerProtocol {

    private let c: (_ vpnInterfaceWhileOffline: Bool) -> Void

    init(c: @escaping (_ vpnInterfaceWhileOffline: Bool) -> Void) {
        self.c = c
    }

    func vpnInterfaceWhileOfflineChanged(_ vpnInterfaceWhileOffline: Bool) {
        c(vpnInterfaceWhileOffline)
    }
}

private class DefaultLocationChangeListener: NSObject, SdkDefaultLocationChangeListenerProtocol {

    private let c: (_ location: SdkConnectLocation?) -> Void

    init(c: @escaping (_ location: SdkConnectLocation?) -> Void) {
        self.c = c
    }

    func defaultLocationChanged(_ location: SdkConnectLocation?) {
        c(location)
    }
}

private class ExtenderProvideStatusChangeListener: NSObject, SdkExtenderProvideStatusChangeListenerProtocol {

    private let c: (_ status: SdkExtenderProvideStatus?) -> Void

    init(c: @escaping (_ status: SdkExtenderProvideStatus?) -> Void) {
        self.c = c
    }

    func extenderProvideStatusChanged(_ status: SdkExtenderProvideStatus?) {
        c(status)
    }
}

private class JwtRefreshListener: NSObject, SdkJwtRefreshListenerProtocol {

    private let c: (_ jwt: String?) -> Void

    init(c: @escaping (_ jwt: String?) -> Void) {
        self.c = c
    }

    func jwtRefreshed(_ jwt: String?) {
        c(jwt)
    }
}

private class AuthLogoutListener: NSObject, SdkAuthLogoutListenerProtocol {

    private let c: () -> Void

    init(c: @escaping () -> Void) {
        self.c = c
    }

    func authLogout() {
        c()
    }
}

private class AccountSignInRequiredListener: NSObject, SdkAccountSignInRequiredListenerProtocol {

    private let c: () -> Void

    init(c: @escaping () -> Void) {
        self.c = c
    }

    func accountSignInRequired() {
        c()
    }
}
