//
//  VPNProfileSet.swift
//  URnetwork
//
//  This process's packet tunnel profiles: one set of manager objects, read
//  whole once and refreshed in place after that, shared by every part of the
//  app that reads the profiles (VPNManager, TunnelStatusObserver, the widget
//  previews, the diagnostics flush).
//
//  Each NETunnelProviderManager.loadAllFromPreferences makes a new manager
//  and connection object per profile, and NetworkExtension keeps those
//  connection objects alive: each one goes on receiving the session's events
//  and logs "Last disconnect error changed" on every status change, however
//  long ago the app let go of it. The app read every profile whole on each
//  tunnel start and stop, on each JWT refresh, and in each status observer on
//  each configuration change, which every start's save is. With an iOS
//  extension that died at every startup, the app started the tunnel again
//  every few seconds and its live connection objects grew from 429 to 738 in
//  12 minutes (TestFlight 2026.12.13), the app at 110-164 MiB. The macOS app
//  ran out of mach ports from the same kind of loads in 2026.12.3
//  (TunnelStatusObserver). So:
//  - the profiles are read whole only while the set holds none: on first
//    use, after a refresh failed or ran out its deadline, after invalidate,
//    and while no profile is installed;
//  - every other load refreshes the managers the set holds, each with its own
//    loadFromPreferences, which makes no new objects;
//  - loads asked for together share one run; a load asked for during a run
//    gets the run after it, since the change it reports may have come after
//    the running one read the profiles;
//  - a run that has not called back by its deadline is given up, so one lost
//    callback cannot hold every later load;
//  - a profile this process saves for the first time is read in by the next
//    load (invalidate), and a profile it removes leaves the set (forget).
//
//  Every caller shares the manager objects. A caller sets a manager's
//  properties and starts its save in one main-actor turn, as VPNManager does,
//  so no refresh lands between the two.
//
//  Main actor only.
//

import Foundation
import NetworkExtension

struct VPNProfileSetSettings: Equatable {
    /// A run that has not called back by this, in seconds, is given up: its
    /// loads fail with VPNProfileSetTimeoutError and the next load reads the
    /// profiles whole. As VPNManagerSettings.preferencesOperationTimeout,
    /// which bounds each of VPNManager's own loads. Must be positive.
    var runTimeout: TimeInterval = 30
}

struct VPNProfileSetTimeoutError: LocalizedError {
    let timeout: TimeInterval

    var errorDescription: String? {
        "Timed out after \(timeout)s reading the VPN profiles"
    }
}

@MainActor
final class VPNProfileSet {

    static let shared = VPNProfileSet()

    private let settings: VPNProfileSetSettings
    // nil when the next run reads the profiles whole
    private var managers: [NETunnelProviderManager]?
    private var running = false
    // a callback or a deadline of an earlier run does nothing
    private var generation: UInt64 = 0
    // the run's managers left to refresh, and its first refresh error
    private var refreshRemaining = 0
    private var refreshError: Error?
    // invalidate during a run: the run's managers are not kept
    private var invalidatedDuringRun = false
    private var runWaiters: [(Result<[NETunnelProviderManager], Error>) -> Void] = []
    private var queuedWaiters: [(Result<[NETunnelProviderManager], Error>) -> Void] = []

    /// The whole reads started, each of which makes new connection objects.
    private(set) var wholeLoadCount = 0

    init(settings: VPNProfileSetSettings = VPNProfileSetSettings()) {
        self.settings = settings
    }

    /// The profiles, as NETunnelProviderManager.loadAllFromPreferences would
    /// answer, in the set's own manager objects. `completion` runs on the
    /// main actor, after the run that started at or after this call.
    func load(completion: @escaping (Result<[NETunnelProviderManager], Error>) -> Void) {
        if running {
            queuedWaiters.append(completion)
            return
        }
        runWaiters = [completion]
        run()
    }

    func load() async throws -> [NETunnelProviderManager] {
        try await withCheckedThrowingContinuation { continuation in
            load { result in
                continuation.resume(with: result)
            }
        }
    }

    /// The next load reads the profiles whole: this process saved a profile
    /// for the first time, from a manager object the set does not hold.
    func invalidate() {
        managers = nil
        if running {
            invalidatedDuringRun = true
        }
    }

    /// `manager` was removed from the preferences: it leaves the set.
    func forget(_ manager: NETunnelProviderManager) {
        managers?.removeAll { $0 === manager }
    }

    // MARK: - Runs

    private func run() {
        running = true
        invalidatedDuringRun = false
        generation &+= 1
        let generation = self.generation
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.runTimeout) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.running, generation == self.generation else {
                    return
                }
                print("[VPNProfileSet]profile read ran out its deadline")
                // the held managers may be half refreshed
                self.managers = nil
                self.finish(.failure(VPNProfileSetTimeoutError(timeout: self.settings.runTimeout)))
            }
        }
        // no profile held: one may have been installed since, and a whole
        // read of none makes no objects
        if let managers, !managers.isEmpty {
            refresh(managers, generation: generation)
        } else {
            loadWhole(generation: generation)
        }
    }

    private func loadWhole(generation: UInt64) {
        wholeLoadCount += 1
        VPNProfileSystem.loadAllFromPreferences { [weak self] managers, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.running, generation == self.generation else {
                        return
                    }
                    if let error {
                        self.finish(.failure(error))
                        return
                    }
                    let managers = managers ?? []
                    self.keep(managers)
                    self.finish(.success(managers))
                }
            }
        }
    }

    /// Each held manager reads its own profile again, in place.
    private func refresh(_ managers: [NETunnelProviderManager], generation: UInt64) {
        refreshRemaining = managers.count
        refreshError = nil
        for manager in managers {
            VPNProfileSystem.loadFromPreferences(manager) { [weak self] error in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.refreshed(managers, generation: generation, error: error)
                    }
                }
            }
        }
    }

    private func refreshed(_ managers: [NETunnelProviderManager], generation: UInt64, error: Error?) {
        guard running, generation == self.generation else {
            return
        }
        if let error, refreshError == nil {
            refreshError = error
        }
        refreshRemaining -= 1
        guard refreshRemaining == 0 else {
            return
        }
        if let refreshError {
            // a profile may be gone: the next load reads them whole
            print("[VPNProfileSet]profile refresh failed: \(refreshError.localizedDescription)")
            self.managers = nil
            finish(.failure(refreshError))
            return
        }
        // a profile removed elsewhere, such as in Settings, may read back
        // with no configuration instead of an error: it leaves the set
        let present = managers.filter { $0.protocolConfiguration != nil }
        keep(present)
        finish(.success(present))
    }

    private func keep(_ managers: [NETunnelProviderManager]) {
        self.managers = invalidatedDuringRun ? nil : managers
    }

    /// Ends the run with `result`, then starts the run its queued loads wait
    /// for, before the waiters run: a load a waiter asks for queues behind it.
    private func finish(_ result: Result<[NETunnelProviderManager], Error>) {
        running = false
        refreshRemaining = 0
        refreshError = nil
        let waiters = runWaiters
        runWaiters = []
        if !queuedWaiters.isEmpty {
            runWaiters = queuedWaiters
            queuedWaiters = []
            run()
        }
        for waiter in waiters {
            waiter(result)
        }
    }
}
