//
//  StorageArea.swift
//  URnetwork
//
//  Where the network's data lives, and moving it (DESIGN-UI ST2 to ST19).
//

import SwiftUI

enum StorageRoute: Hashable {
    case home
    /// the devices this one pairs with
    case pairing
    /// moving stores, which the migration bar opens
    case move
    /// moving the storage to our servers for a plan: from the purchase of a
    /// Team, which needs it there first, and from this area's own first page
    case moveTo(StorageMovePlan)
    /// old versions of files, and deleting them. Nothing leads there with a file
    /// or a time chosen
    case oldVersions
    /// changes that aren't in the storage, which the person decides about
    case unsentChanges
    /// a readable copy of everything. A link may open the page, and never begins
    /// a copy
    case takeout
}

/// What a storage moves to our servers for.
enum StorageMovePlan: Hashable {
    case team
    case pro
}

struct StorageArea: View {
    let route: StorageRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            StorageView(open: open)
        case .pairing:
            StoragePairingView()
        case .move:
            StorageMoveView(plan: nil, open: open)
        case .moveTo(let plan):
            StorageMoveView(plan: plan, open: open)
        case .oldVersions:
            OldVersionsView()
        case .unsentChanges:
            UnsentChangesView()
        case .takeout:
            TakeoutView()
        }
    }
}
