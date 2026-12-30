//
//  BotThreadController.swift
//  URnetwork
//
//  A run's transcript (DESIGN-UI T1) over the sdk's
//  SidecarSessionThreadViewController. All of its text is someone else's
//  words: nothing here reads it as markup.
//

import Foundation
import URnetworkSdk

struct BotThreadScreen: SidecarScreenValue {
    /// A part of a tool's whole output, `offset` bytes in.
    struct Output: Equatable {
        let key: String
        let offset: Int64
        let shown: KitShown
        let text: String
        let nextOffset: Int64
        let byteCount: Int64
    }

    /// What this device can tell the agent of another harness. Nothing for its
    /// own, whose run's controller takes that.
    struct Can: Equatable {
        var prompt = false
        /// also what waits until the agent has no more work
        var steer = false
        var stop = false
        var answer = false
        var stopJob = false
        var takeBack = false
    }

    /// What became of what the person told it.
    struct Told: Equatable {
        var isSending = false
        /// how many texts arrived since the thread opened
        var sentCount: Int64 = 0
        var isStopping = false
        /// the dialog whose answer is on its way, "" for none
        var answeringId = ""
        /// the last that failed, an SdkSidecarThreadTold*, and why, an
        /// SdkSidecarThreadTell*; "" for none
        var failedActId = ""
        var failedId = ""
        /// the dialog, for an answer that failed
        var requestId = ""
    }

    struct NotChecked: Equatable, Identifiable {
        let id: String
        let deviceName: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// its agent is followed as it works
    var isLive = false
    /// the connection to it is lost, and comes back by itself
    var isReconnecting = false
    /// the link to its harness ended, and why, "" for no reason that is known
    var isEnded = false
    var linkErrorId = ""
    var can = Can()
    var told = Told()
    /// its files open on its own device alone
    var hasFilesElsewhere = false
    /// removed devices whose entries nobody checked, one for each
    var notChecked: [NotChecked] = []
    var rows = SidecarRows<BotThreadRow>()
    /// what waits on the person, whole
    var waiting: [BotThreadRow] = []
    /// an SdkSidecarThreadStopAsking*, "" where no card tells of a device that
    /// was away
    var stopAskingId = ""
    var isRunning = false
    /// what the agent hasn't been given yet, in the order in which it is. From
    /// a device from before it, only the person's texts are in `waitingToGo`
    var queued: [BotQueuedMessage] = []
    var waitingToGo: [String] = []
    /// of a session elsewhere: the bot's own are its run's
    var acts = BotRunActs()
    var isOlderUnavailable = false
    /// earlier messages are still on their way here
    var isIncomplete = false
    var output: Output?
}

/// One row. Its text is in the rows' `texts`, since it may still grow.
struct BotThreadRow: SidecarRow, Equatable {
    let id: String
    let version: Int64
    /// an SdkSidecarThread* kind
    let kindId: String
    /// the text goes on from the row before it
    let continues: Bool
    let isWriting: Bool
    /// a person wrote it, not a program, a job or another agent
    let isPerson: Bool
    /// whose words they are where a teammate wrote them, "" for a teammate
    /// without a name; nil for everybody else
    var guestName: String?
    /// text from outside, which the run read
    let isUntrusted: Bool
    /// an SdkSidecarThreadGone* for a row whose text isn't there, "" for others
    let goneId: String
    let part: BotThreadPart?
    /// the run it is of, and what the record keeps of it: "" while there is
    /// nothing to erase
    var runId = ""
    var entryIds = ""
    /// for a screen reader alone: the line over the thread says it once
    var isNotChecked = false
    /// the device that erased a hidden one
    var goneDeviceName = ""

    /// The sdk never gives other content under the same key and version.
    static func == (left: BotThreadRow, right: BotThreadRow) -> Bool {
        left.id == right.id && left.version == right.version
    }
}

/// What a row has beside or in place of its text.
enum BotThreadPart {
    case tool(BotThreadTool)
    case status(BotThreadStatus)
    case approval(BotThreadApproval)
    case request(BotThreadRequest)
    case plan(BotThreadPlan)
    case review(BotThreadReview)
    case result(BotThreadResult)
    case line(BotThreadLine)
}

struct BotThreadTool {
    struct DiffLine {
        let text: String
        let isAdded: Bool
        let isRemoved: Bool
    }

    struct Diff {
        let lines: [DiffLine]
        let addedCount: Int
        let removedCount: Int
        let omittedLineCount: Int
    }

