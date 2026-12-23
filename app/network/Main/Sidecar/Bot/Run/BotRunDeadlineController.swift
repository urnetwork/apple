//
//  BotRunDeadlineController.swift
//  URnetwork
//
//  The run's deadline and what it understood (DESIGN-UI T33) over the sdk's
//  SidecarRunDeadlineViewController.
//

import Foundation
import URnetworkSdk

struct BotDeadlineScreen: SidecarScreenValue {
    /// A line the agent wrote, and what stands with it: what answers an ask,
    /// why a thing is for later, what an unclear one is taken to be.
    struct Line {
        let text: String
        var detail = ""
    }

    struct Intent {
        let goal: String
        let ask: String
        let done: String
        let asks: [Line]
        let firstPass: [Line]
        let firstPassMinutes: Int
        let later: [Line]
        /// offered beside the ask
        let offers: [Line]
        let unclear: [Line]
    }

    struct Step: Identifiable {
        let id: String
        let title: String
        let minutes: Int
    }

    struct Cut: Identifiable {
        let id: String
        let title: String
        let why: String
        let canMoveBack: Bool
    }

    /// The checks and what the reviewer said are a tool's and a model's words.
    struct Pass {
        /// an SdkSidecarRunResult*
        let kindId: String
        let at: Date?
        let checks: String
        let detail: String
        let review: String
    }

    struct Host: Identifiable {
        let id: String
        let name: String
        let cpuPercent: Int
        let memoryUsedBytes: Int64
        let memoryBytes: Int64
        let diskUsedBytes: Int64
        let diskBytes: Int64
    }

    struct Card {
        let runId: String
        /// a change of the deadline names it
        let revision: Int64
        /// an SdkSidecarRun* phase, one that this build may not know
        let phaseId: String
        /// nil for no deadline, and who set it, an SdkSidecarRunDue*
        let dueAt: Date?
        let dueFromId: String
        let readyAt: Date?
        let overdueMinutes: Int
        let remainingMinutes: Int
        let firstCount: Int
        let firstCheckedCount: Int
        let laterCount: Int
        let laterKeptCount: Int
        let isSkeletonWorking: Bool
        let canChangeDue: Bool
        let canExtend: Bool
        let canStop: Bool
        let canReview: Bool
        let intent: Intent?
        /// the plan's later steps in their order, which the person may change
        let movable: [Step]
        let cuts: [Cut]
        /// the passes that ended, in their order
        let passes: [Pass]
        let hosts: [Host]
        /// of the hosts together, -1 for none
        let cpuPercent: Int

        /// Its time or its first pass is worth a card over the run.
        var isShown: Bool {
            dueAt != nil || readyAt != nil || 0 < overdueMinutes || isSkeletonWorking
        }
    }

    var version: Int64 = 0
    /// whose run it is: the holder follows the session with this
    var agentId = ""
    var card: Card?
    /// the change under way, an SdkSidecarRunAct* or "": no other can be made
    var actId = ""
    /// the last one that was not made, and why
    var failedActId = ""
    var failedReasonId = ""
}

final class BotDeadlineController: SidecarScreenController {
    private let deadline: SdkSidecarRunDeadlineViewController

    init?(_ source: SidecarSource) {
        guard let deadline = source.sidecar.openRunDeadlineViewController(source.api) else { return nil }
        self.deadline = deadline
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = deadline.add(BotDeadlineChanges(changed))
        return { sub?.close() }
    }

    func start() { deadline.start() }
    func stop() { deadline.stop() }
    func close() { deadline.close() }

    func read(after held: BotDeadlineScreen?) -> BotDeadlineScreen? {
        guard let snapshot = deadline.getSnapshot(), snapshot.version != held?.version else { return nil }
        return BotDeadlineScreen(
            version: snapshot.version,
            agentId: snapshot.agentId,
            card: snapshot.card.map(BotDeadlineScreen.Card.init),
            actId: snapshot.act,
            failedActId: snapshot.failedAct,
            failedReasonId: snapshot.failedReason
        )
    }

    // MARK: what the person does. Each returns at once, and names what was
    // drawn: a card that changed since is refused

