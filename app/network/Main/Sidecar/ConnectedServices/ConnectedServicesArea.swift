//
//  ConnectedServicesArea.swift
//  URnetwork
//
//  The services the Bot may use for the person (Settings).
//

import SwiftUI

enum ConnectedServicesRoute: Hashable {
    case home
}

struct ConnectedServicesArea: View {
    let route: ConnectedServicesRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            ConnectedServicesView { open(.calendars(.setAgain(key: $0))) }
        }
    }
}
