//
//  PacketTunnelProvider.swift
//  network
//
//  Created by Stuart Kuentzel on 2024/12/24.
//

import NetworkExtension
import URnetworkExtensionSdk
import OSLog
import Security
import CryptoKit
#if os(iOS)
import CoreTelephony
#endif

//import Atomics

private struct TunnelNetworkSettingsPlan {
    let settings: NEPacketTunnelNetworkSettings
    let signature: String
}

private struct SharedTunnelJwtEnvelope: Codable {
    static let currentVersion = 2
    let version: Int
    let instanceId: String
    let byJwt: String
    let issuedAt: Int64?
    let expiresAt: Int64?

    init(
        instanceId: String,
        byJwt: String,
        issuedAt: Int64?,
        expiresAt: Int64?
    ) {
        self.version = Self.currentVersion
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

private enum SharedTunnelJwtStore {
    private static let service = "network.ur.shared-tunnel-jwt"
    private static let accountPrefix = "v2-"
    private static let retainedTokensPerInstance = 3

    static func load(expectedInstanceId: String, configuredByJwt: String) -> String? {
        #if DIRECT_DOWNLOAD
        // Root boundary (system extension): never read the user's keychain.
        // The configured by_jwt is the credential: the one the app handed
        // over, or the newest this extension rotated itself, kept in the
        // System keychain (TunnelProfileSecretStore); the SDK's local state
        // prefers a fresher one it stored.
        return nil
        #else
        let dates = jwtDates(configuredByJwt)
        let configured = account(byJwt: configuredByJwt, instanceId: expectedInstanceId).map {
            TunnelStartupJwtCandidate(
                account: $0,
                byJwt: configuredByJwt,
                issuedAt: dates.issuedAt,
                expiresAt: dates.expiresAt
            )
        }
        return selectTunnelStartupClient(
            configured: configured,
            persisted: loadCandidates(expectedInstanceId: expectedInstanceId)
        )
        #endif
    }

    @discardableResult
    static func save(byJwt: String, instanceId: String) -> Bool {
        #if DIRECT_DOWNLOAD
        // no shared history (see load): the system extension's own secrets
        // keep the newest token for its next start (TunnelProfileSecretStore)
        TunnelProfileSecretStore.keepByJwt(byJwt, instanceId: instanceId)
        return true
        #else
        let dates = jwtDates(byJwt)
        guard !byJwt.isEmpty, !instanceId.isEmpty,
              let account = account(byJwt: byJwt, instanceId: instanceId),
              let data = try? JSONEncoder().encode(
                SharedTunnelJwtEnvelope(
                    instanceId: instanceId,
                    byJwt: byJwt,
                    issuedAt: dates.issuedAt,
                    expiresAt: dates.expiresAt
                )
              ), var query = keychainIdentityQuery(account: account) else {
            return false
        }
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] =
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecDuplicateItem else {
            return false
        }
        prune(expectedInstanceId: instanceId)
        return true
        #endif
    }

    static func clear() {
        #if !DIRECT_DOWNLOAD
        guard let query = keychainIdentityQuery() else { return }
        _ = SecItemDelete(query as CFDictionary)
        #endif
    }

    private static func loadCandidates(
        expectedInstanceId: String
    ) -> [TunnelStartupJwtCandidate] {
        guard var query = keychainIdentityQuery() else { return [] }
        query[kSecReturnAttributes as String] = true
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else {
            return []
        }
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

    private static func candidate(
        data: Data,
        account: String,
        expectedInstanceId: String
    ) -> TunnelStartupJwtCandidate? {
        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(
            SharedTunnelJwtEnvelope.self,
            from: data
        ), envelope.version == SharedTunnelJwtEnvelope.currentVersion,
           envelope.instanceId == expectedInstanceId,
           !envelope.byJwt.isEmpty {
            return TunnelStartupJwtCandidate(
                account: account,
                byJwt: envelope.byJwt,
                issuedAt: envelope.issuedAt,
                expiresAt: envelope.expiresAt
            )
        }
        if let legacy = try? decoder.decode(
            LegacySharedTunnelJwtEnvelope.self,
            from: data
        ), legacy.version == 1,
           legacy.instanceId == expectedInstanceId,
           !legacy.byJwt.isEmpty {
            let dates = jwtDates(legacy.byJwt)
            return TunnelStartupJwtCandidate(
                account: account,
                byJwt: legacy.byJwt,
                issuedAt: dates.issuedAt,
                expiresAt: dates.expiresAt
            )
        }
        return nil
    }

    private static func prune(expectedInstanceId: String) {
        let candidates = loadCandidates(expectedInstanceId: expectedInstanceId)
        guard candidates.count > retainedTokensPerInstance else { return }
        let now = Int64(Date().timeIntervalSince1970)
        let keep = Set(
            candidates.sorted { TunnelStartupJwtCandidate.isPreferred($0, over: $1, now: now) }
                .prefix(retainedTokensPerInstance)
                .map(\.account)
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
            forInfoDictionaryKey: "URSharedKeychainAccessGroup"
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

#if os(macOS)
/// This process's client leases (sdk client_lease.go), one per instance: a
/// session that replaces another in this process takes its hold while the old
/// device still closes, so the lease is not let go in between.
enum TunnelClientLeases {
    /// The app's provider closes its device in a few seconds; past this the
    /// start fails rather than run a second client.
    static let acquireTimeoutMilliseconds: Int64 = 20_000
    /// The profile key the app puts its provider's identity in (AppProviderHost).
    static let clientIdentityConfigurationKey = "client_identity"
    /// The app asks for the identity this client presents (AppProviderHost).
    static let clientIdentityProviderMessage = "client-identity"

    private static let lock = NSLock()
    private static var leases: [String: SdkClientLease] = [:]

    static func lease(instanceId: SdkId) -> SdkClientLease? {
        lock.lock()
        defer { lock.unlock() }
        let key = instanceId.string()
        if let lease = leases[key] {
            return lease
        }
        var err: NSError?
        guard let lease = SdkNewClientLease(instanceId, SdkClientLeaseRoleTunnel, &err), err == nil else {
            return nil
        }
        leases[key] = lease
        return lease
    }
}
#endif

// see https://developer.apple.com/documentation/networkextension/nepackettunnelprovider
// discussion on how the PacketTunnelProvider is excluded from the routes it sets up:
// see https://forums.developer.apple.com/forums/thread/677180
// note we do not use the df "ioloop" on ios - see https://developer.apple.com/forums/thread/13503
class PacketTunnelProvider: NEPacketTunnelProvider {

    /**
     * Print does not work for logging with extensions in XCode.
     * You can open up the console app on Mac and filter by subsystem
     */
    private let logger = Logger(
        subsystem: "network.ur.extension",
        category: "PacketTunnel"
    )
    // support lines for the logs "send feedback with logs" uploads, which are
    // this process's glog files only (TunnelDiagnosticLog)
    private let diagnosticLog: TunnelDiagnosticLog = {
        let logger = Logger(subsystem: "network.ur.extension", category: "PacketTunnel")
        return TunnelDiagnosticLog(
            osLog: { line in logger.info("\(line, privacy: .public)") },
            sdkLog: { tag, line in SdkLogAppInfo(tag, line) }
        )
    }()
    private let lifecycleId = String(UUID().uuidString.prefix(8))
    private let lifecycleLock = NSLock()
    private var sleepStartedAt: Date?
    // counts stops, so a start that waited for the client lease across a stop
    // builds nothing (lifecycleLock)
    private var stopGeneration: UInt64 = 0

    private struct ProviderSession {
        let device: SdkDeviceLocal
        let localState: SdkLocalState
        var configuration: [String: String]?
        var close: (() -> Void)?
        var snapshotWriter: WidgetSnapshotWriter?
        #if os(iOS)
        // the slow internet Live Activity (TransportDelayActivityController)
        var transportDelayActivity: TransportDelayActivityController?
        // the connections the re-engagement reminders count
        // (TunnelReengageRecorder)
        var reengageRecorder: TunnelReengageRecorder?
        #endif
        var networkStateRefresh: (() -> Void)?
        var destinationRecovery: DestinationRecovery?
        var recoveryEffects: RecoveryEffects?
        var connected = false
        var started = false
        var shouldSaveKeyMaterial = true
    }
    private let providerSessions = TunnelProviderSessionOwner<ProviderSession>()
    // Readers take retained, coherent references. Publication/update/take below
    // carries the reservation ticket; a stale callback cannot write a new slot.
    private var device: SdkDeviceLocal? { providerSessions.snapshot()?.value.device }
    private var localState: SdkLocalState? { providerSessions.snapshot()?.value.localState }
    private var deviceConfiguration: [String: String]? { providerSessions.snapshot()?.value.configuration }
    private var shouldSaveKeyMaterial: Bool { providerSessions.snapshot()?.value.shouldSaveKeyMaterial ?? false }
    private var networkStateRefresh: (() -> Void)? { providerSessions.snapshot()?.value.networkStateRefresh }
    private var connected: Bool { providerSessions.snapshot()?.value.connected ?? false }
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var memoryMonitor: ExtensionMemoryMonitor?
    private var fips140Enabled = false
    private typealias RecoverySession = TunnelRecoverySession<TunnelIntentOwner, TunnelIntent>
    private typealias DestinationRecovery = TunnelAuthRecoveryContinuation<RecoverySession.DestinationTicket>
    private typealias RecoveryEffects = TunnelRecoveryEffectScheduler<RecoverySession.DestinationTicket>
    private let recoverySession = RecoverySession()
    private var recoveryBreadcrumbs: [String: String] = [:]
    private let recoveryBreadcrumbLock = NSLock()
    // NetworkExtension applies settings asynchronously. Listener bursts during
    // connect/reconnect used to overlap several identical applies; serialize
    // them and retain only the newest distinct pending plan.
    private let tunnelSettingsLock = NSLock()
    private var tunnelSettingsSessionActive = false
    private var tunnelSettingsGeneration: UInt64 = 0
    private var appliedTunnelSettingsSignature: String?
    private var tunnelSettingsInFlight: TunnelNetworkSettingsPlan?
    private var tunnelSettingsInFlightCompletions: [((Error?) -> Void)] = []
    private var pendingTunnelSettings: TunnelNetworkSettingsPlan?
    private var pendingTunnelSettingsForce = false
    private var pendingTunnelSettingsCompletions: [((Error?) -> Void)] = []
    private let packetReads = TunnelPacketReadOwner()
    // Main-queue-only recovery state. Path and lifecycle signals are coalesced
    // here so wake + NWPath cannot tear down the same reconnect attempt twice.
    private var transportRecoveryWork: DispatchWorkItem?
    private var recoveryWorkGeneration: UInt64 = 0
    private var wakeHealthWork: DispatchWorkItem?
    private var lastTransportRecoveryAt: Date?
    // A path change kicks the SDK transports directly (kickTransports), spaced
    // but never dropped; a kick still pending when the system puts the
    // provider to sleep is owed, and wake runs it first.
    private var transportKickWork: DispatchWorkItem?
    private var transportKickOwed = false
    private let transportKickQueue = DispatchQueue(label: "network.ur.extension.transport-kick", qos: .userInitiated)
    // every path and recovery delay; defaults in TunnelRecoveryTiming
    private let timing = TunnelRecoveryTiming()
    private let logoutProviderMessage = "logout"
    // the app asks for this immediately before it reads this process's log
    // files for a diagnostic export
    private let flushLogsProviderMessage = "flush-logs"
    // NetworkExtension takes one settings apply at a time: the session's
    // applies and the start's early capture wait here in order, on the main
    // queue (applyToNetworkExtension)
    private var networkExtensionApplies: [(plan: TunnelNetworkSettingsPlan, completion: (Error?) -> Void)] = []
    private var networkExtensionApplyOutstanding = false
    // settings this process has applied since its last stop
    // (tunnelSettingsLock): an in-place session restart keeps them, and the
    // start's early capture never goes over them
    private var tunnelSettingsAppliedSinceStop = false
    // the provider configuration the current session started with
    // (lifecycleLock): the profile's, or the one an in-place session restart
    // handed over (startSession)
    private var sessionProviderConfiguration: [String: Any]?
    // set by stopTunnel (lifecycleLock): no in-place session restart is
    // started in a provider NetworkExtension is stopping
    private var providerStopping = false
    // (lifecycleLock) this start is held by a system stop
    // (startHeldBySystemStop): it carries no traffic and runs no device
    // until the app restarts the session in place or stops it
    private var heldBySystemStop = false
    // (lifecycleLock) this start holds for a connect the start gate is
    // deciding (startHeldForConnect): a capture plan, no device, until the
    // app restarts the session in place or stops it, or the expiry cancels it
    private var heldForConnect = false
    private var heldForConnectExpiry: DispatchWorkItem?
    // the running session's connect hold (TunnelConnectHold), and its expiry
    // (lifecycleLock)
    private let connectHold = TunnelConnectHold()
    private var connectHoldExpiry: DispatchWorkItem?


    override init() {
        super.init()

        // FIRST, before anything that can log or fail: glog writes nothing
        // anywhere until SetLogDirForProcess has run, so every line emitted
        // before this point is lost. This used to sit inside startTunnel after
        // device creation, past seventeen completionHandler(...)/return paths
        // -- so a tunnel that failed to start produced no extension log files
        // at all, and the diagnostic export of the most diagnostically
        // valuable window the feature exists to capture came back empty with
        // nothing saying why.
        ExtensionDiagnosticsLogLocation.configure()

        logger.info("[PacketTunnelProvider][\(self.lifecycleId)] init")

        fips140Enabled = SdkGetFips140Enabled()
        if fips140Enabled {
            logger.fault("[PacketTunnelProvider]FIPS 140 is outside the network-extension memory budget")
        }

        // the memory limit in the PacketTunnelProvider is 50mib on iOS
        // see https://forums.developer.apple.com/forums/thread/73148?page=2
        //
        // SdkSetMemoryLimit sizes the global message pools (their free lists
        // retain at most a sixteenth of it) + the go soft limit; the per-device
        // memory target is set separately at device creation and must fit
        // inside this budget twice over (TunnelDeviceMemoryTarget). iOS holds a
        // 32-MiB Go soft limit for the constrained extension; macOS, which reports
        // no packet-tunnel jetsam limit, runs whichever desktop tier its
        // MEASURED host memory selects. The tier is resolved once per process,
        // so this budget and the device target read at session start are always
        // the same pair.
        //
        // One value per platform, not per OS version: the extension deploys to
        // iOS 16 / macOS 13.5, so every version it runs on takes the same
        // budget. The availability ladder this replaces ended in an
        // unreachable 8mib branch that no shipped OS could select, and 8mib
        // was a quarter of the device target it was setting the limit for.
        SdkSetMemoryLimit(TunnelDeviceMemoryTarget.processBudgetByteCount)

        // respond to memory pressure events
        // see https://developer.apple.com/documentation/dispatch/dispatchsource/makememorypressuresource(eventmask:queue:)
        memoryPressureSource = DispatchSource.makeMemoryPressureSource(eventMask: .all, queue: nil)
        if let memoryPressureSource = memoryPressureSource {
            memoryPressureSource.setEventHandler { [weak self] in
                guard let self, let source = self.memoryPressureSource else {
                    return
                }
                let event = DispatchSource.MemoryPressureEvent(rawValue: source.data)
                if event.contains(.warning) || event.contains(.critical) {
                    // iOS sends tens of warnings a second near the warning
                    // line, and each sample stops the Go world and writes two
                    // log lines. One before/after pair is taken per interval
                    // (sdk memory_pressure_sample.go, 5 s); its before line
                    // counts the warnings in between. FreeMemory coalesces
                    // its own releases.
                    let pressureSkippedCount = SdkAdmitExtensionMemoryPressureSample()
                    let sampled = 0 <= pressureSkippedCount
                    if sampled {
                        self.memoryMonitor?.samplePressure(
                            event: "pressure-before-free",
                            pressureSkippedCount: pressureSkippedCount
                        )
                    }
                    SdkFreeMemory()
                    if sampled {
                        self.memoryMonitor?.sample(event: "pressure-after-free")
                    }
                }
            }
            memoryPressureSource.activate()
        }

        // the sdk's startup trace (sdk startup_trace.go) reads the footprint
        // through this host and writes its [memory] lines to os_log, which a
        // live capture reads and which outlive a process killed in its first
        // seconds. Before the memory report, which writes the repeat-start
        // line when the previous process died within 10 s of its start, and
        // before the monitor's start-requested sample, which starts a trace.
        SdkSetExtensionStartupTraceHost(ExtensionStartupTraceHost(logger: logger))

        // the memory report "send feedback with logs" carries first (sdk
        // memory_report.go): before the monitor's first sample, so it counts
        // every event of the process, and after the log directory and the Go
        // limit are set, which it reads. iOS only, where jetsam kills the
        // extension near its limit; the sdk's other calls do nothing without
        // it. (The direct-download system extension writes its logs as root,
        // and the app's mirror reads only what root lets every user read.)
        #if os(iOS)
        SdkStartExtensionMemoryReport(ExtensionMemoryReportHost.shared)
        #endif

        memoryMonitor = ExtensionMemoryMonitor(logger: logger)
        memoryMonitor?.start()
    }

    deinit {
        memoryMonitor?.sample(event: "deinit")
        memoryMonitor?.stop()
        memoryPressureSource?.cancel()
    }


    override func startTunnel(options: [String : NSObject]? = nil, completionHandler: @escaping ((any Error)?) -> Void) {
        let providerConfiguration = (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration
        #if !DIRECT_DOWNLOAD
        // the system extension cannot read the shared intent, and records no
        // system stop (recordSharedIntentForStop)
        if TunnelIntentStore.systemStopHoldsStart(
            startSource: TunnelIntentStore.startSource(options: options),
            intent: TunnelIntentStore.load(),
            owner: providerConfiguration.flatMap(TunnelIntentOwner.fromProviderConfiguration)
        ) {
            startHeldBySystemStop(completionHandler: completionHandler)
            return
        }
        #endif
        // the profile's, with the secrets it does not carry
        // (TunnelProfileSecrets.swift)
        let startConfiguration = TunnelProfileSecretStore.startConfiguration(
            providerConfiguration,
            options: options
        )
        if TunnelIntentStore.startHoldsForConnect(options: options) {
            startHeldForConnect(completionHandler: completionHandler)
            return
        }
        startSession(
            providerConfiguration: startConfiguration,
            options: options,
            completionHandler: completionHandler
        )
    }

    /**
     * A start the app makes only to hold the device's traffic while the sdk's
     * start gate reads a stale balance for the user's connect
     * (TunnelIntentStore.connectHoldOptionKey; owner 2026-12-18, "Fix all
     * closable"). Until then nothing started while the gate read, for up to
     * 5 s, and the traffic took the ordinary route.
     *
     * It comes up as a capture plan and nothing else: the early capture's
     * addresses (tunnelEarlyCaptureInputs: the last capture's, or the sdk's
     * defaults), the default routes with the local destinations excluded, and
     * the DNS stand-ins. No device, no client lease, no sign-in, no providing,
     * no destination: the gate decides before anything connects, and the
     * traffic waits in the tunnel, unread. An admitted connect starts the
     * session in place over it (restartSessionInPlace), its routes kept; a
     * refused one is stopped by the app, and the device is as it was before
     * the connect. A hold no app comes back for ends at
     * tunnelConnectHoldLimit and follows the kill switch, which was off (with
     * it on, the tunnel was up already and nothing is held this way).
     */
    private func startHeldForConnect(completionHandler: @escaping ((any Error)?) -> Void) {
        let expiry = DispatchWorkItem { [weak self] in
            guard let self, self.startIsHeldForConnect else { return }
            self.logger.info("[PacketTunnelProvider][\(self.lifecycleId)] connect hold start expired: no app came back")
            self.cancelTunnelWithError(nil)
        }
        lifecycleLock.lock()
        heldForConnect = true
        heldForConnectExpiry?.cancel()
        heldForConnectExpiry = expiry
        lifecycleLock.unlock()
        logger.info("[PacketTunnelProvider][\(self.lifecycleId)] start held for a connect: capture only, no device")
        diagnosticLog.write(
            tag: TunnelDiagnosticLog.tunnelTag,
            line: "start source=\(TunnelIntentStore.sourceApp) held=connect-gate"
        )
        let plan = makeEarlyCaptureSettingsPlan(earlyCaptureInputs())
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + tunnelConnectHoldLimit, execute: expiry)
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                completionHandler(TunnelLocalAuthIdentityError.superseded)
                return
            }
            self.applyToNetworkExtension(plan) { error in
                completionHandler(error)
            }
        }
    }

    /// Whether this start holds for a connect and runs no session yet
    /// (startHeldForConnect).
    private var startIsHeldForConnect: Bool {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        return heldForConnect
    }

    /// The hold start ran its session (restartSessionInPlace) or stopped: it
    /// holds for a connect no longer.
    private func endHeldForConnect() {
        lifecycleLock.lock()
        heldForConnect = false
        let expiry = heldForConnectExpiry
        heldForConnectExpiry = nil
        lifecycleLock.unlock()
        expiry?.cancel()
    }

    /**
     * A start iOS made on its own after a system stop
     * (TunnelIntentStore.systemStopHoldsStart; owner 2026-12-17, "System stop
     * always wins"; alert 243): VPN On Demand, still on in the profile until
     * the app turns it off, starting the tunnel the user stopped in Settings
     * or Control Center. It used to start the whole session, which read the
     * stop as a disconnect and came up with no destination: connected for
     * iOS, disconnected in the app, the traffic taken by the kill switch with
     * nowhere to go, and providing too.
     *
     * Now the start comes up as a tunnel that takes no traffic, with no
     * device: the plan of a tunnel up only to provide (the one settings
     * builder, capture off: its addresses, no route, no DNS), with the last
     * capture's addresses (TunnelEarlyCaptureStore). The device's traffic
     * stays on its own network, nothing provides, and iOS has no failed start
     * to retry. The app, at its next reconcile, stops the tunnel with Connect
     * On Demand off (VPNManager.stopForSystemStop); a request from the app
     * for a session it holds ends the start (handleAppMessage), and an
     * in-place session restart starts the session. With no addresses kept
     * (the tunnel never captured) the start fails instead.
     */
    private func startHeldBySystemStop(completionHandler: @escaping ((any Error)?) -> Void) {
        lifecycleLock.lock()
        heldBySystemStop = true
        lifecycleLock.unlock()
        logger.info("[PacketTunnelProvider][\(self.lifecycleId)] start held by a system stop: no routes, no device")
        diagnosticLog.write(
            tag: TunnelDiagnosticLog.tunnelTag,
            line: "start source=\(TunnelIntentStore.sourceSystem) held=system-stop"
        )
        let heldError = NSError(domain: "network.ur.extension", code: 12, userInfo: [NSLocalizedDescriptionKey: "The VPN was stopped outside the app"])
        guard let inputs = TunnelEarlyCaptureStore.load() else {
            completionHandler(heldError)
            return
        }
        let build = tunnelNetworkSettings(
            capture: false,
            ipv4Address: inputs.ipv4Address,
            ipv6Address: inputs.ipv6Address,
            ipv6PrefixLength: inputs.ipv6PrefixLength,
            excludedRoutesIpv4: [],
            excludedRoutesIpv6: [],
            dnsServers: [],
            mtu: SdkGetDefaultTunnelMtu()
        )
        let plan = TunnelNetworkSettingsPlan(settings: build.settings, signature: "held|system-stop")
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                completionHandler(heldError)
                return
            }
            self.applyToNetworkExtension(plan) { error in
                completionHandler(error)
            }
        }
    }

    /// Whether this start is held by a system stop (startHeldBySystemStop).
    private var startIsHeldBySystemStop: Bool {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        return heldBySystemStop
    }

    /// A session start with `providerConfiguration`: NetworkExtension's start,
    /// with the profile's, or the app's in-place session restart
    /// (restartSessionInPlace), with the configuration it hands over while
    /// the tunnel keeps running and holding the traffic.
    private func startSession(
        providerConfiguration: [String: Any]?,
        options: [String : NSObject]?,
        completionHandler: @escaping ((any Error)?) -> Void
    ) {
        // Capture at Connect (owner 2026-12-16): the routes go in first,
        // before the client lease (macOS), the device and any network work
        // (sign-in, the platform dial), so a connect's traffic waits in the
        // tunnel for the seconds this start takes instead of taking the
        // ordinary route. The early capture reads only the provider
        // configuration, this process's own defaults and the interfaces, and
        // makes one settings call: nothing the lease guards (the client, its
        // keys, its local state), so it is safe while the app's provider still
        // holds the lease. That provider's sockets are bound to the physical
        // interface from the moment the tunnel is connecting (ApiEgress.swift),
        // so its close is not held by these routes. Before 2026-12-18 it came
        // after the lease, up to 20 s on macOS. This process's own sockets
        // never enter its tunnel, so the start's work is unaffected. The
        // device's plan replaces these settings once it is up
        // (tunnelEarlyCaptureApplies)
        if let providerConfiguration {
            applyEarlyCaptureIfIntended(providerConfiguration: providerConfiguration)
        }

        #if os(macOS)
        // One client per install (sdk client_lease.go, docs/MACOS-APP-PROVIDER.md):
        // the app runs the provider while the VPN is off, so this process
        // takes the client lease before it builds its device. The app's
        // holder closes its device and lets the lease go when asked; the hold
        // is bound to this process's device below and ends only when that
        // device's close has completed. A start without a usable instance
        // goes on to fail on the body's own checks, holding nothing.
        guard let configuredInstanceId = providerConfiguration?["instance_id"] as? String,
              !configuredInstanceId.isEmpty,
              let leaseInstanceId = SdkParseId(configuredInstanceId, nil),
              let lease = TunnelClientLeases.lease(instanceId: leaseInstanceId) else {
            startTunnelHoldingClientLease(
                providerConfiguration: providerConfiguration,
                options: options,
                hold: nil,
                completionHandler: completionHandler
            )
            return
        }
        lifecycleLock.lock()
        let stopGeneration = self.stopGeneration
        lifecycleLock.unlock()
        logger.info("[PacketTunnelProvider][\(self.lifecycleId)] start: taking the client lease on port \(lease.getPort())")
        DispatchQueue.global(qos: .userInitiated).async {
            let hold: SdkClientLeaseHold
            do {
                hold = try lease.acquire(TunnelClientLeases.acquireTimeoutMilliseconds)
            } catch {
                self.logger.error("[PacketTunnelProvider]the client is still held by the app: \(error.localizedDescription, privacy: .public)")
                completionHandler(error)
                return
            }
            self.lifecycleLock.lock()
            let stopped = self.stopGeneration != stopGeneration
            self.lifecycleLock.unlock()
            guard !stopped else {
                hold.end()
                completionHandler(TunnelLocalAuthIdentityError.superseded)
                return
            }
            self.startTunnelHoldingClientLease(
                providerConfiguration: providerConfiguration,
                options: options,
                hold: hold
            ) { error in
                // a no-op once the hold is bound to the device
                hold.end()
                completionHandler(error)
            }
        }
        #else
        startTunnelHoldingClientLease(
            providerConfiguration: providerConfiguration,
            options: options,
            hold: nil,
            completionHandler: completionHandler
        )
        #endif
    }

    /// The start itself. `hold` is the client lease hold on macOS, bound to
    /// the device this start builds; nil on iOS, where the extension is the
    /// only process that runs the client.
    private func startTunnelHoldingClientLease(
        providerConfiguration: [String: Any]?,
        options: [String : NSObject]?,
        hold: SdkClientLeaseHold?,
        completionHandler: @escaping ((any Error)?) -> Void
    ) {
        logger.info("[PacketTunnelProvider][\(self.lifecycleId)] start")
        // who started the tunnel (the system for VPN On Demand), and why no
        // network country is reported, for the uploaded logs
        diagnosticLog.write(
            tag: TunnelDiagnosticLog.tunnelTag,
            line: "start source=\(TunnelIntentStore.startSource(options: options))"
        )
#if os(iOS)
        let platformHasCellular = true
#else
        let platformHasCellular = false
#endif
        diagnosticLog.write(
            tag: TunnelDiagnosticLog.networkCountryTag,
            line: tunnelNetworkCountryLogLine(platformHasCellular: platformHasCellular)
        )
        recordRecoveryStage("startup", "started")
        memoryMonitor?.sample(event: "start-requested")

        guard !fips140Enabled else {
            completionHandler(NSError(domain: "network.ur.extension", code: 11, userInfo: [NSLocalizedDescriptionKey: "FIPS 140 exceeds the network extension memory budget"]))
            return
        }

        guard let providerConfiguration else {
            logger.error( "[PacketTunnelProvider]start failed - no providerConfiguration")
            completionHandler(NSError(domain: "network.ur.extension", code: 1, userInfo: [NSLocalizedDescriptionKey: "No provider configuration"]))
            return
        }


        guard let configuredByJwt = providerConfiguration["by_jwt"] as? String else {
            completionHandler(NSError(domain: "network.ur.extension", code: 2, userInfo: [NSLocalizedDescriptionKey: "Missing by_jwt"]))
            return
        }

        guard let configuredInstanceId =
                providerConfiguration["instance_id"] as? String,
              !configuredInstanceId.isEmpty else {
            completionHandler(NSError(domain: "network.ur.extension", code: 5, userInfo: [NSLocalizedDescriptionKey: "Missing instance_id"]))
            return
        }

        // Include the profile snapshot in read-only freshness selection. An
        // aborted startup must not publish a speculative shared-history item.
        let byJwt = SharedTunnelJwtStore.load(
            expectedInstanceId: configuredInstanceId,
            configuredByJwt: configuredByJwt
        ) ?? configuredByJwt

        guard let networkSpaceJson = providerConfiguration["network_space"] as? String else {
            completionHandler(NSError(domain: "network.ur.extension", code: 3, userInfo: [NSLocalizedDescriptionKey: "Missing network_space"]))
            return
        }

        // opaque PEM strings from the app, used verbatim (mTLS server cert+key
        // and pinned client cert)
        guard let rpcServerPem = providerConfiguration["rpc_server_pem"] as? String else {
            completionHandler(NSError(domain: "network.ur.extension", code: 4, userInfo: [NSLocalizedDescriptionKey: "Missing rpc_server_pem"]))
            return
        }

        guard let rpcClientPem = providerConfiguration["rpc_client_pem"] as? String else {
            completionHandler(NSError(domain: "network.ur.extension", code: 10, userInfo: [NSLocalizedDescriptionKey: "Missing rpc_client_pem"]))
            return
        }

        guard let rpcListenHostPort = providerConfiguration["rpc_listen_hostport"] as? String else {
            completionHandler(NSError(domain: "network.ur.extension", code: 9, userInfo: [NSLocalizedDescriptionKey: "Missing rpc_listen_hostport"]))
            return
        }


        var err: NSError?

        let instanceId = SdkParseId(configuredInstanceId, &err)
        if let err {
            completionHandler(err)
            return
        }
        guard let instanceId = instanceId else {
            completionHandler(NSError(domain: "network.ur.extension", code: 5, userInfo: [NSLocalizedDescriptionKey: "Failed to parse instance_id"]))
            return
        }
        // include the rpc material (cert + listen host/port) so a change across
        // launches recreates the device
        var deviceConfiguration = [
            "by_jwt": byJwt,
            "network_space": networkSpaceJson,
            "rpc_server_pem": rpcServerPem,
            "rpc_client_pem": rpcClientPem,
            "rpc_listen_hostport": rpcListenHostPort,
            "instance_id": instanceId.string(),
        ]
        lifecycleLock.lock()
        sessionProviderConfiguration = providerConfiguration
        lifecycleLock.unlock()

        // the early capture went in at the start's beginning, before the
        // client lease (startSession)


        // Reservation and old bookkeeping retirement share one admission.
        // Detached settings/cancellation callbacks run only after owner unlock.
        var previousRecovery: RecoverySession.Snapshot?
        var previousSettings: TunnelSettingsSessionTransition?
        let providerTicket: TunnelProviderSessionOwner<ProviderSession>.Ticket
        let previousProvider: ProviderSession?
        switch providerSessions.beginStartup(isAlreadyRunning: { existing in
            existing.started && existing.configuration == deviceConfiguration && !existing.device.getDone()
        }, prepareWithLock: {
            self.stopPacketReads()
            previousSettings = self.prepareTunnelSettingsSession(active: false)
            previousRecovery = self.recoverySession.prepareRetire()
            self.recoveryBreadcrumbLock.lock()
            self.recoveryBreadcrumbs.removeAll()
            self.recoveryBreadcrumbLock.unlock()
        }, enqueue: { work in
            DispatchQueue.main.async(execute: work)
        }, cancelRecovery: { [weak self] in
            self?.cancelPendingTransportRecovery(owingKick: false)
        }) {
        case .alreadyRunning:
            finishTunnelStartup(
                recordOutcome: {
                    self.recordRecoveryStage("startup", "preserved")
                },
                flushLogs: {
                    SdkFlushGlog()
                },
                completion: {
                    completionHandler(nil)
                }
            )
            return
        case .unavailable:
            completionHandler(TunnelLocalAuthIdentityError.superseded)
            return
        case .reserved(let ticket, let previous):
            providerTicket = ticket
            previousProvider = previous
        }
        defer {
            // An early constructor/read failure also retires its unpublished
            // reservation, without touching a newer start's slot.
            if providerSessions.snapshot(ticket: providerTicket) == nil { providerSessions.take(providerTicket) }
        }
        previousProvider?.destinationRecovery?.cancel()
        previousProvider?.recoveryEffects?.cancel()
        self.recoverySession.completeRetirement(previousRecovery)
        self.completeTunnelSettingsTransition(previousSettings, errorDescription: "Tunnel network settings session was superseded")
        if let close = previousProvider?.close { close() }
        else { previousProvider?.device.close() }
        


        let documentsPath = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        )[0].path()
        // the sign-in token and device keys stay out of backups (SdkStorageBackup)
        let backup = SdkStorageBackup.exclude(directoryPath: documentsPath)
        if 0 < backup.failedCount {
            logger.error("[PacketTunnelProvider]storage backup exclusion: \(backup.failedCount) items not marked, \(backup.markedCount) marked")
        }
        let networkSpaceManager = SdkNewNetworkSpaceManager(documentsPath)
        // Import, auth reads and selection can fail before a device owns
        // this manager. Release those workers on every early return.
        let managerStartupCleanup = TunnelStartupCleanup {
            networkSpaceManager?.close()
        }

        var networkSpace: SdkNetworkSpace?
        do {
            try networkSpace = networkSpaceManager?.importNetworkSpace(fromJson: networkSpaceJson)
        } catch {
            completionHandler(error)
            return
        }

        guard let networkSpace = networkSpace else {
            completionHandler(NSError(domain: "network.ur.extension", code: 6, userInfo: [NSLocalizedDescriptionKey: "Network space is nil"]))
            return
        }

        guard let localState = networkSpace.getAsyncLocalState()?.getLocalState() else {
            completionHandler(NSError(domain: "network.ur.extension", code: 7, userInfo: [NSLocalizedDescriptionKey: "Failed to get local state"]))
            return
        }

        let appVersionString: String = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "unknown"
        let buildNumber: String = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "0"
        let deviceAppVersion = "\(appVersionString)-\(buildNumber)"

        // The tunnel's api calls and connect auth are uses of the signed-in
        // session too, so they report the device type, version and
        // distribution the app reports (AppClientInfo in the app target);
        // Account > Sessions shows the first two with the session's last use.
        // Only the system extension of the direct-download build defines
        // DIRECT_DOWNLOAD. Set before a device is built on the space.
        #if os(macOS)
        let clientInfoDeviceType = "macos"
        #else
        let clientInfoDeviceType = "ios"
        #endif
        #if DIRECT_DOWNLOAD
        let clientInfoDistribution = SdkClientDistributionMacDirect
        #else
        let clientInfoDistribution = SdkClientDistributionAppStore
        #endif
        networkSpace.getApi()?.setClientInfo(SdkNewClientInfoWithDistribution(clientInfoDeviceType, deviceAppVersion, clientInfoDistribution))

        // Conditional reset returns the exact keys it preserved under its
        // auth/storage lock. A failed ordinary read cannot become fresh keys.
        var keyMaterial: SdkDeviceLocalKeyMaterial?
        var initialAuthSnapshot: SdkLocalAuthStateSnapshot?
        var didResetAuth = false
        let configuredOwner = TunnelIntentOwner.make(
            instanceId: configuredInstanceId, clientJwt: byJwt, networkSpaceJson: networkSpaceJson
        )

        // KNOWN LIMITATION -- the control-plane ip family force is Auto here
        // for the FIRST connect after it is set with the tunnel down, and
        // that is deliberate.
        //
        // importNetworkSpace above restores the persisted policy from THIS
        // process's container. A force set while the tunnel was down lives
        // only in the app's container, so the restore finds nothing; the
        // device below starts control-plane work during construction (the
        // provider's platform websocket dial and the api jwt refresh both go
        // out before this function returns), and the rpc listener that
        // carries the app's queued policy is not opened until setRpcServer
        // further down. The app's first sync lands roughly a second later --
        // after those dials are already issued, so it governs what follows
        // rather than rescuing them.
        //
        // Not closed, because the cost is one repetition of a cost the
        // Automatic path already pays on every single connect. The sdk's
        // demotion ledger is in-memory and process-global, so a fresh
        // extension process starts with an empty one every time: an
        // unforced user re-learns the bad family, at the price of one
        // stalled first handshake, on every connect.
        //
        // That price is bounded and known: ControlFamilyFirstHandshakeTimeout,
        // 8s -- the floor connect puts on the first handshake of a control
        // dial so the retry over the other family still has budget to run
        // (connect/control_family_dial.go). The api jwt refresh is the dial
        // that pays it and the dial that learns; the platform websocket
        // arrives with gorilla's 5s cap, which is under 8s +
        // ControlFamilyRetryReserve, so connect leaves that handshake
        // unbounded and it inherits the answer from the process-global ledger
        // instead of paying for its own. (An earlier revision of this comment
        // said ~3s. That figure came from a budget-halving helper which has
        // since been deleted in favour of the floor, and it was wrong from the
        // moment the floor landed.)
        //
        // The force-setter pays that same 8s once and is then strictly better
        // off, because the sync persists the policy into this process's own
        // container and every later start restores it here.
        //
        // The regimes that actually hurt are already covered: the app
        // process dials pre-login and with the tunnel down, and there the
        // force is in effect the moment it is set -- which is the state a
        // user is in when they open the Developer menu to reach for it.
        //
        // Every available fix (a key in providerConfiguration, the
        // startTunnel options dict, or the group.network.ur App Group) works
        // by copying a preference into a durable store owned by the OS or by
        // the filesystem, beside LocalState which already owns it. That is a
        // second, staleable source of truth and a third channel for
        // preferences into this process, bought for one stalled 8s handshake
        // on one connect of a developer-only setting. It also contradicts the
        // contract the rest of this block states plainly below: the extension
        // seeds from its own local state, and those values hold "until the app
        // connects and sets the user values".

        let device: SdkDeviceLocal
        do {
            device = try prepareTunnelLocalAuthState(
                configuredInstanceId: instanceId.string(),
                readAuthIdentity: {
                    do {
                        let snapshot = try networkSpace.getAuthStateSnapshot()
                        initialAuthSnapshot = snapshot
                        let storedClient = snapshot.getByClientJwt()
                        let storedOwner = snapshot.getInstanceId().flatMap {
                            TunnelIntentOwner.make(
                                instanceId: $0.string(), clientJwt: storedClient,
                                networkSpaceJson: networkSpaceJson
                            )
                        }
                        if !storedClient.isEmpty && storedOwner == nil {
                            throw TunnelLocalAuthIdentityError.incomplete
                        }
                        self.recordRecoveryStage("auth-observation", "accepted")
                        let storedNetworkId = storedOwner?.networkId
                        return TunnelLocalAuthIdentitySnapshot(
                            isEmpty: snapshot.getEmpty(),
                            instanceId: snapshot.getInstanceId()?.string(),
                            knownClientOwnerConflict: storedOwner.flatMap { stored in
                                configuredOwner.map { !stored.matches($0) }
                            } ?? false,
                            sameNetwork: storedNetworkId != nil && storedNetworkId == configuredOwner?.networkId
                        )
                    } catch {
                        self.recordRecoveryStage("auth-observation", "failed")
                        throw error
                    }
                },
                clearStaleState: {
                    do {
                        guard let initialAuthSnapshot else {
                            throw TunnelLocalAuthIdentityError.superseded
                        }
                        let result = try networkSpace.resetLocalStateIfCurrent(initialAuthSnapshot)
                        try requireTunnelResetCompleted(result.getReset())
                        didResetAuth = true
                        keyMaterial = result.getDeviceLocalKeyMaterial()
                        self.recordRecoveryStage("auth-reset", "completed")
                    } catch {
                        self.recordRecoveryStage("auth-reset", "failed")
                        throw error
                    }
                },
                clearStaleIdentity: {
                    // The reset kept the identity file; another network's
                    // device must not run on it, now or after a failed start,
                    // so it goes with the rest of the reset store.
                    do {
                        try localState.logout()
                        keyMaterial = nil
                        self.recordRecoveryStage("identity-reset", "completed")
                    } catch {
                        self.recordRecoveryStage("identity-reset", "failed")
                        throw error
                    }
                },
                selectClientJwt: {
                    // Read-only selection. The constructor commits its client
                    // and instance only when the replacement can publish.
                    try checkedTunnelSdkValue {
                        localState.selectClientJwt(forInstance: byJwt, instanceId: instanceId, error: $0)
                    }
                },
                startSession: { selectedClientJwt in
                    if !didResetAuth {
                        self.recordRecoveryStage("auth-reset", "preserved")
                        do {
                            keyMaterial = try localState.readDeviceLocalKeyMaterial().getKeyMaterial()
                            self.recordRecoveryStage("key-load", keyMaterial == nil ? "missing" : "present")
                        } catch {
                            self.recordRecoveryStage("key-load", "failed")
                            throw error
                        }
                    }
                    #if os(macOS)
                    // the identity the app's provider presents while the VPN
                    // is off (sdk client_identity.go): this device presents the
                    // same one. One of another network is refused, and the
                    // stored one stands.
                    if let identityJson = providerConfiguration[TunnelClientLeases.clientIdentityConfigurationKey] as? String,
                       !identityJson.isEmpty {
                        var importError: NSError?
                        let imported = SdkImportClientIdentityJson(localState, identityJson, selectedClientJwt, &importError)
                        if importError == nil, let imported {
                            keyMaterial = imported
                            self.recordRecoveryStage("key-load", "configured")
                        } else {
                            self.recordRecoveryStage("key-load", "configured-refused")
                        }
                    }
                    #endif
                    self.recordRecoveryStage("auth-observation", "accepted")
                    // the per-device memory target (split dns 2 : client 9 :
                    // platform carriers 5 : provider 4 inside the sdk, with the
                    // provider share backing the client pair while providing is
                    // off), set explicitly where the device is created: 32 MiB on
                    // iOS, 128/256 MiB on macOS (see TunnelDeviceMemoryTarget). The
                    // process-level SdkSetMemoryLimit above sizes the shared
                    // message pools and go soft limit
                    guard let deviceSettings = SdkDefaultDeviceLocalSettingsWithMemoryTarget(
                        TunnelDeviceMemoryTarget.byteCount
                    ) else {
                        throw NSError(
                            domain: "network.ur.extension", code: 8,
                            userInfo: [NSLocalizedDescriptionKey: "Failed to create device settings"]
                        )
                    }
                    // rpc is started explicitly below with the per-session server pem
                    deviceSettings.enableRpc = false
                    deviceSettings.keyMaterial = keyMaterial
                    // what lets the network's other devices reach this one, in
                    // the extension's own container and keychain
                    deviceSettings.forwardStateDir = TunnelForwardKeyStore.stateFolder()
                    let newDevice = SdkNewDeviceLocalWithForwardKeyStore(
                        networkSpace,
                        selectedClientJwt,
                        "ios-network-extension",
                        deviceModel() ?? "ios-unknown",
                        deviceAppVersion,
                        instanceId,
                        deviceSettings,
                        TunnelForwardKeyStore(),
                        &err
                    )
                    if let err {
                        newDevice?.close()
                        throw err
                    }
                    guard let newDevice else {
                        throw NSError(
                            domain: "network.ur.extension", code: 8,
                            userInfo: [NSLocalizedDescriptionKey: "Failed to create device"]
                        )
                    }
                    // the lease is let go only once this device's close has
                    // completed, whichever path closes it
                    _ = hold?.bindDevice(newDevice)
                    return newDevice
                }
            )
        } catch {
            self.recordRecoveryStage("startup", "failed")
            logger.error("[PacketTunnelProvider]failed to prepare local auth state")
            completionHandler(error)
            return
        }
        #if os(iOS)
        // The hotspot proxy's join notification (TunnelHotspotProxyJoinNotifier):
        // listening before the proxy starts below, so no join is missed, and
        // closed with the device, whichever path closes it
        let hotspotProxyJoinNotifier = TunnelHotspotProxyJoinNotifier(device: device)
        hotspotProxyJoinNotifier.start()
        #endif
        // DeviceLocal starts background work during construction. Until the
        // complete session close closure is installed below, any early return
        // must close it and its manager. This owner is later retained by the
        // session close closure, not disarmed before RPC/settings setup.
        let startupCleanup = TunnelStartupCleanup {
            #if os(iOS)
            hotspotProxyJoinNotifier.close()
            #endif
            device.close()
            // The manager joins its API and async-storage workers. This
            // lifecycle path is outside SDK auth callbacks; it must not be
            // moved into one of those callbacks, where it could self-join.
            networkSpaceManager?.close()
        }
        managerStartupCleanup.commit()

        let acceptedOwner = TunnelIntentOwner.make(
            instanceId: configuredInstanceId, clientJwt: device.getClientJwt(),
            networkSpaceJson: networkSpaceJson
        )
        let savedLocationHasCurrentOwner = !(initialAuthSnapshot?.getEmpty() ?? true) && !didResetAuth
        let readDiagnostics = {
            RecoverySession.Diagnostics(
                consumerPresent: device.getConnectEnabled(),
                hasLocation: device.getConnectLocation() != nil,
                providerCount: Int64(device.getWindowStatus()?.providerStateAdded ?? -1)
            )
        }
        var admitted: (packet: UInt64, recovery: RecoverySession.Ticket)?
        var publicationRecovery: RecoverySession.Snapshot?
        var publicationSettings: TunnelSettingsSessionTransition?
        guard providerSessions.publish(
            ProviderSession(device: device, localState: localState, configuration: deviceConfiguration),
            ticket: providerTicket,
            prepareWithLock: {
                let packet = self.beginPacketReads()
                let settings = self.prepareTunnelSettingsSession(active: true)
                let (recovery, previous) = self.recoverySession.prepareBegin(
                    owner: acceptedOwner, savedLocationHasCurrentOwner: savedLocationHasCurrentOwner,
                    readDiagnostics: readDiagnostics
                )
                publicationSettings = settings
                publicationRecovery = previous
                admitted = (packet, recovery)
            }
        ), let admitted else {
            startupCleanup.cleanUpNow()
            completionHandler(TunnelLocalAuthIdentityError.superseded)
            return
        }
        let packetReadGeneration = admitted.packet
        let packetOrigin = TunnelPacketReadOrigin(device: device, generation: packetReadGeneration)
        let sessionTicket = admitted.recovery
        self.recoverySession.completeRetirement(publicationRecovery)
        self.completeTunnelSettingsTransition(publicationSettings, errorDescription: "Tunnel network settings session was superseded")
        self.reasserting = true
        memoryMonitor?.sample(event: "device-created")
        // The SDK's memory brake samples the footprint from here a few times
        // a second; the SDK's iOS defaults engage it, other platforms ignore
        // the source (sdk memory_brake.go)
        device.setPhysicalFootprintSource(ExtensionPhysicalFootprintSource())
        // the session the memory report describes: this device's profile,
        // ledgers, brake and windows (the sdk holds it weakly)
        SdkSetExtensionMemoryReportDevice(device)
        // The hotspot proxy (sdk hotspot): the devices on this device's
        // Personal Hotspot or Internet Sharing use the tunnel through an HTTP
        // or SOCKS5 proxy here. The sdk keeps it off until the owner turns it
        // on in the app, finds the hotspot itself, and closes it with the
        // device. Started before the rpc server, so the app's queued choice
        // finds it at the first sync.
        _ = HotspotStartHotspotProxy(device)
        let currentProvider = {
            guard let state = self.providerSessions.snapshot(ticket: providerTicket) else { return false }
            return state.value.shouldSaveKeyMaterial && !device.getDone()
        }
        let currentAuthSnapshot = { () throws -> SdkLocalAuthStateSnapshot in
            do {
                guard self.recoverySession.isCurrent(sessionTicket),
                      currentProvider() else {
                    throw TunnelLocalAuthIdentityError.superseded
                }
                let snapshot = try networkSpace.getAuthStateSnapshot()
                guard snapshot.getInstanceId()?.string() == configuredInstanceId else {
                    throw TunnelLocalAuthIdentityError.superseded
                }
                if let acceptedOwner {
                    guard let currentOwner = TunnelIntentOwner.make(
                        instanceId: configuredInstanceId, clientJwt: snapshot.getByClientJwt(),
                        networkSpaceJson: networkSpaceJson
                    ), acceptedOwner.matches(currentOwner) else {
                        throw TunnelLocalAuthIdentityError.superseded
                    }
                } else if snapshot.getByClientJwt() != device.getClientJwt() {
                    throw TunnelLocalAuthIdentityError.superseded
                }
                self.recordRecoveryStage("auth-observation", "accepted")
                return snapshot
            } catch {
                let result = (error as NSError).localizedDescription == "auth snapshot was superseded or is not settled"
                    ? "superseded" : "failed"
                self.recordRecoveryStage("auth-observation", result)
                throw error
            }
        }
        let readSharedIntent = { () throws -> TunnelIntent? in
            do {
                let intent = try self.loadSharedIntentChecked()
                self.recordRecoveryStage("intent-load", intent == nil ? "missing" : "present")
                return intent
            } catch {
                self.recordRecoveryStage("intent-load", "failed")
                throw error
            }
        }
        let restoreDestinationOnce = { (expected: RecoverySession.DestinationTicket?) throws -> Void in
            guard let state = self.recoverySession.snapshot(ticket: sessionTicket),
                  expected == nil || expected == state.destinationTicket else {
                throw TunnelLocalAuthIdentityError.superseded
            }
            let destinationTicket = state.destinationTicket
            let currentDestinationTicket = {
                self.recoverySession.isCurrent(destinationTicket)
                    && currentProvider() && self.isPacketReadActive(generation: packetReadGeneration)
            }
            _ = try currentAuthSnapshot()
            let sharedIntent = try readSharedIntent()
            let intent: TunnelDestinationIntent
            if let sharedIntent, sharedIntent.applies(to: acceptedOwner) {
                intent = sharedIntent.connect ? .connect : .disconnect
            } else {
                intent = .none
            }
            let plan = try restoreTunnelDestination(
                intent: intent,
                savedLocationHasCurrentOwner: state.savedLocationHasCurrentOwner,
                loadSaved: { device.getConnectLocation() },
                loadDefault: {
                    guard !state.defaultPreferenceUnavailable else {
                        throw TunnelLocalAuthIdentityError.unavailable
                    }
                    return device.getDefaultLocation()
                },
                bestAvailable: {
                    let id = SdkConnectLocationId()
                    id.bestAvailable = true
                    let location = SdkConnectLocation()
                    location.connectLocationId = id
                    return location
                },
                isCurrent: {
                    guard currentDestinationTicket() else { return false }
                    do { return try self.loadSharedIntentChecked() == sharedIntent }
                    catch {
                        self.recordRecoveryStage("intent-load", "failed")
                        return false
                    }
                },
                apply: { plan in
                    let location = plan.location
                    guard self.recoverySession.acceptDestination(
                        destinationTicket, present: location != nil, observedIntent: sharedIntent,
                        savedLocationIsVerified: plan.stage == .saved
                    ) else { throw TunnelLocalAuthIdentityError.superseded }
                    if plan.stage == .saved && device.getConnectEnabled() { return }
                    if plan.stage == .localOnly && device.getConnectLocation() == nil { return }
                    // Only a missing consumer for a current intended route
                    // needs reconstruction. Healthy existing clients retain
                    // the SDK's idempotent destination path.
                    do {
                        try applyTunnelRecoveryDestination(device, location: location)
                        if let current = self.recoverySession.snapshot(ticket: sessionTicket) {
                            self.recoverySession.savedLocationPersisted(current.destinationTicket)
                            self.recordRecoveryStage("destination-persist", "completed", snapshot: current)
                        }
                    } catch {
                        // A checked mutation can commit storage and then
                        // fail during live application. Its SDK operation
                        // record distinguishes those stages; error alone
                        // cannot establish whether persistence completed.
                        if let current = self.recoverySession.snapshot(ticket: sessionTicket) {
                            self.recordRecoveryStage("destination", "failed", snapshot: current)
                        }
                        throw error
                    }
                },
                report: { self.recordRecoveryStage($0, $1) }
            )
            self.recordRecoveryStage("destination", plan.location == nil ? "local" : "restored")
        }
        // Retain the existing callback shape. Post-start work below supplies
        // its original destination ticket and waits for actual publication.
        let restoreDestination = { () throws -> Void in
            try restoreDestinationOnce(nil)
        }

        // Load only authenticated existing preferences (or the known-empty
        // result of a completed reset). Fresh auth cannot adopt orphan files.
        // The SDK owns current/default read, atomic save, and live adoption.
        device.setTunnelStarted(true)
        device.setProvidePaused(true)
        // Confined to the initial caller and then the serial startup worker.
        // A changed finish-time intent repeats destination reconciliation,
        // never a successful Load/autosave preparation.
        var initialPreferencesPrepared = false
        let restoreInitialPreferences = { () throws -> Void in
            if initialPreferencesPrepared {
                try restoreDestinationOnce(nil)
                return
            }
            let initialSharedIntent = try readSharedIntent()
            let initialIntent: TunnelDestinationIntent
            if let initialSharedIntent, initialSharedIntent.applies(to: acceptedOwner) {
                initialIntent = initialSharedIntent.connect ? .connect : .disconnect
            } else {
                initialIntent = .none
            }
            let currentStartup = {
                self.recoverySession.isCurrent(sessionTicket)
                    && currentProvider()
                    && self.isPacketReadActive(generation: packetReadGeneration)
            }
            let snapshot = try currentAuthSnapshot()
            let loaded: SdkDeviceLocalLoadResult? = try loadTunnelPreferences(
                intent: initialIntent,
                loadOwnedPreferences: !(initialAuthSnapshot?.getEmpty() ?? true) || didResetAuth,
                isCurrent: {
                    guard currentStartup() else { return false }
                    return try readSharedIntent() == initialSharedIntent
                },
                persistDisconnect: { try snapshot.setConnectLocation(nil) },
                load: {
                    let result = try device.load()
                    guard result.getLoaded() else {
                        throw TunnelLocalAuthIdentityError.unavailable
                    }
                    return result
                },
                enableAutoSave: { try device.setAutoSave(true) },
                report: { self.recordRecoveryStage($0, $1) }
            )
            let defaultUnavailable = loaded.map { !$0.getDefaultError().isEmpty } ?? false
            guard self.recoverySession.observeDefaultPreference(sessionTicket, unavailable: defaultUnavailable) else {
                throw TunnelLocalAuthIdentityError.superseded
            }
            if let loaded {
                self.recordRecoveryStage("saved-load", loaded.getHasConnectLocation() ? "present" : "missing")
                self.recordRecoveryStage("default-load", defaultUnavailable ? "failed" : (loaded.getHasDefaultLocation() ? "present" : "missing"))
                if defaultUnavailable { self.recordRecoveryStage("consumer", "preserved") }
            }
            initialPreferencesPrepared = true
            try restoreDestinationOnce(nil)
        }
        let finishStartup = { [self] in
            // The SDK's checked Load owns the full local preference catalog.
            // Native code retains intent, keys/auth and OS/path observations;
            // it must not replay orphan preferences after an unowned skip.

    //        let packetContext = ManagedAtomic<Int>(0)
    //        let startPacketFlow = {
    ////            packetContext.wrappingIncrement(ordering: .relaxed)
    //            self.readToDevice()
    //        }

            let reconcileReadiness = {
                guard let state = self.recoverySession.snapshot(ticket: sessionTicket),
                      self.device === device, !device.getDone(),
                      self.isPacketReadActive(generation: packetReadGeneration) else { return }
                let destinationPresent = device.getConnectLocation() != nil
                if destinationPresent && self.connectHold.end() {
                    // the connect's destination is in the device, which holds
                    // the traffic from here: the plan below is its own
                    self.recordRecoveryStage("connect-hold", "destination")
                }
                let providerCount = device.getWindowStatus()?.providerStateAdded ?? 0
                let next = tunnelReadiness(
                    connectIntended: state.connectIntended || destinationPresent,
                    consumerPresent: device.getConnectEnabled(), providerCount: providerCount
                )
                let dnsOwned = device.getTunnelDnsClaimed()
                let level = TunnelReadinessOwner.State(readiness: next, dnsOwned: dnsOwned)
                guard let ticket = state.readiness.begin(level) else {
                    // the level is already applied, but a failed recovery may
                    // have raised `reasserting` since; only an applied level
                    // ever lowered it, so re-assert the level's own value
                    if state.readiness.isApplied(level), self.reasserting != (next == .establishing) {
                        self.reasserting = next == .establishing
                    }
                    return
                }
                guard self.providerSessions.update(providerTicket, { $0.connected = next == .connected }) else { return }
                self.reasserting = true
                self.recordRecoveryStage("readiness", next.rawValue)
                self.recordRecoveryStage("dns", dnsOwned ? "owned" : "unowned")
                self.applyTunnelNetworkSettings(device: device, providerTicket: providerTicket) { error in
                    guard self.recoverySession.isCurrent(sessionTicket), self.device === device,
                          self.isPacketReadActive(generation: packetReadGeneration) else { return }
                    switch state.readiness.complete(ticket, succeeded: error == nil) {
                    case .stale:
                        return
                    case .failed(let retry):
                        self.recordRecoveryStage("settings", "failed")
                        if retry { self.scheduleSettingsRetry() }
                    case .applied:
                        self.reasserting = next == .establishing
                        self.recordRecoveryStage("settings", "applied")
                    }
                }
            }
            guard recoverySession.installCallbacks(
                ticket: sessionTicket, restoreDestination: restoreDestination,
                reconcileReadiness: reconcileReadiness
            ) else {
                startupCleanup.cleanUpNow()
                completionHandler(TunnelLocalAuthIdentityError.superseded)
                return
            }
            let setLocal = { self.recoverySession.snapshot(ticket: sessionTicket)?.reconcileReadiness?() }

            let recoveryQueue = DispatchQueue(label: "network.ur.extension.destination-recovery", qos: .utility)
            let currentRecovery = { (ticket: RecoverySession.DestinationTicket) in
                ticket.session == sessionTicket && self.recoverySession.isCurrent(ticket)
                    && currentProvider() && self.isPacketReadActive(generation: packetReadGeneration)
            }
            let recoveryEffects = RecoveryEffects(
                enqueue: { action in recoveryQueue.async { action() } },
                schedule: { delay, fire in
                    let work = DispatchWorkItem(block: fire)
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay, execute: work)
                    return { work.cancel() }
                },
                now: { ProcessInfo.processInfo.systemUptime },
                minimumInterval: self.timing.minimumPathRecoveryInterval,
                isCurrent: currentRecovery,
                perform: { ticket, reasons in
                    self.completeDestinationRecovery(
                        device: device, providerTicket: providerTicket, ticket: ticket,
                        reasons: reasons, isCurrent: { currentRecovery(ticket) }
                    )
                }
            )
            let destinationRecovery = DestinationRecovery(
                enqueue: { action in recoveryQueue.async { action() } },
                scheduleDeadline: { expire in
                    let deadline = DispatchWorkItem(block: expire)
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + self.timing.authObservationDeadline, execute: deadline)
                    return { deadline.cancel() }
                },
                isCurrent: currentRecovery,
                observe: { ticket in
                    try self.reconcileIntendedDestinationIfNeeded(
                        device: device, ticket: ticket, isCurrent: { currentRecovery(ticket) },
                        restoreDestination: { try restoreDestinationOnce(ticket) }
                    )
                },
                completed: { ticket, reasons in
                    recoveryEffects.submit(ticket, reasons: reasons)
                },
                failed: { ticket in
                    DispatchQueue.main.async {
                        guard currentRecovery(ticket) else { return }
                        self.reasserting = true
                        self.recordRecoveryStage("destination", "failed")
                    }
                },
                report: { ticket, phase in
                    guard currentRecovery(ticket) else { return }
                    self.recordRecoveryStage("auth-observation", phase == .waiting ? "waiting" : "timeout")
                }
            )
            // Subscribe before publishing the request entry point. Healthy
            // refreshes only maintain the existing mirror; no pending request
            // means no recovery work. A failed mirror cannot lose settlement.
            let jwtRefreshSub = device.add(TunnelDeviceAuthSettlementObserver(
                device: device, isCurrent: currentProvider,
                settled: { destinationRecovery.settled() },
                accepted: { jwt in
                    if !SharedTunnelJwtStore.save(byJwt: jwt, instanceId: configuredInstanceId) {
                        self.logger.error("[PacketTunnelProvider]could not save refreshed shared tunnel JWT")
                    }
                }
            ))
            let recoveryLogoutSub = device.add(TunnelStartupAuthLogoutListener {
                destinationRecovery.cancel()
                recoveryEffects.cancel()
            })
            guard self.providerSessions.update(providerTicket, {
                $0.destinationRecovery = destinationRecovery
                $0.recoveryEffects = recoveryEffects
            }) else {
                destinationRecovery.cancel()
                recoveryEffects.cancel()
                jwtRefreshSub?.close()
                recoveryLogoutSub?.close()
                startupCleanup.cleanUpNow()
                completionHandler(TunnelLocalAuthIdentityError.superseded)
                return
            }

