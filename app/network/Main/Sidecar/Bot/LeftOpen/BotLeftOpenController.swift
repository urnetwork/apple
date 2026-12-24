//
//  BotLeftOpenController.swift
//  URnetwork
//
//  What the runs left open (DESIGN-UI T35), and the review of its Finish
//  (T36), Drop (T37) or Restore, over the sdk's SidecarLeftOpenViewController.
//

import Foundation
import URnetworkSdk

struct BotLeftOpenScreen: SidecarScreenValue {
    struct Row: SidecarRow {
        let id: String
        let version: Int64
        /// of what was shown: an act names it
        let revision: String
        let groupId: String
        /// SdkSidecarLeftOpenQuestion, …Work or …Problem
        let kindId: String
        /// an SdkSidecarLeftOpenState*
        let stateId: String
        /// the core's, a run's or a repository's words
        let title: String
        /// they are of a run that read content from outside
        let isUntrusted: Bool
        /// it has waited on the person too long
        let isLate: Bool
        let waitsSince: Date?
        let closedAt: Date?
        /// by what it closed, the core's name
        var closedById = ""
        /// the person dropped it, and the device it waits on hasn't said yet
        /// what became of it
        var isDropUnconfirmed = false
        let restoreUntil: Date?
        let repository: String
        let branch: String
        let deviceName: String
        let fromName: String
        /// the agent whose run it is from, "" for a session or a folder
        let agentId: String
        /// the runs that reported a problem
        let runCount: Int
        let canFinish: Bool
        let canDrop: Bool
        let canRestore: Bool
        let canRecommend: Bool
        /// the page it is decided on, an SdkSidecarLeftOpenPage*
        let pageId: String
    }

    struct Group: Identifiable {
        let id: String
        /// SdkSidecarLeftOpenWaiting and its like
        let kindId: String
        let repository: String
        let count: Int
        /// how many Finish all takes, 0 for none
        let finishCount: Int
        let canDropAll: Bool
    }

    /// The item that is open.
    struct Item {
        let row: Row
        let why: String
        let next: String
        let standing: String
        let closed: String
        let folder: String
        let paths: [String]
        let runIds: [String]
    }

    struct Outcome {
        let id: String
        let verbId: String
        let title: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var groups: [Group] = []
    var rows = SidecarRows<Row>()
    /// how many Finish all takes, 0 for none
    var finishCount = 0
    /// as BotLeftOpenCounts has them
    var keptId = ""
    var isNothingLeft = false
    var canSearch = false
    var query = ""
    var groupId = ""
    var isNoMatch = false
    var item: Item?
    /// one from another screen is looked up, or was not there
    var isOpening = false
    var isGone = false
    var review: BotLeftOpenReview?
    var outcome: Outcome?

    var isNarrowed: Bool { !query.isEmpty || !groupId.isEmpty }

    /// Names what is open beside the list, nil for nothing.
    var openId: String? {
        if let item {
            return item.row.id
        }
        return isOpening || isGone ? "" : nil
    }
}

/// What a choice does and what it takes away, before it is made.
struct BotLeftOpenReview {
    /// One line of it.
    struct Effect: SidecarRow {
        struct Step {
            let repository: String
            let branch: String
            let target: String
            /// an SdkSidecarLeftOpenPractice*
            let practiceId: String
            let remote: String
            let destination: String
            let place: String
            let session: String
            let isUpdated: Bool
            let hasConflict: Bool
            let afterBranch: String
        }

        struct Loss {
            let title: String
            let repository: String
            let branch: String
            let folder: String
            let deviceName: String
            let archiveByteCount: Int64
            let restoreUntil: Date?
        }

        let id: String
        let version: Int64
        /// an SdkSidecarLeftOpenEffect*
        let kindId: String
        /// the path, the commit, the command, the check, or words
        let text: String
        let about: String
        let preview: String
        let byteCount: Int64
        /// of a file, the core's name
        let changeId: String
        let isDeleted: Bool
        let step: Step?
        let loss: Loss?
    }

    struct Note {
        /// the core's name for it
        let id: String
        let text: String
        let count: Int64
    }

    /// What a review names in a request: 0 until it is read.
    var version: Int64 = 0
    var shown = KitShown.loading
    var verbId = ""
    /// what it is of: an item, a group, or neither for the whole list
    var itemId = ""
    var groupId = ""
    var kindId = ""
    var title = ""
    var isUntrusted = false
    var notes: [Note] = []
    var effects = SidecarRows<Effect>()
    // of all the rows, whatever they are limited to
    var stepCount = 0
    var conflictCount = 0
    var commitFileCount = 0
    var ignoredCount = 0
    var ignoredByteCount: Int64 = 0
    var fileCount = 0
    var commitCount = 0
    var stashCount = 0
    var canSearch = false
    var query = ""
    var filterId = ""
    /// what it still needs, an SdkSidecarLeftOpenNeed*
    var needId = ""
    /// why it can't be made as it is, the core's name
    var blockedId = ""
    var blockedText = ""
    var question: [BotQuestionPart] = []
    var answer = ""
    var canReviewAnswer = false
    var canSetPractice = false
    var practiceId = ""
    var canSetAlways = false
    var isAlways = false
    var canSetClosePull = false
    var closesPull = false
    var canConfirm = false
    var isConfirming = false
    /// what came of the last try, an SdkSidecarLeftOpenOutcome*
    var outcomeId = ""

