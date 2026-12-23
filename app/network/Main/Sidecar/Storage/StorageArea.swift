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
            StorageMoveView()
        }
    }
}