    /// `url` is an https link that opens when the person asks, or ""
    struct Found {
        let title: String
        let url: String
        let site: String
        let excerpt: String
    }

    struct Search {
        let results: [Found]
        let nanoUsd: Int64
        let disclosureId: String
        /// who answered and an SdkSidecarModelTier*, "" of an older core
        var providerName = ""
        var tierId = ""
        /// who was asked before that, the first one first
        var passedOver: [Passed] = []
    }

    /// A company that a search left for the next. It may have read the search too.
    struct Passed {
        let providerName: String
        /// an SdkSidecarThreadSearchPassed*
        let reasonId: String
    }

    /// An email that the call read. All of it is other people's text.
    struct Mail {
        /// the inbox it came to
        let address: String
        let sender: String
        let subject: String
    }

    /// Events that the call was to add and that no linked calendar took. The
    /// titles are the agent's words, and there can be fewer than events.
    struct NotAdded {
        let count: Int
        let titles: [String]
        /// what opens their card, "" where none can be added by hand
        var offer = ""
    }

    let callId: String
    let name: String
    let summary: String
    /// an SdkSidecarThreadTool* state
    let stateId: String
    /// -1 where it isn't known
    let durationMillis: Int64
    /// of the output's beginning, which the row leaves out
    let omittedLineCount: Int
    let canReadOutput: Bool
    /// what it runs as in the background, "" for none
    var jobId = ""
    let diff: Diff?
    let search: Search?
    /// what became of a parked one, once that was decided
    let parkedOutcomeId: String
    /// what it waits for, or was refused for want of, an
    /// SdkSidecarThreadNeeds*, and for a file its path
    var needsId = ""
    var needsOf = ""
    var mail: Mail?
    var notAdded: NotAdded?
}

struct BotThreadStatus {
    let model: String
    /// how its model was seen: local, A1, A2, AP or none; "" where not known
    let seenId: String
    let nanoUsd: Int64
    let runNanoUsd: Int64
    let mentorCount: Int
    let mentorNanoUsd: Int64
    let attempt: Int
    /// the tier that the call had, an SdkSidecarModelTier*, who ran it, and who
    /// holds the machine
    var tierId = ""
    var providerName = ""
    var holder = ""
}

struct BotThreadApproval {
    let approvalId: String
    /// all of what is approved. Its text is cut where it is shortened, which
    /// the card says
    let request: PendingApproval
    let isShortened: Bool
    let isTainted: Bool
    /// "" while it waits, else approved, denied, expired, cancelled or resolved
    let stateId: String
    /// this device's own check decided it, not the person
    let isAutomatic: Bool
    let note: String
    /// the agent goes on meanwhile
    let isParked: Bool
    /// a new request took its place
    let isChanged: Bool
    /// the person's other devices that can decide it, and whether there are
    /// more
    var devices: [String] = []
    var hasMoreDevices = false
    /// the person answered it on this device, and the answer goes out by itself
    /// once the network takes it
    var isUnsent = false
}

/// A dialog. One of this device's own run that waits is BotRequestsScreen's.
struct BotThreadRequest {
    let title: String
    let message: String
    let isClosed: Bool
    var requestId = ""
    /// an SdkSidecarRunRequest* kind
    var kindId = ""
    var options: [String] = []
    var placeholder = ""
    /// of a delivery (T70), whose own approval is the card to show
    var isDeliveryReview = false
    /// nobody can tell whether the call that failed was charged; the message
    /// doesn't say it
    var maybeCharged = false
    /// an SdkSidecarRunPurpose* of the harness's own question, "" for any other,
    /// and what each of the options does, an SdkSidecarRunChoice*
    var purposeId = ""
    var choiceIds: [String] = []
}

struct BotThreadPlan {
    /// `stateId` is todo, doing, done, failed, skipped or blocked
    struct Step: Identifiable {
        let id: String
        let title: String
        let note: String
        let stateId: String
    }

    let goal: String
    let isNewGoal: Bool
    let steps: [Step]
    let totalCount: Int
    let doneCount: Int
    let addedCount: Int
    let failedCount: Int
    let skippedCount: Int
    let blockedCount: Int
    /// the steps at work at once, 0 for fewer than two
    let togetherCount: Int
}

struct BotThreadReview {
    let model: String
    let nanoUsd: Int64
    let isPassed: Bool
    /// an SdkSidecarReviewSeverity*
    let severityId: String
    let reasons: [BotVerdict.Reason]
}

struct BotThreadResult {
    struct Attempt {
        let index: Int
        let status: String
        let nanoUsd: Int64
    }

