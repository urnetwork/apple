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
        var isThisDevice = false
        var isPhone = false
        /// a cloud computer of the person's
        var isEnclave = false
        /// why it can't be chosen now, an SdkSidecarStorageMoveBlocked*, "" for
        /// it can
        var blockedId = ""
        /// when our servers last heard from it, nil for not known
        var heardAt: Date?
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
        /// what the page says and offers, in its order. Empty while a clash or
        /// settings are asked about
        var lines: [StorageLine] = []
        var buttons: [StorageButton] = []
        /// the device that does the moving, "" for this one
        var doneByName = ""
        /// what a move that runs waits for, an SdkSidecarStorageMoveWaitsFor*
        var waitsForId = ""
        /// this app does the moving, which stops when it closes
        var keepsOpen = false
        /// what the storage is offered a place in, an SdkSidecarStorageMovePlan*
        var planId = ""
        /// each device that brings a storage in, this one first
        var devices: [Device] = []
        /// what the lost device brought that can't be kept, which the next yes
        /// gives up too
        var left: [Left] = []
        /// the devices that have to be on for a while, or be removed, before
        /// anything is given up. No yes helps before that
        var turnOn: [TurnOn] = []
        /// the reason for a message to Support, "" while the person or time can
        /// help it
        var supportId = ""
        let canStart: Bool
        let canPause: Bool
        let canResume: Bool
        /// why this device can't do it, an SdkSidecarStorageMoveNotHere*, ""
        /// where it can
        let notHereId: String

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
        }

        /// Another device does it, or this one can't.
        var isElsewhere: Bool { !notHereId.isEmpty }

        /// It asks for a yes that can't be taken back, or that means a lot: the
        /// whole of it is read first.
        var isAsked: Bool {
            [SdkSidecarStorageMoveStepOffer, SdkSidecarStorageMoveStepAsk].contains(stepId)
        }

        /// What would move is looked at first, with where it goes and its size.
        var isReviewed: Bool {
            [
                SdkSidecarStorageMoveStepNew, SdkSidecarStorageMoveStepReview, SdkSidecarStorageMoveStepClash,
                SdkSidecarStorageMoveStepSettings,
            ].contains(stepId)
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

    init?(_ source: SidecarSource, lookingFor look: StorageMoveLook?) {
        guard let moving = source.sidecar.openStorageMoveViewController(source.api) else { return nil }
        self.moving = moving
        // it may be asked before the start, and once for each controller
        switch look {
        case .team: moving.lookForTeam()
        case .pro: moving.lookForPro()
        case .home: moving.lookForHome()
        case .device: moving.lookForDevice()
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
    /// Where it goes, among its places. Nothing moves with it.
    func choose(_ place: StorageMoveScreen.Place) { moving.choosePlace(place.id) }
    /// Does what a button says, of the page as it was drawn.
    func press(_ actionId: String, of move: StorageMoveScreen.Move) {
        moving.press(move.planVersion, key: move.key, actionId: actionId)
    }
    func answer(_ clash: StorageMoveScreen.Clash, choiceId: String) { moving.answer(clash.version, choiceId: choiceId) }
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
        self.init(
            id: place?.key ?? "", storeId: place?.storeId ?? "", name: place?.name ?? "",
            isThisDevice: place?.thisDevice ?? false, isPhone: place?.phone ?? false, isEnclave: place?.enclave ?? false,
            blockedId: place?.blockedId ?? "", heardAt: sidecarDate(millis: place?.heardAtMillis ?? 0)
        )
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
        lines = StorageLine.all(move.lines)
        buttons = StorageButton.all(move.buttons)
        doneByName = move.doneByName
        waitsForId = move.waitsForId
        keepsOpen = move.keepOpen
        planId = move.planId
        devices = sidecarValues(move.devices?.len(), { move.devices?.get($0) }) {
            .init(
                id: $0.key, name: $0.name, isThisDevice: $0.thisDevice, stateId: $0.stateId,
                waitsForId: $0.waitsForId, byteCount: $0.byteCount, movedByteCount: $0.movedByteCount
            )
        }
        left = sidecarValues(move.left?.len(), { move.left?.get($0) }) {
            .init(id: $0.key, name: $0.name, isKeyless: $0.keyless)
        }
        turnOn = sidecarValues(move.turnOn?.len(), { move.turnOn?.get($0) }) {
            .init(id: $0.key, name: $0.name, isPhone: $0.phone, heardAt: sidecarDate(millis: $0.heardAtMillis))
        }
        supportId = move.supportId
        canStart = move.canStart
        canPause = move.canPause
        canResume = move.canResume
        notHereId = move.notHereId
    }
}
