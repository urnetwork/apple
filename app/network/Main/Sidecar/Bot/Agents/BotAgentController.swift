//
//  BotAgentController.swift
//  URnetwork
//
//  One agent (DESIGN-UI T8) over the sdk's SidecarAgentViewController.
//

import Combine
import SwiftUI
import URnetworkSdk

struct BotAgentScreen: SidecarScreenValue {
    /// What it is and does. Its words are the agent's or its harness's.
    struct Facts {
        let hostName: String
        let harness: String
        let model: String
        /// how much structure its harness gives it, by the harness's own word
        let strength: String
        /// its session that is open here, "" for none
        let openAgentId: String
        /// an SdkSidecarAgentState*
        let stateId: String
        let activity: String
        /// what its run did so far; nil where that reports a plan or its device
        /// doesn't say
        var counts: BotWorkCounts?
        let task: String
        /// the agent that started it, "" for the person
        let parentName: String
        let isRetired: Bool
        var isStopped = false
        let isTrusted: Bool
        let startedAt: Date?
    }

    /// The end of the agent, which the person alone asks for.
    struct End: Equatable {
        /// it works on this device
        var isOffered = false
        var isRunning = false
        /// an SdkSidecarAgentEnd*
        var outcomeId = SdkSidecarAgentEndNone
        /// it left the lists too: false while the network can't be reached
        var hasLeft = false

        var isDone: Bool { outcomeId == SdkSidecarAgentEndDone }
    }

    struct Summary {
        let text: String
        let at: Date?
        let isWithheld: Bool
    }

    struct Thread: Identifiable {
        let id: String
        /// the agents it is with, and whether the person is in it: neither for
        /// a thread to every agent
        let names: [String]
        let isWithPerson: Bool
        let messageCount: Int
        let isClosed: Bool
        let at: Date?
    }

    struct Run: Identifiable {
        let id: String
        let model: String
        let at: Date?
        let entryCount: Int
        /// it is open on this device
        let isOpen: Bool
    }

    /// Whether its session may use the skill library, from its next search on.
    struct SkillLibrary: Equatable {
        var isOn = false
        /// why the last change of it wasn't saved, "" for none, with the core's
        /// words
        var errorId = ""
        var errorText = ""
    }

    /// The thread that is open, nil until it is read.
    struct Open {
        let key: String
        let shown: KitShown
        let item: BotFeedScreen.Item?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// nil until it is read
    var facts: Facts?
    /// the newest first, and how many there are of each
    var summaries: [Summary] = []
    var threads: [Thread] = []
    var threadCount = 0
    var children: [BotFeedScreen.Agent] = []
    var childCount = 0
    var runsShown = KitShown.loading
    var runs: [Run] = []
    var runCount = 0
    var canMessage = false
    var end = End()
    /// nil where it has no such switch: it leads no session of this device, or
    /// the device keeps no library
    var skillLibrary: SkillLibrary?
    var open: Open?
}

final class BotAgentController: SidecarScreenController {
    private let agent: SdkSidecarAgentViewController

    init?(_ source: SidecarSource, name: String) {
        guard let agent = source.sidecar.openAgentViewController(source.api, name: name) else { return nil }
        self.agent = agent
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = agent.add(BotAgentChanges(changed))
        return { sub?.close() }
    }

    func start() { agent.start() }
    func stop() { agent.stop() }
    func close() { agent.close() }

    func read(after held: BotAgentScreen?) -> BotAgentScreen? {
        guard let snapshot = agent.getSnapshot(), snapshot.version != held?.version else { return nil }
        return BotAgentScreen(snapshot)
    }

    // MARK: what the person does. Each returns at once

    func retry() { agent.retry() }
    func openThread(_ key: String) { agent.openThread(key) }
    func closeThread() { agent.closeThread() }
    /// For good, once the person said yes to it.
    func end() { agent.end() }
    func setSkillLibraryOn(_ isOn: Bool) { agent.setSkillLibraryOn(isOn) }
}

/// The controller's listener, on an sdk thread.
private final class BotAgentChanges: NSObject, SdkSidecarAgentListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func agentChanged() {
        changed()
    }
}

