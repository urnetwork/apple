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
    /// the same from the purchase of a Team, whose storage has to be with us
    /// first
    case moveForTeam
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
            StorageMoveView(isForTeam: false, open: open)
        case .moveForTeam:
            StorageMoveView(isForTeam: true, open: open)
        }
    }
}
