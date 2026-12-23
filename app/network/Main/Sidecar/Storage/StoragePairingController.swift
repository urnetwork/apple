//
//  StoragePairingController.swift
//  URnetwork
//
//  Storage > Paired devices over the sdk's SidecarStoragePairingViewController.
//

import Foundation
import URnetworkSdk

struct StoragePairingScreen: SidecarScreenValue {
    struct Device: SidecarRow {
        let id: String
        let version: Int64
        /// an SdkSidecarPairingGroup*
        let groupId: String
        let name: String
        let stateId: String
        /// an SdkSidecarPairingAction*
        let actionId: String
        let since: Date?
        let receivesMail: Bool
        /// its end waits for the other device
        let isEndingWaiting: Bool
    }

    /// the number both devices show
    struct Number {
        /// what an answer names
        let version: Int64
        let key: String
        let deviceName: String
        let text: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// nil until the storage says
    var canPair: Bool?
    /// an SdkSidecarPairingReason*, where it can't
    var reasonId = ""
    var isOpen = false
    var isOpening = false
    var rows = SidecarRows<Device>()
    var actingKey = ""
    var number: Number?
    /// an SdkSidecarStorageNotice*
    var noticeId = ""
    var noticeText = ""
}

final class StoragePairingController: SidecarScreenController {
    private let pairing: SdkSidecarStoragePairingViewController

    init?(_ source: SidecarSource) {
        guard let pairing = source.sidecar.openStoragePairingViewController(source.api) else { return nil }
        self.pairing = pairing
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = pairing.add(StoragePairingChanges(changed))
        return { sub?.close() }
    }

    func start() { pairing.start() }
    func stop() { pairing.stop() }
    func close() { pairing.close() }

    func read(after held: StoragePairingScreen?) -> StoragePairingScreen? {
        sidecarRead(after: held, from: StoragePairingScreen(), since: pairing.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.canPair = next.shown.body == .skeleton ? nil : snapshot.canPair
            next.reasonId = snapshot.reasonId
            next.isOpen = snapshot.open
            next.isOpening = snapshot.opening
            next.actingKey = snapshot.actingKey
            next.number = snapshot.number.map {
                .init(version: $0.version, key: $0.key, deviceName: $0.deviceName, text: $0.numberText)
            }
            next.noticeId = snapshot.noticeId
            next.noticeText = snapshot.noticeText
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map {
                    .init(
                        id: $0.key,
                        version: $0.version,
                        groupId: $0.groupId,
                        name: $0.deviceName,
                        stateId: $0.stateId,
                        actionId: $0.actionId,
                        since: sidecarDate(millis: $0.sinceMillis),
                        receivesMail: $0.receivesMail,
                        isEndingWaiting: $0.endingWaits
                    )
                }
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { pairing.refresh() }
    func loadOlder() { pairing.loadOlder() }
    func loadNewer() { pairing.loadNewer() }
    func openPairing() { pairing.openPairing() }
    func offer(_ device: StoragePairingScreen.Device) { pairing.offer(device.id) }
    func compare(_ device: StoragePairingScreen.Device) { pairing.compare(device.id) }
    func closeNumber() { pairing.closeNumber() }
    func confirm(_ number: StoragePairingScreen.Number, matches: Bool) {
        pairing.confirm(number.version, matches: matches)
    }
    func unpair(_ device: StoragePairingScreen.Device) { pairing.unpair(device.id) }
    func dismissNotice() { pairing.dismissNotice() }
}

/// The controller's listener, on an sdk thread.
private final class StoragePairingChanges: NSObject, SdkSidecarStoragePairingViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func storagePairingViewChanged() {
        changed()
    }
}
