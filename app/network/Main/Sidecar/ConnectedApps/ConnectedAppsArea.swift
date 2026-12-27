//
//  ConnectedAppsArea.swift
//  URnetwork
//
//  The sites signed in to with URnetwork, and the applications that may use the
//  account (DESIGN-UI A5).
//

import SwiftUI

enum ConnectedAppsRoute: Hashable {
    case home
    case applications
}

struct ConnectedAppsArea: View {
    let route: ConnectedAppsRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            ConnectedAppsView(open: open)
        case .applications:
            ApplicationsView()
        }
    }
}