            let locationChangeSub = device.add(ConnectLocationChangeListener { _ in
                // Reserve the choice ticket at callback receipt, before main.
                guard let destinationTicket = self.recoverySession.noteDestinationChange(ticket: sessionTicket) else { return }
                destinationRecovery.retireStalePending()
                recoveryEffects.retireStalePending()
                DispatchQueue.main.async {
                    guard self.recoverySession.isCurrent(destinationTicket),
                          self.device === device, !device.getDone(), self.shouldSaveKeyMaterial else { return }
                    // Consume the current level, not a queued obsolete payload.
                    let location = device.getConnectLocation()
                    guard self.recoverySession.observeLocation(destinationTicket, present: location != nil, at: Date()) else { return }
                    if location == nil {
                        // An explicit live nil destination is local/disconnected,
                        // not a request to replay the same old connect intent.
                        do {
                            try self.recoverySession.observeIntentAfterLiveDisconnect(
                                destinationTicket, readIntent: { try self.loadSharedIntentChecked() }
                            )
                        } catch { self.recordRecoveryStage("intent-load", "failed") }
                    }
                    self.recoverySession.snapshot(ticket: sessionTicket)?.reconcileReadiness?()
                }
            })
            let localStateSaveSub = device.add(TunnelLocalStateSaveListener { result in
                guard let result, let state = self.recoverySession.snapshot(ticket: sessionTicket),
                      self.device === device, !device.getDone(), self.shouldSaveKeyMaterial else { return }
                // Consume this callback's immutable operation, not the last-result
                // getter, which a later mutation may already have replaced. The
                // SDK's fixed failure record also preserves its local sequence.
                let succeeded = reportTunnelPreferenceSave(
                    preference: result.getPreference(), autoSaveEnabled: result.getAutoSaveEnabled(),
                    saved: result.getSaved(), hasError: !result.getError().isEmpty,
                    report: { self.recordRecoveryStage($0, $1, snapshot: state) }
                )
                switch result.getPreference() {
                case "connect-location":
                    if succeeded {
                        self.recoverySession.savedLocationPersisted(state.destinationTicket)
                    }
                case "default-location":
                    if succeeded {
                        self.recoverySession.observeDefaultPreference(sessionTicket, unavailable: false)
                    }
                default:
                    break
                }
            })
            let keyPersistence = TunnelDeviceKeyPersistence(
                device: device, isCurrent: currentProvider,
                reportFailure: {
                    self.logger.error("[PacketTunnelProvider]failed to save device key material")
                }
            )
            let provideSecretKeysSub = device.add(keyPersistence)
            if let keyMaterial {
                device.setKeyMaterial(keyMaterial)
            }
            // persist the identity immediately: a freshly generated key must
            // survive this session even if no provide-key event fires, and a
            // loaded key must be re-written after a stale-state wipe
            keyPersistence.save()

