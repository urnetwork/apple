//
//  OtherDevicesController.swift
//  URnetwork
//
//  Settings > Other devices over the sdk's SidecarOtherDevicesViewController.
//

import Foundation
import URnetworkSdk

struct OtherDevicesScreen: SidecarScreenValue {
    struct Device: SidecarRow {
        let id: String
        let version: Int64
        let name: String
        /// an SdkSidecarDevice*
        let stateId: String
        /// the day it was added; when it was last used is not known
        let addedAt: Date?
        /// it can be taken away, or be reported as lost or stolen after it was
        let canRevoke: Bool
    }

    /// a line of the plan: what goes, stays or changes with the device
    struct PlanRow: SidecarRow {
        let id: String
        let version: Int64
        /// an SdkSidecarRevokeEffect*
        let effectId: String
        let kindId: String
        let name: String
        let idText: String
        let canChoose: Bool
        let isOn: Bool
    }

    /// the device being taken away, from the question to done
    struct Revocation {
        /// what Revoke names, so that it is of the plan the person read
        var version: Int64 = 0
        var deviceKey = ""
        var deviceName = ""
        /// an SdkSidecarRevokeStep*
        var stepId = ""
        /// it already went the ordinary way: this reports it as lost or stolen
        var isRemoved = false
        /// the person's answer, an SdkSidecarRevokeLost or Compromise, "" until
        /// they gave one
        var reasonId = ""
        var heldAt: Date?
        var canPreview = false
        var undoneFrom: Date?
        var plan = SidecarRows<PlanRow>()
        /// how many lines each effect has, by its id
        var counts: [String: Int64] = [:]
        var signatureCount: Int64 = 0
        var asksPresence = false
        /// it asks for one, and this device has no key to give it
        var hasNoPresence = false
        var canRevoke = false
        var refusalId = ""
        var refusalText = ""
        /// another of the person's devices can take it away where this one can't
        var canAnotherRevoke = false

        /// The core's code for a device that the storage still comes from,
        /// which the sdk passes on without a name of its own.
        static let storageMovingId = "REVOKE_MOVING"

        /// It can't go the ordinary way before that ended.
        var isStorageMoving: Bool { refusalId == Self.storageMovingId }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var rows = SidecarRows<Device>()
    var revocation: Revocation?
    /// what came of the last one, an SdkSidecarRevokeOutcome*, and of which
    /// device
    var outcomeId = ""
    var outcomeName = ""
}

final class OtherDevicesController: SidecarScreenController {
    private let devices: SdkSidecarOtherDevicesViewController

    init?(_ source: SidecarSource) {
        guard let devices = source.sidecar.openOtherDevicesViewController(source.api) else { return nil }
        self.devices = devices
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = devices.add(OtherDevicesChanges(changed))
        return { sub?.close() }
    }

    func start() { devices.start() }
    func stop() { devices.stop() }
    func close() { devices.close() }

    func read(after held: OtherDevicesScreen?) -> OtherDevicesScreen? {
        sidecarRead(after: held, from: OtherDevicesScreen(), since: devices.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.outcomeId = snapshot.outcomeId
            next.outcomeName = snapshot.outcomeName
            if let revocation = snapshot.revocation {
                guard let applied = Self.next(next.revocation, revocation) else { return false }
                next.revocation = applied
            } else {
                next.revocation = nil
            }
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map {
                    .init(
                        id: $0.key,
                        version: $0.version,
                        name: $0.name,
                        stateId: $0.stateId,
                        addedAt: sidecarDate(millis: $0.admittedAtMillis),
                        canRevoke: $0.canRevoke
                    )
                }
            }
        }
    }

    private static func next(
        _ held: OtherDevicesScreen.Revocation?, _ revocation: SdkSidecarDeviceRevocation
    ) -> OtherDevicesScreen.Revocation? {
        var next = held ?? OtherDevicesScreen.Revocation()
        next.version = revocation.version
        next.deviceKey = revocation.deviceKey
        next.deviceName = revocation.deviceName
        next.stepId = revocation.stepId
        next.isRemoved = revocation.removed
        next.reasonId = revocation.reasonId
        next.heldAt = sidecarDate(millis: revocation.heldAtMillis)
        next.canPreview = revocation.canPreview
        next.undoneFrom = sidecarDate(millis: revocation.sinceAtMillis)
        next.counts = [
            SdkSidecarRevokeEffectVoid: revocation.voidCount,
            SdkSidecarRevokeEffectPark: revocation.parkCount,
            SdkSidecarRevokeEffectReseal: revocation.resealCount,
            SdkSidecarRevokeEffectStands: revocation.standsCount,
            SdkSidecarRevokeEffectKey: revocation.keyCount,
        ]
        next.signatureCount = revocation.signatureCount
        next.asksPresence = revocation.asksPresence
        next.hasNoPresence = revocation.noPresence
        next.canRevoke = revocation.canRevoke
        next.refusalId = revocation.refusalId
        next.refusalText = revocation.refusalText
        next.canAnotherRevoke = revocation.anotherCanRevoke
        let fits = next.plan.apply(revocation.list) { index in
            revocation.rows?.get(index).map {
                .init(
                    id: $0.key,
                    version: $0.version,
                    effectId: $0.effectId,
                    kindId: $0.kindId,
                    name: $0.name,
                    idText: $0.idText,
                    canChoose: $0.canChoose,
                    isOn: $0.on
                )
            }
        }
        return fits ? next : nil
    }

    // MARK: what the person does. Each returns at once

    func refresh() { devices.refresh() }
    func loadOlder() { devices.loadOlder() }
    func loadNewer() { devices.loadNewer() }
    func choose(_ device: OtherDevicesScreen.Device) { devices.choose(device.id) }
    /// The person's own answer, never one that was chosen for them.
    func answer(_ reasonId: String) { devices.answer(reasonId) }
    /// From a refusal: back at the question, which then asks since when.
    func answerLostOrStolen() {
        devices.back()
        devices.answer(SdkSidecarRevokeCompromise)
    }
    func setHeldAt(_ heldAt: Date) { devices.setHeldAt(Int64(heldAt.timeIntervalSince1970 * 1000)) }
    func preview() { devices.preview(0) }
    func previewAgain() { devices.previewAgain() }
    func setKey(_ row: OtherDevicesScreen.PlanRow, isOn: Bool) { devices.setKeyOn(row.id, on: isOn) }
    func loadMorePlan() { devices.loadMorePlan() }
    func loadPlanBefore() { devices.loadPlanBefore() }
    func back() { devices.back() }
    func revoke(_ revocation: OtherDevicesScreen.Revocation) { devices.revoke(revocation.version) }
}

/// The controller's listener, on an sdk thread.
private final class OtherDevicesChanges: NSObject, SdkSidecarOtherDevicesViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func otherDevicesViewChanged() {
        changed()
    }
}
