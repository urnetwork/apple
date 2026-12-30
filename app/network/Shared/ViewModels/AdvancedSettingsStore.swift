//
//  AdvancedSettingsStore.swift
//  URnetwork
//
//  The connect drawer's Advanced row and its editor (owner, 2026-12-07). The
//  editor draws the sdk's Advanced panel, one view controller
//  (AdvancedSettingsViewController, advanced_settings_view_controller.go;
//  connect CODESTYLE, "SDK": each complex screen has one sdk view controller,
//  and the apps only draw it). The controller holds every rule of the panel:
//  the advanced provider settings with their steppers' bounds, the carriers
//  where the connection would draw (it asks for them itself), Fixed IP's
//  backup and whether it applies, the exit filter status, and the speed check
//  with each row's indicator and tone and the button's state. It publishes
//  one snapshot on every change, and runs every action on its own goroutine,
//  in order, so an action returns at once.
//
//  The store has the device's controller open while the window shows (macOS)
//  or the app is in front (iOS), for the drawer's Advanced row and its editor
//  alike, as the device stores have theirs (DeviceStores): NetworkApp sets it
//  up with them, and suspends it when they reset, so the controller, which
//  follows the connected providers and the device's other sources, does no
//  work while nobody looks. The panel stays drawn through a suspend, so a
//  show draws the row as it was until the new controller's first snapshot
//  replaces it; a sign-out resets it. The controller asks the api for
//  nothing until the carrier picker wants the carriers (SetCarriersWanted),
//  and its first snapshot, read as it opens, already carries the settings,
//  their bounds and the row's chips. The store hops each snapshot to the
//  main actor as an AdvancedPanel and forwards the actions. It derives
//  nothing: which rows pick, and why one is greyed, are the snapshot's too.
//
//  The controller opens and closes on the store's device work queue, never on
//  the main actor: the open reads the local state, whose lock a sign-in's
//  write holds while it syncs to disk, and the close takes the device's state
//  lock, which a connect command holds through its rpc (DeviceStores).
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
    case nearbyLocationsOff
    case postQuantumOff
}

/// One carrier of the panel's Carrier list (AdvancedCarrier).
struct AdvancedPanelCarrier: Identifiable, Equatable {
    // opaque: SetCarrier saves it as it is
    let id: String
    let name: String
    let providerCount: Int
    // the carrier chosen
    let selected: Bool
}

/// One speed check row of the panel (AdvancedSpeedRow), as the sdk made it
/// to draw: where it is, its values once measured, and what to draw.
struct AdvancedPanelSpeedRow: Identifiable, Equatable {
    // the provider's client id: what its remove names
    let id: String
    // its city, region and country, those it has; empty when unknown
    let place: String
    // a ProviderSpeedState* value
    let state: String
    let latencyMillis: Int?
    let speedMbps: Int?
    // the test could measure no more: the provider may be faster
    let speedAtLeast: Bool
    let slow: Bool
    // too old to answer the speed test: "Speed test not supported" in place
    // of its speed
    let legacy: Bool
    // whether a remove applies to it
    let removable: Bool
    // a ProviderSpeedIndicator* value, the ring's progress, and a
    // ProviderSpeedTone* value
    let indicator: String
    let indicatorProgress: Double
    let tone: String
}

/// The Advanced panel, as the sdk's snapshot has it (AdvancedSettingsSnapshot).
struct AdvancedPanel {
    let minProviders: Int
    let minProvidersLowerBound: Int
    let minProvidersUpperBound: Int
    let maxProviders: Int
    let maxProvidersLowerBound: Int
    let maxProvidersUpperBound: Int
    let residentialOnly: Bool
    let uniqueIp: Bool
    // Unique IP's New address: whether it can be pressed, and the note under
    // it, an AdvancedNewAddressNote* value
    let newAddressEnabled: Bool
    let newAddressNote: String
    let chips: [AdvancedSummaryChip]
    // "" for any carrier
    let carrierId: String
    let carrierName: String
    let carriers: [AdvancedPanelCarrier]
    let carriersLoading: Bool
    let carriersFailed: Bool
    // whether the carrier row picks, and why not: an AdvancedRowReason* value
    let carrierEnabled: Bool
    let carrierReason: String
    // nil for none
    let fixedIpBackup: SdkConnectLocation?
    // whether the backup row picks, and why not: an AdvancedRowReason* value
    let fixedIpBackupEnabled: Bool
    let fixedIpBackupReason: String
    // whether the connection may use a provider in the same region or country
    // while the chosen place has none available
    let useNearbyLocations: Bool
    // and whether its row shows
    let postQuantumEncryption: Bool
    let postQuantumEncryptionAvailable: Bool
    // an ExitFilterStatus* value
    let exitFilterStatus: String
    let speedConnected: Bool
    let speedRunning: Bool
    let speedHasSlowProviders: Bool
    // a ProviderSpeedButton* value
    let speedButton: String
    var speedRows: [AdvancedPanelSpeedRow]