    /// The same review while it is changed and read again.
    var id: String { [verbId, itemId, groupId].joined(separator: "\n") }
}

final class BotLeftOpenController: SidecarScreenController {
    private let leftOpen: SdkSidecarLeftOpenViewController

    init?(_ source: SidecarSource) {
        guard let leftOpen = source.sidecar.openLeftOpenViewController(source.api) else { return nil }
        self.leftOpen = leftOpen
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = leftOpen.add(BotLeftOpenPageChanges(changed))
        return { sub?.close() }
    }

    /// The person looks at the list while it runs, so its reminder is seen.
    func start() {
        leftOpen.start()
        leftOpen.setLooking(true)
    }

    func stop() {
        leftOpen.setLooking(false)
        leftOpen.stop()
    }

    func close() { leftOpen.close() }

    func read(after held: BotLeftOpenScreen?) -> BotLeftOpenScreen? {
        sidecarRead(after: held, from: BotLeftOpenScreen(), since: leftOpen.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.groups = sidecarValues(snapshot.groups?.len(), { snapshot.groups?.get($0) }) {
                .init(
                    id: $0.key, kindId: $0.kind, repository: $0.repository, count: $0.rowCount,
                    finishCount: $0.finishCount, canDropAll: $0.canDropAll
                )
            }
            next.finishCount = snapshot.finishCount
            next.keptId = snapshot.keptId
            next.isNothingLeft = snapshot.nothingLeft
            next.canSearch = snapshot.canSearch
            next.query = snapshot.query
            next.groupId = snapshot.groupKey
            next.isNoMatch = snapshot.noMatch
            next.item = snapshot.item.flatMap(BotLeftOpenScreen.Item.init)
            next.isOpening = snapshot.opening
            next.isGone = snapshot.gone
            next.outcome = snapshot.outcome.map { .init(id: $0.outcomeId, verbId: $0.verb, title: $0.title) }
            var isWhole = true
            if let review = snapshot.review {
                // the rows held are of this review alone
                var shown = next.review ?? BotLeftOpenReview()
                isWhole = shown.apply(review)
                next.review = shown
            } else {
                next.review = nil
            }
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(BotLeftOpenScreen.Row.init)
            } && isWhole
        }
    }

    // MARK: what the person does. Each returns at once

