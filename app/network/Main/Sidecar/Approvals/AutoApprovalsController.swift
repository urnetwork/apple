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
    /// one act the check approved
    struct Row: SidecarRow {
        let id: String
        let version: Int64
        let actionId: String
        let deviceName: String
        let at: Date?
        let reviewText: String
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
    /// nil when not known
    var todayCount: Int64?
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
                        actionId: $0.actionId,
                        deviceName: $0.deviceName,
                        at: sidecarDate(millis: $0.atMillis),
                        reviewText: $0.reviewText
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
