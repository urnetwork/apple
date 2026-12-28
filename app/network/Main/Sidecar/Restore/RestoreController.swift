//
//  RestoreController.swift
//  URnetwork
//
//  "Restore from an export", as the sdk's controller has it
//  (sidecar_storage_restore_view_controller.go).
//

import Foundation
import URnetworkSdk

extension RestoreScreen: SidecarScreenValue {}

final class RestoreController: SidecarScreenController {
    private let restore: SdkSidecarStorageRestoreViewController

    init?(_ source: SidecarSource) {
        guard let restore = source.sidecar.openStorageRestoreViewController(source.api) else { return nil }
        self.restore = restore
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = restore.add(RestoreChanges(changed))
        return { sub?.close() }
    }

    func start() { restore.start() }
    func stop() { restore.stop() }
    func close() {
        // a restore goes on without its page, and reads on
        let isRestoring = restore.getSnapshot()?.actId == SdkSidecarStorageRestoreActRestore
        restore.close()
        PickedFolder.restore.leave(self, isStillRead: isRestoring)
    }

    func read(after held: RestoreScreen?) -> RestoreScreen? {
        guard let snapshot = restore.getSnapshot() else { return nil }
        PickedFolder.restore.follow(self, isRead: snapshot.holdsFolder)
        return RestoreScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            stateId: snapshot.stateId,
            export: snapshot.export.map(RestoreScreen.Export.init),
            wait: RestoreWait(
                admitsAt: sidecarDate(millis: snapshot.admitsAtMillis),
                lapsesAt: sidecarDate(millis: snapshot.lapsesAtMillis)
            ),
            actId: snapshot.actId,
            errorId: snapshot.errorId,
            otherHolder: StorageOtherHolder(snapshot.otherHolder),
            hasBegun: snapshot.begun,
            isOffered: snapshot.offered,
            doneByteCount: snapshot.doneByteCount,
            totalByteCount: snapshot.totalByteCount,
            canCancel: snapshot.canCancel,
            canGiveUp: snapshot.canGiveUp,
            stoppedByteCount: snapshot.stoppedByteCount,
            stoppedExportAt: sidecarDate(millis: snapshot.stoppedExportMillis)
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { restore.refresh() }
    func check(_ folder: URL) {
        PickedFolder.restore.hold(folder)
        restore.check(folder.path)
    }
    func cancel() { restore.cancel() }
    func giveUp() { restore.giveUp() }
    /// The person still has the device that was asked about: nothing changes.
    func keepOtherHolder() { restore.cancelHolderLost() }
    /// Their word that the device of `key` is lost too.
    func confirmHolderLost(_ key: String) { restore.confirmHolderLost(key) }
    /// False where it is no recovery code, and nothing begins. The words are
    /// kept nowhere, nor in an error.
    func restore(words: String) -> Bool { restore.restore(words) }
    func goOn(words: String) -> Bool { restore.go(on: words) }
}

private extension RestoreScreen.Export {
    init(_ export: SdkSidecarStorageRestoreExport) {
        self.init(
            madeAt: sidecarDate(millis: export.timeMillis),
            devices: sidecarValues(export.devices?.len(), { export.devices?.get($0) }) {
                RestoreScreen.Device(id: $0.sidecarId, admittedAt: sidecarDate(millis: $0.admittedMillis))
            },
            memberCount: export.memberCount,
            hasCode: export.hasCode,
            byteCount: export.byteCount,
            needByteCount: export.needByteCount,
            freeByteCount: export.freeByteCount,
            hasRoom: export.hasRoom,
            signOutHintId: export.signOutHintId,
            wait: RestoreWait(
                admitsAt: sidecarDate(millis: export.admitsAtMillis),
                lapsesAt: sidecarDate(millis: export.lapsesAtMillis)
            )
        )
    }
}

/// The controller's listener, on an sdk thread.
private final class RestoreChanges: NSObject, SdkSidecarStorageRestoreViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func storageRestoreViewChanged() {
        changed()
    }
}
