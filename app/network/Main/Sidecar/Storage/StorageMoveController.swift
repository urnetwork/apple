//
//  StorageMoveController.swift
//  URnetwork
//
//  Moving storage over the sdk's SidecarStorageMoveViewController.
//

import Foundation
import URnetworkSdk

struct StorageMoveScreen: SidecarScreenValue {
    /// a store as a move names it
    struct Place: Identifiable {
        let id: String
        /// an SdkSidecarStorageStore*
        let storeId: String
        let name: String
    }

    /// one of the moves that stand
    struct Choice: Identifiable {
        let id: String
        let from: Place
        let to: Place?
        let byteCount: Int64
    }

    /// the move that is shown
    struct Move {
        /// A repo that can't be kept without the device that brought it.
        struct Left: Identifiable, Hashable {
            let id: String
            /// "" where this device doesn't know it
            let name: String
            /// only that device can read it; else its copy isn't whole, or it is
            /// someone else's
            let isKeyless: Bool
        }

        /// A device that may still have the keys of what the lost one brought.
        struct TurnOn: Identifiable, Hashable {
            let id: String
            /// "" where nobody here knows it
            let name: String
            let isPhone: Bool
            /// nil for not known
            let heardAt: Date?
        }

        let key: String
        /// an SdkSidecarStorageMoveStep*
        let stepId: String
        let from: Place
        let to: Place?
        let places: [Place]
        /// what a yes names
        let planVersion: Int64
        let byteCount: Int64
        /// nil when not known
        let roomByteCount: Int64?
        let hasNoRoom: Bool
        let remainingMillis: Int64
        let movedByteCount: Int64
        let nowRepoName: String
        let isNowFreeing: Bool
        let readmitCount: Int64
        /// the device that does the moving, "" for this one, and whether it is
        /// away
        let doneByName: String
        let isWaiting: Bool
        /// that device is a phone, which moves only while its app is open
        var isDoneByPhone = false
        /// when our servers last heard from it, nil for not known
        var heardAt: Date?
        /// what a move that runs waits for, an SdkSidecarStorageMoveWaitsFor*
        var waitsForId = ""
        var canUseMobileData = false
        /// this app does the moving, which stops when it closes
        var keepsOpen = false
        /// why nothing can be moved, an SdkSidecarStorageMoveBlocked*, and the
        /// device that it is about
        var blockedId = ""
        var blockedName = ""
        /// the room that is missing on this device, 0 for not known
        var needByteCount: Int64 = 0
        /// what the storage is offered a place in, an SdkSidecarStorageMovePlan*
        var planId = ""
        /// another admin has to approve it too
        var needsSecond = false
        /// each device that brings a storage in, this one first, and at the
        /// offer each that gets full access
        var devices: [Device] = []
        /// the session or the removed device that it waits for, and how many
        /// sessions there are
        var waitsForName = ""
        var waitsForCount: Int64 = 0
        /// while it waits, the repo whose changes on this device wait too, ""
        /// for none
        var closedName = ""
        /// an SdkSidecarStorageMovePhase*
        var phaseId = ""
        /// what can't be restored once this device has changed over, and what
        /// the person connects again after it
        var trashNames: [String] = []
        var reconnectNames: [String] = []
        /// those of them that can't deliver into this device's folders until
        /// then
        var depositingNames: [String] = []
        /// who can read this device's folders once they are there, by the
        /// network's rules
        var readerNames: [String] = []
        /// what the lost device brought that can't be kept, which the next yes
        /// gives up too
        var left: [Left] = []
        /// the devices that have to be on for a while, or be removed, before
        /// anything is given up. No yes helps before that
        var turnOn: [TurnOn] = []
        /// what stays on the device because it couldn't be read or compared
        var keptByteCount: Int64 = 0
        /// what the plan keeps without credit, what the storage above it costs
        /// a month from the person's credit, and how much credit is missing; 0
        /// for not known
        var includedByteCount: Int64 = 0
        var monthNanoUsd: Int64 = 0
        var needNanoUsd: Int64 = 0
        /// the reason for a message to Support, "" while the person or time can
        /// help it
        var supportId = ""
        /// without the device that is lost, changes to the network could be
        /// missing too
        var hasLostChanges = false
        let graceEndsAt: Date?
        let canStart: Bool
        let canPause: Bool
        let canResume: Bool
        /// why this device can't do it, an SdkSidecarStorageMoveNotHere*, ""
        /// where it can
        let notHereId: String
        /// why there is a move, such as upgrade
        var reasonId = ""
        var errorId = ""
        let errorText: String