    func setAgent(_ agentId: String) { deadline.setAgent(agentId) }
    func retry() { deadline.retry() }
    func extend(_ card: BotDeadlineScreen.Card, minutes: Int) {
        deadline.extend(card.runId, revision: card.revision, minutes: minutes)
    }
    func setDue(_ card: BotDeadlineScreen.Card, at due: Date) {
        deadline.setDue(card.runId, revision: card.revision, dueMillis: Int64(due.timeIntervalSince1970 * 1000))
    }
    func removeDue(_ card: BotDeadlineScreen.Card) { deadline.removeDue(card.runId, revision: card.revision) }
    func stopRun(_ card: BotDeadlineScreen.Card) { deadline.stopRun(card.runId, revision: card.revision) }
    func review(_ card: BotDeadlineScreen.Card) { deadline.review(card.runId, revision: card.revision) }
    func moveStep(_ card: BotDeadlineScreen.Card, _ stepId: String, before otherId: String) {
        deadline.moveStep(card.runId, revision: card.revision, stepId: stepId, beforeStepId: otherId)
    }
    func moveBack(_ card: BotDeadlineScreen.Card, _ stepId: String) {
        deadline.moveBack(card.runId, revision: card.revision, stepId: stepId)
    }
}

/// The controller's listener, on an sdk thread.
private final class BotDeadlineChanges: NSObject, SdkSidecarRunDeadlineListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func runDeadlineChanged() {
        changed()
    }
}

private extension BotDeadlineScreen.Card {
    init(_ card: SdkSidecarRunCard) {
        runId = card.runId
        revision = card.revision
        phaseId = card.phase
        dueAt = sidecarDate(millis: card.dueMillis)
        dueFromId = card.dueFrom
        readyAt = sidecarDate(millis: card.readyMillis)
        overdueMinutes = card.overdueMinutes
        remainingMinutes = card.remainingMinutes
        firstCount = card.firstCount
        firstCheckedCount = card.firstCheckedCount
        laterCount = card.laterCount
        laterKeptCount = card.laterKeptCount
        isSkeletonWorking = card.skeletonWorking
        canChangeDue = card.canChangeDue
        canExtend = card.canExtend
        canStop = card.canStop
        canReview = card.canReview
        intent = card.intent.map(BotDeadlineScreen.Intent.init)
        movable = sidecarValues(card.movable?.len(), { card.movable?.get($0) }) {
            .init(id: $0.stepId, title: $0.title, minutes: $0.minutes)
        }
        cuts = sidecarValues(card.cuts?.len(), { card.cuts?.get($0) }) {
            .init(id: $0.stepId, title: $0.title, why: $0.why, canMoveBack: $0.canMoveBack)
        }
        passes = sidecarValues(card.results?.len(), { card.results?.get($0) }) {
            .init(
                kindId: $0.kind, at: sidecarDate(millis: $0.atMillis),
                checks: $0.checks, detail: $0.detail, review: $0.review
            )
        }
        hosts = sidecarValues(card.hosts?.len(), { card.hosts?.get($0) }) {
            .init(
                id: $0.deviceId, name: $0.name, cpuPercent: $0.cpuPercent,
                memoryUsedBytes: $0.memoryUsedBytes, memoryBytes: $0.memoryBytes,
                diskUsedBytes: $0.diskUsedBytes, diskBytes: $0.diskBytes
            )
        }
        cpuPercent = card.cpuPercent
    }
}

private extension BotDeadlineScreen.Intent {
    init(_ intent: SdkSidecarRunIntent) {
        func further(_ list: SdkSidecarRunFurtherList?) -> [BotDeadlineScreen.Line] {
            sidecarValues(list?.len(), { list?.get($0) }) { .init(text: $0.text, detail: $0.why) }
        }
        goal = intent.goal
        ask = intent.ask
        done = intent.done
        asks = sidecarValues(intent.asks?.len(), { intent.asks?.get($0) }) {
            .init(text: $0.text, detail: $0.answered)
        }
        firstPass = (intent.firstPass.map(sidecarStrings) ?? []).map { .init(text: $0) }
        firstPassMinutes = intent.firstPassMinutes
        later = further(intent.later)
        offers = further(intent.also)
        unclear = sidecarValues(intent.unclear?.len(), { intent.unclear?.get($0) }) {
            .init(text: $0.text, detail: $0.takes)
        }
    }
}
