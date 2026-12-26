//
//  BotFeedController.swift
//  URnetwork
//
//  The agents' feed (DESIGN-UI T5) and the message to them (T6) over the
//  sdk's SidecarAgentsFeedViewController, which decides everything of both.
//

import Foundation
import URnetworkSdk

struct BotFeedScreen: SidecarScreenValue {
    /// One of the member's agents, by its name. Its words are its own.
    struct Agent: SidecarRow {
        let id: String
        let version: Int64
        let hostName: String
        /// an SdkSidecarAgentState*
        let stateId: String
        let task: String
        let isRetired: Bool
        /// a message starts no turn of it: it reads what waits at its next
        /// prompt
        var isStopped = false
    }

    /// Where agents run, and how many items are from there.
    struct Host {
        let name: String
        let count: Int
    }

    /// One thing that happened.
    struct Item: SidecarRow {
        struct Reply: Identifiable {
            let id: String
            let agentName: String
            let isPerson: Bool
            let isVerified: Bool
            let text: String
            let isWithheld: Bool
            let at: Date?
        }

        let id: String
        let version: Int64
        /// an SdkSidecarFeedKind*
        let kindId: String
        let at: Date?
        let agentName: String
        let hostName: String
        let stateId: String
        let text: String
        let parentName: String
        /// the person wrote its first message
        let isPerson: Bool
        let isVerified: Bool
        /// none is every agent
        let toNames: [String]
        let isWithheld: Bool
        let isClosed: Bool
        /// the newest, of `replyCount`
        let replies: [Reply]
        let replyCount: Int
    }

    /// T6: what is written, whom it goes to, and the agents that a mention may
    /// mean while one is typed.
    struct Composer {
        /// the field takes it wherever `draftVersion` rises
        var draft = ""
        var draftVersion: Int64 = 0
        var isTooLong = false
        /// an SdkSidecarFeedTo*, and the names it is about
        var toId = SdkSidecarFeedToAll
        var names: [String] = []
        var canSend = false
        var isSending = false
        /// nil while no mention is typed
        var mentions: [Agent]?
        var canMentionAll = false
        /// an SdkSidecarFeedSend*, and the agents that the last message didn't
        /// reach, none for every one
        var outcomeId = ""
        var outcomeNames: [String] = []
    }

    var version: Int64 = 0
    var agentsShown = KitShown.loading
    var agents = SidecarRows<Agent>()
    var activeCount = 0
    /// there are these that the read didn't name
    var unlistedCount = 0
    /// the offline and the retired ones too
    var isShowingAll = false
    var hasRetiredFailed = false
    var shown = KitShown.loading
    var items = SidecarRows<Item>()
    /// before the words and the host narrow them
    var itemCount = 0
    var hosts: [Host] = []
    var hostName = ""
    var query = ""
    /// what changes isn't heard now
    var isLiveEnded = false
    /// the one that is open, whole
    var open: Item?
    var composer = Composer()
}

final class BotFeedController: SidecarScreenController {
    private let feed: SdkSidecarAgentsFeedViewController

    init?(_ source: SidecarSource) {
        guard let feed = source.sidecar.openAgentsFeedViewController(source.api) else { return nil }
        self.feed = feed
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = feed.add(BotFeedChanges(changed))
        return { sub?.close() }
    }

    func start() { feed.start() }
    func stop() { feed.stop() }
    func close() { feed.close() }

