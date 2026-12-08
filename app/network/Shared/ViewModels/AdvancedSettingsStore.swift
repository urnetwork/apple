//
//  AdvancedSettingsStore.swift
//  URnetwork
//
//  The connect drawer's Advanced row and its editor (owner, 2026-12-07): the
//  advanced provider settings the sdk keeps in the account's local state
//  (advanced_provider_settings.go). Every rule is the sdk's: the steppers'
//  bounds and clamping, which settings differ from their defaults (the
//  summary the row's chips show), what can be a Fixed IP backup, and the
//  performance profile they make (DeviceManager builds it with
//  LocalState.BuildPerformanceProfile). The store only reads and writes them.
//
//  A local state call takes the lock a sign-in's write holds while it syncs to
//  disk, so the reads and writes run on `storeQueue`, in order, never on the
//  main actor; what they read lands on the main actor. The sdk's listener is a
//  signal only: each fire reads everything again, and so does each write, so
//  a value the sdk moved inside its bounds shows as the sdk keeps it.
//
//  The device adds what the connection says about the settings (sdk milestone
//  2): the exit filter status (Device.GetExitFilterStatus and its listener),
//  and the speed check, a view controller the editor opens and closes
//  (Device.OpenProviderSpeedCheckViewController). The carrier list is the
//  api's (Api.FindProviderCarriers). Their calls run on `storeQueue` too: a
//  remote device's reach the tunnel extension.
//
//  The speed check's rows are every connected provider, from the moment it
//  opens, each with its state in the test as it runs (owner, 2026-12-07: "we
//  need to see a list of all the providers, and status updates in real time
//  as the checks are running"), and whether the device is connected at all;
//  the sdk keeps the rows' order and fires its listener on every change.
//  A row's remove drops the row at once, as the sdk drops it, and keeps it
//  out of any read queued before the remove (see removeSpeedCheckProvider).
//

import Foundation
import SwiftUI
import URnetworkSdk

/// One chip of the Advanced row: a setting that differs from its default,
/// in the editor's order, as the sdk's summary lists it.
enum AdvancedSummaryChip: Hashable {
    case providers(min: Int, max: Int)
    case residentialOnly
    case uniqueIp
    case carrier(name: String)
    case excludedLocations(count: Int)
    case fixedIpBackup
}

/// The advanced provider settings as the local state holds them.
struct AdvancedSettingsState {
    var minProviders: Int
    var maxProviders: Int
    var minProvidersBounds: ClosedRange<Int>
    var maxProvidersBounds: ClosedRange<Int>
    var residentialOnly: Bool
    var uniqueIp: Bool
    // "" for any carrier
    var carrierId: String
    var carrierName: String
    // nil for none
    var fixedIpBackup: SdkConnectLocation?
    // the places the connection's picks avoid (Settings › Excluded exit
    // locations), as the summary counts them
    var excludedLocationCount: Int
    var chips: [AdvancedSummaryChip]
}

/// Where a provider is in the speed check's test (ProviderSpeedResult.State).
enum AdvancedSpeedCheckState: Equatable {
    // not reached yet, or measured and waiting for its download; every row
    // before a test
    case waiting
    case testingLatency
    case testingSpeed
    case done
    // it answered none of the test's pings
    case noAnswer

    init(sdkState: String) {
        switch sdkState {
        case SdkProviderSpeedStateTestingLatency:
            self = .testingLatency
        case SdkProviderSpeedStateTestingSpeed:
            self = .testingSpeed
        case SdkProviderSpeedStateDone:
            self = .done
        case SdkProviderSpeedStateNoAnswer:
            self = .noAnswer
        default:
            self = .waiting
        }
    }
}

