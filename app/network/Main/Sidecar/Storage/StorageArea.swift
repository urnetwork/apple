//
//  StorageArea.swift
//  URnetwork
//
//  Where the network's data lives, and moving it (DESIGN-UI ST2 to ST18).
//

import SwiftUI

enum StorageRoute: Hashable {
    case home
}

struct StorageArea: View {
    let route: StorageRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            SidecarComing(title: sidecarText("account_storage"), line: sidecarText("coming_storage_line"))
        }
    }
}
