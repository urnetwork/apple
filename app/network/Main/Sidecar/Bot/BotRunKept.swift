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

    /// A session that a page of another tab opens here.
    struct Asked: Equatable {
        let agentId: String
        let number: Int
    }

    @Published private(set) var asked: Asked?
    private var takenNumber = 0

    private var signIn: [String] = []

    func belong(networkId: String, deviceClientId: String) {
        let signIn = [networkId, deviceClientId]
        guard signIn != self.signIn else { return }
        // what a page asked for before the tab was first there is this sign-in's
        let isFirst = self.signIn.isEmpty
        self.signIn = signIn
        guard !isFirst else { return }
        agentId = ""
        takenNumber = asked?.number ?? 0
        type("")
        typeToAgents("")
    }

    func show(agentId: String) {
        self.agentId = agentId
    }

    /// Shows the session once the tab is there.
    func ask(agentId: String) {
        asked = Asked(agentId: agentId, number: (asked?.number ?? 0) + 1)
    }

    /// Whether `asked` is still to be shown: the tab is built again on a visit.
    func takes(_ asked: Asked) -> Bool {
        guard takenNumber < asked.number else { return false }
        takenNumber = asked.number
        return true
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
