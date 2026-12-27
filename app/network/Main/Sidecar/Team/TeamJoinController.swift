//
//  TeamJoinController.swift
//  URnetwork
//
//  Joining a Team with an invitation (DESIGN-UI TM2), as the sdk's controller
//  has it (sidecar_team_join_view_controller.go). It never gives the
//  invitation back.
//

import Foundation
import URnetworkSdk

struct TeamJoinScreen: SidecarScreenValue {
    /// What the invitation is for. Its names are other people's words.
    struct Invitation {
        /// an SdkSidecarTeamInvitation*
        let stateId: String
        let teamName: String
        let roleId: String
        let inviterEmail: String
        let expiresAt: Date?
        /// when the name came to this Team from another, nil for not lately
        let nameChangedAt: Date?
        /// joined with it before, as the same person
        let isAccepted: Bool
        /// why it is refused or wasn't read
        let errorId: String
    }

    /// Going to the Team, once it is joined.
    struct Opening {
        let isSending: Bool
        /// once done, given here alone
        let byJwt: TeamSecret?
        let refusal: TeamRefusal?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// the addresses the person signs in with
    var addresses: [String] = []
    /// the network that they leave for the Team
    var networkName = ""
    /// this sign-in has no address that an invitation could be for
    var hasNoAddress = false
    var inviteErrorId = ""
    /// nil without a whole invitation
    var invitation: Invitation?
    var canJoin = false
    /// SdkSidecarTeamStepEdit, or another SdkSidecarTeamStep*
    var stateId = ""
    var refusal: TeamRefusal?
    /// what the invitation gave, an SdkSidecarTeamRole*, "" where the server
    /// said none
    var roleId = ""
    /// joined while every seat of the Team was taken
    var isWaitingForSeat = false
    /// they were in the Team before
    var wasMember = false
    /// this device couldn't keep the invitation, which it is let in by
    var isNotKept = false
    var opening: Opening?

    var isJoined: Bool { stateId == SdkSidecarTeamStepDone }
    var isJoining: Bool { stateId == SdkSidecarTeamStepSending }
}

final class TeamJoinController: SidecarScreenController {
    private let join: SdkSidecarTeamJoinViewController

    /// It joins at the server, so it needs no Sidecar that runs
    /// (SidecarHost.openTeamJoin).
    init?(_ join: SdkSidecarTeamJoinViewController?) {
        guard let join else { return nil }
        self.join = join
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = join.add(TeamJoinChanges(changed))
        return { sub?.close() }
    }

    func start() { join.start() }
    func stop() { join.stop() }
    func close() { join.close() }

    func read(after held: TeamJoinScreen?) -> TeamJoinScreen? {
        guard let snapshot = join.getSnapshot() else { return nil }
        var next = TeamJoinScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.addresses = snapshot.addresses.map(sidecarStrings) ?? []
        next.networkName = snapshot.networkName
        next.hasNoAddress = snapshot.signInReasonId == SdkSidecarTeamJoinNoAddress
        next.inviteErrorId = snapshot.inviteErrorId
        next.invitation = snapshot.invitation.map {
            .init(
                stateId: $0.stateId, teamName: $0.teamName, roleId: $0.roleId, inviterEmail: $0.inviterEmail,
                expiresAt: sidecarDate(millis: $0.expiresMillis),
                nameChangedAt: sidecarDate(millis: $0.nameChangedMillis), isAccepted: $0.accepted,
                errorId: $0.errorId
            )
        }
        next.canJoin = snapshot.canJoin
        next.stateId = snapshot.stateId
        next.refusal = TeamRefusal(id: snapshot.errorId, message: snapshot.errorMessage)
        next.roleId = snapshot.roleId
        next.isWaitingForSeat = snapshot.waitingForSeat
        next.wasMember = snapshot.wasMember
        next.isNotKept = snapshot.notKept
        next.opening = snapshot.opening.map {
            .init(
                isSending: $0.stateId == SdkSidecarTeamStepSending,
                byJwt: TeamSecret($0.byJwt),
                refusal: TeamRefusal(id: $0.errorId, message: $0.errorMessage)
            )
        }
        return next
    }

    // MARK: what the person does. Each returns at once

    func refresh() { join.refresh() }
    /// What the field holds: an invitation, its link, or a message with either.
    func set(invite: String) { join.setInvite(invite) }
    func join(with invite: String) { join.join(invite) }
    func openTeam() { join.openTeam() }
    /// They stay in their network after all, and the Team's sign-in is dropped.
    func stayHere() { join.stayHere() }
}

/// The controller's listener, on an sdk thread.
private final class TeamJoinChanges: NSObject, SdkSidecarTeamJoinViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamJoinChanged() {
        changed()
    }
}