    func retry() { leftOpen.retry() }
    func loadOlder() { leftOpen.loadOlder() }
    func loadNewer() { leftOpen.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { leftOpen.setAtNewest(isAtNewest) }
    func search(groupId: String, words: String) { leftOpen.search(groupId, words: words) }
    func openItem(_ id: String) { leftOpen.openItem(id) }
    func openWork(runId: String, agentId: String, itemId: String) {
        leftOpen.openWork(runId, agentId: agentId, itemKey: itemId)
    }
    func openProblem(programId: String, itemId: String) { leftOpen.openProblem(programId, itemKey: itemId) }
    /// Closes the review that is open, else the item.
    func back() { leftOpen.back() }

    func finish(_ row: BotLeftOpenScreen.Row) { leftOpen.finish(row.id, revision: row.revision) }
    func finishRecommended(_ row: BotLeftOpenScreen.Row) { leftOpen.finishRecommended(row.id, revision: row.revision) }
    func drop(_ row: BotLeftOpenScreen.Row) { leftOpen.drop(row.id, revision: row.revision) }
    func restore(_ row: BotLeftOpenScreen.Row) { leftOpen.restore(row.id, revision: row.revision) }
    /// "" for all of the list.
    func finishAll(groupId: String) { leftOpen.finishAll(groupId) }
    func dropAll(groupId: String) { leftOpen.dropAll(groupId) }

    // of the review
    func retryReview() { leftOpen.retryReview() }
    func loadOlderOfReview() { leftOpen.loadOlderOfReview() }
    func loadNewerOfReview() { leftOpen.loadNewerOfReview() }
    func setAtNewestOfReview(_ isAtNewest: Bool) { leftOpen.setAtNewestOfReview(isAtNewest) }
    func searchReview(filterId: String, words: String) { leftOpen.searchReview(filterId, words: words) }
    func setPractice(_ review: BotLeftOpenReview, _ practiceId: String) {
        leftOpen.setPractice(review.version, practice: practiceId)
    }
    func setAlways(_ review: BotLeftOpenReview, _ isAlways: Bool) { leftOpen.setAlways(review.version, always: isAlways) }
    func setClosePull(_ review: BotLeftOpenReview, _ closesPull: Bool) {
        leftOpen.setClosePull(review.version, closePull: closesPull)
    }
    func setAnswer(_ answer: String) { leftOpen.setAnswer(answer) }
    func choose(part: Int, option: Int, isChosen: Bool) { leftOpen.choose(part, option: option, chosen: isChosen) }
    func setOther(part: Int, _ text: String) { leftOpen.setOther(part, chosen: !text.isEmpty, text: text) }
    func reviewAnswer(_ review: BotLeftOpenReview) { leftOpen.reviewAnswer(review.version) }
    /// Makes the choice as the review of this version shows it.
    func confirm(_ review: BotLeftOpenReview) { leftOpen.confirm(review.version) }
}

/// The controller's listener, on an sdk thread.
private final class BotLeftOpenPageChanges: NSObject, SdkSidecarLeftOpenListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func leftOpenChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension BotLeftOpenScreen.Row {
    init(_ row: SdkSidecarLeftOpenRow) {
        id = row.key
        version = row.version
        revision = row.revision
        groupId = row.groupKey
        kindId = row.kind
        stateId = row.state
        title = row.title
        isUntrusted = row.untrusted
        isLate = row.amber
        waitsSince = sidecarDate(millis: row.sinceMillis)
        closedAt = sidecarDate(millis: row.closedMillis)
        closedById = row.closedBy
        isDropUnconfirmed = row.dropUnconfirmed
        restoreUntil = sidecarDate(millis: row.restoreUntilMillis)
        repository = row.repository
        branch = row.branch
        deviceName = row.deviceName
        fromName = row.fromName
        agentId = row.agentId
        runCount = row.runCount
        canFinish = row.canFinish
        canDrop = row.canDrop
        canRestore = row.canRestore
        canRecommend = row.canRecommend
        pageId = row.pageId
    }
}

private extension BotLeftOpenScreen.Item {
    init?(_ item: SdkSidecarLeftOpenItem) {
        guard let row = item.row else { return nil }
        self.row = .init(row)
        why = item.why
        next = item.next
        standing = item.standing
        closed = item.closed
        folder = item.worktree
        paths = item.paths.map(sidecarStrings) ?? []
        runIds = item.runIds.map(sidecarStrings) ?? []
    }
}

private extension BotLeftOpenReview {
    /// False where the rows held don't lead to these.
    mutating func apply(_ review: SdkSidecarLeftOpenReview) -> Bool {
        if id != [review.verb, review.itemKey, review.groupKey].joined(separator: "\n") {
            effects = SidecarRows()
        }
        version = review.version
        shown = KitShown(review.read)
        verbId = review.verb
        itemId = review.itemKey
        groupId = review.groupKey
        kindId = review.kind
        title = review.title
        isUntrusted = review.untrusted
        notes = sidecarValues(review.notes?.len(), { review.notes?.get($0) }) {
            Note(id: $0.id_, text: $0.text, count: $0.count)
        }
        stepCount = review.stepCount
        conflictCount = review.conflictCount
        commitFileCount = review.commitFileCount
        ignoredCount = review.ignoredCount
        ignoredByteCount = review.ignoredBytes
        fileCount = review.fileCount
        commitCount = review.commitCount
        stashCount = review.stashCount
        canSearch = review.canSearch
        query = review.query
        filterId = review.filter
        needId = review.needId
        blockedId = review.blockedId
        blockedText = review.blockedText
        question = BotQuestionPart.parts(review.question?.parts)
        answer = review.answer
        canReviewAnswer = review.canReviewAnswer
        canSetPractice = review.canSetPractice
        practiceId = review.practice
        canSetAlways = review.canSetAlways
        isAlways = review.always
        canSetClosePull = review.canSetClosePull
        closesPull = review.closePull
        canConfirm = review.canConfirm
        isConfirming = review.confirming
        outcomeId = review.outcomeId
        return effects.apply(review.list) { index in review.rows?.get(index).map(Effect.init) }
    }
}

private extension BotLeftOpenReview.Effect {
    init(_ effect: SdkSidecarLeftOpenEffect) {
        id = effect.key
        version = effect.version
        kindId = effect.kind
        text = effect.text
        about = effect.description
        preview = effect.preview
        byteCount = effect.byteCount
        changeId = effect.change
        isDeleted = effect.deleted
        step = effect.step.map {
            Step(
                repository: $0.repository, branch: $0.branch, target: $0.target, practiceId: $0.practice,
                remote: $0.remote, destination: $0.destination, place: $0.where, session: $0.session,
                isUpdated: $0.update, hasConflict: $0.conflict, afterBranch: $0.afterBranch
            )
        }
        loss = effect.loss.map {
            Loss(
                title: $0.title, repository: $0.repository, branch: $0.branch, folder: $0.worktree,
                deviceName: $0.deviceName, archiveByteCount: $0.archiveBytes,
                restoreUntil: sidecarDate(millis: $0.restoreUntilMillis)
            )
        }
    }
}