    /// The excluded locations the summary counts: its chip's, else none.
    var excludedLocationCount: Int {
        for chip in chips {
            if case .excludedLocations(let count) = chip {
                return count
            }
        }
        return 0
    }
}

@MainActor
final class AdvancedSettingsStore: ObservableObject {

    /// The device's panel, the row's and the editor's: from the setup's
    /// first snapshot, through a suspend, until a reset; nil without one.
    @Published private(set) var panel: AdvancedPanel?

    // the device the panel is drawn for, set up or suspended
    private var device: SdkDeviceRemote?
    // the panel's controller while set up, and its listener
    private var controller: SdkAdvancedSettingsViewController?
    private var controllerSub: SdkSubProtocol?
    // each setup, suspend and reset retires the opens and reports before it
    private var generation = 0
    // whether the carrier picker shows: a controller opened since asks for
    // the carriers too, across a suspend
    private var carriersWanted = false
    private let deviceWorkQueue: DispatchQueue
    // the last snapshot, and the rows a remove has asked the sdk to drop,
    // out of sight until a snapshot comes without them: the list's remove
    // has drawn them gone
    private var lastPanel: AdvancedPanel?
    private var removing: Set<String> = []

    init(deviceWorkQueue: DispatchQueue = newDeviceWorkQueue()) {
        self.deviceWorkQueue = deviceWorkQueue
    }

    // MARK: the panel

    /// Opens the device's panel, as the device stores set up (the window
    /// shown, the app in front): its controller opens on the device work
    /// queue. The panel drawn for the device through a suspend stays until the
    /// first snapshot replaces it; another device's goes at once.
    func setup(_ device: SdkDeviceRemote) {
        suspend()
        if device !== self.device {
            reset()
        }
        self.device = device
        let generation = self.generation
        let deviceWorkQueue = self.deviceWorkQueue
        let work = AdvancedSettingsOpenWork(device: device)
        readOnDeviceWorkQueue(deviceWorkQueue, work.run) { [weak self] controller in
            guard let controller else {
                return
            }
            guard let self, self.generation == generation else {
                // suspended, reset or set up again while it opened
                closeAdvancedSettingsViewController(controller, device: device, on: deviceWorkQueue)
                return
            }
            self.adopt(controller)
        }
    }

    /// Closes the panel's controller, as the device stores reset (the window
    /// hidden, the app in the background, another device): it follows nothing
    /// while nobody looks. The panel stays drawn for the next setup on the
    /// device. The controller closes through the device that opened it, on
    /// the device work queue; its own listener closes at once.
    func suspend() {
        generation += 1
        controllerSub?.close()
        controllerSub = nil
        if let controller {
            closeAdvancedSettingsViewController(controller, device: device, on: deviceWorkQueue)
        }
        controller = nil
    }

    /// Closes the panel and forgets it: signed out, or another device.
    func reset() {
        suspend()
        device = nil
        lastPanel = nil
        panel = nil
        removing = []
    }

    /// Listens to the opened controller and shows its snapshot: the first,
    /// loaded as it opened, then every change it reports.
    private func adopt(_ controller: SdkAdvancedSettingsViewController) {
        self.controller = controller
        controllerSub = controller.add(AdvancedSettingsChangeListener { [weak self] snapshot in
            // read on the controller's goroutine, shown on the main actor
            let panel = snapshot.flatMap { Self.panel(of: $0) }
            DispatchQueue.main.async {
                self?.show(panel, from: controller)
            }
        })
        if carriersWanted {
            // the picker shows since before this controller
            controller.setCarriersWanted(true)
        }
        show(controller.getSnapshot().flatMap { Self.panel(of: $0) }, from: controller)
    }

