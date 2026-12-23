//
//  AgentsArea.swift
//  URnetwork
//
//  The agents' settings (DESIGN-UI T72; Settings).
//

import SwiftUI

enum AgentsRoute: Hashable {
    case home
}

struct AgentsArea: View {
    let route: AgentsRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            SidecarComing(title: sidecarText("bot_agents_title"))
        }
    }
}
