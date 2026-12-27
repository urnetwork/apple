//
//  TeamController.swift
//  URnetwork
//
//  The Team as a whole, and the person's networks (DESIGN-UI A3, A4, TM1), as
//  the sdk's controller has them (sidecar_team_view_controller.go).
//

import Foundation
import URnetworkSdk

struct TeamScreen: SidecarScreenValue {
    struct Row: Identifiable {
        /// an SdkSidecarTeamRow*
        let id: String
        /// nil where it isn't known
        let count: Int64?
        /// there are more than `count`
        let isMore: Bool
        let isEnabled: Bool
        let reasonId: String
    }

    struct Section: Identifiable {
        /// an SdkSidecarTeamSection*
        let id: String
        let rows: [Row]
    }

    /// What waits for the person.
    struct Waits: Identifiable {
        /// an SdkSidecarTeamAttention*
        let id: String
        let count: Int64
    }

    /// Something that the Team allows its people, or doesn't.
    struct Switch {
        struct Change: Identifiable {
            let id: Int64
            let stateId: String
            let refusal: TeamRefusal?
        }

        let isAllowed: Bool
        /// the Team's rules allow a part of it alone
        var isPartly = false
        /// why the person can't change it now, "" where they can
        let reasonId: String
        /// one that is asked about, on its way or failed
        let change: Change?
    }

    /// Deleting the Team, bound to the one it was opened for.
    struct Deletion: Identifiable {
        let id: Int64
        let stateId: String
        let networkId: String
        /// written by a person
        let networkName: String
        let canConfirm: Bool
        let refusal: TeamRefusal?
    }

    struct Network: Identifiable {
        let id: String
        /// written by a person
        let name: String
        let roleId: String
        let tierId: String
        let isCurrent: Bool
    }

    /// One of the person's Teams that they can't go to now.
    struct ClosedNetwork: Identifiable {
        let id: String
        /// written by a person
        let name: String
        let roleId: String
        /// an SdkSidecarTeamClosed*, or one that a later server has
        let reasonId: String
        /// its Owner can ask to repair its sign-in
        let canRepair: Bool
    }

    /// Going to another network, or asking to repair its sign-in.
    struct Switching {
        let networkId: String
        let isSending: Bool
        /// the repair that was asked for is there to open, once
        var opensRepair = false
        /// refused, and its Owner can ask to repair its sign-in
        var canRepair = false
        /// once done, given here alone
        let byJwt: TeamSecret?
        let refusal: TeamRefusal?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarTeamAccount*
    var accountId = ""
    /// written by a person
    var networkName = ""
    /// "" while no device has verified it
    var roleId = ""
    var tierId = ""
    /// nil while they aren't known
    var seats: (used: Int64, paid: Int64)?
    /// the most urgent first
    var waits: [Waits] = []
    /// an SdkSidecarTeamAdmins*, "" for a Team that can lose an admin
    var adminsStandingId = ""
    var sections: [Section] = []
    /// Whether the Team pays for its people's data on other people's sites, nil
    /// where there is no such switch.
    var charges: Switch?
    /// Whether its people may run agents on provider keys of their own, nil the
    /// same.
    var ownKeys: Switch?
    var canAdd = false
    var addReasonId = ""
    var canJoin = false
    var hasServices = false
    /// Every member of a Team may, and why not right now, "" where they can.
    var canLeave = false
    var leaveReasonId = ""
    var canDelete = false
    var deleteReasonId = ""
    var deletion: Deletion?

    var networksShown = KitShown.loading
    var networks: [Network] = []
    /// the person has more than are listed
    var hasMoreNetworks = false
    var closedNetworks: [ClosedNetwork] = []
    var switching: Switching?

    /// The person may buy the Team's plan and its seats.
    var buysPlan: Bool {
        sections.contains { $0.rows.contains { $0.id == SdkSidecarTeamRowBilling } }
    }
}

final class TeamController: SidecarScreenController {
    private let team: SdkSidecarTeamViewController

    init?(_ source: SidecarSource) {
        guard let team = source.sidecar.openTeamViewController(source.api) else { return nil }
        self.team = team
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = team.add(TeamChanges(changed))
        return { sub?.close() }
    }

    func start() { team.start() }
    func stop() { team.stop() }
    func close() { team.close() }

