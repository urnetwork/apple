//
//  StorageCopiesController.swift
//  URnetwork
//
//  Account > Storage > Full copies, as the sdk's controller has it
//  (sidecar_storage_copies_view_controller.go).
//

import Foundation
import URnetworkSdk

struct StorageCopiesScreen: SidecarScreenValue {
    /// One device and its copy.
    struct Row: Identifiable, Equatable {
        let id: String
        /// an SdkSidecarStorageCopyGroup*
        let groupId: String
        let deviceName: String
        let isThisDevice: Bool
        /// an SdkSidecarStorageCopy* value, "" for no copy
        let stateId: String
        let doneByteCount: Int64
        let totalByteCount: Int64
        /// repositories that it may not read and doesn't hold
        let unreadCount: Int64
        /// everything until then is in it, nil before the first pass
        let currentAt: Date?
        /// an SdkSidecarStorageCopyAction*
        let actionId: String
        let canRemove: Bool
        /// not 0: some of it couldn't be read and is missing from the copy
        var leftOutCount: Int64 = 0
    }

    /// Asked before a copy takes the place of a holder that is lost: what the
    /// copy doesn't have is gone with that device.
    struct TakeOver: Equatable {
        /// a yes counts for what this version said, and for nothing else
        let version: Int64
        let key: String
        let deviceName: String
        let oldName: String
        /// nil for a copy that was never finished
        let currentAt: Date?
        /// the repositories that aren't in the copy are counted
        let isMissingKnown: Bool
        let missingCount: Int64
        let missingNames: [String]
        /// beside those that are named
        let moreCount: Int64
        let canConfirm: Bool
        /// what the lost device's removal does to its app, an
        /// SdkSidecarSignOutHint*
        var signOutHintId = ""
        /// not 0: some of it couldn't be read and is missing from the copy
        var leftOutCount: Int64 = 0
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// the network keeps its own storage
    var isOffered = false
    /// an SdkSidecarStorageHolder*
    var holderKindId = ""
    var holderName = ""
    /// nil while the holder is online
    var awaySince: Date?
    var isHolderRemoved = false
    /// it is an enclave that may only be locked, with everything on it
    var isHolderLocked = false
    var rows: [Row] = []
    /// an SdkSidecarStorageTakeOver*
    var takeOverId = ""
    var takeOverName = ""
    /// the lost device, while it is still in the network after the storage moved
    var takeOverOldName = ""
    /// what its removal does to its app, an SdkSidecarSignOutHint*
    var signOutHintId = ""
    /// nil while nothing is asked
    var question: TakeOver?
    var progress = StorageBrought.Progress()
    /// an SdkSidecarStorageCopyAction*, and the row it is for
    var actId = ""
    var actKey = ""
    /// an SdkSidecarStorageNotice*
    var noticeId = ""
    var noticeText = ""
    /// a device that the person is asked about, nil for none
    var otherHolder: StorageOtherHolder?
}

final class StorageCopiesController: SidecarScreenController {
    private let copies: SdkSidecarStorageCopiesViewController

    init?(_ source: SidecarSource) {
        guard let copies = source.sidecar.openStorageCopiesViewController(source.api) else { return nil }
        self.copies = copies
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = copies.add(StorageCopiesChanges(changed))
        return { sub?.close() }
    }

    func start() { copies.start() }
    func stop() { copies.stop() }
    func close() { copies.close() }

    func read(after held: StorageCopiesScreen?) -> StorageCopiesScreen? {
        copies.getSnapshot().map { snapshot in
            StorageCopiesScreen(
                version: snapshot.version,
                shown: KitShown(snapshot.read),
                isOffered: snapshot.offered,
                holderKindId: snapshot.holderKindId,
                holderName: snapshot.holderName,
                awaySince: sidecarDate(millis: snapshot.awaySinceMillis),
                isHolderRemoved: snapshot.holderRemoved,
                isHolderLocked: snapshot.holderLocked,
                rows: sidecarValues(snapshot.rows?.len(), { snapshot.rows?.get($0) }) {
                    StorageCopiesScreen.Row(
                        id: $0.key, groupId: $0.groupId, deviceName: $0.deviceName, isThisDevice: $0.thisDevice,
                        stateId: $0.stateId, doneByteCount: $0.doneByteCount, totalByteCount: $0.totalByteCount,
                        unreadCount: $0.unreadCount, currentAt: sidecarDate(millis: $0.currentAtMillis),
                        actionId: $0.actionId, canRemove: $0.canRemove, leftOutCount: $0.leftOutCount
                    )
                },
                takeOverId: snapshot.takeOverId,
                takeOverName: snapshot.takeOverName,
                takeOverOldName: snapshot.takeOverOldName,
                signOutHintId: snapshot.signOutHintId,
                question: snapshot.takeOverQuestion.map {
                    StorageCopiesScreen.TakeOver(
                        version: $0.questionVersion, key: $0.key, deviceName: $0.deviceName, oldName: $0.oldName,
                        currentAt: sidecarDate(millis: $0.currentAtMillis), isMissingKnown: $0.missingKnown,
                        missingCount: $0.missingCount, missingNames: $0.missingNames.map(sidecarStrings) ?? [],
                        moreCount: $0.moreCount, canConfirm: $0.canConfirm, signOutHintId: snapshot.signOutHintId,
                        leftOutCount: $0.leftOutCount
                    )
                },
                progress: StorageBrought.Progress(
                    doneByteCount: snapshot.doneByteCount, totalByteCount: snapshot.totalByteCount,
                    waitsId: snapshot.waitsId
                ),
                actId: snapshot.actId,
                actKey: snapshot.actKey,
                noticeId: snapshot.noticeId,
                noticeText: snapshot.noticeText,
                otherHolder: StorageOtherHolder(snapshot.otherHolder)
            )
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { copies.refresh() }
    /// The device keeps a full copy from now on.
    func keep(on row: StorageCopiesScreen.Row) { copies.add(row.id) }
    /// Once the person said yes to it: the device deletes its copy.
    func remove(_ row: StorageCopiesScreen.Row) { copies.remove(row.id) }
    /// Once the person said yes to it: this device deletes its copy with the
    /// changes that the network's storage doesn't have.
    func delete(_ row: StorageCopiesScreen.Row) { copies.delete(row.id) }
    /// The question first: nothing is done by this.
    func askTakeOver(_ row: StorageCopiesScreen.Row) { copies.askTakeOver(row.id) }
    func cancelTakeOver() { copies.cancelTakeOver() }
    /// The person's yes to the question as it was drawn: the lost holder can't
    /// come back into the storage. To an older one it does nothing.
    func confirm(_ question: StorageCopiesScreen.TakeOver) { copies.confirmTakeOver(question.version) }
    /// Takes the lost device out of the network, with the person's key.
    func removeLost() { copies.removeLost() }
    func dismissNotice() { copies.dismissNotice() }
    /// The person still has the device that was asked about: nothing changes.
    func keepOtherHolder() { copies.cancelHolderLost() }
    /// Their word that the device of `key` is lost too.
    func confirmHolderLost(_ key: String) { copies.confirmHolderLost(key) }
}

/// The controller's listener, on an sdk thread.
private final class StorageCopiesChanges: NSObject, SdkSidecarStorageCopiesViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func storageCopiesViewChanged() {
        changed()
    }
}
