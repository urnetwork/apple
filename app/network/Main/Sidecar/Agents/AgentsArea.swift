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
            // the models' track draws the rest of T72 around this row
            KitScreen(title: sidecarText("bot_agents_title")) {
                KitSection {
                    KitGroup {
                        KitRow(title: sidecarText("agent_prefs_instructions"), end: .go()) {
                            open(.agents(.instructions))
                        }
                    }
                }
            }
        case .instructions:
            AgentInstructionsView()
        }
    }
}
