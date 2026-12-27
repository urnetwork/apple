//
//  TeamGroupRolesController.swift
//  URnetwork
//
//  Groups at the Team's identity provider and the roles that follow them
//  (DESIGN-UI TM8), as the sdk's controller has them
//  (sidecar_team_group_roles_view_controller.go).
//

import Foundation
import URnetworkSdk

struct TeamGroupRolesScreen: SidecarScreenValue {
    struct Group: SidecarRow {
        let id: String
        let version: Int64
        /// as the provider calls it: other people's words
        let name: String
        let personCount: Int64
        /// those of its people who aren't in the Team
        let outsideCount: Int64
        /// the role that follows it, nil for none
        let role: TeamRulesScreen.Choice?
        /// a role follows it, and the provider doesn't tell of it any more
        let isGone: Bool
        /// that the role follows it isn't signed, so nobody loses the role by
        /// leaving the group
        let isUnsigned: Bool
    }

    /// Somebody whose group and role differ.
    struct Person: Identifiable, Equatable {
        let id: String
        let email: String
        let group: String
        let role: TeamRulesScreen.Choice?
        let isChosen: Bool
        /// somebody who lacks the role: why there is nothing to press here, "" where
        /// there is. Somebody who left: why the role isn't gone by itself
        let reasonId: String
        /// somebody who left: the role can be taken from them, whatever the reason
        let canTake: Bool
        /// somebody who left: the role goes once a device that has its keys is on,
        /// and at the latest then. Nil for one who loses it without that wait
        var keysUntil: Date?
    }

    /// What a role that is to follow a group takes away at once: said before the
    /// yes on the page that begins it, and on another admin's before theirs.
    struct Losing: Equatable {
        /// who has the role though they left the group. One with a reason keeps it
        /// until a person takes it
        var people: [Person] = []
        /// somebody whose sign-in names no groups counts as in none
        var isBySignIn = false
    }

    /// What a press does, shown before it, and what became of it.
    struct Change: Identifiable {
        let id: Int64
        /// an SdkSidecarTeamGroupFollow, Unfollow, Give or Take
        let actId: String
        /// an SdkSidecarTeamStep*
        let stateId: String
        let group: String
        let role: TeamRulesScreen.Choice?
        let isManaging: Bool
        let lackCount: Int64
        let besideCount: Int64
        var losing = Losing()
        let people: [Person]
        let neededCount: Int64
        /// it is done, and waits for the other Owners and Admins
        let isWaiting: Bool
        /// it is done, signed on this device, and whether it arrived isn't known
        var isPending = false
        /// what to think of twice, as on the rules' sheet, and the yes that the
        /// hard ones take
        var warnings: [TeamRulesScreen.Warning] = []
        var needsUnderstood = false
        var isUnderstood = false
        /// what it does to the addresses of the Team's devices, nil for nothing
        var addresses: TeamRulesScreen.AddressMoves?
        /// what may be lost for good with the roles, and the yes to it
        var keys = TeamPeopleScreen.LostKeys()
        let canSend: Bool
        var errorId = ""
        /// the server's words
        var errorMessage = ""
        /// an SdkSidecarPresenceKey*, "" where it isn't known
        var presenceId = ""

        var isSending: Bool { stateId == SdkSidecarTeamStepSending }
        var isDone: Bool { stateId == SdkSidecarTeamStepDone }

        /// what a yes agrees to: another of it takes the press anew
        var asked: [String] {
            [actId, group, role?.id ?? "", neededCount.description] + people.flatMap { [$0.id, $0.role?.id ?? ""] }
                + warnings.map(TeamRulesReviewWords.warning) + TeamGroupRolesWords.lines(losing)
                + (addresses.map(TeamAddressMovesWords.lines) ?? []) + InboxKeysWords.lines(keys.losses)
        }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var isConnected = false
    var isSignInsOnly = false
    var query = ""
    var groups = SidecarRows<Group>()
    /// the group whose page is open, and the roles it can stand for
    var group: Group?
    var roles: [TeamRulesScreen.Choice] = []
    var waiting: [Person] = []
    var chosenCount: Int64 = 0
    var hasMoreWaiting = false
    var leaving: [Person] = []
    /// why a group can't be given a role here, "" where it can
    var changeReasonId = ""
    var change: Change?
}

final class TeamGroupRolesController: SidecarScreenController {
    private let groups: SdkSidecarTeamGroupRolesViewController

    init?(_ source: SidecarSource) {
        guard let groups = source.sidecar.openTeamGroupRolesViewController(source.api) else { return nil }
        self.groups = groups
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = groups.add(TeamGroupRolesChanges(changed))
        return { sub?.close() }
    }

