//
//  AgentsArea.swift
//  URnetwork
//
//  The agents' settings (DESIGN-UI T72; Settings), and the person's own
//  instructions, which every run starts with (T34).
//

import SwiftUI

enum AgentsRoute: Hashable {
    case home
    case instructions
}

struct AgentsArea: View {
    let route: AgentsRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            AgentSettingsView { open(.agents(.instructions)) }
        case .instructions:
            AgentInstructionsView()
        }
    }
}
