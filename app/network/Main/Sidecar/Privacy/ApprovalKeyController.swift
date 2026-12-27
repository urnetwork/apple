//
//  ApprovalKeyController.swift
//  URnetwork
//
//  This device's approval key over the sdk's SidecarPresenceKeyViewController,
//  which makes, registers and removes it.
//

import Foundation
import URnetworkSdk

struct ApprovalKeyScreen: SidecarScreenValue {
    /// one of the person's keys on another of their devices
    struct Other: Identifiable {
        let id: String
        let deviceName: String
        let expiresAt: Date?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarPresenceKey*, "" until it is known
    var stateId = ""
    var expiresAt: Date?
    var canAdd = false
    var canRemove = false
    /// this is the person's only device and they have no recovery code: they
    /// are asked for one before the first key
    var asksRecoveryCode = false
    var others: [Other] = []
    /// the change that is out, an SdkSidecarPresenceAct*, and the key on
    /// another device it is of
    var changingId = ""
    var changingKey = ""
    /// an SdkSidecarPresenceKeyOutcome*, and why a check did not pass
    var outcomeId = ""
    var outcomePresenceId = ""
}

final class ApprovalKeyController: SidecarScreenController {
    private let key: SdkSidecarPresenceKeyViewController

    init?(_ source: SidecarSource) {
        guard let key = source.sidecar.openPresenceKeyViewController(source.api) else { return nil }
        self.key = key
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = key.add(ApprovalKeyChanges(changed))
        return { sub?.close() }
    }

    func start() { key.start() }
    func stop() { key.stop() }
    func close() { key.close() }

    func read(after held: ApprovalKeyScreen?) -> ApprovalKeyScreen? {
        guard let snapshot = key.getSnapshot() else { return nil }
        return ApprovalKeyScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            stateId: snapshot.stateId,
            expiresAt: sidecarDate(millis: snapshot.expiresAtMillis),
            canAdd: snapshot.canAdd,
            canRemove: snapshot.canRemove,
            asksRecoveryCode: snapshot.asksRecoveryCode,
            others: sidecarValues(snapshot.others?.len(), { snapshot.others?.get($0) }) {
                .init(id: $0.key, deviceName: $0.deviceName, expiresAt: sidecarDate(millis: $0.expiresAtMillis))
            },
            changingId: snapshot.changingId,
            changingKey: snapshot.changingKey,
            outcomeId: snapshot.outcomeId,
            outcomePresenceId: snapshot.outcomePresenceId
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { key.refresh() }

    /// The device then asks for the person itself.
    func add() { key.add() }

    /// The same for a person who was asked for a recovery code and goes on
    /// without one.
    func addWithoutRecoveryCode() { key.addWithoutRecoveryCode() }

    /// `other` is nil for this device's own key.
    func remove(_ other: ApprovalKeyScreen.Other?) { key.remove(other?.id ?? "") }
}

/// The controller's listener, on an sdk thread.
private final class ApprovalKeyChanges: NSObject, SdkSidecarPresenceKeyViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func presenceKeyViewChanged() {
        changed()
    }
}
