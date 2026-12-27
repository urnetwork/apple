//
//  AutoApprovalsController.swift
//  URnetwork
//
//  Settings > Automatic approvals over the sdk's
//  SidecarAutoApprovalsViewController.
//

import Foundation
import URnetworkSdk

struct AutoApprovalsScreen: SidecarScreenValue {
    /// one request that the check decided: approved, or left to the person
    struct Row: SidecarRow {
        let id: String
        let version: Int64
        /// an SdkSidecarAutoApprovalApproved or Asked
        let outcomeId: String
        /// an SdkSidecarAutoApprovalKind*, and where the request went
        let kindId: String
        let placeText: String
        /// why it asked
        let reasons: [ApprovalNote]
        let actionId: String
        let deviceName: String
        let modelText: String
        let at: Date?
        let reviewText: String
        /// the person can say that this one should have been asked
        let canMark: Bool
        /// they did
        let isMarked: Bool
    }

    /// The check on this device.
    struct Check {
        /// an SdkSidecarSafetyCheck*
        var stateId = SdkSidecarSafetyCheckUnknown
        /// an SdkSidecarSafetyCheckReason*
        var reasonId = SdkSidecarSafetyCheckReasonNone
        var byteCount: Int64 = 0
        var doneByteCount: Int64 = 0
        var modelName = ""
        var publisherName = ""
        var licenseName = ""
        var canGet = false
        var canCancel = false
        /// the person's agents on this device always ask
        var isAskingHere = false
    }

    /// the change to Automatic that waits for the person
    struct Review {
        /// what Save names
        let version: Int64
        let disclosure: DisclosureText?
        let canSave: Bool
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarAutoApproval*, "" until it is known
    var modeId = ""
    var isAutoOffered = false
    var networkRefuses = false
    /// how many the check approved today, and left to the person: nil when not
    /// known
    var todayCount: Int64?
    var todayAskedCount: Int64?
    var check = Check()
    var canChange = false
    var review: Review?
    var changingToId = ""
    var isSaving = false
    /// an SdkSidecarAutoApprovalsNotice*
    var noticeId = ""

    var historyShown = KitShown.loading
    var rows = SidecarRows<Row>()
    var isHistoryComplete = true
}

final class AutoApprovalsController: SidecarScreenController {
    private let approvals: SdkSidecarAutoApprovalsViewController

    init?(_ source: SidecarSource) {
        guard let approvals = source.sidecar.openAutoApprovalsViewController(source.api) else { return nil }
        self.approvals = approvals
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = approvals.add(AutoApprovalsChanges(changed))
        return { sub?.close() }
    }

    func start() { approvals.start() }
    func stop() { approvals.stop() }
    func close() { approvals.close() }

    func read(after held: AutoApprovalsScreen?) -> AutoApprovalsScreen? {
        sidecarRead(after: held, from: AutoApprovalsScreen(), since: approvals.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.modeId = snapshot.modeId
            next.isAutoOffered = snapshot.autoOffered
            next.networkRefuses = snapshot.networkRefuses
            next.todayCount = snapshot.todayCount < 0 ? nil : snapshot.todayCount
            next.todayAskedCount = snapshot.todayAskedCount < 0 ? nil : snapshot.todayAskedCount
            next.check = snapshot.check.map(AutoApprovalsScreen.Check.init) ?? .init()
            next.canChange = snapshot.canChange
            next.review = snapshot.review.map {
                .init(version: $0.version, disclosure: $0.disclosure.map(DisclosureText.init), canSave: $0.canSave)
            }
            next.changingToId = snapshot.changingToId
            next.isSaving = snapshot.saving
            next.noticeId = snapshot.noticeId
            next.historyShown = KitShown(snapshot.historyRead)
            next.isHistoryComplete = snapshot.historyComplete
            return next.rows.apply(snapshot.history) { index in
                snapshot.rows?.get(index).map {
                    .init(
                        id: $0.key,
                        version: $0.version,
                        outcomeId: $0.outcomeId,
                        kindId: $0.kindId,
                        placeText: $0.placeText,
                        reasons: ApprovalNote.list($0.reasons),
                        actionId: $0.actionId,
                        deviceName: $0.deviceName,
                        modelText: $0.modelText,
                        at: sidecarDate(millis: $0.atMillis),
                        reviewText: $0.reviewText,
                        canMark: $0.canMark,
                        isMarked: $0.markedAtMillis != 0
                    )
                }
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { approvals.refresh() }
    func loadOlder() { approvals.loadOlder() }
    func loadNewer() { approvals.loadNewer() }
    func choose(_ modeId: String) { approvals.setMode(modeId) }
    func cancelReview() { approvals.cancelReview() }
    func save(_ review: AutoApprovalsScreen.Review) { approvals.save(review.version) }
    func getCheck() { approvals.getCheck() }
    func cancelGetCheck() { approvals.cancelGetCheck() }
    func markShouldHaveAsked(_ row: AutoApprovalsScreen.Row) { approvals.markShouldHaveAsked(row.id) }
    func dismissNotice() { approvals.dismissNotice() }
}

private extension AutoApprovalsScreen.Check {
    init(_ check: SdkSidecarSafetyCheckState) {
        self.init(
            stateId: check.stateId,
            reasonId: check.reasonId,
            byteCount: check.byteCount,
            doneByteCount: check.doneByteCount,
            modelName: check.modelName,
            publisherName: check.publisherName,
            licenseName: check.licenseName,
            canGet: check.canGet,
            canCancel: check.canCancel,
            isAskingHere: check.asksHere
        )
    }
}

/// The controller's listener, on an sdk thread.
private final class AutoApprovalsChanges: NSObject, SdkSidecarAutoApprovalsViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func autoApprovalsViewChanged() {
        changed()
    }
}
