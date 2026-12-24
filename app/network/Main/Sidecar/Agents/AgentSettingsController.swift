//
//  AgentSettingsController.swift
//  URnetwork
//
//  What a run takes where nothing else says, the weekly digest, the watched
//  folders and the standing approvals, over the sdk's
//  SidecarAgentSettingsViewController (DESIGN-UI T72).
//

import Foundation
import URnetworkSdk

struct AgentSettingsScreen: SidecarScreenValue {
    /// The weekly digest, at a day (0 is Sunday) and a time of this device.
    struct Digest: Equatable {
        var isOn = false
        var day = 0
        var hour = 0
        var minute = 0
    }

    /// How a repository's work finishes.
    struct Approval: Identifiable {
        let id: String
        let repository: String
        /// where the work's branch goes, for a merge into `target`
        let destination: String
        let target: String
        let isMerge: Bool
        /// Finish does it without asking
        let isStanding: Bool
    }

    struct Folder: Identifiable {
        var id: String { path }
        let path: String
        /// an SdkSidecarAgentFolder* state
        let stateId: String
        let fileCount: Int64
        let repositoryCount: Int64
        /// "" for none
        let warningId: String
    }

    struct Review {
        /// names what is asked about
        let revision: String
        /// an SdkSidecarAgentReview* value
        let kindId: String
        let approval: Approval?
        let path: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var canChange = false
    var instructionsByteCount = 0
    var instructionsChangedAt: Date?
    /// "" for a choice this version doesn't know
    var hedgeId = ""
    var whenBusyId = ""
    /// 0 for limits this version doesn't know
    var defaultMinutes: Int64 = 0
    var longestMinutes: Int64 = 0
    var isToldOfFirstPass = false
    var digestShown = KitShown.loading
    var digest = Digest()
    var approvalsShown = KitShown.loading
    var approvals: [Approval] = []
    var hasMoreApprovals = false
    var foldersShown = KitShown.loading
    var folders: [Folder] = []
    var hasMoreFolders = false
    var review: Review?
    /// what Undo puts back, "" for nothing
    var undoId = ""
    /// why the last change was not kept, "" for none
    var errorId = ""
}

final class AgentSettingsController: SidecarScreenController {
    private let settings: SdkSidecarAgentSettingsViewController

    init?(_ source: SidecarSource) {
        guard let settings = source.sidecar.openAgentSettingsViewController(source.api) else { return nil }
        self.settings = settings
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = settings.add(AgentSettingsChanges(changed))
        return { sub?.close() }
    }

    func start() { settings.start() }
    func stop() { settings.stop() }
    func close() { settings.close() }

    func read(after held: AgentSettingsScreen?) -> AgentSettingsScreen? {
        sidecarRead(after: held, from: AgentSettingsScreen(), since: settings.getSnapshotSince) { next, snapshot in
            next = AgentSettingsScreen(
                version: snapshot.version,
                shown: KitShown(snapshot.read),
                canChange: snapshot.canChange,
                instructionsByteCount: snapshot.instructionsByteCount,
                instructionsChangedAt: sidecarDate(millis: snapshot.instructionsChangedMillis),
                hedgeId: snapshot.hedge,
                whenBusyId: snapshot.whenBusy,
                defaultMinutes: snapshot.defaultMinutes,
                longestMinutes: snapshot.proposalCapMinutes,
                isToldOfFirstPass: snapshot.notifyFirstPass,
                digestShown: KitShown(snapshot.digestRead),
                digest: .init(
                    isOn: snapshot.digestOn, day: snapshot.digestDay, hour: snapshot.digestHour,
                    minute: snapshot.digestMinute
                ),
                approvalsShown: KitShown(snapshot.approvalsRead),
                approvals: sidecarValues(
                    snapshot.approvals?.len(), { snapshot.approvals?.get($0) }, AgentSettingsScreen.Approval.init
                ),
                hasMoreApprovals: snapshot.moreApprovals,
                foldersShown: KitShown(snapshot.foldersRead),
                folders: sidecarValues(snapshot.folders?.len(), { snapshot.folders?.get($0) }) {
                    .init(
                        path: $0.path, stateId: $0.state, fileCount: $0.fileCount, repositoryCount: $0.repositoryCount,
                        warningId: $0.warning
                    )
                },
                hasMoreFolders: snapshot.moreFolders,
                review: snapshot.review.map {
                    .init(
                        revision: $0.revision, kindId: $0.kind,
                        approval: $0.approval.map(AgentSettingsScreen.Approval.init), path: $0.path
                    )
                },
                undoId: snapshot.undoSetting,
                errorId: snapshot.errorId
            )
            #if os(macOS)
            if [.content, .empty].contains(next.foldersShown.body), !next.hasMoreFolders {
                PickedFolders.shared.keepOnly(next.folders.map(\.path))
            }
            #endif
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { settings.refresh() }
    func clearError() { settings.clearError() }
    func undo() { settings.undo() }
    /// On asks first, since both copies are paid for.
    func setHedge(_ hedgeId: String) { settings.setHedge(hedgeId) }
    func setWhenBusy(_ whenBusyId: String) { settings.setWhenBusy(whenBusyId) }
    func setDefaultMinutes(_ minutes: Int64) { settings.setDefaultMinutes(minutes) }
    func setLongestMinutes(_ minutes: Int64) { settings.setProposalCapMinutes(minutes) }
    func setToldOfFirstPass(_ isTold: Bool) { settings.setNotifyFirstPass(isTold) }
    func setDigest(_ digest: AgentSettingsScreen.Digest) {
        settings.setDigest(digest.isOn, day: digest.day, hour: digest.hour, minute: digest.minute)
    }
    func askRevoke(_ approval: AgentSettingsScreen.Approval) { settings.askRevoke(approval.id) }
    func askRemove(_ folder: AgentSettingsScreen.Folder) { settings.askRemoveFolder(folder.path) }
    #if os(macOS)
    /// Watches a folder that the person picked with the system's own picker.
    func add(folder: URL) { settings.addFolder(PickedFolders.shared.keep(folder)) }
    #endif
    func cancelReview() { settings.cancelReview() }
    /// Does what the open review asks about, by what was shown of it.
    func confirm(_ review: AgentSettingsScreen.Review) { settings.confirm(review.revision) }
    func loadMoreFolders() { settings.loadMoreFolders() }
    func loadMoreApprovals() { settings.loadMoreApprovals() }
}

/// The controller's listener, on an sdk thread.
private final class AgentSettingsChanges: NSObject, SdkSidecarAgentSettingsViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func agentSettingsViewChanged() {
        changed()
    }
}

private extension AgentSettingsScreen.Approval {
    init(_ row: SdkSidecarAgentApprovalRow) {
        self.init(
            id: row.key, repository: row.repository, destination: row.destination, target: row.target,
            isMerge: row.practice == "merge", isStanding: row.standing
        )
    }
}
