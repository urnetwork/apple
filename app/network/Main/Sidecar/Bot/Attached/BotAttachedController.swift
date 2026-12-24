//
//  BotAttachedController.swift
//  URnetwork
//
//  The runs in sessions of other harnesses open on the person's devices, and
//  the one task that is being sent to such a session, over the sdk's
//  SidecarAttachedRunsViewController (DESIGN-UI T19 to T22).
//

import Foundation
import URnetworkSdk

struct BotAttachedScreen: SidecarScreenValue {
    /// What a harness asks at its own prompt.
    struct Prompt {
        /// an answer names the prompt that was drawn
        let id: String
        /// as the harness shows it: whole
        let text: String
        let deviceName: String
        /// an SdkSidecarAttachedPrompt*
        let stateId: String
        let canAnswer: Bool
    }

    struct Run: SidecarRow {
        let id: String
        let version: Int64
        let deviceName: String
        let session: String
        let project: String
        let harness: String
        let model: String
        let effort: String
        /// what was asked, in the sender's words
        let task: String
        let sentAt: Date?
        /// an SdkSidecarAttached* state
        let stateId: String
        /// a queued one's place, 0 for none yet
        let position: Int
        /// its device has not answered for a while
        let isAway: Bool
        let startsAfterTurn: Bool
        let reason: String
        let tool: String
        /// another program's texts
        let lastWords: String
        let result: String
        let stopReason: String
        let prompt: Prompt?
        let canStop: Bool
        let canSteer: Bool
        /// how it can start instead, an SdkSidecarAttached* way, "" for none
        let switchId: String
        /// an SdkSidecarAttachedAct* on its way
        let sendingId: String
        /// why the last one was not taken, an SdkSidecarAttachedFailed*
        let failedId: String
        /// words that were not taken, to stand where they were typed
        let unsentText: String

        var hasEnded: Bool {
            [SdkSidecarAttachedFinished, SdkSidecarAttachedFailed, SdkSidecarAttachedStopped].contains(stateId)
        }

        /// it asks the person, here
        var isAsking: Bool { prompt?.stateId == SdkSidecarAttachedPromptAnswer }
    }

    struct Session: Identifiable {
        let id: String
        let deviceName: String
        let project: String
        let session: String
        let harness: String
        let model: String
        let effort: String
        /// what it may do without asking, the harness's name for it
        let permission: String
        let isBusy: Bool
    }

    /// A task on its way to a session, and what it still needs.
    struct Send {
        /// what an act of the person names
        let version: Int64
        /// an SdkSidecarAttachedSend*
        let stepId: String
        let task: String
        let sessions: [Session]
        let sessionCount: Int
        let canSearch: Bool
        let query: String
        let hasMore: Bool
        /// the ones that would have a session for the model
        let harnesses: [String]
        /// the harness of the session that was picked
        let harness: String
        /// nil until it is read
        let disclosure: DisclosureText?
        let disclosureShown: KitShown
        let failedId: String
        let canResend: Bool

        /// The composer shows the steps that need nothing of the person.
        var needsPerson: Bool {
            ![SdkSidecarAttachedSendNone, SdkSidecarAttachedSendReading, SdkSidecarAttachedSendSending].contains(stepId)
        }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// what the chat shows: the first sent first
    var open: [Run] = []
    // of all the runs, whatever the rows are limited to
    var needsYouCount = 0
    var workingCount = 0
    var queuedCount = 0
    var endedCount = 0
    var rows = SidecarRows<Run>()
    var canSearch = false
    var query = ""
    var filterId = ""
    var isNoMatch = false
    /// the run that is open, with its texts whole
    var run: Run?
    var send: Send?
    /// the run of the last send that was taken
    var sentRunId = ""
}

final class BotAttachedController: SidecarScreenController {
    private let runs: SdkSidecarAttachedRunsViewController

    init?(_ source: SidecarSource) {
        guard let runs = source.sidecar.openAttachedRunsViewController(source.api) else { return nil }
        self.runs = runs
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = runs.add(BotAttachedChanges(changed))
        return { sub?.close() }
    }

    func start() { runs.start() }
    func stop() { runs.stop() }
    func close() { runs.close() }

