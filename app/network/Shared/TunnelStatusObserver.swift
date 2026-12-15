//
//  TunnelStatusObserver.swift
//  URnetwork
//
//  The status of this app's own packet tunnel profiles, for a store that acts
//  on it. The macOS provider host reports the status to the app's provider
//  and asks a tunnel that connected for the identity it presents
//  (AppProviderHost); the provide power store hands a tunnel that connected
//  the power mode (ProvidePowerStore). Each owns one.
//
//  NetworkExtension posts NEVPNStatusDidChange for every connection object in
//  the process, and a profile load makes a new connection object per profile,
//  which posts the status once it has read it. An observer of every connection
//  (object nil) that loads the profiles, or messages the tunnel, on each
//  notification feeds itself: each load posts the next notification. The
//  macOS app did this from 2026.11.28: it made mach ports faster than
//  NetworkExtension let them go, until its port name space was full and it
//  crashed (2026.12.3 crash reports, "no room in IPC name space"). So:
//  - only the connections of the profiles this observer loaded are observed:
//    never another load's connection objects, and never the split tunnel's;
//  - a status change is read from those connections, never by a load;
//  - the profiles load at start and on a configuration change, one load at a
//    time, with at most one more queued, from the process's one set of
//    profile objects (VPNProfileSet), which refreshes them in place: every
//    tunnel start saves its profile, and a whole read per change made new
//    connection objects that NetworkExtension never lets go (TestFlight
//    2026.12.13: 429 to 738 in 12 minutes of restarts on iOS);
//  - a connect acts once, by the sdk's decision (SdkTunnelConnectOnce, keyed
//    by the session's connect time), however often the status repeats.
//
//  Main actor only.
//

import Foundation
import NetworkExtension
import URnetworkSdk

struct TunnelStatusObserverSettings: Equatable {
    // Every value is in seconds.

    /// After a profile load that failed, before the next. Doubles after each
    /// failure up to loadRetryIntervalMax, and starts over after a load that
    /// succeeded. A load this process may not make (VPNProfileSystem) is not
    /// retried.
    var loadRetryInterval: TimeInterval = 5
    var loadRetryIntervalMax: TimeInterval = 300
}

@MainActor
final class TunnelStatusObserver {

    private let settings: TunnelStatusObserverSettings
    private let connectOnce: SdkTunnelConnectOnce? = SdkNewTunnelConnectOnce()
    private var onStatus: ((String) -> Void)?
    private var onConnect: ((NETunnelProviderSession) -> Void)?
    private var started = false
    // a load completion or a retry from before the last stop does nothing
    private var generation: UInt64 = 0
    private var loading = false
    private var loadQueued = false
    private var loadRetryScheduled = false
    private var loadRetryInterval: TimeInterval
    // retained, so their connections keep posting NEVPNStatusDidChange
    private var managers: [NETunnelProviderManager] = []
    private var statusObservers: [NSObjectProtocol] = []
    private var configurationObserver: NSObjectProtocol?

    init(settings: TunnelStatusObserverSettings = TunnelStatusObserverSettings()) {
        self.settings = settings
        self.loadRetryInterval = settings.loadRetryInterval
    }