    private func show(_ panel: AdvancedPanel?, from controller: SdkAdvancedSettingsViewController) {
        guard controller === self.controller else {
            return
        }
        lastPanel = panel
        guard var shown = panel else {
            self.panel = nil
            return
        }
        // a removed row stays out of sight until the sdk drops it
        removing = removing.filter { id in shown.speedRows.contains { $0.id == id } }
        shown.speedRows = shown.speedRows.filter { !removing.contains($0.id) }
        self.panel = shown
    }

    // MARK: the panel's actions (each returns at once; the snapshot follows)

    func stepMinProviders(_ step: Int) {
        controller?.stepMinProviders(step)
    }

    func stepMaxProviders(_ step: Int) {
        controller?.stepMaxProviders(step)
    }

    func setResidentialOnly(_ residentialOnly: Bool) {
        controller?.setResidentialOnly(residentialOnly)
    }

    func setUniqueIp(_ uniqueIp: Bool) {
        controller?.setUniqueIp(uniqueIp)
    }

    /// Another exit for this device while Unique IP is on.
    func requestNewAddress() {
        controller?.requestNewAddress()
    }

    /// "" with "" is any carrier.
    func setCarrier(id: String, name: String) {
        controller?.setCarrier(id, carrierName: name)
    }

    /// Whether the carrier picker shows: the panel asks for the carriers
    /// only while it does.
    func setCarriersWanted(_ wanted: Bool) {
        carriersWanted = wanted
        controller?.setCarriersWanted(wanted)
    }

    func reloadCarriers() {
        controller?.reloadCarriers()
    }

    /// nil for none.
    func setFixedIpBackup(_ location: SdkConnectLocation?) {
        controller?.setFixedIpBackup(location)
    }

    func setUseNearbyLocations(_ useNearbyLocations: Bool) {
        controller?.setUseNearbyLocations(useNearbyLocations)
    }

    func setPostQuantumEncryption(_ postQuantumEncryption: Bool) {
        controller?.setPostQuantumEncryption(postQuantumEncryption)
    }

    func resetToDefaults() {
        controller?.resetToDefaults()
    }

    func testConnectedProviders() {
        controller?.testConnectedProviders()
    }

    func stopTest() {
        controller?.stopTest()
    }

    func removeSlowProviders() {
        controller?.removeSlowProviders()
    }

    /// A row's remove: the sdk removes the provider from the connection and
    /// drops its row at once.
    func removeProvider(_ row: AdvancedPanelSpeedRow) {
        guard let controller else {
            return
        }
        removing.insert(row.id)
        show(lastPanel, from: controller)
        controller.removeProvider(row.id)
    }

    // MARK: reading the sdk's values