            let provideChangeSub = device.add(ProvideChangeListener { provideEnabled in
                if provideEnabled && device.getConnectLocation() == nil {
                    DispatchQueue.main.async {
                        setLocal()
                    }
                }
            })
            // re-apply the network settings when the dns settings change the tunnel
            // dns servers (e.g. unencrypted local servers set or cleared)
            let dnsResolverSettingsChangeSub = device.add(DnsResolverSettingsChangeListener { _ in
                DispatchQueue.main.async {
                    guard self.device === device, !device.getDone() else { return }
                    self.applyTunnelNetworkSettings(device: device, providerTicket: providerTicket) { error in
                        if let error = error {
                            self.logger.error("[PacketTunnelProvider]failed to set tunnel network settings: \(error.localizedDescription)")
                        }
                    }
                }
            })
            // the addresses of the network's own devices, one route each beside
            // the others. No reasserting: the tunnel itself stays as it is
            let bridgeRoutesChangeSub = device.add(TunnelBridgeRoutesListener {
                DispatchQueue.main.async {
                    guard self.device === device, !device.getDone() else { return }
                    self.applyTunnelNetworkSettings(device: device, providerTicket: providerTicket) { error in
                        if let error = error {
                            self.logger.error("[PacketTunnelProvider]failed to set tunnel network settings: \(error.localizedDescription)")
                        }
                    }
                }
            })
            // re-apply the network settings when the kill switch changes: it
            // decides whether a tunnel up only to provide takes the device's
            // traffic (DeviceLocal.TunnelCapturesTraffic)
            let routeLocalChangeSub = device.add(RouteLocalChangeListener { _ in
                DispatchQueue.main.async {
                    guard self.device === device, !device.getDone() else { return }
                    self.applyTunnelNetworkSettings(device: device, providerTicket: providerTicket) { error in
                        if let error = error {
                            self.logger.error("[PacketTunnelProvider]failed to set tunnel network settings: \(error.localizedDescription)")
                        }
                    }
                }
            })
            let updateWindowStatus = { (_: SdkWindowStatus?) in self.recoverySession.snapshot(ticket: sessionTicket)?.reconcileReadiness?() }
            let windowStatusChangeSub = device.add(WindowStatusChangeListener { windowStatus in
                DispatchQueue.main.async {
                    updateWindowStatus(windowStatus)
                }
            })