/// One provider's line in the speed check, as the sdk's speed check rows it
/// (ProviderSpeedResult): where the provider is, as the provider list says
/// it, never its carrier, address or network.
struct AdvancedSpeedCheckRow: Identifiable, Equatable {
    // the provider's client id: what its remove names
    let id: String
    // empty when the server does not know
    let country: String
    let countryCode: String
    let region: String
    let city: String
    let state: AdvancedSpeedCheckState
    // the median round trip of the test's pings, rounded, once measured
    let latencyMillis: Int?
    // the test's download, else once done what it carried lately, in
    // megabits per second (bytes per second × 8 / 1e6), rounded, once
    // measured
    let speedMbps: Int?
    // how far its latency and its speed are measured, 0 to 1, while the test
    // measures them (ProviderSpeedResult.LatencyProgress, SpeedProgress)
    let latencyProgress: Double
    let speedProgress: Double
    // slow compared with the rest, once a test is done: Remove slow
    // providers removes it
    let slow: Bool
}

/// One mobile carrier the server lists where the connection would draw.
struct AdvancedCarrier: Identifiable, Equatable {
    // opaque: saved as it is
    let id: String
    let name: String
    let providerCount: Int
}

/// The carrier list, as the api answered it.
enum AdvancedCarrierList: Equatable {
    case loading
    case loaded([AdvancedCarrier])
    case failed
}

@MainActor
final class AdvancedSettingsStore: ObservableObject {

    /// The settings of the followed local state; nil before its first read
    /// and without one.
    @Published private(set) var state: AdvancedSettingsState?

    /// What the server said about the exit filters, as the device reports it
    /// (Device.GetExitFilterStatus): "" (SdkExitFilterStatusNone) while there
    /// is nothing to say, "upgrade_required", "no_residential_supply" or
    /// "carrier_unsupported". "" without a device.
    @Published private(set) var exitFilterStatus: String = ""

    /// The speed check's rows, a row for every connected provider in the
    /// sdk's order, whether a test runs, whether the device is connected (nil
    /// until the first read), and whether any row is slow, while the editor
    /// has it open.
    @Published private(set) var speedCheckRows: [AdvancedSpeedCheckRow] = []
    @Published private(set) var speedCheckRunning = false
    @Published private(set) var speedCheckConnected: Bool?
    @Published private(set) var speedCheckHasSlowProviders = false

    /// The carriers the carrier picker offers, from its last load.
    @Published private(set) var carrierList: AdvancedCarrierList = .loading

    private var localState: SdkLocalState?
    private var advancedSub: SdkSubProtocol?
    private var device: SdkDeviceRemote?
    private var exitFilterStatusSub: SdkSubProtocol?
    private var speedCheck: SdkProviderSpeedCheckViewController?
    private var speedCheckSub: SdkSubProtocol?
    // advanced by each row's remove; a read carries the value it was queued
    // at
    private var speedCheckRevision = 0
    // the rows removed, by client id, with the revision of their remove:
    // kept out of the reads queued before it
    private var speedCheckRemovals: [String: Int] = [:]
    // advanced by each carrier load: only the latest load's answer shows
    private var carrierLoadRevision = 0
    private let storeQueue = DispatchQueue(label: "network.ur.advanced-settings")

    /// Follows the local state of the network space in use: reads it, and
    /// again on every change it reports. None shows nothing.
    func follow(localState: SdkLocalState?) {
        if localState === self.localState {
            return
        }
        advancedSub?.close()
        advancedSub = nil
        self.localState = localState
        state = nil
        guard let localState else {
            return
        }
        advancedSub = localState.add(AdvancedProviderSettingsListener { [weak self] in
            DispatchQueue.main.async {
                self?.reload()
            }
        })
        reload()
    }

    /// Reads the followed local state again.
    func reload() {
        guard let localState else {
            return
        }
        storeQueue.async { [weak self] in
            let state = Self.read(localState)
            DispatchQueue.main.async {
                self?.show(state, from: localState)
            }
        }
    }

    func setMinProviders(_ minProviders: Int) {
        write { try $0.setMinProviders(minProviders) }
    }

    func setMaxProviders(_ maxProviders: Int) {
        write { try $0.setMaxProviders(maxProviders) }
    }

    func setResidentialOnly(_ residentialOnly: Bool) {
        write { try $0.setResidentialOnly(residentialOnly) }
    }

    func setUniqueIp(_ uniqueIp: Bool) {
        write { try $0.setUniqueIp(uniqueIp) }
    }

