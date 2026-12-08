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
//  The store opens the controller when the editor appears and closes it when
//  the editor goes away (it asks the api for the carriers when it opens, so it
//  is not open while the editor is not), hops each snapshot to the main actor
//  as an AdvancedPanel, and forwards the editor's actions. It derives nothing.
//
//  The Advanced row in the drawer shows the settings that differ from their
//  defaults while the editor is closed: the local state's own summary
//  (LocalState.GetAdvancedSummary), read off the main actor on `storeQueue`
//  whenever its listener fires (a local state call takes the lock a sign-in's
//  write holds while it syncs to disk).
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
    let slow: Bool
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
    let chips: [AdvancedSummaryChip]
    // "" for any carrier
    let carrierId: String
    let carrierName: String
    let carriers: [AdvancedPanelCarrier]
    let carriersLoading: Bool
    let carriersFailed: Bool
    // nil for none
    let fixedIpBackup: SdkConnectLocation?
    let fixedIpBackupAvailable: Bool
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

    /// The Advanced row's chips, from the local state's summary.
    @Published private(set) var rowChips: [AdvancedSummaryChip] = []

    /// The panel while the editor has it open, from its first read; nil
    /// before it and while closed.
    @Published private(set) var panel: AdvancedPanel?

    // the row's local state, and its listener
    private var localState: SdkLocalState?
    private var advancedSub: SdkSubProtocol?
    // the device the panel opens on
    private var device: SdkDeviceRemote?
    // the panel's controller while the editor is open, and its listener
    private var controller: SdkAdvancedSettingsViewController?
    private var controllerSub: SdkSubProtocol?
    // the last snapshot, and the rows a remove has asked the sdk to drop,
    // out of sight until a snapshot comes without them: the list's remove
    // has drawn them gone
    private var lastPanel: AdvancedPanel?
    private var removing: Set<String> = []
    private let storeQueue = DispatchQueue(label: "network.ur.advanced-settings")

    // MARK: the Advanced row

    /// Follows the local state of the network space in use for the row: its
    /// summary, and again on every change it reports. None shows no chips.
    func follow(localState: SdkLocalState?) {
        if localState === self.localState {
            return
        }
        advancedSub?.close()
        advancedSub = nil
        self.localState = localState
        rowChips = []
        guard let localState else {
            return
        }
        advancedSub = localState.add(AdvancedProviderSettingsListener { [weak self] in
            DispatchQueue.main.async {
                self?.reloadRow()
            }
        })
        reloadRow()
    }

    private func reloadRow() {
        guard let localState else {
            return
        }
        storeQueue.async { [weak self] in
            let chips = Self.chips(localState.getAdvancedSummary())
            DispatchQueue.main.async {
                guard let self, localState === self.localState else {
                    return
                }
                self.rowChips = chips
            }
        }
    }

    // MARK: the panel

    /// The device the panel opens on. A new device (a sign-in, a bring-up)
    /// closes the panel of the one before.
    func follow(device: SdkDeviceRemote?) {
        if device === self.device {
            return
        }
        closePanel()
        self.device = device
    }

    /// Opens the panel for the editor: the sdk's controller, its snapshot,
    /// and every change it reports. Without a device there is none.
    func openPanel() {
        guard controller == nil, let device, let controller = device.openAdvancedSettingsViewController() else {
            return
        }
        self.controller = controller
        controllerSub = controller.add(AdvancedSettingsChangeListener { [weak self] snapshot in
            // read on the controller's goroutine, shown on the main actor
            let panel = snapshot.flatMap { Self.panel(of: $0) }
            DispatchQueue.main.async {
                self?.show(panel, from: controller)
            }
        })
        show(controller.getSnapshot().flatMap { Self.panel(of: $0) }, from: controller)
    }

    /// Closes the panel, when the editor goes away, through the device that
    /// opened it.
    func closePanel() {
        controllerSub?.close()
        controllerSub = nil
        if let controller {
            if let device {
                device.close(controller)
            } else {
                controller.close()
            }
        }
        controller = nil
        lastPanel = nil
        panel = nil
        removing = []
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

    /// "" with "" is any carrier.
    func setCarrier(id: String, name: String) {
        controller?.setCarrier(id, carrierName: name)
    }

    func reloadCarriers() {
        controller?.reloadCarriers()
    }

    /// nil for none.
    func setFixedIpBackup(_ location: SdkConnectLocation?) {
        controller?.setFixedIpBackup(location)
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
                    slow: row.slow,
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
            chips: chips(snapshot.chips),
            carrierId: snapshot.carrierId,
            carrierName: snapshot.carrierName,
            carriers: carriers,
            carriersLoading: snapshot.carriersLoading,
            carriersFailed: snapshot.carriersFailed,
            fixedIpBackup: snapshot.fixedIpBackup,
            fixedIpBackupAvailable: snapshot.fixedIpBackupAvailable,
            exitFilterStatus: snapshot.exitFilterStatus,
            speedConnected: snapshot.speedConnected,
            speedRunning: snapshot.speedRunning,
            speedHasSlowProviders: snapshot.speedHasSlowProviders,
            speedButton: snapshot.speedButton,
            speedRows: rows
        )
    }

    /// The summary's chips, in its order; a kind this app does not know has
    /// no chip.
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
            default:
                break
            }
        }
        return chips
    }
}

/// The local state's advanced provider settings listener: a signal, on the
/// writer's thread, for each change made in this process and a sign-out.
/// The row's and the device manager's (the performance profile).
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
