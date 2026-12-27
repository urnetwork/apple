//
//  WaitingDevicesController.swift
//  URnetwork
//
//  Other devices, "Waiting for approval": devices that were set up and that the
//  network's log doesn't name (sidecar_waiting_devices_view_controller.go).
//

import Foundation
import URnetworkSdk

struct WaitingDevicesScreen: SidecarScreenValue {
    struct Device: Identifiable {
        let id: String
        /// "" for one with no name
        let name: String
        let addedAt: Date?
        let isBrowser: Bool
    }

    var version: Int64 = 0
    var rows: [Device] = []
    /// the row whose request is being opened, "" for none
    var openingId = ""
    /// the request to show, and its device's key, "" for none
    var approvalId = ""
    var approvalKey = ""
    /// why the last press led nowhere, an SdkSidecarWaitingDevice*, "" for
    /// none, and the name of that device
    var errorId = ""
    var errorName = ""

    var isShown: Bool { !rows.isEmpty || !errorId.isEmpty }
}

final class WaitingDevicesController: SidecarScreenController {
    private let devices: SdkSidecarWaitingDevicesViewController

    init?(_ source: SidecarSource) {
        guard let devices = source.sidecar.openWaitingDevicesViewController(source.api) else { return nil }
        self.devices = devices
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = devices.add(WaitingDevicesChanges(changed))
        return { sub?.close() }
    }

    func start() { devices.start() }
    func stop() { devices.stop() }
    func close() { devices.close() }

    func read(after held: WaitingDevicesScreen?) -> WaitingDevicesScreen? {
        guard let snapshot = devices.getSnapshot() else { return nil }
        return WaitingDevicesScreen(
            version: snapshot.version,
            rows: sidecarValues(snapshot.rows?.len(), { snapshot.rows?.get($0) }) {
                .init(
                    id: $0.key, name: $0.name, addedAt: sidecarDate(millis: $0.createdAtMillis), isBrowser: $0.browser
                )
            },
            openingId: snapshot.openingKey,
            approvalId: snapshot.approvalId,
            approvalKey: snapshot.approvalKey,
            errorId: snapshot.errorId,
            errorName: snapshot.errorName
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { devices.refresh() }
    func open(_ device: WaitingDevicesScreen.Device) { devices.open(device.id) }
    /// The request's page is on its way to the screen.
    func shown() { devices.shown() }
}

/// The controller's listener, on an sdk thread.
private final class WaitingDevicesChanges: NSObject, SdkSidecarWaitingDevicesViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func waitingDevicesChanged() {
        changed()
    }
}
