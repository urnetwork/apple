//
//  ConnectedAppsArea.swift
//  URnetwork
//
//  The sites signed in to with URnetwork (DESIGN-UI A5).
//

import SwiftUI

enum ConnectedAppsRoute: Hashable {
    case home
}

struct ConnectedAppsArea: View {
    let route: ConnectedAppsRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            ConnectedAppsView()
        }
    }
}
