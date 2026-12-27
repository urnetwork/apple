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
        /// a removed one whose notes and settings the person kept: they are
        /// still being saved, or they weren't kept after all
        var isKeepSaving = false
        var isNotKept = false
        /// nil where this device can't tell
        var letIn: DeviceLetIn?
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
        /// what may lose its keys with the device, of SdkSidecarRevokeEffectLose
        /// alone
        var loss: InboxKeysLoss?
    }

    /// What no device opens any more once the plan is signed.
    struct LostFiles: Equatable {
        /// what the removal names, so that it loses what the person read
        let id: String
        var projectCount: Int64 = 0
        var vaultCount: Int64 = 0
        /// of agents, programs and mail
        var otherCount: Int64 = 0
        /// what the person can do about it, an SdkSidecarRevokeLossHint*
        var hintId = ""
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
        /// files that the device brought in stop opening where the person last
        /// had it before this; nil for a device that brought none
        var keepsFrom: Date?
        var canPreview = false
        /// what the removal does to the device's app, an SdkSidecarSignOutHint*,
        /// known with the plan
        var signOutHintId = ""
        var undoneFrom: Date?
        var plan = SidecarRows<PlanRow>()
        /// how many lines each effect has, by its id
        var counts: [String: Int64] = [:]
        var signatureCount: Int64 = 0
        /// nil for a plan that loses nothing
        var lost: LostFiles?
        /// whether to keep what the device wrote last: the person says so
        /// before it can be taken away
        var asksKeep = false
        /// their answer, an SdkSidecarRevokeKeep*, "" until they gave one
        var keepId = ""
        /// when it last changed its notes or settings
        var keepAt: Date?
        /// they couldn't be read, so they can't be kept now
        var isKeepUnread = false
        var asksPresence = false
        /// it asks for one, and this device has no key to give it
        var hasNoPresence = false
        var canRevoke = false
        var refusalId = ""
        var refusalText = ""
        /// another of the person's devices can take it away where this one can't
        var canAnotherRevoke = false

        /// The storage still comes from it, and until that ended it can't go
        /// the ordinary way.
        var isStorageMoving: Bool { refusalId == SdkSidecarCodeRevokeMoving }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var rows = SidecarRows<Device>()
    var revocation: Revocation?
    /// what let this device in, nil where it can't tell
    var thisLetIn: DeviceLetIn?
    /// what came of the last one, an SdkSidecarRevokeOutcome*, and of which
    /// device
    var outcomeId = ""
    var outcomeName = ""
    /// what came of keeping its notes and settings, an SdkSidecarRevokeKept*
    var outcomeKeptId = ""
    /// the settings that weren't kept, an SdkSidecarSetting* each
    var outcomeSetAgain: [String] = []
    /// our servers refused to sign its app out
    var isOutcomeStillSignedIn = false
    /// how many things removed devices may still open
    var removedShown = KitShown.loading
    var removedCount = 0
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
            next.outcomeKeptId = snapshot.outcomeKeptId
            next.outcomeSetAgain = snapshot.outcomeSetAgain.map(sidecarStrings) ?? []
            next.isOutcomeStillSignedIn = snapshot.outcomeStillSignedIn
            next.removedShown = KitShown(snapshot.replacesRead)
            next.thisLetIn = snapshot.thisLetIn.map { DeviceLetIn($0) }
            next.removedCount = snapshot.replaces?.len() ?? 0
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
                        canRevoke: $0.canRevoke,
                        isKeepSaving: $0.keepSaving,
                        isNotKept: $0.notKept,
                        letIn: $0.letIn.map { DeviceLetIn($0) }
                    )
                }
            }
        }
    }

    static func next(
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
        next.keepsFrom = sidecarDate(millis: revocation.keepsFromMillis)
        next.canPreview = revocation.canPreview
        next.signOutHintId = revocation.signOutHintId
        next.undoneFrom = sidecarDate(millis: revocation.sinceAtMillis)
        next.counts = [
            SdkSidecarRevokeEffectVoid: revocation.voidCount,
            SdkSidecarRevokeEffectPark: revocation.parkCount,
            SdkSidecarRevokeEffectReseal: revocation.resealCount,
            SdkSidecarRevokeEffectStands: revocation.standsCount,
            SdkSidecarRevokeEffectKey: revocation.keyCount,
            SdkSidecarRevokeEffectLose: revocation.loseCount,
        ]
        next.lost = revocation.lossId.isEmpty ? nil : .init(
            id: revocation.lossId,
            projectCount: revocation.lostProjectCount,
            vaultCount: revocation.lostVaultCount,
            otherCount: revocation.lostOtherCount,
            hintId: revocation.lossHintId
        )
        next.asksKeep = revocation.asksKeep
        next.keepId = revocation.keepId
        next.keepAt = sidecarDate(millis: revocation.keepAtMillis)
        next.isKeepUnread = revocation.keepUnread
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
                    isOn: $0.on,
                    loss: $0.effectId == SdkSidecarRevokeEffectLose
                        ? .init(kindId: $0.inboxId, keysId: $0.keysId, name: $0.name) : nil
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
    /// The removal that answers an alarm, at its plan.
    func choose(alarmId: String, deviceKey: String) { devices.chooseAlarm(alarmId, deviceKey: deviceKey) }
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
    /// The person's own answer to whether the device's notes and settings are
    /// kept, never one that was chosen for them.
    func keep(_ keepId: String) { devices.setKeep(keepId) }
    /// By the plan that the person confirmed, with the files that it said it
    /// loses. The sdk refuses one that loses any other.
    func revoke(_ revocation: OtherDevicesScreen.Revocation) {
        devices.revokeLosing(revocation.version, lossId: revocation.lost?.id ?? "")
    }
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
