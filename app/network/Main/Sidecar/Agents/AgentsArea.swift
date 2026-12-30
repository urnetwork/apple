//
//  AgentsArea.swift
//  URnetwork
//
//  The agents' settings (DESIGN-UI T72; Settings), the person's own
//  instructions, which every run starts with (T34), git outside URnetwork (T78
//  to T84), and the skills on this device (T87).
//

import SwiftUI

enum AgentsRoute: Hashable {
    case home
    case instructions
    /// at the name for commits where an agent waits for it
    case git(isAskingName: Bool = false)
    /// Claude, ChatGPT and others that use the network from outside (C15)
    case assistants
    /// the library of SkillHub, the person's own skills and the report of
    /// missing commands (T87)
    case skills
    #if os(iOS)
    /// the folders of this iPhone or iPad that agents may use
    case folders
    #endif
}

struct AgentsArea: View {
    let route: AgentsRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            AgentSettingsView(
                openInstructions: { open(.agents(.instructions)) }, openGit: { open(.agents(.git())) },
                openFolders: openFolders
            )
        case .instructions:
            AgentInstructionsView()
        case .git(let isAskingName):
            GitView(isAskingName: isAskingName, links: GitLinks(
                services: { open(.connectedServices(.home)) },
                providerKeys: { open(.plans(.home)) },
                plans: { open(.plans(.home)) }
            ))
        case .assistants:
            AssistantsView(openApprovals: { open(.approvals(.pending)) })
        case .skills:
            SkillsView()
        #if os(iOS)
        case .folders:
            GivenFoldersView()
        #endif
        }
    }

    /// Nil on a Mac, whose agents have folders by their paths.
    private var openFolders: (() -> Void)? {
        #if os(iOS)
        return { open(.agents(.folders)) }
        #else
        return nil
        #endif
    }
}