    /// nil for none. The sdk refuses a location that cannot be a backup
    /// (SdkCanBeFixedIpBackup), which changes nothing.
    func setFixedIpBackup(_ location: SdkConnectLocation?) {
        write { try $0.setFixedIpBackup(location) }
    }

    /// Every advanced provider setting back to its default; the excluded exit
    /// locations are their own list and stay.
    func resetToDefaults() {
        write { try $0.resetAdvancedToDefaults() }
    }

    /// The carrier, by the id and name the carrier list gave it; "" for any
    /// carrier.
    func setCarrier(id: String, name: String) {
        write { try $0.setCarrier(id, carrierName: name) }
    }

    // MARK: the device

    /// Follows the device: its exit filter status, read and on every change
    /// it reports. A new device (a sign-in, a bring-up) closes the speed check
    /// of the one before; none shows no status.
    func follow(device: SdkDeviceRemote?) {
        if device === self.device {
            return
        }
        closeSpeedCheck()
        exitFilterStatusSub?.close()
        exitFilterStatusSub = nil
        self.device = device
        exitFilterStatus = ""
        guard let device else {
            return
        }
        exitFilterStatusSub = device.add(ExitFilterStatusChangeListener { [weak self] status in
            DispatchQueue.main.async {
                self?.showExitFilterStatus(status ?? "", from: device)
            }
        })
        storeQueue.async { [weak self] in
            let status = device.getExitFilterStatus()
            DispatchQueue.main.async {
                self?.showExitFilterStatus(status, from: device)
            }
        }
    }

    private func showExitFilterStatus(_ status: String, from device: SdkDeviceRemote) {
        guard device === self.device else {
            return
        }
        exitFilterStatus = status
    }

    /// Opens the device's speed check for the editor: its rows from the last
    /// test, and every change it reports. Without a device there is none.
    func openSpeedCheck() {
        guard speedCheck == nil, let device, let viewController = device.openProviderSpeedCheckViewController() else {
            return
        }
        speedCheck = viewController
        speedCheckSub = viewController.add(ProviderSpeedCheckListener { [weak self] in
            DispatchQueue.main.async {
                self?.reloadSpeedCheck()
            }
        })
        reloadSpeedCheck()
    }

    /// Closes the speed check, when the editor closes, through the device
    /// that opened it.
    func closeSpeedCheck() {
        speedCheckSub?.close()
        speedCheckSub = nil
        if let speedCheck {
            if let device {
                device.close(speedCheck)
            } else {
                speedCheck.close()
            }
        }
        speedCheck = nil
        speedCheckRows = []
        speedCheckRunning = false
        speedCheckConnected = nil
        speedCheckHasSlowProviders = false
        speedCheckRemovals = [:]
    }

    /// Test connected providers: a test, unless one runs or the device is not
    /// connected.
    func testConnectedProviders() {
        guard let speedCheck else {
            return
        }
        storeQueue.async {
            speedCheck.testConnectedProviders()
        }
    }

    /// Stop testing: the sdk ends the running test
    /// (ProviderSpeedCheckViewController.StopTest), and its listener reports
    /// the rows as the test left them.
    func stopSpeedCheck() {
        guard let speedCheck else {
            return
        }
        storeQueue.async {
            speedCheck.stopTest()
        }
    }

    /// Remove slow providers: the sdk removes the slow ones, the slowest
    /// first, keeping the connection's fewest, and tells the listener.
    func removeSlowProviders() {
        guard let speedCheck else {
            return
        }
        storeQueue.async {
            _ = speedCheck.removeSlowProviders()
        }
    }

    /// A row's remove: the sdk removes the provider from the connection, as
    /// the provider list's remove does, and drops its row at once, so the row
    /// goes here at once too (the list's remove has already drawn it gone).
    /// A read queued before the remove may still list the provider: until a
    /// read queued after it lands, the row stays out.
    func removeSpeedCheckProvider(_ row: AdvancedSpeedCheckRow) {
        guard let speedCheck else {
            return
        }
        speedCheckRevision += 1
        speedCheckRemovals[row.id] = speedCheckRevision
        speedCheckRows.removeAll { $0.id == row.id }
        let clientId = row.id
        storeQueue.async {
            speedCheck.removeProvider(clientId)
        }
    }