// MARK: from the sdk's values

extension BotAgentScreen {
    init(_ snapshot: SdkSidecarAgentSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        facts = snapshot.facts.map(Facts.init)
        summaries = sidecarValues(snapshot.summaries?.len(), { snapshot.summaries?.get($0) }) {
            Summary(text: $0.text, at: sidecarDate(millis: $0.atMillis), isWithheld: $0.withheld)
        }
        threads = sidecarValues(snapshot.threads?.len(), { snapshot.threads?.get($0) }) {
            Thread(
                id: $0.key, names: $0.names.map(sidecarStrings) ?? [], isWithPerson: $0.person,
                messageCount: Int($0.messageCount), isClosed: $0.closed, at: sidecarDate(millis: $0.lastMillis)
            )
        }
        threadCount = Int(snapshot.threadCount)
        children = sidecarValues(snapshot.children?.len(), { snapshot.children?.get($0) }, BotFeedScreen.Agent.init)
        childCount = Int(snapshot.childCount)
        runsShown = KitShown(snapshot.runsRead)
        runs = sidecarValues(snapshot.runs?.len(), { snapshot.runs?.get($0) }) {
            Run(
                id: $0.key, model: $0.modelName, at: sidecarDate(millis: $0.lastMillis), entryCount: Int($0.entryCount),
                isOpen: $0.open
            )
        }
        runCount = Int(snapshot.runCount)
        canMessage = snapshot.canMessage
        end = End(
            isOffered: snapshot.canEnd, isRunning: snapshot.ending, outcomeId: snapshot.endOutcome,
            hasLeft: snapshot.endRetired
        )
        if snapshot.canSetSkillLibrary {
            skillLibrary = SkillLibrary(
                isOn: snapshot.skillLibraryOn, errorId: snapshot.skillLibraryErrorId,
                errorText: snapshot.skillLibraryErrorText
            )
        }
        if !snapshot.openThreadKey.isEmpty {
            open = Open(
                key: snapshot.openThreadKey, shown: KitShown(snapshot.threadRead),
                item: snapshot.thread.map(BotFeedScreen.Item.init)
            )
        }
    }
}

private extension BotAgentScreen.Facts {
    init(_ facts: SdkSidecarAgentFacts) {
        hostName = facts.hostName
        harness = facts.harness
        model = facts.modelName
        strength = facts.strength
        openAgentId = facts.openAgentId
        stateId = facts.state
        activity = facts.activity
        counts = facts.counts.map(BotWorkCounts.init)
        task = facts.task
        parentName = facts.parentName
        isRetired = facts.retired
        isStopped = facts.stopped
        isTrusted = facts.trusted
        startedAt = sidecarDate(millis: facts.startedAtMillis)
    }
}

// MARK: its pages

/// The controllers of one agent, which its page and the pages of what it has
/// share: the agent, and the sessions a run of it is taken up through (T10).
@MainActor
final class BotAgentPages: ObservableObject {
    let agent: BotHolder<BotAgentController>
    let sessions = BotHolder(BotSessionsController.init)

    private var places: Set<UUID> = []

    init(name: String) {
        agent = BotHolder { BotAgentController($0, name: name) }
    }

    func follow(_ host: SidecarHost, isShown: Bool, in place: UUID) {
        if isShown {
            places.insert(place)
        } else {
            places.remove(place)
        }
        let id = host.ready.map { AnyHashable($0.id) }
        agent.follow(host.source, id: id, isShown: !places.isEmpty)
        sessions.follow(host.source, id: id, isShown: !places.isEmpty)
    }
}

/// The agents whose pages are open. It keeps none alive: an agent's
/// controllers go with the last page of it.
@MainActor
final class BotAgentsOpen: ObservableObject {
    private struct Held {
        weak var pages: BotAgentPages?
    }

    private var held: [String: Held] = [:]

    func pages(_ name: String) -> BotAgentPages {
        if let pages = held[name]?.pages {
            return pages
        }
        held = held.filter { $0.value.pages != nil }
        let pages = BotAgentPages(name: name)
        held[name] = Held(pages: pages)
        return pages
    }
}
