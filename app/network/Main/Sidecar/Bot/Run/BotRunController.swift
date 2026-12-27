//
//  BotRunController.swift
//  URnetwork
//
//  The run around its transcript (DESIGN-UI T1) over the sdk's
//  SidecarBotRunViewController: the session shown, its model, the message
//  being written, and the sheets that change them.
//

import Foundation
import URnetworkSdk

struct BotRunScreen: SidecarScreenValue {
    struct Session {
        let agentId: String
        /// "" before its first run
        let runId: String
        let name: String
        let isRunning: Bool
        /// it read content from outside
        let isTainted: Bool
        /// the task type its model was picked for
        let taskId: String
        /// "strong" or "weak" as its model was measured, "" where it was not
        let strengthId: String
        /// 0 where it isn't known, and then there is no percent
        let contextWindow: Int64
        let contextPercent: Int64
        let isContextNearFull: Bool
        /// the app closed while its agent was at work, and nothing went on since
        var isCutOff = false
    }

    struct Model {
        let name: String
        let shortName: String
        /// whose plan of the person's own answers, "" for none
        let planName: String
        /// an SdkSidecarBotModelSeen*
        let seenId: String
        /// an SdkSidecarBotHold*, "" while it can be sent to
        let holdId: String
        /// the model on this device that can be used instead, "" for none
        let localModel: String
        /// after Stop it may still finish its answer, which is paid for
        let isStopCharged: Bool
    }

    /// What the next session starts with.
    struct Next {
        /// another model that goes on where the first one fails, "" for none
        var fallback = ""
        var isSingleAttempt = false
    }

    struct Notice: Equatable {
        /// an SdkSidecarBotNotice*
        let id: String
        let text: String
        /// an SdkSidecarBotFailed*, "" for a cause this build doesn't know
        var failedId = ""
    }

    struct ModelChange {
        /// confirming names it
        let version: Int64
        /// an SdkSidecarBotModelChange*
        let stateId: String
        /// as every screen names it, or its id
        let fromModelName: String
        let toModel: String
        let toModelName: String
        let contextTokens: Int64
        let writeNanoUsd: Int64
        let readNanoUsd: Int64
        let cachedPercent: Int64
        let isOffline: Bool
        /// as a notice's
        let failedId: String
    }

    struct Compact {
        /// an SdkSidecarBotCompact*
        let stateId: String
        let contextTokens: Int64
        let contextWindow: Int64
        let focus: String
        let hasFailed: Bool
        let isOffline: Bool
        /// as a notice's
        let failedId: String
    }

    /// A page that a command opens, with what is looked for there.
    struct Open: Equatable {
        /// an SdkSidecarBotCommand*
        let id: String
        let text: String
    }

    struct FirstPass: Equatable {
        let agentId: String
        let runId: String
    }

    var version: Int64 = 0
    /// of the harness, which is loading while it opens
    var shown = KitShown.loading
    /// nil for none: the next message starts one
    var session: Session?
    /// nil while it isn't known
    var model: Model?
    /// of a person who has no model, while no session is open
    var noModel: ModelNone?
    var next = Next()
    /// nil while they aren't read
    var agentCount: Int?
    var agentsWait = false
    var balanceNanoUsd: Int64?
    /// the field takes it wherever `draftVersion` is another: the message was
    /// sent, or it was a command
    var draft = ""
    var draftVersion: Int64 = 0
    var isDraftTooLong = false
    /// what is typed can become these, SdkSidecarBotCommand* values
    var commands: [String] = []
    var canSend = false
    /// the agent is at work: a message can also wait for all of it
    var canQueue = false
    var canStop = false
    /// the session was cut off and can go on now
    var canGoOn = false
    var isSending = false
    var notice: Notice?
    var modelChange: ModelChange?
    var compact: Compact?
    var open: Open?
    var firstPass: FirstPass?
    var acts = BotRunActs()
}

final class BotRunController: SidecarScreenController {
    private let run: SdkSidecarBotRunViewController

    init?(_ source: SidecarSource) {
        guard let run = source.sidecar.openBotRunViewController(
            source.api, workspaceDirectory: BotWorkspace.path, mobile: BotWorkspace.isMobile
        ) else { return nil }
        self.run = run
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = run.add(BotRunChanges(changed))
        return { sub?.close() }
    }

    func start() { run.start() }
    func stop() { run.stop() }
    func close() { run.close() }

    func read(after held: BotRunScreen?) -> BotRunScreen? {
        guard let snapshot = run.getSnapshot(), snapshot.version != held?.version else { return nil }
        var next = BotRunScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.session = snapshot.session.map(BotRunScreen.Session.init)
        next.model = snapshot.model.map(BotRunScreen.Model.init)
        next.noModel = snapshot.noModel.map(ModelNone.init)
        next.next = snapshot.next.map { .init(fallback: $0.fallback, isSingleAttempt: $0.singleAttempt) } ?? .init()
        next.agentCount = snapshot.hasAgentCount ? Int(snapshot.agentCount) : nil
        next.agentsWait = snapshot.agentsWait
        next.balanceNanoUsd = snapshot.hasBalance ? snapshot.balanceNanoUsd : nil
        next.draft = snapshot.draft
        next.draftVersion = snapshot.draftVersion
        next.isDraftTooLong = 0 < snapshot.draftOverByteCount
        next.commands = snapshot.commands.map(sidecarStrings) ?? []
        next.canSend = snapshot.canSend
        next.canQueue = snapshot.canQueue
        next.canStop = snapshot.canStop
        next.canGoOn = snapshot.canGoOn
        next.isSending = !snapshot.sendingMode.isEmpty
        next.notice = snapshot.notice.map(BotRunScreen.Notice.init)
        next.modelChange = snapshot.modelChange.map(BotRunScreen.ModelChange.init)
        next.compact = snapshot.compact.map(BotRunScreen.Compact.init)
        next.open = snapshot.open.map { .init(id: $0.id_, text: $0.text) }
        next.firstPass = snapshot.firstPass.map { .init(agentId: $0.agentId, runId: $0.runId) }
        next.acts = snapshot.acts.map { BotRunActs($0) } ?? .init()
        return next
    }