    /// Something the run left open, which T35 has by its id where it can be
    /// opened.
    struct LeftOpen: Identifiable {
        let id: String
        let title: String
        let why: String
        let isUntrusted: Bool
        let canOpen: Bool
    }

    /// passed, failed or none
    let checkId: String
    let checkDetail: String
    let attempts: [Attempt]
    let leftOpen: [LeftOpen]
    let remembered: [String]
    /// three tries failed: offer another with a stronger model
    let canRetry: Bool
}

/// `whatId` is an SdkSidecarThreadLine*, which says what the others hold.
struct BotThreadLine {
    let whatId: String
    let text: String
    let detail: String
    let first: Int64
    let second: Int64
    /// what the run waited for, "" where nobody said
    var causeId = ""
    /// why the run or its compacting failed, an SdkSidecarThreadFailed*; ""
    /// for a cause this build doesn't know
    var failedId = ""
}

final class BotThreadController: SidecarScreenController {
    private let thread: SdkSidecarSessionThreadViewController

    /// The transcript of the session that `agentId` has open.
    init?(_ source: SidecarSource, agentId: String) {
        guard let thread = source.sidecar.openSessionThreadViewController(source.api, agentId: agentId, runId: "")
        else { return nil }
        self.thread = thread
    }

    /// The transcript of a session that another harness holds, by a link of
    /// its own, which closing it ends.
    init?(_ source: SidecarSource, session: BotRemoteSession) {
        guard let thread = source.sidecar.openHarnessThreadViewController(
            source.api, harnessId: session.harnessId, agentId: session.agentId, runId: session.runId
        ) else { return nil }
        self.thread = thread
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = thread.add(BotThreadChanges(changed))
        return { sub?.close() }
    }

    func start() { thread.start() }
    func stop() { thread.stop() }
    func close() { thread.close() }