            // whether this device is on external power, for a provider set to
            // provide only while charging (P077)
            let chargingMonitor = ProvideChargingMonitor()
            let updatePath = { (path: Network.NWPath) in
                let canProvideOnCell = device.getProvideNetworkMode() == "all"
                let canProvideOnNetwork = canProvideOnNetwork(path: path, canProvideOnCell: canProvideOnCell)
                // the battery pauses providing too: in Low Power Mode by
                // default, and off external power when the user chose to
                // provide only while charging. One decision from both, so a
                // path update cannot clear a battery pause (P077)
                let power = ProvidePowerState(
                    lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
                    charging: chargingMonitor.charging
                )
                let powerMode = ProvidePowerModeStore.load()
                let pauseReason = ProvidePausePolicy.pauseReason(
                    networkCanProvide: canProvideOnNetwork,
                    power: power,
                    mode: powerMode
                )
                let chargingText = power.charging.map { $0 ? "true" : "false" } ?? "unknown"
                let reasonText = pauseReason?.rawValue ?? "none"
                // whether this device provides at all (the control mode and the
                // effective sdk provide mode, 0 none), apart from whether this
                // network would let it: networkCanProvide is the path alone, and
                // is true on unmetered Wi-Fi with providing off
                let provideControlMode = device.getProvideControlMode()
                let provideMode = device.getProvideMode()
                self.logger.info(
                    "[PacketTunnelProvider]provider network update provideControlMode=\(provideControlMode, privacy: .public) provideMode=\(provideMode) networkCanProvide=\(canProvideOnNetwork) cell=\(canProvideOnCell) expensive=\(path.isExpensive) constrained=\(path.isConstrained) lowPower=\(power.lowPowerMode) charging=\(chargingText, privacy: .public) powerMode=\(powerMode.rawValue, privacy: .public) provide paused = \(pauseReason != nil) reason=\(reasonText, privacy: .public)"
                )
                device.setProvidePaused(pauseReason != nil)
            }
            let pathMonitor = NWPathMonitor.init(prohibitedInterfaceTypes: [.loopback, .other])
            let pathMonitorQueue = DispatchQueue(label: "network.ur.extension.pathMonitor")
            // Signature of the physical path (the tunnel's utun is .other, excluded
            // above): the interfaces the path actually uses, not every available
            // interface in preference order, their gateways and their own addresses.
            // Commit a satisfied signature only after it is stable so Wi-Fi/cellular
            // transition bursts produce one transport recovery at most; a gateway
            // reported late refines the path instead of recovering it again
            // (TunnelPhysicalPathTransition). Mutable state is pathMonitorQueue-confined.
            var pathTransition = TunnelPhysicalPathTransition(lateGatewayGrace: self.timing.lateGatewayGrace)
            // the newest observation of the path that is settling: a repeated
            // update refreshes these without restarting its settle timer
            var pendingQuality: TunnelNetworkQuality?
            var pendingDiagnostic: TunnelPathDiagnostic?
            var lastPathConstrained: Bool = false
            var qualityTracker = TunnelNetworkQualityTracker()
            // the settled path, for the uploaded logs: a line each time it
            // changes, bounded per session (TunnelDiagnosticLog)
            var pathLineFilter = TunnelDiagnosticLineFilter(limit: TunnelDiagnosticLog.pathLineLimit)
            let writePathLine = { (diagnostic: TunnelPathDiagnostic) in
                if let line = pathLineFilter.admit(diagnostic.line) {
                    self.diagnosticLog.write(tag: TunnelDiagnosticLog.pathTag, line: line)
                }
                // a network switch in the memory report: the kinds of
                // interface the settled path uses changed, every time, past
                // the path lines' bound too. The sample and the report's
                // write go off this queue, so they never hold up the
                // switch's recovery.
                let network = ExtensionMemoryReportHostInfo.network(
                    interfaceNames: diagnostic.interfaceTypes.map(tunnelInterfaceTypeName)
                )
                if ExtensionMemoryReportHost.shared.state.setNetwork(network) {
                    DispatchQueue.global(qos: .utility).async { [weak self] in
                        self?.memoryMonitor?.sample(event: "network-changed")
                    }
                }
            }
#if os(iOS)
            let telephonyInfo = CTTelephonyNetworkInfo()
#endif
            var wifiSignalLevel: Int? = nil
#if os(iOS)
            var wifiQualityFetchInFlight = false
#endif
            // degraded performance: a device in low power mode, thermally throttled, or on
            // a constrained (Low Data Mode) path answers control pings slowly — ease the
            // SDK's liveness probe timings so slow is not misread as dead
            let updatePerformanceDegraded = {
                let processInfo = ProcessInfo.processInfo
                let degraded = processInfo.isLowPowerModeEnabled
                    || processInfo.thermalState == .serious
                    || processInfo.thermalState == .critical
                    || lastPathConstrained
                device.setPerformanceDegraded(degraded)
            }
            let pathSignature = { (path: Network.NWPath) -> TunnelPhysicalPathSignature in
                let interfaces = path.availableInterfaces.filter { path.usesInterfaceType($0.type) }
                return TunnelPhysicalPathSignature(
                    interfaces: interfaces.map { "\($0.name):\($0.type)" }.sorted(),
                    gateways: path.gateways.map { "\($0)" }.sorted(),
                    addresses: tunnelInterfaceAddressIdentities(interfaceNames: Set(interfaces.map(\.name)))
                )
            }
            let pathQuality = { (path: Network.NWPath) -> (TunnelNetworkQuality, TunnelPathDiagnostic) in
#if os(iOS)
                let cellularTypes = tunnelActiveCellularTypes(
                    usesCellular: path.usesInterfaceType(.cellular),
                    dataServiceIdentifier: telephonyInfo.dataServiceIdentifier,
                    serviceTypes: telephonyInfo.serviceCurrentRadioAccessTechnology ?? [:]
                )
#else
                let cellularTypes: [String] = []
#endif
                let quality = TunnelNetworkQuality(
                    expensive: path.isExpensive,
                    constrained: path.isConstrained,
                    supportsDns: path.supportsDNS,
                    supportsIpv4: path.supportsIPv4,
                    supportsIpv6: path.supportsIPv6,
                    cellularTypes: cellularTypes,
                    wifiSignalLevel: wifiSignalLevel
                )
                return (quality, TunnelPathDiagnostic(path: path, cellularTypes: cellularTypes))
            }
            // a quality change on the settled path takes the lighter estimator signal
            let observeQuality = { (signature: TunnelPhysicalPathSignature, quality: TunnelNetworkQuality) in
                if qualityTracker.observe(pathSignature: signature.identity, quality: quality) {
                    self.logger.info(
                        "[PacketTunnelProvider][\(self.lifecycleId)] physical network quality changed; remeasuring transfer pacing"
                    )
                    device.networkQualityChanged()
                }
            }
            var handlePathUpdate: ((Network.NWPath) -> Void)!
            handlePathUpdate = { (path: Network.NWPath) in
                guard self.providerSessions.isCurrent(providerTicket) else { return }
                // Tell the sdk whether the phone has any network (none in
                // airplane mode or with no signal). It hides the slow internet
                // notice while there is none, and retries a failed connect
                // when the network comes back. The same value again does nothing.
                device.setOffline(path.status == .unsatisfied)
                #if os(macOS)
                // the network's routes leave out what this Mac uses itself.
                // Nothing where the system doesn't tell all of it
                let localAddresses = SdkNewStringList()
                TunnelLocalAddresses.now()?.forEach { localAddresses?.add($0) }
                device.setBridgeLocalAddresses(localAddresses)
                #endif
                updatePath(path)
                lastPathConstrained = path.isConstrained
                updatePerformanceDegraded()
                if !path.usesInterfaceType(.wifi) {
                    wifiSignalLevel = nil
                }
                guard path.status == .satisfied else {
                    // A Wi-Fi sleep/rejoin can return with the same interface and
                    // gateway, and a tunnel can start with no network at all.
                    // Remember the unavailable edge so signature equality cannot
                    // hide the fact that existing sockets crossed a dead path.
                    let generation = pathTransition.observeUnavailable()
                    // an unusable path (and why) is logged once it settles,
                    // as a usable one is below
                    let diagnostic = TunnelPathDiagnostic(path: path, cellularTypes: [])
                    pathMonitorQueue.asyncAfter(
                        deadline: .now() + self.timing.pathSettleDelay
                    ) {
                        guard self.providerSessions.isCurrent(providerTicket) else { return }
                        guard pathTransition.isCurrent(generation) else { return }
                        writePathLine(diagnostic)
                    }
                    return
                }

                let signature = pathSignature(path)
                let (quality, diagnostic) = pathQuality(path)
                pendingQuality = quality
                pendingDiagnostic = diagnostic
                // this exact path already settling keeps its timer, which
                // reads the newest observation above
                guard let generation = pathTransition.observeUsable(signature: signature) else { return }
                pathMonitorQueue.asyncAfter(
                    deadline: .now() + self.timing.pathSettleDelay
                ) {
                    guard self.providerSessions.isCurrent(providerTicket) else { return }
                    guard let outcome = pathTransition.settle(
                              generation,
                              signature: signature,
                              at: ProcessInfo.processInfo.systemUptime
                          ),
                          let quality = pendingQuality,
                          let diagnostic = pendingDiagnostic else { return }
                    writePathLine(diagnostic)
                    let cause = pathTransition.lastCause?.rawValue ?? "none"
                    switch outcome {
                    case .changed(let restored):
                        let reason = restored ? "physical-path-restored" : "physical-path-change"
                        self.logger.info(
                            "[PacketTunnelProvider][\(self.lifecycleId)] stable physical path transition=\(reason) cause=\(cause); scheduling transport recovery"
                        )
                        self.requestTransportRecovery(reason: reason)
                        // a new path's quality is only its baseline
                        _ = qualityTracker.observe(pathSignature: signature.identity, quality: quality)
                    case .refined:
                        self.logger.info(
                            "[PacketTunnelProvider][\(self.lifecycleId)] stable physical path refined cause=\(cause); no transport recovery"
                        )
                        observeQuality(signature, quality)
                    case .baseline, .unchanged:
                        observeQuality(signature, quality)
                    }
                }
            }
#if os(iOS)
            // Radio-type and Wi-Fi-bar changes are quality, not path: they
            // re-measure on the settled path and never restart the settle timer
            // of a pending hard change. A path the monitor has not reported yet
            // still goes through the path update.
            let handleQualityUpdate = { (path: Network.NWPath) in
                guard self.providerSessions.isCurrent(providerTicket),
                      path.status == .satisfied else { return }
                let signature = pathSignature(path)
                let (quality, diagnostic) = pathQuality(path)
                if pathTransition.pendingSignature == signature {
                    pendingQuality = quality
                    pendingDiagnostic = diagnostic
                    return
                }
                guard pathTransition.pendingSignature == nil,
                      pathTransition.stableSignature == signature else {
                    handlePathUpdate(path)
                    return
                }
                writePathLine(diagnostic)
                observeQuality(signature, quality)
            }
#endif
            pathMonitor.pathUpdateHandler = { path in
                handlePathUpdate(path)
            }
            pathMonitor.start(queue: pathMonitorQueue)
            // Apple exposes Wi-Fi strength as a snapshot rather than a change
            // listener. Sample one five-bar value at a low cadence; the first
            // successful value is a baseline and later bar crossings remeasure.
#if os(iOS)
            let wifiQualityTimer = DispatchSource.makeTimerSource(queue: pathMonitorQueue)
            let wifiQualitySampleInterval = self.timing.wifiQualitySampleInterval
            wifiQualityTimer.schedule(
                deadline: .now(),
                repeating: wifiQualitySampleInterval > 0
                    ? .milliseconds(Int(wifiQualitySampleInterval * 1000))
                    : .never,
                leeway: .milliseconds(Int(self.timing.wifiQualitySampleLeeway * 1000))
            )
            wifiQualityTimer.setEventHandler {
                guard self.providerSessions.isCurrent(providerTicket) else { return }
                let path = pathMonitor.currentPath
                guard path.status == .satisfied, path.usesInterfaceType(.wifi),
                      !wifiQualityFetchInFlight else { return }
                wifiQualityFetchInFlight = true
                let fetchGeneration = pathTransition.generation
                NEHotspotNetwork.fetchCurrent { network in
                    pathMonitorQueue.async {
                        wifiQualityFetchInFlight = false
                        guard self.providerSessions.isCurrent(providerTicket) else { return }
                        // A result requested on an older path is not evidence
                        // about the current Wi-Fi association.
                        guard pathTransition.isCurrent(fetchGeneration) else { return }
                        let currentPath = pathMonitor.currentPath
                        guard currentPath.status == .satisfied,
                              currentPath.usesInterfaceType(.wifi) else { return }
                        let nextLevel = tunnelWifiSignalLevel(network?.signalStrength)
                        guard nextLevel != wifiSignalLevel else { return }
                        wifiSignalLevel = nextLevel
                        handleQualityUpdate(currentPath)
                    }
                }
            }
            wifiQualityTimer.resume()
#endif
            // NEProvider.defaultPath is the VPN-aware default-path signal; it can lead the
            // physical monitor on transitions, so a change prompts a re-check of the
            // physical path signature now, and again once the monitor has had time to
            // catch up. A path already settling keeps its timer (the signature dedups
            // the extra notifications).
            let defaultPathObservation = self.observe(\.defaultPath) { _, _ in
                pathMonitorQueue.async {
                    handlePathUpdate(pathMonitor.currentPath)
                }
                pathMonitorQueue.asyncAfter(deadline: .now() + self.timing.defaultPathRecheckDelay) {
                    handlePathUpdate(pathMonitor.currentPath)
                }
            }
            // low power / thermal transitions ease or restore the probe timings,
            // and Low Power Mode pauses or resumes providing (P077)
            let powerStateObserver = NotificationCenter.default.addObserver(
                forName: Notification.Name.NSProcessInfoPowerStateDidChange,
                object: nil,
                queue: nil
            ) { _ in
                pathMonitorQueue.async {
                    updatePerformanceDegraded()
                    guard self.providerSessions.isCurrent(providerTicket) else { return }
                    updatePath(pathMonitor.currentPath)
                }
            }
            // a charger connecting or disconnecting decides the pause again
            chargingMonitor.start {
                pathMonitorQueue.async {
                    guard self.providerSessions.isCurrent(providerTicket) else { return }
                    updatePath(pathMonitor.currentPath)
                }
            }
            let thermalStateObserver = NotificationCenter.default.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification,
                object: nil,
                queue: nil
            ) { _ in
                pathMonitorQueue.async { updatePerformanceDegraded() }
            }
            // a set clock moves what the forwarding role waits for (wake() is
            // the other check: its waits stand still while the device sleeps)
            let clockObserver = NotificationCenter.default.addObserver(
                forName: .NSSystemClockDidChange,
                object: nil,
                queue: nil
            ) { _ in
                pathMonitorQueue.async {
                    guard self.providerSessions.isCurrent(providerTicket) else { return }
                    device.checkClock()
                }
            }