    func read(after held: BotFeedScreen?) -> BotFeedScreen? {
        sidecarRead(after: held, from: BotFeedScreen(), since: feed.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.agentsShown = KitShown(snapshot.agentsRead)
            next.activeCount = Int(snapshot.activeCount)
            next.unlistedCount = Int(snapshot.unlistedCount)
            next.isShowingAll = snapshot.showAll
            next.hasRetiredFailed = snapshot.retiredFailed
            next.shown = KitShown(snapshot.read)
            next.itemCount = Int(snapshot.itemCount)
            next.hosts = sidecarValues(snapshot.hosts?.len(), { snapshot.hosts?.get($0) }) {
                .init(name: $0.name, count: Int($0.count))
            }
            next.hostName = snapshot.hostName
            next.query = snapshot.query
            next.isLiveEnded = snapshot.liveEnded
            next.open = snapshot.open.map(BotFeedScreen.Item.init)
            next.composer = BotFeedScreen.Composer(
                draft: snapshot.draft,
                draftVersion: snapshot.draftVersion,
                isTooLong: 0 < snapshot.draftOverByteCount,
                toId: snapshot.recipients?.kind ?? SdkSidecarFeedToAll,
                names: snapshot.recipients?.names.map(sidecarStrings) ?? [],
                canSend: snapshot.canSend,
                isSending: snapshot.sending,
                mentions: snapshot.mentioning
                    ? sidecarValues(snapshot.mentions?.len(), { snapshot.mentions?.get($0) }, BotFeedScreen.Agent.init)
                    : nil,
                canMentionAll: snapshot.mentionAll,
                outcomeId: snapshot.sendOutcome,
                outcomeNames: snapshot.sendNames.map(sidecarStrings) ?? []
            )
            // both lists have their changes since the same version
            let hasAgents = next.agents.apply(snapshot.agentList) { index in
                snapshot.agents?.get(index).map(BotFeedScreen.Agent.init)
            }
            return next.items.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(BotFeedScreen.Item.init)
            } && hasAgents
        }
    }

    // MARK: what the person does. Each returns at once

    func retry() { feed.retry() }
    func loadOlder() { feed.loadOlder() }
    func loadNewer() { feed.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { feed.setAtNewest(isAtNewest) }
    func loadMoreAgents() { feed.loadMoreAgents() }
    func loadPreviousAgents() { feed.loadPreviousAgents() }
    func setAgentsAtStart(_ isAtStart: Bool) { feed.setAgentsAtStart(isAtStart) }
    func setShowingAll(_ isShowingAll: Bool) { feed.setShowAll(isShowingAll) }
    func setHost(_ hostName: String) { feed.setHost(hostName) }
    func setQuery(_ query: String) { feed.setQuery(query) }
    func openItem(_ key: String) { feed.openItem(key) }
    func closeItem() { feed.closeItem() }

    /// `cursor` in UTF-16 units.
    func setDraft(_ text: String, cursor: Int) { feed.setDraft(text, cursor: cursor) }
    /// The agent that a typed mention means, "" for every agent.
    func chooseMention(_ name: String) { feed.chooseMention(name) }
    func messageAgent(_ name: String) { feed.messageAgent(name) }
    func sendMessage() { feed.send() }
}

/// The controller's listener, on an sdk thread.
private final class BotFeedChanges: NSObject, SdkSidecarAgentsFeedListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func agentsFeedChanged() {
        changed()
    }
}

// MARK: from the sdk's values

extension BotFeedScreen.Agent {
    init(_ agent: SdkSidecarFeedAgent) {
        id = agent.key
        version = agent.version
        hostName = agent.hostName
        stateId = agent.state
        task = agent.task
        isRetired = agent.retired
        isStopped = agent.stopped
    }
}

extension BotFeedScreen.Item {
    init(_ row: SdkSidecarFeedRow) {
        id = row.key
        version = row.version
        kindId = row.kind
        at = sidecarDate(millis: row.atMillis)
        agentName = row.agentName
        hostName = row.hostName
        stateId = row.state
        text = row.text
        parentName = row.parentName
        isPerson = row.person
        isVerified = row.verified
        toNames = row.toNames.map(sidecarStrings) ?? []
        isWithheld = row.withheld
        isClosed = row.closed
        replies = sidecarValues(row.replies?.len(), { row.replies?.get($0) }) {
            Reply(
                id: $0.key, agentName: $0.agentName, isPerson: $0.person, isVerified: $0.verified, text: $0.text,
                isWithheld: $0.withheld, at: sidecarDate(millis: $0.atMillis)
            )
        }
        replyCount = Int(row.replyCount)
    }
}