    private func reloadSpeedCheck() {
        guard let speedCheck else {
            return
        }
        let revision = speedCheckRevision
        storeQueue.async { [weak self] in
            let running = speedCheck.getRunning()
            let connected = speedCheck.getConnected()
            let hasSlowProviders = speedCheck.getHasSlowProviders()
            let rows = Self.speedCheckRows(speedCheck.getResults())
            DispatchQueue.main.async {
                guard let self, speedCheck === self.speedCheck else {
                    return
                }
                // the removes queued before this read are in it; the later
                // ones are not yet
                self.speedCheckRemovals = self.speedCheckRemovals.filter { revision < $0.value }
                let shownRows = rows.filter { self.speedCheckRemovals[$0.id] == nil }
                self.speedCheckRunning = running
                self.speedCheckConnected = connected
                self.speedCheckHasSlowProviders = hasSlowProviders
                if self.speedCheckRows != shownRows {
                    self.speedCheckRows = shownRows
                }
            }
        }
    }

    nonisolated private static func speedCheckRows(_ list: SdkProviderSpeedResultList?) -> [AdvancedSpeedCheckRow] {
        guard let list else {
            return []
        }
        var rows: [AdvancedSpeedCheckRow] = []
        for i in 0..<list.len() {
            // a row without a provider could be neither named nor removed
            guard let result = list.get(i), let clientId = result.clientId?.idStr else {
                continue
            }
            rows.append(AdvancedSpeedCheckRow(
                id: clientId,
                country: result.country,
                countryCode: result.countryCode,
                region: result.region,
                city: result.city,
                state: AdvancedSpeedCheckState(sdkState: result.state),
                latencyMillis: result.hasLatency ? Int(result.latencyMillis.rounded()) : nil,
                speedMbps: result.hasSpeed ? Int((Double(result.speedBytesPerSecond) * 8 / 1_000_000).rounded()) : nil,
                latencyProgress: min(1, max(0, Double(result.latencyProgress))),
                speedProgress: min(1, max(0, Double(result.speedProgress))),
                slow: result.slow
            ))
        }
        return rows
    }

    // MARK: the carrier list

    /// Loads the carriers where a connection to the location would draw
    /// (FindProviderCarriersArgsForLocation: its place or collection, else
    /// best available). Without an api it fails.
    func loadCarriers(api: SdkApi?, location: SdkConnectLocation?) {
        carrierLoadRevision += 1
        let revision = carrierLoadRevision
        carrierList = .loading
        guard let api else {
            carrierList = .failed
            return
        }
        let callback = FindProviderCarriersCallback { [weak self] result, err in
            var carriers: [AdvancedCarrier]? = nil
            if err == nil, let list = result?.carriers {
                var loaded: [AdvancedCarrier] = []
                for i in 0..<list.len() {
                    if let carrier = list.get(i) {
                        loaded.append(AdvancedCarrier(
                            id: carrier.carrierId,
                            name: carrier.name,
                            providerCount: carrier.providerCount
                        ))
                    }
                }
                carriers = loaded
            }
            DispatchQueue.main.async {
                guard let self, revision == self.carrierLoadRevision else {
                    return
                }
                self.carrierList = carriers.map { .loaded($0) } ?? .failed
            }
        }
        api.findProviderCarriers(SdkFindProviderCarriersArgsForLocation(location), callback: callback)
    }

    /// Writes on the store queue, then reads again: a write that changes
    /// nothing does not fire the listener, and a clamped one shows as kept.
    private func write(_ change: @escaping @Sendable (SdkLocalState) throws -> Void) {
        guard let localState else {
            return
        }
        storeQueue.async { [weak self] in
            do {
                try change(localState)
            } catch {
                print("[advanced] write refused: \(error)")
            }
            let state = Self.read(localState)
            DispatchQueue.main.async {
                self?.show(state, from: localState)
            }
        }
    }