    func read(after held: TeamScreen?) -> TeamScreen? {
        guard let snapshot = team.getSnapshotSince(held?.version ?? 0) else { return nil }
        var next = TeamScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.accountId = snapshot.accountId
        next.networkName = snapshot.networkName
        next.roleId = snapshot.roleId
        next.tierId = snapshot.tierId
        next.seats = snapshot.seatsKnown ? (used: snapshot.seatsUsed, paid: snapshot.seatsPaid) : nil
        next.waits = sidecarValues(snapshot.attention?.len(), { snapshot.attention?.get($0) }) {
            .init(id: $0.id_, count: $0.count)
        }
        next.adminsStandingId = snapshot.adminsStandingId
        next.sections = sidecarValues(snapshot.sections?.len(), { snapshot.sections?.get($0) }) { section in
            .init(id: section.id_, rows: sidecarValues(section.rows?.len(), { section.rows?.get($0) }) {
                .init(
                    id: $0.id_,
                    count: $0.hasCount ? $0.count : nil,
                    isMore: $0.countOver,
                    isEnabled: $0.enabled,
                    reasonId: $0.reasonId
                )
            })
        }
        next.charges = snapshot.charges.map { charges in
            .init(
                isAllowed: charges.allowed,
                reasonId: charges.reasonId,
                change: charges.change.map {
                    .init(
                        id: $0.id_,
                        stateId: $0.stateId,
                        refusal: TeamRefusal(id: $0.errorId, message: $0.errorMessage)
                    )
                }
            )
        }
        next.ownKeys = snapshot.ownKeys.map { keys in
            .init(
                isAllowed: keys.allowed,
                isPartly: keys.some,
                reasonId: keys.reasonId,
                change: keys.change.map {
                    .init(id: $0.id_, stateId: $0.stateId, refusal: TeamRefusal(id: $0.errorId, message: ""))
                }
            )
        }
        next.canAdd = snapshot.showAdd
        next.addReasonId = snapshot.addReasonId
        next.canJoin = snapshot.showJoin
        next.hasServices = snapshot.showServices
        next.canLeave = snapshot.showLeave
        next.leaveReasonId = snapshot.leaveReasonId
        next.canDelete = snapshot.showDelete
        next.deleteReasonId = snapshot.deleteReasonId
        next.deletion = snapshot.deletion.map {
            .init(
                id: $0.id_,
                stateId: $0.stateId,
                networkId: $0.networkId,
                networkName: $0.networkName,
                canConfirm: $0.canConfirm,
                refusal: TeamRefusal(id: $0.errorId, message: $0.errorMessage)
            )
        }
        // nil until openNetworks asked for them
        next.networksShown = KitShown(snapshot.networksRead)
        next.networks = sidecarValues(snapshot.networks?.len(), { snapshot.networks?.get($0) }) {
            .init(
                id: $0.networkId,
                name: $0.name,
                roleId: $0.roleId,
                tierId: $0.tierId,
                isCurrent: $0.current
            )
        }
        next.hasMoreNetworks = snapshot.networksMore
        next.closedNetworks = sidecarValues(snapshot.networksClosed?.len(), { snapshot.networksClosed?.get($0) }) {
            .init(
                id: $0.networkId,
                name: $0.name,
                roleId: $0.roleId,
                reasonId: $0.reasonId,
                canRepair: $0.canRepair
            )
        }
        next.switching = snapshot.switching.map {
            .init(
                networkId: $0.networkId,
                isSending: $0.stateId == SdkSidecarTeamStepSending,
                opensRepair: $0.stateId == SdkSidecarTeamStepRepair,
                canRepair: $0.canRepair,
                byJwt: TeamSecret($0.byJwt),
                refusal: TeamRefusal(id: $0.errorId, message: $0.errorMessage)
            )
        }
        return next
    }

    // MARK: what the person does. Each returns at once

    func refresh() { team.refresh() }
    /// Reads the person's networks, each time their page shows.
    func openNetworks() { team.openNetworks() }
    func go(to network: TeamScreen.Network) { team.switchNetwork(network.id) }
    /// Asks for the repair of a Team's own sign-in, with the person's own
    /// sign-in here. They stay signed in where they are.
    func repairSignIn(of networkId: String) { team.repairSign(in: networkId) }
    /// They stay in this network after all, and can choose again.
    func stayHere() { team.stayHere() }

    /// On is sent at once; off is asked first, as a change to confirm.
    func setCharges(isAllowed: Bool) { team.openCharges(isAllowed) }
    func confirmCharges(_ change: TeamScreen.Switch.Change) { team.confirmCharges(change.id) }
    func closeCharges(_ change: TeamScreen.Switch.Change) { team.closeCharges(change.id) }

    /// The same.
    func setOwnKeys(isAllowed: Bool) { team.openOwnKeys(isAllowed) }
    func confirmOwnKeys(_ change: TeamScreen.Switch.Change) { team.confirmOwnKeys(change.id) }
    func closeOwnKeys(_ change: TeamScreen.Switch.Change) { team.closeOwnKeys(change.id) }

    func askDeletion() { team.openDeletion() }
    func set(_ deletion: TeamScreen.Deletion, name: String) { team.setDeletionName(deletion.id, name: name) }
    func close(_ deletion: TeamScreen.Deletion) { team.cancelDeletion(deletion.id) }
    /// `gone` runs once, on an sdk thread, when the Team is deleted, whether or
    /// not the page is still there.
    func confirm(_ deletion: TeamScreen.Deletion, gone: @escaping (_ networkId: String) -> Void) {
        team.confirmDeletion(deletion.id, listener: TeamGone(gone))
    }
}

/// The controller's listener, on an sdk thread.
private final class TeamChanges: NSObject, SdkSidecarTeamViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamChanged() {
        changed()
    }
}

private final class TeamGone: NSObject, SdkSidecarTeamDeletedListenerProtocol {
    private let gone: (String) -> Void

    init(_ gone: @escaping (String) -> Void) {
        self.gone = gone
    }

    func teamDeleted(_ networkId: String?) {
        gone(networkId ?? "")
    }
}