    func read(after held: BotThreadScreen?) -> BotThreadScreen? {
        sidecarRead(after: held, from: BotThreadScreen(), since: thread.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.isLive = snapshot.follow == SdkSidecarThreadLive
            next.isReconnecting = snapshot.follow == SdkSidecarThreadReconnecting
            next.isEnded = snapshot.follow == SdkSidecarThreadEnded
            next.linkErrorId = snapshot.linkErrorId
            next.can = snapshot.can.map(BotThreadScreen.Can.init) ?? .init()
            next.told = snapshot.told.map(BotThreadScreen.Told.init) ?? .init()
            next.hasFilesElsewhere = snapshot.filesElsewhere
            next.notChecked = sidecarValues(snapshot.notChecked?.len(), { snapshot.notChecked?.get($0) }) {
                .init(id: $0.deviceId, deviceName: $0.deviceName)
            }
            // an approval's whole text crosses once, not again with each word
            // that is written beside it
            let waiting = next.waiting
            next.waiting = sidecarValues(snapshot.waiting?.len(), { snapshot.waiting?.get($0) }) { row in
                waiting.first { row.version != 0 && $0.id == row.key && $0.version == row.version } ?? BotThreadRow(row)
            }
            next.stopAskingId = snapshot.stopAskingId
            next.isRunning = snapshot.running
            next.waitingToGo = (snapshot.steering.map(sidecarStrings) ?? []) + (snapshot.followUp.map(sidecarStrings) ?? [])
            next.queued = sidecarValues(snapshot.queued?.len(), { snapshot.queued?.get($0) }) {
                BotQueuedMessage(id: $0.id_, howId: $0.how, text: $0.text, canTakeBack: $0.canTakeBack)
            }
            next.acts = snapshot.acts.map { BotRunActs($0) } ?? .init()
            next.isOlderUnavailable = snapshot.olderUnavailable
            next.isIncomplete = snapshot.incomplete
            next.output = snapshot.output.map { BotThreadScreen.Output($0, held: next.output) }
            return next.rows.apply(snapshot.list, texts: snapshot.texts) { index in
                snapshot.rows?.get(index).map(BotThreadRow.init)
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func loadOlder() { thread.loadOlder() }
    func loadNewer() { thread.loadNewer() }
    func goToNewest() { thread.goToNewest() }
    func setAtNewest(_ isAtNewest: Bool) { thread.setAtNewest(isAtNewest) }
    func refresh() { thread.refresh() }
    func readOutput(_ key: String, from offset: Int64 = 0) { thread.readOutput(key, offset: offset) }
    func closeOutput() { thread.closeOutput() }
    /// Answers no card: from now on nothing waits because of the device that was
    /// away.
    func stopAskingAway() { thread.stopAskingAway() }

    // what goes to the agent of another harness, which `told` says the fate of

    /// `howId` is an SdkSidecarThreadSay*.
    func say(_ text: String, howId: String) { thread.say(howId, text: text) }
    func stopTurn() { thread.stopTurn() }
    func stopJob(_ jobId: String) { thread.stopJob(jobId) }
    func takeBack(_ message: BotQueuedMessage) { thread.takeBack(message.id) }
    func answer(_ requestId: String, _ answer: BotThreadAnswer) {
        thread.answerDialog(requestId, responseJson: answer.json)
    }
}

/// What the person answered a dialog with, as the sdk reads it.
enum BotThreadAnswer {
    case value(String)
    case confirmed(Bool)
    case cancelled

    private struct Wire: Encodable {
        var value: String?
        var confirmed: Bool?
        var cancelled: Bool?
    }

    var json: String {
        let wire: Wire
        switch self {
        case .value(let value): wire = Wire(value: value)
        case .confirmed(let isConfirmed): wire = Wire(confirmed: isConfirmed)
        case .cancelled: wire = Wire(cancelled: true)
        }
        // three optional fields always encode; "" is no answer to the sdk
        return (try? JSONEncoder().encode(wire)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

/// The controller's listener, on an sdk thread.
private final class BotThreadChanges: NSObject, SdkSidecarThreadListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func threadChanged() {
        changed()
    }
}

// MARK: from the sdk's rows

private extension BotThreadScreen.Can {
    init(_ can: SdkSidecarThreadCan) {
        self.init(
            prompt: can.prompt, steer: can.steer, stop: can.stop, answer: can.answer, stopJob: can.stopJob,
            takeBack: can.takeBack
        )
    }
}

private extension BotThreadScreen.Told {
    init(_ told: SdkSidecarThreadTold) {
        self.init(
            isSending: told.sending, sentCount: told.sentCount, isStopping: told.stopping,
            answeringId: told.answeringId, failedActId: told.failed, failedId: told.failedId,
            requestId: told.requestId
        )
    }
}

private extension BotThreadScreen.Output {
    /// The one held where its place and its size say that it is the same, so
    /// that a long text crosses once.
    init(_ output: SdkSidecarThreadOutput, held: BotThreadScreen.Output?) {
        if let held, held.shown.body == .content, output.state == SdkSidecarReadContent, held.key == output.key,
           held.offset == output.offset, held.nextOffset == output.nextOffset, held.byteCount == output.byteCount {
            self = held
            return
        }
        self.init(
            key: output.key,
            offset: output.offset,
            shown: KitShown(body: KitBody(readState: output.state)),
            text: output.text,
            nextOffset: output.nextOffset,
            byteCount: output.byteCount
        )
    }
}

extension BotThreadRow {
    init(_ row: SdkSidecarThreadRow) {
        id = row.key
        version = row.version
        kindId = row.kind
        continues = row.continues
        isWriting = row.writing
        // a teammate's words are never the person's own
        isPerson = row.person && !row.isGuest
        guestName = row.isGuest ? row.guestName : nil
        isUntrusted = row.untrusted
        goneId = row.gone
        part = BotThreadPart(row)
        runId = row.runId
        entryIds = row.entryIds
        isNotChecked = row.notChecked
        goneDeviceName = row.goneDevice
    }
}

private extension BotThreadPart {
    init?(_ row: SdkSidecarThreadRow) {
        if let tool = row.tool {
            self = .tool(BotThreadTool(tool))
        } else if let status = row.status {
            self = .status(BotThreadStatus(
                model: status.modelName, seenId: status.label, nanoUsd: status.nanoUsd, runNanoUsd: status.runNanoUsd,
                mentorCount: status.mentorCount, mentorNanoUsd: status.mentorNanoUsd, attempt: status.attempt,
                tierId: status.tierId, providerName: status.providerName, holder: status.holderText
            ))
        } else if let approval = row.approval {
            self = .approval(BotThreadApproval(
                approvalId: approval.approvalId, request: PendingApproval(approval), isShortened: approval.shortened,
                isTainted: approval.tainted, stateId: approval.state, isAutomatic: approval.automatic,
                note: approval.note, isParked: approval.parked, isChanged: approval.changed,
                devices: approval.answerDevices.map(sidecarStrings) ?? [], hasMoreDevices: approval.answerDevicesMore,
                isUnsent: approval.answerUnsent
            ))
        } else if let request = row.request {
            self = .request(BotThreadRequest(
                title: request.title, message: request.message, isClosed: request.closed,
                requestId: request.requestId, kindId: request.method,
                options: request.options.map(sidecarStrings) ?? [], placeholder: request.placeholder,
                isDeliveryReview: request.isDeliveryReview, maybeCharged: request.maybeCharged,
                purposeId: request.purpose, choiceIds: request.choices.map(sidecarStrings) ?? []
            ))
        } else if let plan = row.plan {
            self = .plan(BotThreadPlan(plan))
        } else if let review = row.review {
            self = .review(BotThreadReview(
                model: review.modelName, nanoUsd: review.nanoUsd, isPassed: review.passed, severityId: review.severity,
                reasons: sidecarValues(review.reasons?.len(), { review.reasons?.get($0) }) {
                    .init(criterion: $0.criterion, finding: $0.finding, evidence: $0.evidence)
                }
            ))
        } else if let result = row.result {
            self = .result(BotThreadResult(result))
        } else if let line = row.line {
            self = .line(BotThreadLine(
                whatId: line.what, text: line.text, detail: line.detail, first: line.first, second: line.second,
                causeId: line.waitCause, failedId: line.failedId
            ))
        } else {
            return nil
        }
    }
}

private extension BotThreadTool {
    init(_ tool: SdkSidecarThreadToolView) {
        callId = tool.callId
        name = tool.name
        summary = tool.summary
        stateId = tool.state
        durationMillis = tool.durationMillis
        omittedLineCount = tool.omittedLineCount
        canReadOutput = tool.canReadOutput
        jobId = tool.jobId
        diff = tool.diff.map { diff in
            Diff(
                lines: sidecarValues(diff.lines?.len(), { diff.lines?.get($0) }) {
                    DiffLine(text: $0.text, isAdded: $0.added, isRemoved: $0.removed)
                },
                addedCount: diff.addedCount, removedCount: diff.removedCount, omittedLineCount: diff.omittedLineCount
            )
        }
        search = tool.search.map { search in
            Search(
                results: sidecarValues(search.results?.len(), { search.results?.get($0) }) {
                    Found(title: $0.title, url: $0.url, site: $0.site, excerpt: $0.excerpt)
                },
                nanoUsd: search.nanoUsd, disclosureId: search.disclosureId, providerName: search.providerName,
                tierId: search.tierId,
                passedOver: sidecarValues(search.passedOver?.len(), { search.passedOver?.get($0) }) {
                    Passed(providerName: $0.providerName, reasonId: $0.reasonId)
                }
            )
        }
        parkedOutcomeId = tool.parkedOutcome
        needsId = tool.needs
        needsOf = tool.needsOf
        mail = tool.mail.map { Mail(address: $0.address, sender: $0.sender, subject: $0.subject) }
        notAdded = tool.calendarNotAdded.map { 
            NotAdded(count: $0.count, titles: $0.titles.map(sidecarStrings) ?? [], offer: $0.offer)
        }
    }
}

private extension BotThreadPlan {
    init(_ plan: SdkSidecarThreadPlanView) {
        goal = plan.goal
        isNewGoal = plan.newGoal
        steps = sidecarValues(plan.steps?.len(), { plan.steps?.get($0) }) {
            Step(id: $0.id_, title: $0.title, note: $0.note, stateId: $0.state)
        }
        totalCount = plan.totalStepCount
        doneCount = plan.doneCount
        addedCount = plan.addedCount
        failedCount = plan.failedCount
        skippedCount = plan.skippedCount
        blockedCount = plan.blockedCount
        togetherCount = plan.togetherCount
    }
}

private extension BotThreadResult {
    init(_ result: SdkSidecarThreadResultView) {
        checkId = result.check
        checkDetail = result.checkDetail
        attempts = sidecarValues(result.attempts?.len(), { result.attempts?.get($0) }) {
            Attempt(index: $0.index, status: $0.status, nanoUsd: $0.nanoUsd)
        }
        leftOpen = sidecarValues(result.leftOpen?.len(), { result.leftOpen?.get($0) }) {
            LeftOpen(id: $0.id_, title: $0.title, why: $0.why, isUntrusted: $0.untrusted, canOpen: $0.canPreview)
        }
        remembered = sidecarValues(result.remembered?.len(), { result.remembered?.get($0) }) { $0.text }
        canRetry = result.canRetry
    }
}