    /// Shows what the followed local state held; a read of a local state no
    /// longer followed shows nothing.
    private func show(_ state: AdvancedSettingsState, from localState: SdkLocalState) {
        guard localState === self.localState else {
            return
        }
        self.state = state
    }

    /// Everything the row and the editor show, from the local state. On the
    /// store queue.
    nonisolated private static func read(_ localState: SdkLocalState) -> AdvancedSettingsState {
        let minLower = localState.getMinProvidersLowerBound()
        let maxLower = localState.getMaxProvidersLowerBound()
        var chips: [AdvancedSummaryChip] = []
        var excludedLocationCount = 0
        if let summary = localState.getAdvancedSummary() {
            for i in 0..<summary.len() {
                guard let item = summary.get(i) else {
                    continue
                }
                switch item.kind {
                case SdkAdvancedSummaryKindProviders:
                    chips.append(.providers(min: item.minProviders, max: item.maxProviders))
                case SdkAdvancedSummaryKindResidentialOnly:
                    chips.append(.residentialOnly)
                case SdkAdvancedSummaryKindUniqueIp:
                    chips.append(.uniqueIp)
                case SdkAdvancedSummaryKindCarrier:
                    chips.append(.carrier(name: item.carrierName))
                case SdkAdvancedSummaryKindExcludedLocations:
                    excludedLocationCount = item.count
                    chips.append(.excludedLocations(count: item.count))
                case SdkAdvancedSummaryKindFixedIpBackup:
                    chips.append(.fixedIpBackup)
                default:
                    // a kind this app does not know: no chip
                    break
                }
            }
        }
        return AdvancedSettingsState(
            minProviders: localState.getMinProviders(),
            maxProviders: localState.getMaxProviders(),
            minProvidersBounds: minLower...max(minLower, localState.getMinProvidersUpperBound()),
            maxProvidersBounds: maxLower...max(maxLower, localState.getMaxProvidersUpperBound()),
            residentialOnly: localState.getResidentialOnly(),
            uniqueIp: localState.getUniqueIp(),
            carrierId: localState.getCarrierId(),
            carrierName: localState.getCarrierName(),
            fixedIpBackup: localState.getFixedIpBackup(),
            excludedLocationCount: excludedLocationCount,
            chips: chips
        )
    }
}

/// The local state's advanced provider settings listener: a signal, on the
/// writer's thread, for each change made in this process and a sign-out.
/// The store's and the device manager's (the performance profile).
final class AdvancedProviderSettingsListener: NSObject, SdkAdvancedProviderSettingsChangeListenerProtocol {

    private let callback: @Sendable () -> Void

    init(callback: @escaping @Sendable () -> Void) {
        self.callback = callback
    }

    func advancedProviderSettingsChanged() {
        callback()
    }
}

/// The device's exit filter status listener: the new status, on an sdk
/// thread.
private class ExitFilterStatusChangeListener: NSObject, SdkExitFilterStatusChangeListenerProtocol {

    private let callback: @Sendable (String?) -> Void

    init(callback: @escaping @Sendable (String?) -> Void) {
        self.callback = callback
    }

    func exitFilterStatusChanged(_ exitFilterStatus: String?) {
        callback(exitFilterStatus)
    }
}

/// The speed check's listener: a signal, on every change of the rows, when a
/// test starts or completes, and when the connection comes or goes.
private class ProviderSpeedCheckListener: NSObject, SdkProviderSpeedCheckListenerProtocol {

    private let callback: @Sendable () -> Void

    init(callback: @escaping @Sendable () -> Void) {
        self.callback = callback
    }

    func providerSpeedCheckChanged() {
        callback()
    }
}

/// The carrier list's answer, on an sdk thread.
private class FindProviderCarriersCallback: SdkCallback<SdkFindProviderCarriersResult, SdkFindProviderCarriersCallbackProtocol>, SdkFindProviderCarriersCallbackProtocol {
    func result(_ result: SdkFindProviderCarriersResult?, err: Error?) {
        handleResult(result, err: err)
    }
}