#if os(iOS)
            let cellularTypeObserver = NotificationCenter.default.addObserver(
                forName: .CTServiceRadioAccessTechnologyDidChange,
                object: nil,
                queue: nil
            ) { _ in
                pathMonitorQueue.async { handleQualityUpdate(pathMonitor.currentPath) }
            }
#endif
            pathMonitorQueue.async { updatePerformanceDegraded() }
            // wake() refreshes path/power state. A stable signature change requests
            // one transport recovery; an unchanged healthy path remains untouched.
            let networkStateRefresh = {
                pathMonitorQueue.async {
                    handlePathUpdate(pathMonitor.currentPath)
                }
            }
            let provideNetworkModeChangeSub = device.add(ProvideNetworkModeChangeListener { _ in
                DispatchQueue.main.async {
                    updatePath(pathMonitor.currentPath)
                }
            })


    //        let packetWriteLock = NSLock()
            let packetReceiverSub = device.add(PacketBatchBytesReceiver { packetBatchBytes in
                packetOrigin.withActiveDevice(self.packetReads) { _ in
                    autoreleasepool {
                        var packets: [Data] = []
                        var protocols: [NSNumber] = []
                        packets.reserveCapacity(TunnelPacketBatchCodec.maxPacketCount)
                        protocols.reserveCapacity(TunnelPacketBatchCodec.maxPacketCount)
                        let valid = TunnelPacketBatchCodec.decode(packetBatchBytes) { packet, ipVersion in
                            packets.append(packet)
                            protocols.append((ipVersion == 4 ? AF_INET : AF_INET6) as NSNumber)
                        }
                        if valid && !packets.isEmpty {
                            // Retired callbacks never decode/inject. Admission
                            // cannot preempt a write already in progress. This
                            // remains Connect's synchronous TUN receive exception;
                            // no native lock spans the NE write/Transfer handoff.
                            self.packetFlow.writePackets(packets, withProtocols: protocols)
                        }
                    }
                }
            })

            // publish location, providers, throughput and balance for the widgets
            let snapshotWriter = WidgetSnapshotWriter(device: device, logger: logger)
            snapshotWriter.start()
#if os(iOS)
            // the slow internet Live Activity, from the device's transport
            // delay listener (apple/DELAY.md §5.5, spike S1)
            let transportDelayActivity = TransportDelayActivityController(device: device, diagnosticLog: diagnosticLog)
            transportDelayActivity.start()
            // a connection this tunnel holds with the app closed counts for
            // the re-engagement reminders; nil without the app group
            let reengageRecorder = TunnelReengageRecorder(device: device)
            reengageRecorder?.start()
