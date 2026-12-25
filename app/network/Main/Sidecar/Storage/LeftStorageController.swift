//
//  LeftStorageController.swift
//  URnetwork
//
//  The storages here that aren't in use, as the sdk's controller has them
//  (sidecar_kept_storage_view_controller.go).
//

import Foundation
import URnetworkSdk

extension LeftStorageScreen: SidecarScreenValue {}

final class LeftStorageController: SidecarScreenController {
    private let left: SdkSidecarKeptStorageViewController

    init?(_ source: SidecarSource) {
        guard let left = source.sidecar.openKeptStorageViewController() else { return nil }
        self.left = left
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = left.add(LeftStorageChanges(changed))
        return { sub?.close() }
    }

    func start() { left.start() }
    func stop() { left.stop() }
    func close() { left.close() }

    func read(after held: LeftStorageScreen?) -> LeftStorageScreen? {
        guard let snapshot = left.getSnapshot() else { return nil }
        return LeftStorageScreen(
            version: snapshot.version,
            rows: sidecarValues(snapshot.rows?.len(), { snapshot.rows?.get($0) }) {
                LeftStorage(
                    id: $0.key,
                    reasonId: $0.reasonId,
                    leftAt: sidecarDate(millis: $0.keptAtMillis),
                    lastUsedAt: sidecarDate(millis: $0.lastUsedAtMillis),
                    byteCount: $0.byteCount,
                    canUse: $0.canUse,
                    oldSidecarId: $0.oldSidecarId,
                    isSetAside: $0.setAside,
                    canDelete: $0.canDelete,
                    isDeleting: $0.deleting,
                    errorId: $0.errorId
                )
            }
        )
    }

    /// For good, once the person confirmed it. Returns at once.
    func delete(_ id: String) { left.delete(id) }
}

/// The controller's listener, on an sdk thread.
private final class LeftStorageChanges: NSObject, SdkSidecarKeptStorageListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func keptStorageChanged() {
        changed()
    }
}
