//
//  BotRunKept.swift
//  URnetwork
//

import Foundation

/// Which session the Bot tab shows, what is typed to it and what to its
/// agents, held over the tabs: the Mac's sidebar builds a tab's screens again
/// on each visit, and a sidecar that paused opens the run's controller anew.
/// It is of one sign-in, so nothing of it is there for the next person.
@MainActor
final class BotRunKept: ObservableObject {
    /// what the composer holds. The controller hears of it as it is typed
    @Published private(set) var draft = ""
    /// the message to the agents (T6)
    @Published private(set) var feedDraft = ""
    /// "" for a new session
    private(set) var agentId = ""

    private var signIn: [String] = []

    func belong(networkId: String, deviceClientId: String) {
        let signIn = [networkId, deviceClientId]
        guard signIn != self.signIn else { return }
        self.signIn = signIn
        agentId = ""
        type("")
        typeToAgents("")
    }

    func show(agentId: String) {
        self.agentId = agentId
    }

    func type(_ text: String) {
        if draft != text {
            draft = text
        }
    }

    func typeToAgents(_ text: String) {
        if feedDraft != text {
            feedDraft = text
        }
    }
}