    func read(after held: BotAttachedScreen?) -> BotAttachedScreen? {
        sidecarRead(after: held, from: BotAttachedScreen(), since: runs.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.open = sidecarValues(snapshot.open?.len(), { snapshot.open?.get($0) }, BotAttachedScreen.Run.init)
            next.needsYouCount = snapshot.needsYouCount
            next.workingCount = snapshot.workingCount
            next.queuedCount = snapshot.queuedCount
            next.endedCount = snapshot.endedCount
            next.canSearch = snapshot.canSearch
            next.query = snapshot.query
            next.filterId = snapshot.filter
            next.isNoMatch = snapshot.noMatch
            next.run = snapshot.run.map(BotAttachedScreen.Run.init)
            next.send = snapshot.send.map(BotAttachedScreen.Send.init)
            next.sentRunId = snapshot.sentRunId
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(BotAttachedScreen.Run.init)
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func retry() { runs.retry() }
    func loadOlder() { runs.loadOlder() }
    func loadNewer() { runs.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { runs.setAtNewest(isAtNewest) }
    func search(filterId: String, words: String) { runs.search(filterId, words: words) }
    func openRun(_ id: String) { runs.openRun(id) }
    func closeRun() { runs.closeRun() }

    /// Answers the prompt that is shown, for this once.
    func answer(_ run: BotAttachedScreen.Run, _ prompt: BotAttachedScreen.Prompt, isAllowed: Bool) {
        runs.answer(run.id, promptId: prompt.id, allow: isAllowed)
    }

    func steer(_ run: BotAttachedScreen.Run, _ text: String) { runs.steer(run.id, text: text) }
    func switchWay(_ run: BotAttachedScreen.Run) { runs.switch(to: run.id, whenBusy: run.switchId) }
    func stopRun(_ run: BotAttachedScreen.Run) { runs.stopRun(run.id) }

    /// `offerId` names the open session that a list of models showed.
    func send(offerId: String, task: String) {
        runs.send(offerId, model: "", effort: "", whenBusy: "", task: task)
    }

    // of the send, by the version of it that is shown
    func cancelSend() { runs.cancelSend() }
    func searchSessions(_ words: String) { runs.searchSessions(words) }
    func choose(_ session: BotAttachedScreen.Session, of send: BotAttachedScreen.Send) {
        runs.chooseSession(send.version, key: session.id)
    }
    func understand(_ send: BotAttachedScreen.Send) { runs.understand(send.version) }
    func resend(_ send: BotAttachedScreen.Send) { runs.resend(send.version) }
    func retryDisclosure() { runs.retryDisclosure() }
}

/// The controller's listener, on an sdk thread.
private final class BotAttachedChanges: NSObject, SdkSidecarAttachedRunsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func attachedRunsChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension BotAttachedScreen.Run {
    init(_ run: SdkSidecarAttachedRun) {
        id = run.key
        version = run.version
        deviceName = run.device
        session = run.session
        project = run.project
        harness = run.harness
        model = run.modelName
        effort = run.effort
        task = run.task
        sentAt = sidecarDate(millis: run.sentMillis)
        stateId = run.state
        position = run.position
        isAway = run.away
        startsAfterTurn = run.afterTurn
        reason = run.reasonText
        tool = run.tool
        lastWords = run.lastWords
        result = run.result
        stopReason = run.stopReason
        prompt = run.prompt.map {
            .init(
                id: $0.id_, text: $0.text, deviceName: $0.device, stateId: $0.state, canAnswer: $0.canAnswer
            )
        }
        canStop = run.canStop
        canSteer = !run.steer.isEmpty
        switchId = run.switchTo
        sendingId = run.sending
        failedId = run.failedReason
        unsentText = run.unsentText
    }
}

private extension BotAttachedScreen.Session {
    init(_ session: SdkSidecarAttachedSession) {
        id = session.key
        deviceName = session.device
        project = session.project
        self.session = session.session
        harness = session.harness
        model = session.modelName
        effort = session.effort
        permission = session.permission
        isBusy = session.busy
    }
}

private extension BotAttachedScreen.Send {
    init(_ send: SdkSidecarAttachedSend) {
        version = send.version
        stepId = send.step
        task = send.task
        sessions = sidecarValues(
            send.sessions?.len(), { send.sessions?.get($0) }, BotAttachedScreen.Session.init
        )
        sessionCount = send.sessionCount
        canSearch = send.canSearch
        query = send.query
        hasMore = send.hasMore
        harnesses = send.harnesses.map(sidecarStrings) ?? []
        harness = send.session?.harness ?? ""
        disclosure = send.disclosure.map(DisclosureText.init)
        disclosureShown = KitShown(send.disclosureRead)
        failedId = send.failedReason
        canResend = send.canResend
    }
}
