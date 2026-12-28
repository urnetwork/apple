//
//  StorageBringBackController.swift
//  URnetwork
//
//  Account > Storage > Bring files back, as the sdk's controller has it
//  (sidecar_storage_bring_back_view_controller.go).
//

import Foundation
import URnetworkSdk

struct StorageBringBackScreen: SidecarScreenValue {
    /// One repository, mailbox or other part of what was picked.
    struct Row: Identifiable, Equatable {
        let id: String
        /// an SdkSidecarStorageBrought*
        let kindId: String
        /// "" for a kind that there is one of
        let name: String
        /// how it stands against the storage, an SdkSidecarStorageBringBack*
        let stateId: String
        let count: Int64
        /// "" where it keeps its name
        let asName: String
        let isChosen: Bool
        let canChoose: Bool
        /// why it stayed out, an SdkSidecarStorageStays*, "" for one that didn't
        let stayedId: String
    }

    /// What the buttons may do.
    struct Can: Equatable {
        var pick = false
        /// this device's own full copy has changes that the storage doesn't have
        var pickCopy = false
        var open = false
        var bring = false
        var cancel = false
        var giveUp = false
        var finish = false
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarStorageBringBack* value
    var stateId = ""
    /// nil where it isn't known
    var madeAt: Date?
    var deviceName = ""
    /// things in it that a newer app made: they stay out
    var unknownCount: Int64 = 0
    /// not 0: some of it couldn't be read and is missing from the files
    var leftOutCount: Int64 = 0
    /// from when the 12 words open it
    var admitsAt: Date?
    var rows: [Row] = []
    var chosenByteCount: Int64 = 0
    var isAllChosen = false
    /// what is free where the storage is, -1 for not known
    var freeByteCount: Int64 = -1
    var hasRoom = true
    var can = Can()
    var progress = StorageBrought.Progress()
    /// the device that has the storage, where the bytes wait for it
    var holderName = ""
    /// an SdkSidecarStorageBringBackAct*, and the row it is for
    var actId = ""
    var actKey = ""
    /// an SdkSidecarStorageBringBackError*
    var errorId = ""
    /// an SdkSidecarStorageNotice*
    var noticeId = ""
    var noticeText = ""

    /// The rows that stayed out, each with its reason.
    var stays: [StorageBrought.Stay] {
        rows.filter { !$0.stayedId.isEmpty }.map {
            StorageBrought.Stay(kindId: $0.kindId, name: $0.name, reasonId: $0.stayedId)
        }
    }
}

final class StorageBringBackController: SidecarScreenController {
    private let bring: SdkSidecarStorageBringBackViewController

    init?(_ source: SidecarSource) {
        guard let bring = source.sidecar.openStorageBringBackViewController(source.api) else { return nil }
        self.bring = bring
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = bring.add(StorageBringBackChanges(changed))
        return { sub?.close() }
    }

    func start() { bring.start() }
    func stop() { bring.stop() }
    func close() {
        // it goes on without its page, and reads on
        let isStillRead = bring.getSnapshot()?.holdsFolder == true
        bring.close()
        PickedFolder.bringBack.leave(self, isStillRead: isStillRead)
    }

    func read(after held: StorageBringBackScreen?) -> StorageBringBackScreen? {
        guard let snapshot = bring.getSnapshot() else { return nil }
        PickedFolder.bringBack.follow(self, isRead: snapshot.holdsFolder)
        return StorageBringBackScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            stateId: snapshot.stateId,
            madeAt: sidecarDate(millis: snapshot.madeAtMillis),
            deviceName: snapshot.deviceName,
            unknownCount: snapshot.unknownCount,
            leftOutCount: snapshot.leftOutCount,
            admitsAt: sidecarDate(millis: snapshot.admitsAtMillis),
            rows: sidecarValues(snapshot.rows?.len(), { snapshot.rows?.get($0) }) {
                StorageBringBackScreen.Row(
                    id: $0.key, kindId: $0.kindId, name: $0.name, stateId: $0.stateId, count: $0.count,
                    asName: $0.asName, isChosen: $0.chosen, canChoose: $0.canChoose, stayedId: $0.stayedId
                )
            },
            chosenByteCount: snapshot.chosenByteCount,
            isAllChosen: snapshot.allChosen,
            freeByteCount: snapshot.freeByteCount,
            hasRoom: snapshot.hasRoom,
            can: StorageBringBackScreen.Can(
                pick: snapshot.canPick, pickCopy: snapshot.canPickCopy, open: snapshot.canOpen,
                bring: snapshot.canBring, cancel: snapshot.canCancel, giveUp: snapshot.canGiveUp, finish: snapshot.canDone
            ),
            progress: StorageBrought.Progress(
                doneByteCount: snapshot.doneByteCount, totalByteCount: snapshot.totalByteCount,
                waitsId: snapshot.waitsId
            ),
            holderName: snapshot.holderName,
            actId: snapshot.actId,
            actKey: snapshot.actKey,
            errorId: snapshot.errorId,
            noticeId: snapshot.noticeId,
            noticeText: snapshot.noticeText
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { bring.refresh() }
    /// Looks at what the person picked. It writes nothing.
    func check(_ folder: URL) {
        PickedFolder.bringBack.hold(folder)
        bring.check(folder.path)
    }
    /// The same with this device's own full copy, which stays.
    func checkCopy() { bring.checkCopy() }
    /// False where it is no recovery code, and nothing begins. The words are
    /// kept nowhere, nor in an error.
    func open(words: String) -> Bool { bring.open(words) }
    func choose(_ row: StorageBringBackScreen.Row, _ isChosen: Bool) { bring.choose(row.id, on: isChosen) }
    /// None that was deleted for good is among them.
    func chooseAll(_ isChosen: Bool) { bring.chooseAll(isChosen) }
    func bringBack() { bring.bring() }
    /// What came in stays.
    func cancel() { bring.cancel() }
    func giveUp() { bring.giveUp() }
    func done() { bring.done() }
    func dismissNotice() { bring.dismissNotice() }
}

/// The controller's listener, on an sdk thread.
private final class StorageBringBackChanges: NSObject, SdkSidecarStorageBringBackViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func storageBringBackViewChanged() {
        changed()
    }
}
