//
//  DeletedNetworkController.swift
//  URnetwork
//
//  A network that was deleted, as the sdk's controller has it
//  (sidecar_deleted_network_view_controller.go). It needs no sign-in: the
//  app's host opens it.
//

import Foundation
import URnetworkSdk

extension DeletedNetworkScreen: SidecarScreenValue {}

final class DeletedNetworkController: SidecarScreenController {
    private let deleted: SdkSidecarDeletedNetworkViewController

    init(_ deleted: SdkSidecarDeletedNetworkViewController) {
        self.deleted = deleted
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = deleted.add(DeletedNetworkChanges(changed))
        return { sub?.close() }
    }

    func start() { deleted.start() }
    func stop() { deleted.stop() }
    func close() { deleted.close() }

    func read(after held: DeletedNetworkScreen?) -> DeletedNetworkScreen? {
        guard let snapshot = deleted.getSnapshot() else { return nil }
        return DeletedNetworkScreen(
            version: snapshot.version,
            stateId: snapshot.stateId,
            kindId: snapshot.kindId,
            key: snapshot.key,
            networkId: snapshot.networkId,
            networkName: snapshot.networkName,
            unsavedId: snapshot.unsavedId,
            unsavedSessionCount: snapshot.unsavedSessionCount,
            unreadSessionCount: snapshot.unreadSessionCount,
            unsavedChangeCount: snapshot.unsavedChangeCount,
            isChangesUnread: snapshot.changesUnread,
            canErase: snapshot.canErase
        )
    }

    /// `shown` is what the person answered. It returns at once.
    func answer(_ act: DeletedNetworkScreen.Act, to shown: DeletedNetworkScreen) {
        switch act {
        case .erase, .tryAgain:
            #if os(macOS)
            // the folders of its agents, which only this app keeps
            PickedFolders.shared.forget(networkId: shown.networkId)
            #endif
            deleted.erase(shown.key)
        case .notNow, .done:
            deleted.dismiss(shown.key)
        }
    }
}

/// The controller's listener, on an sdk thread.
private final class DeletedNetworkChanges: NSObject, SdkSidecarDeletedNetworkListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func deletedNetworkChanged() {
        changed()
    }
}
