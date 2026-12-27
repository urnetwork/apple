//
//  GivenFoldersController.swift
//  URnetwork
//
//  The folders of this iPhone or iPad that the person's agents may use, over
//  the sdk's SidecarGivenFoldersViewController.
//

#if os(iOS)
import Foundation
import URnetworkSdk

struct GivenFoldersScreen: SidecarScreenValue {
    struct Folder: Identifiable, Equatable {
        /// names it in what the person does
        let id: String
        let name: String
        /// whose it is where it isn't the phone's own
        let place: String
        let canWrite: Bool
        /// an SdkSidecarGivenFolder* state
        let stateId: String
        let isBusy: Bool
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var folders: [Folder] = []
    var isBusy = false
    /// why the last change wasn't kept, an SdkSidecarGivenFolders*
    var errorId = ""
}

final class GivenFoldersController: SidecarScreenController {
    private let folders: SdkSidecarGivenFoldersViewController
    private let grants: GivenFolderGrants

    init?(_ source: SidecarSource, grants: GivenFolderGrants = .system) {
        guard let folders = source.sidecar.open(givenFoldersViewController: source.api) else { return nil }
        self.folders = folders
        self.grants = grants
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = folders.add(GivenFoldersChanges(changed))
        return { sub?.close() }
    }

    func start() { folders.start() }
    func stop() { folders.stop() }
    func close() { folders.close() }

    func read(after held: GivenFoldersScreen?) -> GivenFoldersScreen? {
        sidecarRead(after: held, from: GivenFoldersScreen(), since: folders.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.folders = sidecarValues(snapshot.rows?.len(), { snapshot.rows?.get($0) }) {
                .init(
                    id: $0.key, name: $0.name, place: $0.place, canWrite: $0.canWrite, stateId: $0.stateId, isBusy: $0.isBusy
                )
            }
            next.isBusy = snapshot.isBusy
            next.errorId = snapshot.errorId
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { folders.refresh() }
    func dismissError() { folders.dismissError() }
    func setCanWrite(_ folder: GivenFoldersScreen.Folder, _ canWrite: Bool) { folders.setCanWrite(folder.id, canWrite: canWrite) }
    func remove(_ folder: GivenFoldersScreen.Folder) { folders.remove(folder.id) }

    /// The folder that iOS's picker gave, in the place of `again` where that is
    /// one that couldn't be opened. Its bookmark lets the app in again later.
    func picked(_ folder: URL, again: String) {
        let isStarted = grants.start(folder)
        defer {
            if isStarted {
                grants.stop(folder)
            }
        }
        let values = try? folder.resourceValues(forKeys: [.localizedNameKey, .isUbiquitousItemKey])
        let name = values?.localizedName ?? folder.lastPathComponent
        let place = values?.isUbiquitousItem == true ? "iCloud Drive" : ""
        // without one the sdk says that it couldn't be kept
        let bookmark = try? grants.make(folder)
        if again.isEmpty {
            folders.add(name, place: place, bookmark: bookmark)
        } else {
            folders.chooseAgain(again, name: name, place: place, bookmark: bookmark)
        }
    }
}

/// The controller's listener, on an sdk thread.
private final class GivenFoldersChanges: NSObject, SdkSidecarGivenFoldersListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func givenFoldersChanged() {
        changed()
    }
}
#endif
