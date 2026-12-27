//
//  TeamInvitesController.swift
//  URnetwork
//
//  The invitations into the Team that nobody has used yet (DESIGN-UI TM2), as
//  the sdk's controller has them (sidecar_team_invites_view_controller.go).
//

import Foundation
import URnetworkSdk

struct TeamInvitesScreen: SidecarScreenValue {
    /// The link of one is never here: it was shown once, to whoever made it.
    struct Invite: Identifiable, Equatable {
        let id: String
        /// as the inviting person typed it
        let email: String
        /// an SdkSidecarTeamRole*, "" for one this build doesn't know
        let roleId: String
        /// the person made it themselves
        let isMine: Bool
        /// "" for not known
        let inviterEmail: String
        let expiresAt: Date?
    }

    /// Taking one back: the question, and what became of it.
    struct TakeBack: Identifiable {
        let id: Int64
        let email: String
        /// an SdkSidecarTeamStep*
        let stateId: String
        let refusal: TeamRefusal?

        var isSending: Bool { stateId == SdkSidecarTeamStepSending }
        var isDone: Bool { stateId == SdkSidecarTeamStepDone }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// the newest first
    var invites: [Invite] = []
    var hasMore = false
    /// why none can be taken back now, "" where one can
    var changeReasonId = ""
    var takeBack: TakeBack?

    /// The question that is open, nil once it is done: its row is gone then.
    var asked: TakeBack? {
        takeBack.flatMap { $0.isDone ? nil : $0 }
    }
}

final class TeamInvitesController: SidecarScreenController {
    private let invites: SdkSidecarTeamInvitesViewController

    init?(_ source: SidecarSource) {
        guard let invites = source.sidecar.openTeamInvitesViewController(source.api) else { return nil }
        self.invites = invites
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = invites.add(TeamInvitesChanges(changed))
        return { sub?.close() }
    }

    func start() { invites.start() }
    func stop() { invites.stop() }
    func close() { invites.close() }

    func read(after held: TeamInvitesScreen?) -> TeamInvitesScreen? {
        guard let snapshot = invites.getSnapshotSince(held?.version ?? 0) else { return nil }
        var next = TeamInvitesScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.invites = sidecarValues(snapshot.rows?.len(), { snapshot.rows?.get($0) }) {
            .init(
                id: $0.key, email: $0.email, roleId: $0.roleId, isMine: $0.mine, inviterEmail: $0.inviterEmail,
                expiresAt: sidecarDate(millis: $0.expireMillis)
            )
        }
        next.hasMore = snapshot.hasMore
        next.changeReasonId = snapshot.changeReasonId
        next.takeBack = snapshot.takeBack.map {
            .init(
                id: $0.id_, email: $0.email, stateId: $0.stateId,
                refusal: TeamRefusal(id: $0.errorId, message: $0.errorMessage)
            )
        }
        return next
    }

    // MARK: what the person does. Each returns at once

    func refresh() { invites.refresh() }
    func ask(_ invite: TeamInvitesScreen.Invite) { invites.openTakeBack(invite.id) }
    func confirm(_ takeBack: TeamInvitesScreen.TakeBack) { invites.confirmTakeBack(takeBack.id) }
    func close(_ takeBack: TeamInvitesScreen.TakeBack) { invites.cancelTakeBack(takeBack.id) }
}

/// The controller's listener, on an sdk thread.
private final class TeamInvitesChanges: NSObject, SdkSidecarTeamInvitesViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamInvitesChanged() {
        changed()
    }
}
