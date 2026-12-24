//
//  BridgeArea.swift
//  URnetwork
//
//  The network's devices and how each is reached (DESIGN-UI BR1 to BR5).
//

import SwiftUI

enum BridgeRoute: Hashable {
    case home
}

struct BridgeArea: View {
    let route: BridgeRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            BridgeView()
        }
    }
}
