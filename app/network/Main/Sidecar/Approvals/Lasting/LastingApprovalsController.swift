//
//  LastingApprovalsController.swift
//  URnetwork
//
//  Everything the person allowed for longer than one time, on any of their
//  devices, and taking it back (owner decision 1277), over the sdk's
//  SidecarStandingApprovalsViewController.
//

import Foundation
import URnetworkSdk

struct LastingApprovalsScreen: SidecarScreenValue {
    /// One approval that lasts. Its names are other people's words, an
    /// agent's among them.
    struct Approval: Identifiable {
        let id: String
        /// an SdkSidecarStandingKind*, or a newer one
        let kindId: String
        var groupId = ""
        var name = ""
        var hostName = ""
        /// the act a template repeats
        var actionId = ""
        var deviceName = ""
        var targetDeviceName = ""
        var agentName = ""
        /// the agent whose spending limit it raises, and the time that the limit
        /// counts for, an SdkSidecarStandingPeriod*
        var forAgentName = ""
        var periodId = ""
        /// how a device reaches the internet by it, an SdkSidecarStandingEgress*
        var egressModeId = ""
        var isTainted = false
        var approvedOnName = ""
        /// nil where nobody asked for it: the person set it up
        var approvedAt: Date?
        var isOwnKey = false
        /// nil for one that lasts until it is taken back
        var expiresAt: Date?
        var useCount: Int64 = 0
        var useLeftCount: Int64 = 0
        var hasCloudComputers = false
        var canTakeBack = false
        /// an SdkSidecarStandingBlocked*, "" while Take back is offered or runs
        var blockedId = ""
        var endsOnName = ""
        var isTakingBack = false
        /// what came of the last Take back that left it standing, an
        /// SdkSidecarStandingOutcome*
        var outcomeId = ""
        /// nil for every kind but an outside assistant
        var assistant: Assistant?
    }

    /// What an outside assistant may do.
    struct Assistant {
        var readsFiles = false
        var readsMail = false
        var readsSessions = false
        var readsNetwork = false
        var mayChange = false
        /// where its sign-in returned to: a site, "this computer" or an app,
        /// in its own words
        var site = ""
    }

    struct Group: Identifiable {
        /// an SdkSidecarStandingGroup*
        let id: String
        let count: Int64
    }

    struct Ended: Identifiable {
        let id: String
        let approval: Approval
        let endedOnName: String
        let endedAt: Date?
    }

    /// The question before one is taken back.
    struct Review: Identifiable {
        /// what the answer names
        let id: String
        let approval: Approval
    }

    struct Notice {
        let outcomeId: String
        let approval: Approval?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// how many stand, whatever is searched
    var count: Int64 = 0
    /// under the headings of its groups; so many that it has a search and
    /// filters in their place; or neither, the newest first
    var isGrouped = false
    var isLarge = false
    var groups: [Group] = []
    var filterId = ""
    var query = ""
    var matchCount: Int64 = 0
    var approvals: [Approval] = []
    var hasMore = false
    /// some kinds can't be read now, so the list isn't whole
    var isSomeUnread = false
    var isCut = false
    var ended: [Ended] = []
    var hasMoreEnded = false
    var selected: Approval?
    var isSelectedGone = false
    var review: Review?
    var notice: Notice?
}

final class LastingApprovalsController: SidecarScreenController {
    private let standing: SdkSidecarStandingApprovalsViewController

    init?(_ source: SidecarSource) {
        guard let standing = source.sidecar.openStandingApprovalsViewController(source.api) else { return nil }
        self.standing = standing
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = standing.add(LastingApprovalsChanges(changed))
        return { sub?.close() }
    }

    func start() { standing.start() }
    func stop() { standing.stop() }
    func close() { standing.close() }

    func read(after held: LastingApprovalsScreen?) -> LastingApprovalsScreen? {
        standing.getSnapshot().map(LastingApprovalsScreen.init)
    }

    // MARK: what the person does. Each returns at once