#endif

            let closeSession = {
                destinationRecovery.cancel()
                recoveryEffects.cancel()
                snapshotWriter.close()
#if os(iOS)
                transportDelayActivity.close()
                reengageRecorder?.close()
#endif
                packetReceiverSub?.close()
                defaultPathObservation.invalidate()
                NotificationCenter.default.removeObserver(powerStateObserver)
                NotificationCenter.default.removeObserver(thermalStateObserver)
                NotificationCenter.default.removeObserver(clockObserver)
                chargingMonitor.stop()
#if os(iOS)
                NotificationCenter.default.removeObserver(cellularTypeObserver)
#endif
                self.recoverySession.retire(sessionTicket)
#if os(iOS)
                wifiQualityTimer.cancel()
#endif
                pathMonitor.cancel()
                provideChangeSub?.close()
                provideSecretKeysSub?.close()
                jwtRefreshSub?.close()
                recoveryLogoutSub?.close()
                locationChangeSub?.close()
                localStateSaveSub?.close()
                dnsResolverSettingsChangeSub?.close()
                bridgeRoutesChangeSub?.close()
                routeLocalChangeSub?.close()
                windowStatusChangeSub?.close()
                provideNetworkModeChangeSub?.close()
    //            packetContext.wrappingIncrement(ordering: .relaxed)
                startupCleanup.cleanUpNow()
            }
            guard self.providerSessions.update(providerTicket, {
                $0.close = closeSession
                $0.snapshotWriter = snapshotWriter
#if os(iOS)
                $0.transportDelayActivity = transportDelayActivity
                $0.reengageRecorder = reengageRecorder
#endif
                $0.networkStateRefresh = networkStateRefresh
            }) else {
                closeSession()
                completionHandler(TunnelLocalAuthIdentityError.superseded)
                return
            }

            // Open RPC only after explicit Load, autosave, intent reconciliation and
            // observation/readiness listeners. Its first preference mutation cannot
            // predate autosave. Publish only the accepted client after RPC works.
            do {
                try finishTunnelLocalAuthSession(
                    configureRpc: {
                        try device.setRpcServer(rpcServerPem, clientCertPem: rpcClientPem, hostPort: rpcListenHostPort)
                    },
                    publishedClientJwt: { device.getClientJwt() },
                    publishClient: { publishedClientJwt in
                        deviceConfiguration["by_jwt"] = publishedClientJwt
                        guard self.providerSessions.update(providerTicket, { $0.configuration = deviceConfiguration }) else {
                            throw TunnelLocalAuthIdentityError.superseded
                        }
                        if !SharedTunnelJwtStore.save(byJwt: publishedClientJwt, instanceId: configuredInstanceId) {
                            self.recordRecoveryStage("auth-observation", "failed")
                        }
                    }
                )
                self.recordRecoveryStage("rpc", "completed")
            } catch {
                self.retireProviderSession(providerTicket).provider?.close?()
                completionHandler(error)
                return
            }

    //        Thread.setThreadPriority(1.0)
    //        self.setTunnelNetworkSettings(self.networkSettings()) { _ in
    ////            startPacketFlow()
    //            self.readToDevice()
    //            updateWindowStatus(device.getWindowStatus())
    //            completionHandler(nil)
    //        }

            self.applyTunnelNetworkSettings(device: device, providerTicket: providerTicket, force: true) { error in
                DispatchQueue.main.async {
                    guard self.isPacketReadActive(generation: packetReadGeneration) else {
                        completionHandler(NSError(domain: "network.ur.extension", code: 9, userInfo: [NSLocalizedDescriptionKey: "Tunnel start was superseded"]))
                        return
                    }

                    if let error {
                        self.logger.error("[PacketTunnelProvider]failed to set initial tunnel network settings: \(error.localizedDescription)")
                        if let close = self.retireProviderSession(providerTicket).provider?.close {
                            close()
                        } else {
                            startupCleanup.cleanUpNow()
                        }
                        completionHandler(error)
                        return
                    }

                    updateWindowStatus(device.getWindowStatus())
                    self.readToDevice(packetOrigin)
                    self.memoryMonitor?.sample(event: "tunnel-started")
                    guard self.providerSessions.update(providerTicket, { $0.started = true }) else {
                        completionHandler(TunnelLocalAuthIdentityError.superseded)
                        return
                    }
                    finishTunnelStartup(
                        recordOutcome: {
                            self.recordRecoveryStage("startup", "completed")
                        },
                        flushLogs: {
                            SdkFlushGlog()
                        },
                        completion: {
                            completionHandler(nil)
                        }
                    )
                    // the tunnel is up: re-render the quick connect control and
                    // the widgets now that NEVPNStatus reads connected
                    snapshotWriter.tunnelStarted()
#if os(iOS)
                    // and the slow internet Live Activity may show
                    transportDelayActivity.tunnelStarted()
                    // and a connection it holds restarts the quiet stretch
                    reengageRecorder?.tunnelStarted()
#endif
                }
            }
        }

        let startupQueue = DispatchQueue(label: "network.ur.extension.auth-startup", qos: .utility)
        let failStartup = { (error: Error) in
            // Failure is delivered on startupQueue after admitted reads join.
            // Retirement already dispatches NE/settings callbacks to main;
            // SDK cleanup must not wait for a held main finish queue.
            let retiring = self.retireProviderSession(providerTicket).recovery
            if let retiring {
                if error is TunnelAuthStartupError { self.recordRecoveryStage("auth-observation", "timeout", snapshot: retiring) }
                self.recordRecoveryStage("startup", "failed", snapshot: retiring)
            }
            startupCleanup.cleanUpNow()
            completionHandler(error)
        }
        let startup = TunnelAuthStartupContinuation(
            enqueue: { work in startupQueue.async(execute: work) },
            subscribe: { settled, cancelled in
                let refresh = device.add(TunnelJwtRefreshListener { jwt in
                    guard let jwt, !jwt.isEmpty else { return }
                    settled()
                })
                let logout = device.add(TunnelStartupAuthLogoutListener { cancelled() })
                return { refresh?.close(); logout?.close() }
            },
            scheduleDeadline: { expired in
                let work = DispatchWorkItem(block: expired)
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + self.timing.authObservationDeadline, execute: work)
                return { work.cancel() }
            },
            isCurrent: {
                self.recoverySession.isCurrent(sessionTicket) && currentProvider()
                    && self.isPacketReadActive(generation: packetReadGeneration)
            },
            observe: restoreInitialPreferences,
            finishAdmission: self.recoverySession.startupFinishAdmission(
                ticket: sessionTicket,
                enqueue: { work in DispatchQueue.main.async(execute: work) },
                readIntent: readSharedIntent
            ),
            waiting: {
                if let state = self.recoverySession.snapshot(ticket: sessionTicket) {
                    self.recordRecoveryStage("auth-observation", "waiting", snapshot: state)
                }
            },
            completion: { result in
                self.recoverySession.clearAuthStartup(sessionTicket)
                switch result {
                case .success:
                    finishStartup()
                case .failure(let failure):
                    failStartup(failure)
                }
            }
        )
        guard recoverySession.installAuthStartup(startup, ticket: sessionTicket) else {
            startup.cancel()
            return
        }
        startup.start()
    }

    /// The settings plan for the device's current state. Every sdk and device
    /// read happens here, in this order; tunnelNetworkSettings
    /// (TunnelNetworkSettingsBuilder.swift) builds the settings from the
    /// values, so the Go root test builds the same settings for every mode.
    private func makeTunnelNetworkSettingsPlan(device: SdkDeviceLocal) -> TunnelNetworkSettingsPlan {
        // Whether the tunnel takes the device's own traffic, which the sdk
        // decides (DeviceLocal.TunnelCapturesTraffic). A tunnel up only to
        // provide (connect off, the kill switch off) takes none of it: it
        // keeps its addresses and installs no routes and no DNS, so the
        // device's traffic keeps its native path while the provider runs in
        // this process, as android's escape mode does. A connect intended, a
        // destination or the kill switch takes the traffic as before.
        let connectIntended = recoverySession.snapshot()?.connectIntended ?? false
        // a connect hold (TunnelConnectHold) captures too, before the
        // connect's destination is in the device
        let connectHeld = connectHold.isHolding
        let capture = device.tunnelCapturesTraffic(connectIntended) || connectHeld

        // The local destinations bypass the tunnel in every mode that
        // captures: the sdk's one list for every platform (sdk
        // tunnel_local_routes.go), read only when the plan captures.
        let tunnelLocalAddress = device.tunnelLocalAddress()
        let excludedRoutesIpv4 = capture ? sdkRouteStrings(SdkGetTunnelExcludedRoutesIpv4()) : []
        let tunnelLocalAddressIpv6 = device.tunnelLocalAddressIpv6()
        let tunnelLocalPrefixLengthIpv6 = SdkGetTunnelLocalPrefixLengthIpv6()
        let excludedRoutesIpv6 = capture ? sdkRouteStrings(SdkGetTunnelExcludedRoutesIpv6()) : []
        // the addresses of the network's own devices, which are private ones:
        // more exact than the excluded routes, so they win over them. None in a
        // network without a Sidecar
        let bridgeRoutes = capture ? tunnelBridgeRoutes(device.getBridgeRoutes()) : []

        // DNS from the SDK device: the dns settings' unencrypted local servers
        // when set, otherwise the distinct plain-DNS UpgradeMux mask (see
        // `tunnelDnsServers`), on both families. A tunnel that takes no
        // traffic claims no DNS either. A connect hold the device claims no
        // DNS for takes the stand-ins, so no query leaves on the local
        // network's resolver while it holds (tunnelPlanDnsServers)
        let dnsServers = tunnelPlanDnsServers(
            capture: capture,
            connectHeld: connectHeld,
            deviceServers: capture ? self.tunnelDnsServers(device: device) : [],
            standIns: Self.tunnelDnsStandIns()
        )

        // The interface MTU (connect.DefaultTunnelMtu): 1280, the IPv6 minimum
        // link MTU, which the OS requires before it assigns an IPv6 address.
        // Packets stay within the smaller packet-size contract, so one full
        // encrypted tunnel packet still fits H3's single-DATAGRAM lane.
        let tunnelMtu = SdkGetDefaultTunnelMtu()

        // the addresses the next start's early capture takes
        // (TunnelEarlyCaptureStore)
        if capture {
            TunnelEarlyCaptureStore.save(TunnelEarlyCaptureInputs(
                ipv4Address: tunnelLocalAddress,
                ipv6Address: tunnelLocalAddressIpv6,
                ipv6PrefixLength: tunnelLocalPrefixLengthIpv6,
                dnsServers: dnsServers
            ))
        }

        let build = tunnelNetworkSettings(
            capture: capture,
            ipv4Address: tunnelLocalAddress,
            ipv6Address: tunnelLocalAddressIpv6,
            ipv6PrefixLength: tunnelLocalPrefixLengthIpv6,
            excludedRoutesIpv4: excludedRoutesIpv4,
            excludedRoutesIpv6: excludedRoutesIpv6,
            bridgeRoutes: bridgeRoutes,
            dnsServers: dnsServers,
            mtu: tunnelMtu
        )
        // the sdk's list is constant and canonical, so a dropped entry means
        // the parser and the sdk disagree
        for (family, routeStrings, dropped) in [
            ("ipv4", excludedRoutesIpv4, build.droppedRoutesIpv4),
            ("ipv6", excludedRoutesIpv6, build.droppedRoutesIpv6),
        ] where !dropped.isEmpty {
            logger.error("[PacketTunnelProvider]installed \(routeStrings.count - dropped.count) of the sdk's \(routeStrings.count) \(family, privacy: .public) excluded routes: \(routeStrings.joined(separator: ","), privacy: .public)")
        }

        let signature = tunnelNetworkSettingsSignature(
            ipv4Address: tunnelLocalAddress,
            ipv6Address: tunnelLocalAddressIpv6,
            dnsServers: dnsServers,
            mtu: tunnelMtu,
            capture: capture,
            bridgeRoutes: bridgeRoutes
        )
        return TunnelNetworkSettingsPlan(
            settings: build.settings,
            signature: signature
        )
    }

    // A provider-owner admission may call preparation while holding that
    // owner lock. Detach callbacks/plans without applying NE settings, invoking
    // callbacks or releasing their captures until both locks are released.
    private struct TunnelSettingsSessionTransition {
        let callbacks: [((Error?) -> Void)]
        let retiredPlans: [TunnelNetworkSettingsPlan]
    }

    private func prepareTunnelSettingsSession(active: Bool) -> TunnelSettingsSessionTransition {
        tunnelSettingsLock.lock()
        tunnelSettingsGeneration &+= 1
        tunnelSettingsSessionActive = active
        appliedTunnelSettingsSignature = nil

        let callbacks = tunnelSettingsInFlightCompletions + pendingTunnelSettingsCompletions
        let retiredPlans = [tunnelSettingsInFlight, pendingTunnelSettings].compactMap { $0 }
        tunnelSettingsInFlight = nil
        tunnelSettingsInFlightCompletions = []
        pendingTunnelSettings = nil
        pendingTunnelSettingsForce = false
        pendingTunnelSettingsCompletions = []
        tunnelSettingsLock.unlock()
        return TunnelSettingsSessionTransition(callbacks: callbacks, retiredPlans: retiredPlans)
    }

    private func completeTunnelSettingsTransition(_ transition: TunnelSettingsSessionTransition?, errorDescription: String) {
        guard let transition, !transition.callbacks.isEmpty else { return }
        let error = NSError(
            domain: "network.ur.extension",
            code: 11,
            userInfo: [NSLocalizedDescriptionKey: errorDescription]
        )
        completeTunnelSettingsCallbacks(transition.callbacks, error: error)
        withExtendedLifetime(transition.retiredPlans) {}
    }

    // The provider ticket, not a settings transaction generation, owns all
    // session retirement. Preparation is callback-free; cancellation and NE
    // completion delivery occur after the provider owner releases its lock.
    private func retireProviderSession(
        _ ticket: TunnelProviderSessionOwner<ProviderSession>.Ticket? = nil
    ) -> (provider: ProviderSession?, recovery: RecoverySession.Snapshot?) {
        var recovery: RecoverySession.Snapshot?
        var settings: TunnelSettingsSessionTransition?
        let provider = providerSessions.take(ticket, prepareWithLock: {
            self.stopPacketReads()
            settings = self.prepareTunnelSettingsSession(active: false)
            recovery = self.recoverySession.prepareRetire()
        })
        provider?.destinationRecovery?.cancel()
        provider?.recoveryEffects?.cancel()
        recoverySession.completeRetirement(recovery)
        completeTunnelSettingsTransition(settings, errorDescription: "Tunnel network settings session stopped")
        return (provider, recovery)
    }

    /**
     * Apply at most one NEPacketTunnelNetworkSettings transaction at a time.
     * Equal settings join the active transaction; if settings change while it
     * is active, only the newest plan is retained and applied next.
     */
    private func applyTunnelNetworkSettings(
        device: SdkDeviceLocal, providerTicket: TunnelProviderSessionOwner<ProviderSession>.Ticket,
        force: Bool = false,
        completion: ((Error?) -> Void)? = nil
    ) {
        // All SDK reads use one retained origin, before either native lock.
        let plan = makeTunnelNetworkSettingsPlan(device: device)
        var start: (TunnelNetworkSettingsPlan, UInt64)?
        var inactive = false
        var completeImmediately = false
        var retainedCallbacks: [((Error?) -> Void)] = []
        var retainedPlans: [TunnelNetworkSettingsPlan] = []
        let admitted = providerSessions.admitPrepared(providerTicket) {
            // Same lock order as provider publication/retirement. Retain all
            // replaced captures until both locks are released.
            tunnelSettingsLock.lock()
            retainedCallbacks = tunnelSettingsInFlightCompletions + pendingTunnelSettingsCompletions
            retainedPlans = [tunnelSettingsInFlight, pendingTunnelSettings].compactMap { $0 }
            if !tunnelSettingsSessionActive {
                inactive = true
            } else if let inFlight = tunnelSettingsInFlight {
                if inFlight.signature == plan.signature {
                    // Latest state has returned to the plan already in flight.
                    // Cancel a different pending plan and join this transaction.
                    tunnelSettingsInFlightCompletions.append(contentsOf: pendingTunnelSettingsCompletions)
                    pendingTunnelSettings = nil
                    pendingTunnelSettingsForce = false
                    pendingTunnelSettingsCompletions = []
                    if let completion {
                        tunnelSettingsInFlightCompletions.append(completion)
                    }
                } else {
                    pendingTunnelSettings = plan
                    pendingTunnelSettingsForce = force
                    if let completion {
                        pendingTunnelSettingsCompletions.append(completion)
                    }
                }
            } else if !force, appliedTunnelSettingsSignature == plan.signature {
                completeImmediately = true
            } else {
                tunnelSettingsGeneration &+= 1
                let generation = tunnelSettingsGeneration
                tunnelSettingsInFlight = plan
                if let completion {
                    tunnelSettingsInFlightCompletions = [completion]
                } else {
                    tunnelSettingsInFlightCompletions = []
                }
                start = (plan, generation)
            }
            tunnelSettingsLock.unlock()
        }
        withExtendedLifetime((retainedCallbacks, retainedPlans)) {}

        if !admitted || inactive {
            if let completion {
                completeTunnelSettingsCallbacks([completion], error: TunnelLocalAuthIdentityError.superseded)
            }
            return
        }
        if completeImmediately {
            if let completion {
                completeTunnelSettingsCallbacks([completion], error: nil)
            }
            return
        }
        if let (plan, generation) = start {
            startTunnelSettingsApply(plan, generation: generation)
        }
    }

    private func startTunnelSettingsApply(
        _ plan: TunnelNetworkSettingsPlan,
        generation: UInt64
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self else {
                return
            }

            self.tunnelSettingsLock.lock()
            let valid = self.tunnelSettingsSessionActive
                && self.tunnelSettingsGeneration == generation
                && self.tunnelSettingsInFlight?.signature == plan.signature
            self.tunnelSettingsLock.unlock()
            guard valid else {
                return
            }

            self.applyToNetworkExtension(plan) { [weak self] error in
                self?.finishTunnelSettingsApply(plan, generation: generation, error: error)
            }
        }
    }

    /// The one call to NetworkExtension's settings apply, one at a time and in
    /// order: a second apply must not start before the first has called back,
    /// and the start's early capture is outside the session's own
    /// serialization (applyEarlyCaptureIfIntended). Main queue; `completion`
    /// runs on the main queue.
    private func applyToNetworkExtension(
        _ plan: TunnelNetworkSettingsPlan,
        completion: @escaping (Error?) -> Void
    ) {
        dispatchPrecondition(condition: .onQueue(.main))
        networkExtensionApplies.append((plan, completion))
        applyNextToNetworkExtension()
    }

    private func applyNextToNetworkExtension() {
        guard !networkExtensionApplyOutstanding, !networkExtensionApplies.isEmpty else {
            return
        }
        let (plan, completion) = networkExtensionApplies.removeFirst()
        networkExtensionApplyOutstanding = true
        self.setTunnelNetworkSettings(plan.settings) { [weak self] error in
            DispatchQueue.main.async {
                guard let self else {
                    completion(error)
                    return
                }
                self.networkExtensionApplyOutstanding = false
                if error == nil {
                    self.tunnelSettingsLock.lock()
                    self.tunnelSettingsAppliedSinceStop = true
                    self.tunnelSettingsLock.unlock()
                }
                completion(error)
                self.applyNextToNetworkExtension()
            }
        }
    }

    /**
     * Capture at Connect (connect CODESTYLE.md, "Connected apps hold traffic
     * until a provider is available"; owner 2026-12-16). Before this, a start
     * applied its routes only after it had built its device, waited for sign-in
     * to settle, restored the destination and opened the rpc, and the device's
     * traffic took the ordinary route meanwhile: a second or two, longer on a
     * slow network. This applies a capture plan at the start's beginning
     * (startSession: before the client lease on macOS), with the sdk's local
     * destinations excluded as in every capture plan (tunnelEarlyCaptureApplies
     * decides when). The device's traffic waits in the tunnel until reads
     * begin; DNS goes to the tunnel's resolver stand-ins, so no query leaves
     * either. The device's own plan replaces these settings once it is up.
     *
     * Its addresses are the last capture plan's, or, on a process's first
     * capture or when that plan's subnet is local now, the sdk's defaults
     * (tunnelEarlyCaptureInputs; owner 2026-12-18). Until then such a start
     * captured nothing until its device was up. Not for a start that only
     * provides, not for the kill switch with no connection (the device decides
     * it), and not over settings already applied. It reads only
     * `providerConfiguration` (whose connect it is), the shared intent, this
     * process's defaults and the interfaces: no client, so no lease.
     */
    private func applyEarlyCaptureIfIntended(providerConfiguration: [String: Any]) {
        let owner = TunnelIntentOwner.fromProviderConfiguration(providerConfiguration)
        #if DIRECT_DOWNLOAD
        // the configuration this start was handed carries the intent (the
        // session's, set after the lease, is not this start's yet)
        let intent = try? TunnelIntentStore.load(fromProviderConfiguration: providerConfiguration)
        #else
        let intent = try? TunnelIntentStore.loadChecked()
        #endif
        let connectIntended = intent.map { $0.connect && $0.applies(to: owner) } ?? false
        tunnelSettingsLock.lock()
        let settingsAlreadyApplied = tunnelSettingsAppliedSinceStop
        tunnelSettingsLock.unlock()
        guard tunnelEarlyCaptureApplies(
            connectIntended: connectIntended,
            settingsAlreadyApplied: settingsAlreadyApplied
        ) else {
            logger.info("[PacketTunnelProvider][\(self.lifecycleId)] early capture skipped connect=\(connectIntended) applied=\(settingsAlreadyApplied)")
            return
        }
        let inputs = earlyCaptureInputs()
        let plan = makeEarlyCaptureSettingsPlan(inputs)
        DispatchQueue.main.async { [weak self] in
            self?.applyToNetworkExtension(plan) { [weak self] error in
                guard let self else { return }
                if let error {
                    self.logger.error("[PacketTunnelProvider][\(self.lifecycleId)] early capture failed: \(error.localizedDescription, privacy: .public)")
                } else {
                    self.logger.info("[PacketTunnelProvider][\(self.lifecycleId)] early capture applied")
                }
            }
        }
    }

    /// The early capture's addresses and DNS (tunnelEarlyCaptureInputs): the
    /// last capture plan's, else the sdk's defaults, never on a local subnet.
    private func earlyCaptureInputs() -> TunnelEarlyCaptureInputs {
        tunnelEarlyCaptureInputs(
            saved: TunnelEarlyCaptureStore.load(),
            localIpv4Networks: Self.localIpv4Networks(),
            ipv6PrefixLength: SdkGetTunnelLocalPrefixLengthIpv6(),
            defaultDnsServers: Self.tunnelDnsStandIns()
        )
    }

    /// The sdk's DNS stand-ins, IPv4 then IPv6 (the order of the device's own
    /// list, tunnelDnsServers): public addresses the default routes take, which
    /// the device's UpgradeMux answers and a held tunnel drops.
    private static func tunnelDnsStandIns() -> [String] {
        [SdkGetDefaultTunnelDnsAddressIpv4(), SdkGetDefaultTunnelDnsAddressIpv6()]
    }

    /// The early capture's settings (applyEarlyCaptureIfIntended,
    /// startHeldForConnect): a capture plan from earlyCaptureInputs' addresses
    /// and DNS, built by the same builder as every plan.
    private func makeEarlyCaptureSettingsPlan(_ inputs: TunnelEarlyCaptureInputs) -> TunnelNetworkSettingsPlan {
        let excludedRoutesIpv4 = sdkRouteStrings(SdkGetTunnelExcludedRoutesIpv4())
        let excludedRoutesIpv6 = sdkRouteStrings(SdkGetTunnelExcludedRoutesIpv6())
        let tunnelMtu = SdkGetDefaultTunnelMtu()
        let earlyBuild = tunnelNetworkSettings(
            capture: true,
            ipv4Address: inputs.ipv4Address,
            ipv6Address: inputs.ipv6Address,
            ipv6PrefixLength: inputs.ipv6PrefixLength,
            excludedRoutesIpv4: excludedRoutesIpv4,
            excludedRoutesIpv6: excludedRoutesIpv6,
            dnsServers: inputs.dnsServers,
            mtu: tunnelMtu
        )
        return TunnelNetworkSettingsPlan(
            settings: earlyBuild.settings,
            signature: "early|" + tunnelNetworkSettingsSignature(
                ipv4Address: inputs.ipv4Address,
                ipv6Address: inputs.ipv6Address,
                dnsServers: inputs.dnsServers,
                mtu: tunnelMtu
            )
        )
    }

    /// The device's IPv4 networks now, "a.b.c.d/len", without tunnels and
    /// loopback (tunnelNonLocalInterfacePrefixes).
    private static func localIpv4Networks() -> [String] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else {
            return []
        }
        defer { freeifaddrs(head) }
        var networks: [String] = []
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = entry.pointee
            guard let address = interface.ifa_addr, let netmask = interface.ifa_netmask,
                  address.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }
            let name = String(cString: interface.ifa_name)
            guard !tunnelNonLocalInterfacePrefixes.contains(where: { name.hasPrefix($0) }) else {
                continue
            }
            let ipv4 = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            let mask = netmask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            let text = [24, 16, 8, 0].map { String((ipv4 >> UInt32($0)) & 0xFF) }.joined(separator: ".")
            networks.append("\(text)/\(mask.nonzeroBitCount)")
        }
        return networks
    }

    private func finishTunnelSettingsApply(
        _ plan: TunnelNetworkSettingsPlan,
        generation: UInt64,
        error: Error?
    ) {
        var completedCallbacks: [((Error?) -> Void)] = []
        var deduplicatedCallbacks: [((Error?) -> Void)] = []
        var start: (TunnelNetworkSettingsPlan, UInt64)?

        tunnelSettingsLock.lock()
        guard tunnelSettingsSessionActive,
              tunnelSettingsGeneration == generation,
              tunnelSettingsInFlight?.signature == plan.signature else {
            tunnelSettingsLock.unlock()
            return
        }

        completedCallbacks = tunnelSettingsInFlightCompletions
        tunnelSettingsInFlight = nil
        tunnelSettingsInFlightCompletions = []

        if error == nil {
            appliedTunnelSettingsSignature = plan.signature
        }

        if let pending = pendingTunnelSettings {
            let pendingForce = pendingTunnelSettingsForce
            let pendingCallbacks = pendingTunnelSettingsCompletions
            pendingTunnelSettings = nil
            pendingTunnelSettingsForce = false
            pendingTunnelSettingsCompletions = []

            if error == nil,
               !pendingForce,
               appliedTunnelSettingsSignature == pending.signature {
                deduplicatedCallbacks = pendingCallbacks
            } else {
                tunnelSettingsGeneration &+= 1
                let nextGeneration = tunnelSettingsGeneration
                tunnelSettingsInFlight = pending
                tunnelSettingsInFlightCompletions = pendingCallbacks
                start = (pending, nextGeneration)
            }
        }
        tunnelSettingsLock.unlock()

        if let (nextPlan, nextGeneration) = start {
            startTunnelSettingsApply(nextPlan, generation: nextGeneration)
        }
        completeTunnelSettingsCallbacks(completedCallbacks, error: error)
        completeTunnelSettingsCallbacks(deduplicatedCallbacks, error: nil)
    }

    private func completeTunnelSettingsCallbacks(
        _ callbacks: [((Error?) -> Void)],
        error: Error?
    ) {
        guard !callbacks.isEmpty else {
            return
        }
        DispatchQueue.main.async {
            for callback in callbacks {
                callback(error)
            }
        }
    }

    /// The plain-dns servers for the tunnel, from the sdk device like the tunnel
    /// address: the dns settings' unencrypted local servers when set, otherwise the
    /// default plain-DNS resolvers (which the UpgradeMux can intercept and upgrade).
    /// The tunnel is dual-stack, so the ipv4 resolvers come first and the ipv6
    /// resolvers follow; both route into the tunnel (the ipv6 exclusions leave
    /// the resolver prefix alone).
    private func tunnelDnsServers(device: SdkDeviceLocal) -> [String] {
        var servers: [String] = []
        for addresses in [device.tunnelDnsAddressesIpv4(), device.tunnelDnsAddressesIpv6()] {
            guard let addresses else {
                continue
            }
            for i in 0..<addresses.len() {
                servers.append(addresses.get(i))
            }
        }
        return tunnelOwnedDnsServers(
            dnsClaimed: device.getTunnelDnsClaimed(),
            advertised: servers
        )
    }

    /// One family of the sdk's excluded routes (SdkGetTunnelExcludedRoutesIpv4
    /// or SdkGetTunnelExcludedRoutesIpv6) as "address/length" strings, in the
    /// sdk's order; empty for no list.
    private func sdkRouteStrings(_ list: SdkStringList?) -> [String] {
        var routeStrings: [String] = []
        if let list {
            for i in 0..<list.len() {
                routeStrings.append(list.get(i))
            }
        }
        return routeStrings
    }

    private func reconcileIntendedDestinationIfNeeded(
        device: SdkDeviceLocal, ticket: RecoverySession.DestinationTicket,
        isCurrent: () -> Bool, restoreDestination: () throws -> Void
    ) throws {
        guard isCurrent(), let state = recoverySession.snapshot(ticket: ticket.session),
              state.destinationTicket == ticket else { throw TunnelLocalAuthIdentityError.superseded }
        let sharedIntent: TunnelIntent?
        do {
            sharedIntent = try self.loadSharedIntentChecked()
            recordRecoveryStage("intent-load", sharedIntent == nil ? "missing" : "present")
        } catch {
            recordRecoveryStage("intent-load", "failed")
            throw error
        }
        let hasNewCurrentIntent = sharedIntent != state.observedIntent
            && (sharedIntent?.applies(to: state.owner) ?? false)
            && (sharedIntent.map { !$0.connect || tunnelConnectIntentIsNewer(changedAt: $0.changedAt, liveDisconnectAt: state.liveDisconnectAt) } ?? false)
        let missingIntendedConsumer = state.connectIntended
            && (device.getConnectLocation() == nil || !device.getConnectEnabled())
        if hasNewCurrentIntent || missingIntendedConsumer {
            guard isCurrent() else { throw TunnelLocalAuthIdentityError.superseded }
            try restoreDestination()
        }
    }

    // Called only by the serial recovery worker. Network operations remain
    // outside the main/lifecycle queues and all native locks. The original
    // destination must still own effects after an admitted SDK call returns.
    // A path reason arrives here after kickTransports has already kicked the
    // transports; what remains for it is the destination and readiness.
    private func completeDestinationRecovery(
        device: SdkDeviceLocal, providerTicket: TunnelProviderSessionOwner<ProviderSession>.Ticket,
        ticket: RecoverySession.DestinationTicket, reasons: TunnelDestinationRecoveryReason,
        isCurrent: @escaping () -> Bool
    ) {
        guard isCurrent() else { return }
        let recoveryStartedAt = Date()
        if !reasons.intersection([.wake, .wakeGrace]).isEmpty {
            _ = device.probeAllExits()
        }
        DispatchQueue.main.async {
            guard isCurrent() else { return }
            self.recoverySession.snapshot(ticket: ticket.session)?.reconcileReadiness?()
            if reasons.contains(.wake) {
                self.scheduleWakeHealthCheck(
                    device: device, providerTicket: providerTicket, ticket: ticket,
                    wakeStartedAt: recoveryStartedAt
                )
            }
        }
    }

    // Sparse transition breadcrumbs share the existing SDK/glog export path.
    // The SDK validates the vocabulary and clamps counters; no error text,
    // auth bytes, path, address or peer identifier is accepted here.
    private func recordRecoveryStage(_ stage: String, _ result: String) {
        recordRecoveryStage(stage, result, snapshot: recoverySession.snapshot())
    }

    private func recordRecoveryStage(
        _ stage: String, _ result: String, snapshot state: RecoverySession.Snapshot?
    ) {
        let diagnostics = state?.readDiagnostics?()
        let intended = state?.connectIntended ?? false
        let consumer = diagnostics?.consumerPresent ?? false
        let location = diagnostics?.hasLocation ?? false
        let providers = diagnostics?.providerCount ?? -1
        let generation = Int64(min(state?.readiness.generation ?? 0, UInt64(Int64.max)))
        let fingerprint = "\(result)|\(intended)|\(consumer)|\(location)|\(providers)|\(generation)"
        recoveryBreadcrumbLock.lock()
        let duplicate = recoveryBreadcrumbs[stage] == fingerprint
        recoveryBreadcrumbs[stage] = fingerprint
        recoveryBreadcrumbLock.unlock()
        guard !duplicate else { return }
        let line = SdkRecordTunnelRecoveryStage(stage, result, intended, consumer, location, providers, generation)
        logger.info("\(line, privacy: .public)")
    }

    private func requestTransportRecovery(reason: String) {
        DispatchQueue.main.async { [weak self] in
            self?.kickTransports(reason: reason)
        }
    }

    // A path change kicks the transports here, directly: the SDK documents the
    // kick as cheap and safe on every update, so it must not wait on -- or be
    // dropped by -- the intent/auth/destination reconciliation, which runs
    // right after it. The path queue has already settled the path, so the only
    // pacing is the spacing between kicks: one inside
    // timing.minimumKickInterval is postponed to its end, never dropped.
    private func kickTransports(reason: String) {
        guard let provider = providerSessions.snapshot(), !provider.value.device.getDone() else { return }
        let device = provider.value.device
        let wait = lastTransportRecoveryAt.map {
            max(0, timing.minimumKickInterval - Date().timeIntervalSince($0))
        } ?? 0
        transportKickWork?.cancel()
        let work = DispatchWorkItem { [weak self, weak device] in
            guard let self,
                  let device,
                  self.providerSessions.snapshot(ticket: provider.ticket)?.value.device === device,
                  !device.getDone() else {
                return
            }
            self.transportKickWork = nil
            self.transportKickOwed = false
            self.lastTransportRecoveryAt = Date()
            self.memoryMonitor?.sample(event: "transport-recovery")
            self.recordRecoveryStage("path-recovery", "started")
            self.logger.info(
                "[PacketTunnelProvider][\(self.lifecycleId)] transport kick reason=\(reason, privacy: .public)"
            )
            self.transportKickQueue.async {
                device.networkChanged()
                DispatchQueue.main.async {
                    guard self.providerSessions.snapshot(ticket: provider.ticket)?.value.device === device,
                          !device.getDone() else { return }
                    self.recordRecoveryStage("path-recovery", "completed")
                    // a missing intended consumer is rebuilt on the new path
                    guard let state = self.recoverySession.snapshot(),
                          let recovery = self.providerSessions.snapshot(ticket: provider.ticket)?.value.destinationRecovery else { return }
                    recovery.request(state.destinationTicket, reason: .path)
                }
            }
        }
        transportKickWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    // A failed settings apply gets one retry through this debounce. It never
    // resets otherwise healthy transports; path changes use kickTransports.
    private func scheduleSettingsRetry() {
        guard let provider = providerSessions.snapshot(), !provider.value.device.getDone() else { return }
        let device = provider.value.device
        transportRecoveryWork?.cancel()
        recoveryWorkGeneration &+= 1
        let generation = recoveryWorkGeneration
        let work = DispatchWorkItem { [weak self, weak device] in
            guard let self,
                  let device,
                  self.providerSessions.snapshot(ticket: provider.ticket)?.value.device === device,
                  self.recoveryWorkGeneration == generation,
                  !device.getDone() else {
                return
            }
            self.transportRecoveryWork = nil
            self.recordRecoveryStage("settings", "retry")
            do {
                try performTunnelRecovery(
                    changeTransport: false,
                    isCurrent: { self.device === device && !device.getDone() && self.recoveryWorkGeneration == generation },
                    restoreDestination: {},
                    networkChanged: {},
                    reconcileReadiness: { self.recoverySession.snapshot()?.reconcileReadiness?() }
                )
            } catch {
                self.reasserting = true
                self.recordRecoveryStage("settings", "failed")
            }
        }
        transportRecoveryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + timing.settingsRetryDelay, execute: work)
    }

    // owingKick: sleep keeps a pending kick as owed, so the path change that
    // landed just before sleep is not lost -- its signature is already
    // settled, so wake's path re-check alone would find nothing to recover.
    // Stop owes nothing.
    private func cancelPendingTransportRecovery(owingKick: Bool) {
        transportRecoveryWork?.cancel()
        transportRecoveryWork = nil
        recoveryWorkGeneration &+= 1
        transportKickOwed = owingKick && (transportKickOwed || transportKickWork != nil)
        transportKickWork?.cancel()
        transportKickWork = nil
        wakeHealthWork?.cancel()
        wakeHealthWork = nil
    }

    private func refreshAndProbeAfterWake() {
        guard let provider = providerSessions.snapshot(),
              let recovery = provider.value.destinationRecovery,
              !provider.value.device.getDone(), let state = recoverySession.snapshot() else { return }
        recordRecoveryStage("wake", "started")
        if transportKickOwed {
            kickTransports(reason: "owed-across-sleep")
        }
        provider.value.networkStateRefresh?()
        recovery.request(state.destinationTicket, reason: .wake)
    }

    private func scheduleWakeHealthCheck(
        device: SdkDeviceLocal, providerTicket: TunnelProviderSessionOwner<ProviderSession>.Ticket,
        ticket: RecoverySession.DestinationTicket, wakeStartedAt: Date
    ) {
        wakeHealthWork?.cancel()
        let work = DispatchWorkItem { [weak self, weak device] in
            guard let self,
                  let device,
                  self.providerSessions.snapshot(ticket: providerTicket)?.value.device === device,
                  self.recoverySession.isCurrent(ticket),
                  !device.getDone() else {
                return
            }
            self.wakeHealthWork = nil

            guard let state = self.recoverySession.snapshot(ticket: ticket.session) else { return }
            let providerCount = device.getWindowStatus()?.providerStateAdded ?? 0
            let action = tunnelWakeAction(
                connectIntended: state.connectIntended,
                destinationPresent: device.getConnectLocation() != nil,
                consumerPresent: device.getConnectEnabled(),
                providerCount: providerCount, afterGrace: true,
                pathRecoveryAlreadyRequested: self.lastTransportRecoveryAt.map { $0 >= wakeStartedAt } ?? false
            )
            switch action {
            case .restoreDestination:
                self.providerSessions.snapshot(ticket: providerTicket)?.value.destinationRecovery?
                    .request(state.destinationTicket, reason: .wakeGrace)
            case .coveredByPathRecovery:
                self.logger.info(
                    "[PacketTunnelProvider][\(self.lifecycleId)] wake health covered by path recovery"
                )
            case .local:
                self.recordRecoveryStage("wake", "local")
                self.logger.info(
                    "[PacketTunnelProvider][\(self.lifecycleId)] wake healthy local mode"
                )
            case .probeExisting:
                self.recordRecoveryStage("wake", "present")
                self.logger.info(
                    "[PacketTunnelProvider][\(self.lifecycleId)] wake window present providers=\(providerCount)"
                )
            case .recoverTransport:
                self.recordRecoveryStage("wake", "empty-window")
                self.kickTransports(reason: "wake-unhealthy")
            }
        }
        wakeHealthWork = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + timing.wakeHealthGrace,
            execute: work
        )
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        logger.info("[PacketTunnelProvider][\(self.lifecycleId)] stop reason=\(String(describing: reason))")
        lifecycleLock.lock()
        stopGeneration &+= 1
        providerStopping = true
        lifecycleLock.unlock()
        // NetworkExtension takes the settings away with the stop
        tunnelSettingsLock.lock()
        tunnelSettingsAppliedSinceStop = false
        tunnelSettingsLock.unlock()
        // and every hold with them
        endHeldForConnect()
        if connectHold.end() {
            cancelConnectHoldExpiry()
        }
        let reasonKind: TunnelStopReasonKind
        switch reason {
        case .userInitiated, .providerDisabled, .configurationDisabled, .configurationRemoved:
            reasonKind = .userDisabled
        case .superceded:
            reasonKind = .superseded
        case .appUpdate:
            reasonKind = .appUpdate
        case .providerFailed, .connectionFailed, .configurationFailed, .authenticationCanceled:
            reasonKind = .failure
        default:
            reasonKind = .other
        }
        let reasonClass = tunnelStopReasonClass(reasonKind)
        // the memory report's last stop, with NetworkExtension's own code
        ExtensionMemoryReportHost.shared.state.setLastStopReason("\(reasonClass) (\(reason.rawValue))")
        var retiringProvider: ProviderSession?
        var retiringState: RecoverySession.Snapshot?
        finishTunnelStop(
            cleanup: {
                let retirement = self.retireProviderSession()
                retiringProvider = retirement.provider
                retiringState = retirement.recovery
                self.recordRecoveryStage("stop", reasonClass, snapshot: retiringState)
                self.memoryMonitor?.sample(event: "tunnel-stopping")
                DispatchQueue.main.async { [weak self] in
                    self?.cancelPendingTransportRecovery(owingKick: false)
                }

                self.recordSharedIntentForStop(reason: reason, owner: retiringState?.owner)
                if let snapshotWriter = retiringProvider?.snapshotWriter {
                    // writes the widgets' snapshot as inactive and re-renders the
                    // control and widgets; synchronous, since this process may be
                    // reaped as soon as the completion handler runs
                    snapshotWriter.tunnelStopped()
                }
                #if os(iOS)
                // ends the slow internet Live Activity at once; synchronous
                // for the same reason
                retiringProvider?.transportDelayActivity?.tunnelStopped()
                // records the end of a connection the tunnel held, as the
                // start of the quiet stretch; synchronous for the same reason,
                // and it waits on no notification
                retiringProvider?.reengageRecorder?.tunnelStopped()
                #endif

                if let close = retiringProvider?.close {
                    close()
                } else {
                    retiringProvider?.device.close()
                }
            },
            joinCleanup: {
                retiringProvider?.device.wait(forClose: tunnelStopCloseJoinTimeoutMilliseconds) ?? true
            },
            reportCleanupJoin: { joined in
                self.recordRecoveryStage("stop", joined ? "completed" : "timeout", snapshot: retiringState)
            },
            sampleFinalState: {
                self.memoryMonitor?.sample(event: "tunnel-stopped")
            },
            flushLogs: {
                SdkFlushGlog()
            },
            completion: completionHandler
        )
    }

    /// A stop the user made outside the app (Settings > VPN, the system's VPN
    /// control, or another VPN taking over) is a disconnect the app must not
    /// undo on its next foreground. The app marks the stops it makes itself
    /// (TunnelIntentStore.markAppInitiatedStop) so they are not mistaken for
    /// one; the quick connect control records its own intent before stopping.
    private func recordSharedIntentForStop(reason: NEProviderStopReason, owner: TunnelIntentOwner?) {
        #if DIRECT_DOWNLOAD
        // Root boundary (system extension): this process cannot write the
        // user's App Group defaults, so a stop made in System Settings is not
        // recorded here. TODO(hardware): confirm the direct build's app does
        // not re-connect over such a stop on its next foreground; if it does,
        // the sysext needs an app-readable channel for this record (the tunnel
        // rpc, or a file beside its logs).
        return
        #else
        let appInitiated = TunnelIntentStore.consumeAppInitiatedStop()
        switch reason {
        case .userInitiated, .configurationDisabled, .providerDisabled, .superceded:
            guard !appInitiated else { return }
            if let current = TunnelIntentStore.load(),
               !current.connect,
               Date().timeIntervalSince(current.changedAt) < TunnelIntentStore.appStopWindow {
                // the control or the widget already recorded this disconnect
                return
            }
            TunnelIntentStore.record(connect: false, source: TunnelIntentStore.sourceSystem, owner: owner)
            logger.info("[PacketTunnelProvider][\(self.lifecycleId)] recorded a system disconnect intent")
        default:
            return
        }
        #endif
    }

    /// The shared connect/disconnect intent as this process may read it. The
    /// app extension reads the App Group defaults every other process writes;
    /// the SYSTEM extension (direct-download build, root) reads the copy the
    /// app placed in providerConfiguration when it installed the profile --
    /// see TunnelIntentStore.providerConfigurationKey.
    private func loadSharedIntentChecked() throws -> TunnelIntent? {
        #if DIRECT_DOWNLOAD
        // the configuration the session started with: an in-place session
        // restart's carries the new account's intent before the profile does
        lifecycleLock.lock()
        let sessionConfiguration = sessionProviderConfiguration
        lifecycleLock.unlock()
        guard let configuration = sessionConfiguration
                ?? (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration else {
            return nil
        }
        return try TunnelIntentStore.load(fromProviderConfiguration: configuration)
        #else
        return try TunnelIntentStore.loadChecked()
        #endif
    }

    override func sleep(completionHandler: @escaping () -> Void) {
        lifecycleLock.lock()
        sleepStartedAt = Date()
        lifecycleLock.unlock()

        logger.info("[PacketTunnelProvider][\(self.lifecycleId)] sleep")
        memoryMonitor?.sample(event: "sleep")
        DispatchQueue.main.async { [weak self] in
            self?.cancelPendingTransportRecovery(owingKick: true)
        }
        // Keep the SDK device and its transports intact. Its scheduler-pause
        // detector rebases liveness clocks when execution resumes.
        completionHandler()
    }

    override func wake() {
        lifecycleLock.lock()
        let sleepDuration = sleepStartedAt.map {
            Date().timeIntervalSince($0)
        }
        sleepStartedAt = nil
        lifecycleLock.unlock()

        logger.info(
            "[PacketTunnelProvider][\(self.lifecycleId)] wake sleptSeconds=\(sleepDuration ?? 0)"
        )
        memoryMonitor?.sample(event: "wake")
        DispatchQueue.main.async { [weak self] in
            // the forwarding role's waits stood still in the sleep
            self?.device?.checkClock()
            self?.refreshAndProbeAfterWake()
        }
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        if String(data: messageData, encoding: .utf8) == flushLogsProviderMessage {
            // glog buffers each severity file through a 256KiB writer and
            // flushes on a 30s ticker, and the zip is assembled in the app
            // process -- so without this the last seconds of extension logs,
            // the ones describing whatever the user is reporting, are still in
            // this process's memory when the app reads the files. The memory
            // report is written now too, so the app's read has this moment's
            // (sdk memory_report.go).
            SdkWriteExtensionMemoryReport("flush-logs")
            SdkFlushGlog()
            completionHandler?(Data("ok".utf8))
            return
        }

        if let mode = ProvidePowerModeMessage.decode(messageData) {
            // what providing does on battery, the user's choice (P077): kept
            // for the next tunnel start, and the pause is decided again now
            ProvidePowerModeStore.save(mode)
            logger.info("[PacketTunnelProvider]provide power mode=\(mode.rawValue, privacy: .public)")
            networkStateRefresh?()
            completionHandler?(Data("ok".utf8))
            return
        }

        if let request = TunnelConnectHoldRequest.decode(messageData) {
            completionHandler?(connectHoldInPlace(request).encode())
            return
        }

        if let request = TunnelReconnectRequest.decode(messageData) {
            if startIsHeldForConnect {
                // a start holding for a connect runs nothing to reconnect: it
                // holds until the app restarts the session in place or stops
                // it, or its expiry
                completionHandler?(TunnelInPlaceReply.noSession.encode())
                return
            }
            if startIsHeldBySystemStop {
                // the app took this start for its session (the user connected
                // before the app stopped it): nothing runs here to reconnect,
                // so the start ends and the app's reconcile starts the tunnel
                logger.info("[PacketTunnelProvider][\(self.lifecycleId)] app reconnect in place: held by a system stop, ending the start")
                completionHandler?(TunnelInPlaceReply.noSession.encode())
                cancelTunnelWithError(nil)
                return
            }
            completionHandler?(reconnectInPlace(request).encode())
            return
        }

        if let request = TunnelRpcSessionRequest.decode(messageData) {
            completionHandler?(serveRpcSessionInPlace(request).encode())
            return
        }

        if let request = TunnelSessionRestartRequest.decode(messageData) {
            restartSessionInPlace(request) { reply in
                completionHandler?(reply.encode())
            }
            return
        }

        #if os(macOS)
        if String(data: messageData, encoding: .utf8) == TunnelClientLeases.clientIdentityProviderMessage {
            // the app adopts the identity this client presents, so its own
            // provider presents the same one while the VPN is off
            var exportError: NSError?
            let identityJson = device.map { SdkExportClientIdentityJson($0, &exportError) } ?? ""
            completionHandler?(Data((exportError == nil ? identityJson : "").utf8))
            return
        }
        #endif

        if String(data: messageData, encoding: .utf8) == logoutProviderMessage {
            var retiringState: RecoverySession.Snapshot?
            var retiringSettings: TunnelSettingsSessionTransition?
            do {
                try providerSessions.withLogout(prepareWithLock: {
                    self.stopPacketReads()
                    retiringSettings = self.prepareTunnelSettingsSession(active: false)
                    retiringState = self.recoverySession.prepareRetire()
                }, clear: { provider in
                    // New starts reject until these outside-lock clears finish.
                    // A missing published LocalState does not skip shared logout.
                    provider?.destinationRecovery?.cancel()
                    provider?.recoveryEffects?.cancel()
                    self.recoverySession.completeRetirement(retiringState)
                    self.completeTunnelSettingsTransition(retiringSettings, errorDescription: "Tunnel network settings session stopped")
                    defer {
                        if let close = provider?.close { close() }
                        else { provider?.device.close() }
                    }
                    #if !DIRECT_DOWNLOAD
                    // the system extension cannot write the user's shared store; the
                    // app records its own logout intent
                    TunnelIntentStore.record(connect: false, source: TunnelIntentStore.sourceApp, owner: retiringState?.owner)
                    #endif
                    #if os(iOS)
                    // the re-engagement state the app shares was the signed out
                    // account's: cleared with its reminders once the session's
                    // recorder has stopped, so nothing it had in flight lands
                    // after the clear
                    provider?.reengageRecorder?.close()
                    TunnelReengageRecorder.signedOut()
                    #endif
                    SharedTunnelJwtStore.clear()
                    TunnelProfileSecretStore.clear()
                    try provider?.localState.logout()
                })
                completionHandler?(Data("ok".utf8))
            } catch {
                logger.error("[PacketTunnelProvider]failed to clear local state on logout")
                completionHandler?(Data("error".utf8))
            }
            return
        }

        if let handler = completionHandler {
            handler(messageData)
        }
    }

    /**
     * The app's connect hold (TunnelConnectHoldRequest, TunnelConnectHold;
     * owner 2026-12-18, "Fix all closable"): the user connected while this
     * session runs only to provide (iOS), so it takes none of the traffic. A
     * hold captures now, in place: the session's plan with its default routes
     * and the DNS stand-ins, applied through the session's own serialized
     * settings, and the packets read are dropped until the connect's
     * destination is in the device (reconcileReadiness ends it there). A
     * release applies the device's own plan again: the session goes back to
     * taking none of the traffic. A start that holds for a connect
     * (startHeldForConnect) holds already. The hold expires at
     * tunnelConnectHoldLimit, so an app that died while it waited does not
     * leave the traffic held.
     */
    private func connectHoldInPlace(_ request: TunnelConnectHoldRequest) -> TunnelInPlaceReply {
        if startIsHeldForConnect {
            return request.hold ? .held : .noSession
        }
        let provider = providerSessions.snapshot()
        let sessionStarted = provider.map { $0.value.started && !$0.value.device.getDone() } ?? false
        let destinationPresent = sessionStarted && provider?.value.device.getConnectLocation() != nil
        switch tunnelConnectHoldStep(
            hold: request.hold,
            sessionStarted: sessionStarted,
            destinationPresent: destinationPresent
        ) {
        case .noSession:
            logger.info("[PacketTunnelProvider][\(self.lifecycleId)] connect hold hold=\(request.hold): no running session")
            return .noSession
        case .destinationPresent:
            return .released
        case .begin:
            let generation = connectHold.begin()
            scheduleConnectHoldExpiry(generation)
            logger.info("[PacketTunnelProvider][\(self.lifecycleId)] connect hold: capturing, packets held")
            recordRecoveryStage("connect-hold", "held")
            reapplySessionSettings()
            return .held
        case .end:
            if connectHold.end() {
                cancelConnectHoldExpiry()
                logger.info("[PacketTunnelProvider][\(self.lifecycleId)] connect hold released")
                recordRecoveryStage("connect-hold", "released")
                reapplySessionSettings()
            }
            return .released
        }
    }

    /// Ends the connect hold `generation` began at tunnelConnectHoldLimit,
    /// unless it ended or was renewed.
    private func scheduleConnectHoldExpiry(_ generation: UInt64) {
        let expiry = DispatchWorkItem { [weak self] in
            guard let self, self.connectHold.expire(generation) else { return }
            self.logger.info("[PacketTunnelProvider][\(self.lifecycleId)] connect hold expired: no app came back")
            self.recordRecoveryStage("connect-hold", "expired")
            self.reapplySessionSettings()
        }
        lifecycleLock.lock()
        let previous = connectHoldExpiry
        connectHoldExpiry = expiry
        lifecycleLock.unlock()
        previous?.cancel()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + tunnelConnectHoldLimit, execute: expiry)
    }

    private func cancelConnectHoldExpiry() {
        lifecycleLock.lock()
        let expiry = connectHoldExpiry
        connectHoldExpiry = nil
        lifecycleLock.unlock()
        expiry?.cancel()
    }

    /// The running session's plan again, now (the connect hold changed what
    /// it captures): through the session's own serialized settings apply.
    private func reapplySessionSettings() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let provider = self.providerSessions.snapshot(),
                  provider.value.started, !provider.value.device.getDone() else { return }
            self.applyTunnelNetworkSettings(device: provider.value.device, providerTicket: provider.ticket)
        }
    }

    /**
     * The app's reconnect in place (TunnelReconnectRequest; connect
     * CODESTYLE.md, "Connected apps hold traffic until a provider is
     * available", owner 2026-12-16). The app found this tunnel unhealthy past
     * its grace. While the tunnel holds the device's traffic the app no longer
     * stops it to recover: a stop takes the routes, and the traffic would leave
     * in the clear until the next start. The recovery happens here instead,
     * with the network settings and routes left as they are
     * (tunnelAppReconnectPlan): the rpc listener is opened again, a missing
     * consumer is rebuilt, or a connection with no provider is kicked and built
     * again. The traffic waits in the tunnel meanwhile, as it does while a
     * window forms.
     *
     * The device work runs on the transport kick queue, in order, since the
     * sdk builds a connection under its state lock; the reply says only that it
     * started.
     */
    private func reconnectInPlace(_ request: TunnelReconnectRequest) -> TunnelInPlaceReply {
        guard let provider = providerSessions.snapshot(),
              !provider.value.device.getDone() else {
            logger.info("[PacketTunnelProvider][\(self.lifecycleId)] app reconnect in place: no running session")
            return .noSession
        }
        let device = provider.value.device
        let state = recoverySession.snapshot()
        let sessionStarted = provider.value.started && state != nil
        let plan = tunnelAppReconnectPlan(
            sessionStarted: sessionStarted,
            rpcUnreachable: request.rpcUnreachable,
            connectIntended: state?.connectIntended ?? false,
            destinationPresent: device.getConnectLocation() != nil,
            consumerPresent: device.getConnectEnabled(),
            providerCount: Int(device.getWindowStatus()?.providerStateAdded ?? 0)
        )
        logger.info(
            "[PacketTunnelProvider][\(self.lifecycleId)] app reconnect in place started=\(sessionStarted) rpc=\(plan.reopenRpc) destination=\(plan.restoreDestination) kick=\(plan.kickTransports) connection=\(plan.rebuildConnection)"
        )
        let ticket = provider.ticket
        // the session this request was for, still running
        let currentDevice = { [weak self, weak device] () -> SdkDeviceLocal? in
            guard let self, let device,
                  self.providerSessions.snapshot(ticket: ticket)?.value.device === device,
                  !device.getDone() else { return nil }
            return device
        }
        if plan.reopenRpc,
           let configuration = provider.value.configuration,
           let serverPem = configuration["rpc_server_pem"],
           let clientCertPem = configuration["rpc_client_pem"],
           let hostPort = configuration["rpc_listen_hostport"] {
            transportKickQueue.async { [weak self] in
                guard let self, let device = currentDevice() else { return }
                // the same session on a new listener: setting an unchanged
                // session alone keeps the old one (sdk SetRpcServer)
                device.closeRpcServer()
                do {
                    try device.setRpcServer(serverPem, clientCertPem: clientCertPem, hostPort: hostPort)
                    self.recordRecoveryStage("rpc", "retry")
                } catch {
                    self.recordRecoveryStage("rpc", "failed")
                }
            }
        }
        if plan.restoreDestination, let state {
            provider.value.destinationRecovery?.request(state.destinationTicket, reason: .path)
        }
        if plan.kickTransports {
            DispatchQueue.main.async { [weak self] in
                self?.kickTransports(reason: "app-reconnect")
            }
        }
        if plan.rebuildConnection, let location = device.getConnectLocation() {
            transportKickQueue.async { [weak self] in
                guard let self, let device = currentDevice() else { return }
                do {
                    try device.reconnectChecked(location)
                    self.recordRecoveryStage("destination", "retry")
                } catch {
                    self.recordRecoveryStage("destination", "failed")
                }
            }
        }
        return .reconnecting
    }

    /**
     * The app's in-place session restart (TunnelSessionRestartRequest; owner
     * 2026-12-16, "Restarts the app starts on its own keep traffic held"): the
     * tunnel holds the device's traffic for a session the app can no longer
     * use (another sign-in's device, or one this extension has logged out
     * of), and the app hands over its own provider configuration. The session
     * starts here over the old one, as NetworkExtension's start does (the old
     * device is retired and closed first, then the new one is built and
     * signed in), with this process's network settings left in place: no
     * settings are taken away, the new session's plan replaces them, and the
     * device's traffic waits in the tunnel meanwhile. Until then the app
     * stopped the tunnel and installed the profile again, and the traffic
     * left in the clear until the new start had applied its settings.
     *
     * Refused while a start is in flight (a connecting tunnel's own start is
     * never superseded: NetworkExtension waits on its completion) and once
     * NetworkExtension is stopping this provider. The reply comes when the
     * new session has started or failed; a failed one leaves no session and
     * the tunnel holding the traffic, as a failed recovery does, until the
     * user disconnects.
     */
    private func restartSessionInPlace(
        _ request: TunnelSessionRestartRequest,
        reply: @escaping (TunnelInPlaceReply) -> Void
    ) {
        guard tunnelSessionRestartConfigurationIsServed(request.providerConfiguration) else {
            logger.error("[PacketTunnelProvider][\(self.lifecycleId)] app session restart refused")
            reply(.refused)
            return
        }
        lifecycleLock.lock()
        let stopping = providerStopping
        lifecycleLock.unlock()
        let startInFlight = providerSessions.startupInFlight
            || providerSessions.snapshot().map { !$0.value.started } ?? false
        guard !stopping, !startInFlight else {
            logger.info("[PacketTunnelProvider][\(self.lifecycleId)] app session restart deferred stopping=\(stopping) starting=\(startInFlight)")
            reply(.busy)
            return
        }
        logger.info("[PacketTunnelProvider][\(self.lifecycleId)] app session restart in place")
        // it carries the secrets: the system extension keeps them for its
        // later starts (TunnelProfileSecretStore)
        let configuration = TunnelProfileSecretStore.startConfiguration(
            request.providerConfiguration,
            options: nil
        ) ?? request.providerConfiguration
        // the session of a connect the start gate admitted, over a start that
        // held for it (startHeldForConnect): its plans hold the traffic too
        // until the connect's destination is in its device, so the capture
        // never lapses on the way (TunnelConnectHold)
        let convertsConnectHold = startIsHeldForConnect
        if convertsConnectHold {
            scheduleConnectHoldExpiry(connectHold.begin())
        }
        startSession(
            providerConfiguration: configuration,
            options: TunnelIntentStore.startOptions(source: TunnelIntentStore.sourceApp)
        ) { [weak self] error in
            if let error {
                self?.logger.error("[PacketTunnelProvider]app session restart failed: \(error.localizedDescription, privacy: .public)")
                if convertsConnectHold, let self, self.connectHold.end() {
                    self.cancelConnectHoldExpiry()
                }
                reply(.refused)
            } else {
                // the app's session runs here now: a start a system stop
                // held (startHeldBySystemStop) is held no longer, nor one
                // that held for a connect (startHeldForConnect)
                if let self {
                    self.lifecycleLock.lock()
                    self.heldBySystemStop = false
                    self.lifecycleLock.unlock()
                    self.endHeldForConnect()
                }
                reply(.restarted)
            }
        }
    }

    /**
     * A device rpc session the app hands this tunnel in place
     * (TunnelRpcSessionRequest): the app no longer holds the session the
     * profile carried. Serving the new one in the running device spares a
     * restart, which would send the device's traffic out in the clear until
     * the tunnel was up again. Only for this tunnel's own instance, and never
     * a session that weakens the rpc (tunnelRpcSessionRequestIsServed). The
     * app saves the same session in the profile next, for later starts.
     */
    private func serveRpcSessionInPlace(_ request: TunnelRpcSessionRequest) -> TunnelInPlaceReply {
        guard let provider = providerSessions.snapshot(),
              provider.value.started,
              !provider.value.device.getDone(),
              var configuration = provider.value.configuration else {
            return .noSession
        }
        guard tunnelRpcSessionRequestIsServed(
            configuredInstanceId: configuration["instance_id"],
            requestInstanceId: request.instanceId,
            serverPem: request.serverPem,
            clientCertPem: request.clientCertPem,
            hostPort: request.hostPort
        ) else {
            logger.error("[PacketTunnelProvider][\(self.lifecycleId)] app rpc session refused")
            return .refused
        }
        do {
            try provider.value.device.setRpcServer(
                request.serverPem,
                clientCertPem: request.clientCertPem,
                hostPort: request.hostPort
            )
        } catch {
            recordRecoveryStage("rpc", "failed")
            return .refused
        }
        configuration["rpc_server_pem"] = request.serverPem
        configuration["rpc_client_pem"] = request.clientCertPem
        configuration["rpc_listen_hostport"] = request.hostPort
        _ = providerSessions.update(provider.ticket) { $0.configuration = configuration }
        // the profile the app saves next does not carry the server's key
        TunnelProfileSecretStore.keepRpcServerPem(request.serverPem, instanceId: request.instanceId)
        recordRecoveryStage("rpc", "completed")
        logger.info("[PacketTunnelProvider][\(self.lifecycleId)] app rpc session served in place")
        return .rekeyed
    }


    private func beginPacketReads() -> UInt64 {
        packetReads.begin()
    }

    private func stopPacketReads(generation: UInt64? = nil) {
        packetReads.stop(generation: generation)
    }

    private func isPacketReadActive(generation: UInt64) -> Bool {
        packetReads.isActive(generation: generation)
    }

    private func readToDevice(_ origin: TunnelPacketReadOrigin<SdkDeviceLocal>) {
        guard isPacketReadActive(generation: origin.generation) else { return }

        self.packetFlow.readPackets { packets, protocols in
            // a connect hold (TunnelConnectHold): the packets are dropped,
            // since with no destination the device would send them out
            // through its local nat, the ordinary route
            if self.connectHold.isHolding {
                self.readToDevice(origin)
                return
            }
            origin.withActiveDevice(self.packetReads) { device in
                TunnelPacketBatchCodec.encode(packets) { packetBatchBytes in
                    autoreleasepool {
                        _ = device.sendPacketBatch(packetBatchBytes)
                    }
                }
            }
            self.readToDevice(origin)
        }
    }

}