    func start() { groups.start() }
    func stop() { groups.stop() }
    func close() { groups.close() }

    func read(after held: TeamGroupRolesScreen?) -> TeamGroupRolesScreen? {
        sidecarRead(after: held, from: TeamGroupRolesScreen(), since: groups.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.isConnected = snapshot.connected
            next.isSignInsOnly = snapshot.signInsOnly
            next.query = snapshot.query
            next.group = snapshot.group.map(TeamGroupRolesScreen.Group.init)
            next.roles = TeamRulesScreen.Choice.list(snapshot.roles)
            next.waiting = Self.people(snapshot.waiting)
            next.chosenCount = snapshot.chosenCount
            next.hasMoreWaiting = snapshot.hasMore
            next.leaving = Self.people(snapshot.leaving)
            next.changeReasonId = snapshot.changeReasonId
            next.change = snapshot.change.map { change in
                .init(
                    id: change.id_, actId: change.actId, stateId: change.stateId, group: change.group,
                    role: change.role.map { TeamRulesScreen.Choice($0) }, isManaging: change.manages,
                    lackCount: change.lackCount, besideCount: change.besideCount,
                    losing: .init(people: Self.people(change.losing), isBySignIn: change.bySignIn),
                    people: Self.people(change.people), neededCount: change.neededCount, isWaiting: change.waits,
                    isPending: change.pending, warnings: TeamRulesController.warnings(change.warnings),
                    needsUnderstood: change.needsUnderstood, isUnderstood: change.understood,
                    addresses: change.addresses.map(TeamRulesController.addresses),
                    keys: .init(
                        losses: InboxKeysLoss.all(change.inboxKeys), asks: change.asksLoseKeys,
                        isAccepted: change.losesKeys
                    ),
                    canSend: change.canSend, errorId: change.errorId, errorMessage: change.errorMessage,
                    presenceId: change.presenceId
                )
            }
            return next.groups.apply(snapshot.list) { index in
                snapshot.groups?.get(index).map(TeamGroupRolesScreen.Group.init)
            }
        }
    }

    /// The page of a waiting change has the same.
    static func people(_ list: SdkSidecarTeamGroupPersonList?) -> [TeamGroupRolesScreen.Person] {
        sidecarValues(list?.len(), { list?.get($0) }) { person in
            .init(
                id: person.key, email: person.email, group: person.group,
                role: person.role.map { TeamRulesScreen.Choice($0) }, isChosen: person.chosen,
                reasonId: person.reasonId, canTake: person.canTake,
                keysUntil: sidecarDate(millis: person.keysUntilMillis)
            )
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { groups.refresh() }
    func loadOlder() { groups.loadOlder() }
    func search(_ query: String) { groups.setQuery(query) }
    func open(_ group: TeamGroupRolesScreen.Group) { groups.openGroup(group.id) }
    func closeGroup() { groups.closeGroup() }
    /// nil for no role
    func choose(role: TeamRulesScreen.Choice?) { groups.chooseRole(role?.id ?? "") }
    func choose(_ person: TeamGroupRolesScreen.Person, isChosen: Bool) { groups.choosePerson(person.id, on: isChosen) }
    func chooseAll() { groups.chooseAll(true) }
    func askGive() { groups.openGive() }
    func askTake(_ person: TeamGroupRolesScreen.Person) { groups.openTake(person.id) }
    func understand(_ change: TeamGroupRolesScreen.Change, isUnderstood: Bool) {
        groups.setChangeUnderstood(change.id, understood: isUnderstood)
    }
    /// The person's yes, or its end, to what the roles lose for good.
    func setLosesKeys(_ loses: Bool, by change: TeamGroupRolesScreen.Change) {
        groups.setChangeLosesKeys(change.id, loses: loses)
    }
    func confirm(_ change: TeamGroupRolesScreen.Change) { groups.confirmChange(change.id) }
    func close(_ change: TeamGroupRolesScreen.Change) { groups.closeChange(change.id) }
}

private extension TeamGroupRolesScreen.Group {
    init(_ group: SdkSidecarTeamProviderGroup) {
        self.init(
            id: group.key, version: group.version, name: group.name, personCount: group.personCount,
            outsideCount: group.outsideCount, role: group.role.map { TeamRulesScreen.Choice($0) }, isGone: group.gone,
            isUnsigned: group.unsigned_
        )
    }
}

/// The controller's listener, on an sdk thread.
private final class TeamGroupRolesChanges: NSObject, SdkSidecarTeamGroupRolesViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamGroupRolesChanged() {
        changed()
    }
}