    func refresh() { standing.refresh() }
    func search(_ text: String) { standing.setQuery(text) }
    func filter(_ groupId: String) { standing.setFilter(groupId) }
    func loadMore() { standing.loadMore() }
    func loadMoreEnded() { standing.loadMoreEnded() }
    func open(_ approval: LastingApprovalsScreen.Approval) { standing.select(approval.id) }
    func closeApproval() { standing.select("") }
    /// Asks first: the question comes back in the screen's `review`.
    func askTakeBack(_ approval: LastingApprovalsScreen.Approval) { standing.askTakeBack(approval.id) }
    func cancelReview() { standing.cancelReview() }
    func confirm(_ review: LastingApprovalsScreen.Review) { standing.confirm(review.id) }
    func dismissNotice() { standing.dismissNotice() }
}

/// The controller's listener, on an sdk thread.
private final class LastingApprovalsChanges: NSObject, SdkSidecarStandingApprovalsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func standingApprovalsChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension LastingApprovalsScreen {
    init(_ snapshot: SdkSidecarStandingApprovalsSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        count = snapshot.approvalCount
        isGrouped = snapshot.sizeId == SdkSidecarSizeMedium
        isLarge = snapshot.sizeId == SdkSidecarSizeLarge
        groups = sidecarValues(snapshot.groups?.len(), { snapshot.groups?.get($0) }) {
            Group(id: $0.groupId, count: $0.count)
        }
        filterId = snapshot.filterId
        query = snapshot.query
        matchCount = snapshot.matchCount
        approvals = sidecarValues(snapshot.approvals?.len(), { snapshot.approvals?.get($0) }) { Approval($0) }
        hasMore = snapshot.moreApprovals
        isSomeUnread = 0 < (snapshot.unreadKindIds?.len() ?? 0)
        isCut = snapshot.isCut
        ended = sidecarValues(snapshot.ended?.len(), { snapshot.ended?.get($0) }) { ended in
            ended.approval.map {
                Ended(
                    id: ended.key, approval: Approval($0), endedOnName: ended.endedOnName,
                    endedAt: sidecarDate(millis: ended.endedAtMillis)
                )
            }
        }.compactMap { $0 }
        hasMoreEnded = snapshot.moreEnded
        isSelectedGone = snapshot.selectedGone
        selected = isSelectedGone ? nil : snapshot.selected.map { Approval($0) }
        review = snapshot.review.flatMap { review in
            review.approval.map { Review(id: review.revision, approval: Approval($0)) }
        }
        notice = snapshot.notice.map { Notice(outcomeId: $0.outcomeId, approval: $0.approval.map { Approval($0) }) }
    }
}

extension LastingApprovalsScreen.Approval {
    init(_ approval: SdkSidecarStandingApproval) {
        self.init(
            id: approval.key,
            kindId: approval.kindId,
            groupId: approval.groupId,
            name: approval.name,
            hostName: approval.hostName,
            actionId: approval.actionId,
            deviceName: approval.deviceName,
            targetDeviceName: approval.targetDeviceName,
            agentName: approval.agentName,
            forAgentName: approval.forAgentName,
            periodId: approval.periodId,
            egressModeId: approval.egressModeId,
            isTainted: approval.tainted,
            approvedOnName: approval.approvedOnDeviceName,
            approvedAt: sidecarDate(millis: approval.approvedAtMillis),
            isOwnKey: approval.approvedWithOwnKey,
            expiresAt: sidecarDate(millis: approval.expiresAtMillis),
            useCount: approval.useCount,
            useLeftCount: approval.useLeftCount,
            hasCloudComputers: approval.cloudComputers,
            canTakeBack: approval.canTakeBack,
            blockedId: approval.blockedId,
            endsOnName: approval.endsOnDeviceName,
            isTakingBack: approval.isTakingBack,
            outcomeId: approval.outcomeId,
            assistant: approval.kindId == SdkSidecarStandingKindAssistant
                ? .init(
                    readsFiles: approval.readsFiles, readsMail: approval.readsMail,
                    readsSessions: approval.readsSessions, readsNetwork: approval.readsNetwork,
                    mayChange: approval.mayChange, site: approval.assistantSite
                )
                : nil
        )
    }
}