private final class TunnelJwtRefreshListener: NSObject,
    SdkJwtRefreshListenerProtocol {
    private let callback: (String?) -> Void

    init(_ callback: @escaping (String?) -> Void) {
        self.callback = callback
    }

    func jwtRefreshed(_ jwt: String?) {
        callback(jwt)
    }
}


private final class TunnelStartupAuthLogoutListener: NSObject, SdkAuthLogoutListenerProtocol {
    private let callback: () -> Void
    init(_ callback: @escaping () -> Void) { self.callback = callback }
    func authLogout() { callback() }
}

private final class TunnelLocalStateSaveListener: NSObject, SdkLocalStateSaveListenerProtocol {
    private let callback: (SdkDeviceLocalSaveResult?) -> Void

    init(_ callback: @escaping (SdkDeviceLocalSaveResult?) -> Void) {
        self.callback = callback
    }

    func localStateSaved(_ result: SdkDeviceLocalSaveResult?) {
        callback(result)
    }
}

private class PacketBatchBytesReceiver: NSObject, SdkReceivePacketBatchProtocol {
    func receivePacketBatch(_ packetBatchBytes: Data?) {
        if let packetBatchBytes {
            c(packetBatchBytes)
        }
    }

    private let c: (Data) -> Void

    init(c: @escaping (Data) -> Void) {
        self.c = c
    }

}


