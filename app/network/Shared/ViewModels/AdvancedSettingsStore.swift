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

/// One provider's line in the speed check.
struct AdvancedSpeedCheckRow: Identifiable {
    let id: String
    let providerName: String
    // nil until measured
    let latencyMillis: Int?
    let speedMbps: Int?
}

@MainActor
final class AdvancedSettingsStore: ObservableObject {

    /// The settings of the followed local state; nil before its first read
    /// and without one.
    @Published private(set) var state: AdvancedSettingsState?

    /// Why the connection cannot meet the exit filters, as the device reports
    /// it (Device.GetExitFilterStatus, sdk milestone 2): "" while it can,
    /// "upgrade_required", "no_residential_supply" or "carrier_unsupported".
    /// Set from the device's listener once the sdk has it.
    @Published var exitFilterStatus: String = ""

    /// The speed check's lines and whether a test runs (sdk milestone 2): set
    /// by the sdk's speed check once it has one.
    @Published var speedCheckRows: [AdvancedSpeedCheckRow] = []
    @Published var speedCheckTesting = false

    private var localState: SdkLocalState?
    private var advancedSub: SdkSubProtocol?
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