    deinit {
        for observer in statusObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
        }
    }

    /// Loads the profiles and follows their status. `onStatus` gets the sdk's
    /// tunnel status (SdkAppProviderTunnelStatus...) for every status read:
    /// after each load, and on each status change of an observed connection.
    /// `onConnect` gets the session of a tunnel that connected, once per
    /// connect.
    func start(
        onStatus: @escaping (String) -> Void,
        onConnect: @escaping (NETunnelProviderSession) -> Void
    ) {
        guard !started else {
            return
        }
        started = true
        self.onStatus = onStatus
        self.onConnect = onConnect
        // a profile the app installs, changes or removes, here or in System
        // Settings. Every manager object in the process may post it for one
        // change; however many come, they make one load and at most one more
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNConfigurationChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.load()
            }
        }
        load()
    }

    func stop() {
        guard started else {
            return
        }
        started = false
        generation &+= 1
        loading = false
        loadQueued = false
        loadRetryScheduled = false
        loadRetryInterval = settings.loadRetryInterval
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
            self.configurationObserver = nil
        }
        track([])
        onStatus = nil
        onConnect = nil
    }

    /// The sessions of this app's own profiles, as last loaded.
    var sessions: [NETunnelProviderSession] {
        managers.compactMap { $0.connection as? NETunnelProviderSession }
    }

    /// The sdk's status for a set of profile statuses: the most running one
    /// wins, and no profile at all is invalid.
    nonisolated static func tunnelStatus(_ statuses: [NEVPNStatus]) -> String {
        let order: [(NEVPNStatus, String)] = [
            (.connected, SdkAppProviderTunnelStatusConnected),
            (.reasserting, SdkAppProviderTunnelStatusReasserting),
            (.connecting, SdkAppProviderTunnelStatusConnecting),
            (.disconnecting, SdkAppProviderTunnelStatusDisconnecting),
            (.disconnected, SdkAppProviderTunnelStatusDisconnected),
        ]
        for (status, name) in order where statuses.contains(status) {
            return name
        }
        return SdkAppProviderTunnelStatusInvalid
    }

    /// A session's connect time in unix milliseconds, 0 when it has none.
    nonisolated static func connectTimeUnixMilli(_ connection: NEVPNConnection) -> Int64 {
        guard let connectedDate = connection.connectedDate else {
            return 0
        }
        return Int64((connectedDate.timeIntervalSince1970 * 1000).rounded())
    }

    // MARK: - Loads

    /// One load at a time: a request during a load queues one more, since the
    /// change it reports may have come after the running load read the
    /// profiles.
    private func load() {
        guard started else {
            return
        }
        if loading {
            loadQueued = true
            return
        }
        loading = true
        let generation = self.generation
        VPNProfileSet.shared.load { [weak self] result in
            switch result {
            case .success(let managers):
                self?.loaded(generation: generation, managers: managers, error: nil)
            case .failure(let error):
                self?.loaded(generation: generation, managers: nil, error: error)
            }
        }
    }

    private func loaded(generation: UInt64, managers: [NETunnelProviderManager]?, error: Error?) {
        guard started, generation == self.generation else {
            return
        }
        loading = false
        if let error {
            // the managers from before stay observed. Unknown: the tunnel may
            // be running
            print("[TunnelStatusObserver]profile load failed: \(error.localizedDescription)")
            onStatus?(SdkAppProviderTunnelStatusUnknown)
            if !(error is VPNProfileSystemAccessError) && !loadQueued && !loadRetryScheduled {
                retryLoad()
            }
        } else {
            loadRetryInterval = settings.loadRetryInterval
            track((managers ?? []).filter {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier
                    == TunnelProviderIdentity.bundleIdentifier
            })
            statusChanged()
        }
        if loadQueued {
            loadQueued = false
            load()
        }
    }

    /// One retry at a time, after the backoff.
    private func retryLoad() {
        loadRetryScheduled = true
        let generation = self.generation
        let delay = loadRetryInterval
        loadRetryInterval = min(2 * loadRetryInterval, settings.loadRetryIntervalMax)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.started, generation == self.generation else {
                    return
                }
                self.loadRetryScheduled = false
                self.load()
            }
        }
    }

    // MARK: - Status

    /// Observes the connections of `managers` only, in place of the last.
    private func track(_ managers: [NETunnelProviderManager]) {
        for observer in statusObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        statusObservers = []
        self.managers = managers
        for manager in managers {
            statusObservers.append(NotificationCenter.default.addObserver(
                forName: .NEVPNStatusDidChange,
                object: manager.connection,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.statusChanged()
                }
            })
        }
    }

    /// Reads the observed connections: the status to the owner, and the
    /// session of a tunnel that connected to the owner once per connect.
    private func statusChanged() {
        guard started else {
            return
        }
        let sessions = self.sessions
        let status = Self.tunnelStatus(sessions.map { $0.status })
        onStatus?(status)
        let connected = sessions.first { $0.status == .connected }
        let connectTime = connected.map { Self.connectTimeUnixMilli($0) } ?? 0
        guard connectOnce?.report(status, connectTimeUnixMilli: connectTime) == true,
              let connected else {
            return
        }
        onConnect?(connected)
    }
}
