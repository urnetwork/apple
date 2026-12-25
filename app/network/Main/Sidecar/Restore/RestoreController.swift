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
        RestoreFolder.leave(self, isStillRead: isRestoring)
    }

    func read(after held: RestoreScreen?) -> RestoreScreen? {
        guard let snapshot = restore.getSnapshot() else { return nil }
        RestoreFolder.follow(self, isRead: snapshot.holdsFolder)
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
        RestoreFolder.hold(folder)
        restore.check(folder.path)
    }
    func cancel() { restore.cancel() }
    func giveUp() { restore.giveUp() }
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
            wait: RestoreWait(
                admitsAt: sidecarDate(millis: export.admitsAtMillis),
                lapsesAt: sidecarDate(millis: export.lapsesAtMillis)
            )
        )
    }
}

/// The folder an export is read from. The system lets this app into a folder of
/// the person's only while it says that it uses it, and a restore goes on after
/// its page closes: the folder stays in use until no controller reads it any
/// more, or another is picked.
///
/// A controller counts from the first time it says that it reads. One that only
/// just opened doesn't know yet of a restore that runs, and the set-up page's
/// never reads: neither may take the folder from the one that does.
private enum RestoreFolder {
    private static let lock = NSLock()
    private static var held: URL?
    private static var readers: Set<ObjectIdentifier> = []

    static func hold(_ folder: URL) {
        let isHeld = folder.startAccessingSecurityScopedResource()
        lock.withLock {
            held?.stopAccessingSecurityScopedResource()
            held = isHeld ? folder : nil
            readers = []
        }
    }

    static func follow(_ reader: RestoreController, isRead: Bool) {
        if isRead {
            lock.withLock { _ = readers.insert(ObjectIdentifier(reader)) }
        } else {
            leave(reader, isStillRead: false)
        }
    }

    /// The reader's page is gone, or its export is. `isStillRead` for a restore
    /// that goes on, whose end the next page sees.
    static func leave(_ reader: RestoreController, isStillRead: Bool) {
        lock.withLock {
            guard readers.remove(ObjectIdentifier(reader)) != nil, readers.isEmpty, !isStillRead else { return }
            held?.stopAccessingSecurityScopedResource()
            held = nil
        }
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