    nonisolated private static func panel(of snapshot: SdkAdvancedSettingsSnapshot) -> AdvancedPanel? {
        guard snapshot.loaded else {
            return nil
        }
        var carriers: [AdvancedPanelCarrier] = []
        if let list = snapshot.carriers {
            for i in 0..<list.len() {
                guard let carrier = list.get(i) else {
                    continue
                }
                carriers.append(AdvancedPanelCarrier(
                    id: carrier.carrierId,
                    name: carrier.name,
                    providerCount: carrier.providerCount,
                    selected: carrier.selected
                ))
            }
        }
        var rows: [AdvancedPanelSpeedRow] = []
        if let list = snapshot.speedRows {
            for i in 0..<list.len() {
                // a row without a provider could be neither named nor removed
                guard let row = list.get(i), let clientId = row.clientId?.idStr else {
                    continue
                }
                rows.append(AdvancedPanelSpeedRow(
                    id: clientId,
                    place: row.place,
                    state: row.state,
                    latencyMillis: row.hasLatency ? row.latencyMillis : nil,
                    speedMbps: row.hasSpeed ? row.speedMbps : nil,
                    speedAtLeast: row.speedAtLeast,
                    slow: row.slow,
                    legacy: row.legacy,
                    removable: row.removable,
                    indicator: row.indicator,
                    indicatorProgress: row.indicatorProgress,
                    tone: row.tone
                ))
            }
        }
        return AdvancedPanel(
            minProviders: snapshot.minProviders,
            minProvidersLowerBound: snapshot.minProvidersLowerBound,
            minProvidersUpperBound: snapshot.minProvidersUpperBound,
            maxProviders: snapshot.maxProviders,
            maxProvidersLowerBound: snapshot.maxProvidersLowerBound,
            maxProvidersUpperBound: snapshot.maxProvidersUpperBound,
            residentialOnly: snapshot.residentialOnly,
            uniqueIp: snapshot.uniqueIp,
            newAddressEnabled: snapshot.newAddressEnabled,
            newAddressNote: snapshot.newAddressNote,
            chips: chips(snapshot.chips),
            carrierId: snapshot.carrierId,
            carrierName: snapshot.carrierName,
            carriers: carriers,
            carriersLoading: snapshot.carriersLoading,
            carriersFailed: snapshot.carriersFailed,
            carrierEnabled: snapshot.carrierEnabled,
            carrierReason: snapshot.carrierReason,
            fixedIpBackup: snapshot.fixedIpBackup,
            fixedIpBackupEnabled: snapshot.fixedIpBackupEnabled,
            fixedIpBackupReason: snapshot.fixedIpBackupReason,
            useNearbyLocations: snapshot.useNearbyLocations,
            postQuantumEncryption: snapshot.postQuantumEncryption,
            postQuantumEncryptionAvailable: snapshot.postQuantumEncryptionAvailable,
            exitFilterStatus: snapshot.exitFilterStatus,
            speedConnected: snapshot.speedConnected,
            speedRunning: snapshot.speedRunning,
            speedHasSlowProviders: snapshot.speedHasSlowProviders,
            speedButton: snapshot.speedButton,
            speedRows: rows
        )
    }

    /// The summary's chips, in the panel's order; a kind this app does not
    /// know has no chip.
    nonisolated private static func chips(_ summary: SdkAdvancedSummaryItemList?) -> [AdvancedSummaryChip] {
        var chips: [AdvancedSummaryChip] = []
        guard let summary else {
            return chips
        }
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
                chips.append(.excludedLocations(count: item.count))
            case SdkAdvancedSummaryKindFixedIpBackup:
                chips.append(.fixedIpBackup)
            case SdkAdvancedSummaryKindNearbyLocationsOff:
                chips.append(.nearbyLocationsOff)
            case SdkAdvancedSummaryKindPostQuantumOff:
                chips.append(.postQuantumOff)
            default:
                break
            }
        }
        return chips
    }
}

/// The open, handed to the device work queue. Unchecked, as DeviceReadWork:
/// the device is a gomobile proxy that may be called from any thread.
private struct AdvancedSettingsOpenWork: @unchecked Sendable {
    let device: SdkDeviceRemote

    func run() -> SdkAdvancedSettingsViewController? {
        device.openAdvancedSettingsViewController()
    }
}

/// Closes `controller` on `queue`, through the device that opened it, as
/// DnsLookupsStore closes its controller.
private func closeAdvancedSettingsViewController(
    _ controller: SdkAdvancedSettingsViewController,
    device: SdkDeviceRemote?,
    on queue: DispatchQueue
) {
    closeOnDeviceWorkQueue(queue, []) {
        if let device {
            device.close(controller)
        } else {
            controller.close()
        }
    }
}

/// The local state's advanced provider settings listener: a signal, on the
/// writer's thread, for each change made in this process and a sign-out.
/// The device manager's (the performance profile).
final class AdvancedProviderSettingsListener: NSObject, SdkAdvancedProviderSettingsChangeListenerProtocol {

    private let callback: @Sendable () -> Void

    init(callback: @escaping @Sendable () -> Void) {
        self.callback = callback
    }

    func advancedProviderSettingsChanged() {
        callback()
    }
}

/// The panel's listener: each change of its snapshot, with the snapshot, on
/// one of the controller's goroutines.
private class AdvancedSettingsChangeListener: NSObject, SdkAdvancedSettingsListenerProtocol {

    private let callback: @Sendable (SdkAdvancedSettingsSnapshot?) -> Void

    init(callback: @escaping @Sendable (SdkAdvancedSettingsSnapshot?) -> Void) {
        self.callback = callback
    }

    func advancedSettingsChanged(_ snapshot: SdkAdvancedSettingsSnapshot?) {
        callback(snapshot)
    }
}