        /// One device's part of a move to a plan's storage.
        struct Device: Identifiable {
            let id: String
            /// "" for this one
            let name: String
            let isThisDevice: Bool
            /// an SdkSidecarStorageMoveDevice*
            let stateId: String
            /// an SdkSidecarStorageMoveWaitsFor*
            let waitsForId: String
            let byteCount: Int64
            let movedByteCount: Int64
            /// the yes gives it full access, and when it was paired
            let isLetIn: Bool
            let pairedAt: Date?
        }

        /// It goes to our servers for a plan, and not from one device to
        /// another.
        var isToPlan: Bool { reasonId == "upgrade" }

        /// Another device does it, or this one can't.
        var isElsewhere: Bool { !notHereId.isEmpty }

        /// The device that does the moving doesn't answer.
        var isAway: Bool {
            isWaiting || waitsForId == SdkSidecarStorageMoveWaitsForDevice || stepId == SdkSidecarStorageMoveStepLost
        }

        /// The app has to stay in front for it to go on. While it waits for
        /// something the screen may go off.
        var needsScreen: Bool {
            keepsOpen && waitsForId.isEmpty
                && [SdkSidecarStorageMoveStepAccount, SdkSidecarStorageMoveStepMoving].contains(stepId)
        }
    }

    /// a repo that meets one of the destination's
    struct Clash {
        /// what an answer names
        let version: Int64
        let number: Int64
        let count: Int64
        let repoName: String
        let kindId: String
        let reasonId: String
        let byteCount: Int64
        let choiceIds: [String]
        let keepBothName: String
    }

    struct Repo: SidecarRow {
        let id: String
        let version: Int64
        let name: String
        let kindId: String
        /// an SdkSidecarStorageMoveRepo*
        let stateId: String
        let byteCount: Int64
        /// changes to it wait until all of it has arrived
        var isWholeArrival = false
        let text: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var moves: [Choice] = []
    var move: Move?
    var clash: Clash?
    var repos = SidecarRows<Repo>()
    /// an SdkSidecarStorageMoveAct*, on its way
    var actId = ""
    /// an SdkSidecarStorageNotice*
    var noticeId = ""
    var noticeText = ""
}

final class StorageMoveController: SidecarScreenController {
    private let moving: SdkSidecarStorageMoveViewController

