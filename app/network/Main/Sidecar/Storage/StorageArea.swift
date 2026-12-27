//
//  StorageArea.swift
//  URnetwork
//
//  Where the network's data lives, and moving it (DESIGN-UI ST2 to ST19).
//

import SwiftUI

enum StorageRoute: Hashable {
    case home
    /// one repository's own page over the list, by its key; the list alone for ""
    /// and for one that isn't in it
    case repository(key: String)
    /// the devices this one pairs with
    case pairing
    /// moving stores, which the migration bar opens
    case move
    /// moving the storage as the person asks: to our servers for a plan, from the
    /// purchase of a Team, which needs it there first, or to a device of theirs
    case moveTo(StorageMoveLook)
    /// a sealed copy in a folder of the person's
    case export
    /// old versions of files, and deleting them. Nothing leads there with a file
    /// or a time chosen
    case oldVersions
    /// changes that aren't in the storage, which the person decides about
    case unsentChanges
    /// a readable copy of everything. A link may open the page, and never begins
    /// a copy
    case takeout
    /// this device's own files into the network's storage
    case join
    /// files of an export or a takeout back into the storage in use
    case bringBack
    /// further devices that keep everything
    case copies
    /// who may change files in which folders of one repository
    case folders(key: String, name: String)
}

/// What the page of a move is opened for.
enum StorageMoveLook: Hashable {
    /// to our servers, for a plan
    case team
    case pro
    /// from our servers to this device
    case home
    /// from one device of the person's to another
    case device
}

struct StorageArea: View {
    let route: StorageRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            StorageView(open: open)
        case .repository(let key):
            StorageView(open: open, repositoryKey: key)
        case .pairing:
            StoragePairingView()
        case .move:
            StorageMoveView(look: nil, open: open)
        case .moveTo(let look):
            StorageMoveView(look: look, open: open)
        case .export:
            StorageExportView()
        case .oldVersions:
            OldVersionsView()
        case .unsentChanges:
            UnsentChangesView()
        case .takeout:
            TakeoutView()
        case .join:
            StorageJoinView(onLeave: open.back)
        case .bringBack:
            StorageBringBackView()
        case .copies:
            StorageCopiesView()
        case .folders(let key, let name):
            RepositoryFoldersView(key: key, name: name)
        }
    }
}
