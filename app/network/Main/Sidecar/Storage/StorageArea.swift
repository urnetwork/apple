//
//  StorageArea.swift
//  URnetwork
//
//  Where the network's data lives, and moving it (DESIGN-UI ST2 to ST18).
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
        }
    }
}