    init?(_ source: SidecarSource, to plan: StorageMovePlan?) {
        guard let moving = source.sidecar.openStorageMoveViewController(source.api) else { return nil }
        self.moving = moving
        // it may be asked before the start, and once for each controller
        switch plan {
        case .team: moving.lookForTeam()
        case .pro: moving.lookForPro()
        case nil: break
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = moving.add(StorageMoveChanges(changed))
        return { sub?.close() }
    }

    func start() { moving.start() }
    func stop() { moving.stop() }
    func close() { moving.close() }

    func read(after held: StorageMoveScreen?) -> StorageMoveScreen? {
        sidecarRead(after: held, from: StorageMoveScreen(), since: moving.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.moves = sidecarValues(snapshot.moves?.len(), { snapshot.moves?.get($0) }) {
                .init(id: $0.key, from: .init($0.from), to: $0.to.map { .init($0) }, byteCount: $0.byteCount)
            }
            next.move = snapshot.move.map(StorageMoveScreen.Move.init)
            // a device that doesn't do the move has no answer to give
            next.clash = next.move?.isElsewhere == true ? nil : snapshot.clash.map {
                .init(
                    version: $0.version,
                    number: $0.number,
                    count: $0.count,
                    repoName: $0.repoName,
                    kindId: $0.kindId,
                    reasonId: $0.reasonId,
                    byteCount: $0.byteCount,
                    choiceIds: $0.choiceIds.map(sidecarStrings) ?? [],
                    keepBothName: $0.keepBothName
                )
            }
            next.actId = snapshot.actId
            next.noticeId = snapshot.noticeId
            next.noticeText = snapshot.noticeText
            return next.repos.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map {
                    .init(
                        id: $0.key,
                        version: $0.version,
                        name: $0.name,
                        kindId: $0.kindId,
                        stateId: $0.stateId,
                        byteCount: $0.byteCount,
                        isWholeArrival: $0.wholeArrival,
                        text: $0.text
                    )
                }
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { moving.refresh() }
    func loadOlder() { moving.loadOlder() }
    func loadNewer() { moving.loadNewer() }
    func choose(_ move: StorageMoveScreen.Choice) { moving.choose(move.id) }
    func start(_ move: StorageMoveScreen.Move, to placeKey: String) {
        moving.startMove(move.planVersion, placeKey: placeKey)
    }
    func answer(_ clash: StorageMoveScreen.Clash, choiceId: String) { moving.answer(clash.version, choiceId: choiceId) }
    func pause(_ move: StorageMoveScreen.Move) { moving.pause(move.key) }
    func resume(_ move: StorageMoveScreen.Move) { moving.resume(move.key) }
    /// Holds for this move alone.
    func useMobileData(_ move: StorageMoveScreen.Move) { moving.useMobileData(move.key) }
    /// Pauses the session that this device's change waits for.
    func pauseSession(_ move: StorageMoveScreen.Move) { moving.pauseSession(move.key) }
    /// A device that was removed here alone leaves the network, or stays in it.
    func answerRemovedDevice(_ move: StorageMoveScreen.Move, isRemoved: Bool) {
        moving.answerRemovedDevice(move.key, remove: isRemoved)
    }
    /// The person says that the device that does the moving is lost.
    func goOnWithoutDevice(_ move: StorageMoveScreen.Move) { moving.go(onWithout: move.planVersion) }
    func dismissNotice() { moving.dismissNotice() }
}

/// The controller's listener, on an sdk thread.
private final class StorageMoveChanges: NSObject, SdkSidecarStorageMoveViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func storageMoveViewChanged() {
        changed()
    }
}

private extension StorageMoveScreen.Place {
    init(_ place: SdkSidecarStorageMovePlace?) {
        self.init(id: place?.key ?? "", storeId: place?.storeId ?? "", name: place?.name ?? "")
    }
}

private extension StorageMoveScreen.Move {
    init(_ move: SdkSidecarStorageMove) {
        key = move.key
        stepId = move.stepId
        from = .init(move.from)
        to = move.to.map { .init($0) }
        places = sidecarValues(move.places?.len(), { move.places?.get($0) }) { .init($0) }
        planVersion = move.planVersion
        byteCount = move.byteCount
        roomByteCount = move.roomByteCount < 0 ? nil : move.roomByteCount
        hasNoRoom = move.noRoom
        remainingMillis = move.remainingMillis
        movedByteCount = move.movedByteCount
        nowRepoName = move.nowRepoName
        isNowFreeing = move.nowRepoState == SdkSidecarStorageMoveRepoFreeing
        readmitCount = move.readmitCount
        doneByName = move.doneByName
        isWaiting = move.waits
        isDoneByPhone = move.doneByPhone
        heardAt = sidecarDate(millis: move.heardAtMillis)
        waitsForId = move.waitsForId
        canUseMobileData = move.canUseMobileData
        keepsOpen = move.keepOpen
        blockedId = move.blockedId
        blockedName = move.blockedName
        needByteCount = move.needByteCount
        planId = move.planId
        needsSecond = move.needsSecond
        devices = sidecarValues(move.devices?.len(), { move.devices?.get($0) }) {
            .init(
                id: $0.key, name: $0.name, isThisDevice: $0.thisDevice, stateId: $0.stateId,
                waitsForId: $0.waitsForId, byteCount: $0.byteCount, movedByteCount: $0.movedByteCount,
                isLetIn: $0.letsIn, pairedAt: sidecarDate(millis: $0.pairedAtMillis)
            )
        }
        waitsForName = move.waitsForName
        waitsForCount = move.waitsForCount
        closedName = move.closedName
        phaseId = move.phaseId
        trashNames = move.trashNames.map(sidecarStrings) ?? []
        reconnectNames = move.reconnectNames.map(sidecarStrings) ?? []
        depositingNames = move.depositingNames.map(sidecarStrings) ?? []
        readerNames = move.readerNames.map(sidecarStrings) ?? []
        left = sidecarValues(move.left?.len(), { move.left?.get($0) }) {
            .init(id: $0.key, name: $0.name, isKeyless: $0.keyless)
        }
        turnOn = sidecarValues(move.turnOn?.len(), { move.turnOn?.get($0) }) {
            .init(id: $0.key, name: $0.name, isPhone: $0.phone, heardAt: sidecarDate(millis: $0.heardAtMillis))
        }
        keptByteCount = move.keptByteCount
        includedByteCount = move.includedByteCount
        supportId = move.supportId
        monthNanoUsd = move.monthNanoUsd
        needNanoUsd = move.needNanoUsd
        hasLostChanges = move.lostChanges
        graceEndsAt = sidecarDate(millis: move.graceEndsAtMillis)
        canStart = move.canStart
        canPause = move.canPause
        canResume = move.canResume
        notHereId = move.notHereId
        reasonId = move.reasonId
        errorId = move.errorId
        errorText = move.errorText
    }
}