    // MARK: what the person does. Each returns at once

    func setForeground(_ isForeground: Bool) { run.setForeground(isForeground) }
    func retry() { run.retry() }
    /// Another session of this device's harness, "" for a new one.
    func show(agentId: String) { run.setAgent(agentId) }

    func setDraft(_ text: String) { run.setDraft(text) }
    func sendMessage() { run.send() }
    /// The message waits for all of the work under way.
    func queue() { run.queue() }
    func stopTurn() { run.stopTurn() }
    /// The run goes on without it.
    func stopJob(_ jobId: String) { run.stopJob(jobId) }
    /// Its text comes back into the draft.
    func takeBack(_ message: BotQueuedMessage) { run.takeBack(message.id) }
    /// Has a session that was cut off go on, with `words` as the person's message.
    /// What the composer holds stays.
    func goOn(_ words: String) { run.go(on: words) }
    func dismissNotice() { run.dismissNotice() }
    func runCommand(_ id: String) { run.runCommand(id) }
    /// The page that a command asked for is open.
    func screenOpened() { run.screenOpened() }

    func setTask(_ taskId: String) { run.setTask(taskId) }
    func setFallback(_ model: String) { run.setFallback(model) }
    func setSingleAttempt(_ isSingle: Bool) { run.setSingleAttempt(isSingle) }
    func chooseModel(_ name: String) { run.chooseModel(name) }
    func chooseLocalModel(_ name: String) { run.chooseLocalModel(name) }
    func confirmModel(_ version: Int64) { run.confirmModel(version) }
    func cancelModel() { run.cancelModel() }

    func openCompact() { run.openCompact() }
    func closeCompact() { run.closeCompact() }
    func compact(keeping focus: String) { run.compact(focus) }

    func firstPassTold(_ first: BotRunScreen.FirstPass) { run.firstPassTold(first.agentId, runId: first.runId) }
}

/// Where the agents have their files: a folder of the app's own.
enum BotWorkspace {
    #if os(macOS)
    static let isMobile = false
    #else
    static let isMobile = true
    #endif
    static var path: String { folder(in: .applicationSupportDirectory).path(percentEncoded: false) }

    /// Not among the caches: iOS empties those when storage is low, and work
    /// that nobody saved elsewhere would go with them. Where it can't be made
    /// the harness says that a session couldn't start.
    static func folder(in base: URL) -> URL {
        var folder = base.appending(path: "harness", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return folder
    }
}

/// The controller's listener, on an sdk thread.
private final class BotRunChanges: NSObject, SdkSidecarBotRunListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func botRunChanged() {
        changed()
    }
}

private extension BotRunScreen.Session {
    init(_ session: SdkSidecarBotRunSession) {
        agentId = session.agentId
        runId = session.runId
        name = session.name
        isRunning = session.running
        isTainted = session.tainted
        taskId = session.taskId
        strengthId = session.strengthId
        contextWindow = session.contextWindow
        contextPercent = session.contextPercent
        isContextNearFull = session.contextNearFull
        isCutOff = session.cutOff
    }
}

private extension BotRunScreen.Model {
    init(_ model: SdkSidecarBotRunModel) {
        name = model.name
        shortName = model.shortName
        planName = model.planName
        seenId = model.seen
        holdId = model.holdReason
        localModel = model.localModel
        isStopCharged = model.stopCharged
    }
}

extension BotRunScreen.Notice {
    init(_ notice: SdkSidecarBotRunNotice) {
        self.init(id: notice.id_, text: notice.text, failedId: notice.failedId)
    }
}

private extension BotRunScreen.ModelChange {
    init(_ change: SdkSidecarBotRunModelChange) {
        version = change.version
        stateId = change.state
        fromModelName = change.fromModelName.isEmpty ? change.fromModel : change.fromModelName
        toModel = change.toModel
        toModelName = change.toModelName.isEmpty ? change.toModel : change.toModelName
        contextTokens = change.contextTokens
        writeNanoUsd = change.writeNanoUsd
        readNanoUsd = change.readNanoUsd
        cachedPercent = change.cachedPercent
        isOffline = change.offline
        failedId = change.failedId
    }
}

private extension BotRunScreen.Compact {
    init(_ compact: SdkSidecarBotRunCompact) {
        stateId = compact.state
        contextTokens = compact.contextTokens
        contextWindow = compact.contextWindow
        focus = compact.focus
        hasFailed = compact.failed
        isOffline = compact.offline
        failedId = compact.failedId
    }
}