private class ConnectLocationChangeListener: NSObject, SdkConnectLocationChangeListenerProtocol {

    private let c: (_ location: SdkConnectLocation?) -> Void

    init(c: @escaping (_ location: SdkConnectLocation?) -> Void) {
        self.c = c
    }

    func connectLocationChanged(_ location: SdkConnectLocation?) {
        c(location)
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

private class ProvideControlModeChangeListener: NSObject, SdkProvideControlModeChangeListenerProtocol {

    private let c: (_ provideControlMode: String?) -> Void

    init(c: @escaping (_ provideControlMode: String?) -> Void) {
        self.c = c
    }

    func provideControlModeChanged(_ provideControlMode: String?) {
        c(provideControlMode)
    }
}

private class PerformanceProfileChangeListener: NSObject, SdkPerformanceProfileChangeListenerProtocol {

    private let c: (_ performanceProfile: SdkPerformanceProfile?) -> Void

    init(c: @escaping (_ performanceProfile: SdkPerformanceProfile?) -> Void) {
        self.c = c
    }

    func performanceProfileChanged(_ performanceProfile: SdkPerformanceProfile?) {
        c(performanceProfile)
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

private class VpnInterfaceWhileOfflineChangeListener: NSObject, SdkVpnInterfaceWhileOfflineChangeListenerProtocol {

    private let c: (_ vpnInterfaceWhileOffline: Bool) -> Void

    init(c: @escaping (_ vpnInterfaceWhileOffline: Bool) -> Void) {
        self.c = c
    }

    func vpnInterfaceWhileOfflineChanged(_ vpnInterfaceWhileOffline: Bool) {
        c(vpnInterfaceWhileOffline)
    }
}

private class WindowStatusChangeListener: NSObject, SdkWindowStatusChangeListenerProtocol {

    private let c: (_ windowStatus: SdkWindowStatus?) -> Void

    init(c: @escaping (_ windowStatus: SdkWindowStatus?) -> Void) {
        self.c = c
    }

    func windowStatusChanged(_ windowStatus: SdkWindowStatus?) {
        c(windowStatus)
    }
}

private class DnsResolverSettingsChangeListener: NSObject, SdkDnsResolverSettingsChangeListenerProtocol {

    private let c: (_ dnsResolverSettings: SdkDnsResolverSettings?) -> Void

    init(c: @escaping (_ dnsResolverSettings: SdkDnsResolverSettings?) -> Void) {
        self.c = c
    }

    func dnsResolverSettingsChanged(_ dnsResolverSettings: SdkDnsResolverSettings?) {
        c(dnsResolverSettings)
    }
}

private class ProvideNetworkModeChangeListener: NSObject, SdkProvideNetworkModeChangeListenerProtocol {

    private let c: (_ mode: String?) -> Void

    init(c: @escaping (_ mode: String?) -> Void) {
        self.c = c
    }

    func provideNetworkModeChanged(_ provideNetworkMode: String?) {
        c(provideNetworkMode)
    }

}



func canProvideOnNetwork(path: Network.NWPath, canProvideOnCell: Bool) ->  Bool {
    // TODO it seems like iOS 16,17 have more issues than 18, but the root cause is unknown
    if #available(iOS 18, macOS 15, *) {
        // Low Data Mode is an explicit request to reduce data use, so never
        // provide while the physical path is constrained. An expensive Wi-Fi
        // path is commonly a Personal Hotspot and must not be treated like
        // unmetered Wi-Fi. Cellular remains available only through the user's
        // explicit "Allow providing on cellular network" setting.
        if path.isConstrained {
            return false
        }
        if path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet) {
            return !path.isExpensive
        }
        if path.usesInterfaceType(.cellular) {
            return canProvideOnCell
        }
        return false
    } else {
        // not enough memory in the extension
        // see memory notes at top
        return false
    }
}

func deviceModel() -> String? {
    var systemInfo = utsname()
    uname(&systemInfo)
    let modelCode = withUnsafePointer(to: &systemInfo.machine) { uptr in
        uptr.withMemoryRebound(to: CChar.self, capacity: 1) {
            ptr in String.init(validatingUTF8: ptr)
        }
    }
    return modelCode
}
