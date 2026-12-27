//
//  TeamOwnRoleController.swift
//  URnetwork
//
//  A role that the Team made itself (DESIGN-UI TM5, TM6), as the sdk's
//  controller has it. Its halves are saved apart: name, people, devices and
//  addresses with the draft that the access rules have too, its rights by the
//  Team's Owners and Admins.
//

import Foundation
import URnetworkSdk

struct TeamOwnRoleScreen: SidecarScreenValue {
    struct Role {
        let id: String
        let name: String
        let isForPeople: Bool
        let isForDevices: Bool
        /// how many devices its addresses have room for, 0 for none of its own
        let rangeSize: Int64
        let rangeSizes: [Int64]
        /// only the draft has it
        let isNew: Bool
        /// an SdkSidecarTeamRoleName*, "" for a name that the policy takes
        let nameErrorId: String
        /// the group at the sign-in provider that it follows, as the provider called
        /// it, "" for none: whoever leaves the group loses the role
        var followsGroup = ""
    }

    /// Something that the role's people may manage.
    struct Right: Identifiable {
        /// an SdkSidecarTeamRight*
        let id: String
        /// as it was signed
        let isOn: Bool
        /// as it stands on the page
        let isChosen: Bool
        /// why this person can't change it, "" where they can
        let reasonId: String
    }

    /// Somebody who is in the role, or in its signed rights.
    struct Holder: SidecarRow {
        /// the member's
        let id: String
        let version: Int64
        let email: String
        let isMe: Bool
        /// false for one who left the role and still has its rights
        let isInRole: Bool
        let isOn: Bool
        let isChosen: Bool
        /// they have its access, and not its rights
        let hasAccessOnly: Bool
        /// why the rights can't be given to them. Taking them away works always
        let reasonId: String

        var canChange: Bool { reasonId.isEmpty || isOn || isChosen }
    }

    /// What one person gains and loses, as the ids of rights.
    struct Move {
        let memberId: String
        let email: String
        let isMe: Bool
        /// what they are in the Team now, an SdkSidecarTeamRole*
        let roleId: String
        /// their devices' names, and whether the server confirms the address, as
        /// a role change's
        let devices: [String]
        let addressId: String
        let gains: [String]
        let loses: [String]
    }

    /// The change of the rights that this person signs.
    struct RightsChange {
        let id: Int64
        /// an SdkSidecarTeamStep*
        let stateId: String
        /// what the role may do, as the ids of rights: a role that nobody has
        /// changes without people
        let before: [String]
        let after: [String]
        let people: [Move]
        let signaturesNeeded: Int64
        /// with this person's own signature counted, no Owner has signed yet, and
        /// one has to
        let needsOwner: Bool
        let replacesWaiting: Bool
        /// as TeamPeopleScreen.RoleChange has it
        var followsGroup = ""
        let endsAt: Date?
        /// how it went, an SdkSidecarTeamSignature*
        let signatureId: String
        let errorId: String
        let presenceId: String
    }

    /// Own roles turned on in a Team that is older than they are. There is no
    /// way back from it.
    struct TurnOn {
        let id: Int64
        /// an SdkSidecarTeamStep*
        let stateId: String
        /// the first of those that pause until they are updated
        let devices: [TeamRulesScreen.Subject]
        let deviceCount: Int64
        /// there are more than those, and nobody lists them
        let hasMoreDevices: Bool
        let errorId: String
        let presenceId: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// nil once the policy has it no more
    var role: Role?
    /// why its access can't be changed here, "" where it can
    var editReasonId = SdkSidecarViewNotBuilt
    /// why the last act wasn't done, such as SdkSidecarTeamRoleHasRights
    var errorId = ""
    var draft = TeamRulesDraft()
    /// goes up each time that the draft was thrown away: the name in the field is
    /// then the role's again
    var discardCount = 0
    var change: TeamRulesScreen.Change?
    var rights: [Right] = []
    var holders = SidecarRows<Holder>()
    var rightsChange: RightsChange?
    var turnOn: TurnOn?
    /// what was chosen is a change that can be signed: at least one right, for
    /// at least one person
    var canReviewRights = false

    /// Something of its rights isn't as it was signed, and would be lost.
    var hasChosenRights: Bool {
        rights.contains { $0.isOn != $0.isChosen } || holders.rows.contains { $0.isOn != $0.isChosen }
    }
}

final class TeamOwnRoleController: SidecarScreenController, TeamRulesDrafting {
    private let role: SdkSidecarTeamRoleEditViewController
    // the change that was read last, for the page's Back, and what was thrown
    // away: the page asks on the main thread, and a read is on another
    private let lock = NSLock()
    private var changeId: Int64?
    private var discards = TeamDraftDiscards()

    /// `roleKey` is "" for a new role.
    init?(_ source: SidecarSource, roleKey: String) {
        guard let role = source.sidecar.openTeamRoleEditViewController(source.api) else { return nil }
        self.role = role
        if roleKey.isEmpty {
            role.newRole()
        } else {
            role.openRole(roleKey)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = role.add(TeamOwnRoleChanges(changed))
        return { sub?.close() }
    }

    func start() { role.start() }
    func stop() { role.stop() }
    func close() { role.close() }

    func read(after held: TeamOwnRoleScreen?) -> TeamOwnRoleScreen? {
        // its lists come whole each time
        let screen = sidecarRead(
            after: held, from: TeamOwnRoleScreen(), since: { _ in role.getSnapshot() }
        ) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.role = snapshot.role.map(Self.role)
            next.editReasonId = snapshot.editReasonId
            next.errorId = snapshot.errorId
            next.draft = TeamRulesDraft(snapshot.draft)
            next.discardCount = lock.withLock {
                discards.see(next.draft)
                return discards.count
            }
            next.change = snapshot.change.map(TeamRulesController.change)
            next.rights = sidecarValues(snapshot.rights?.len(), { snapshot.rights?.get($0) }) {
                .init(id: $0.rightId, isOn: $0.on, isChosen: $0.chosen, reasonId: $0.reasonId)
            }
            next.canReviewRights = snapshot.rightsMoved
            next.rightsChange = snapshot.rightsChange.map(Self.rightsChange)
            next.turnOn = snapshot.turnOn.map(Self.turnOn)
            // the sdk gives all of them, and the page searches them itself
            let holders = sidecarValues(
                snapshot.rightHolders?.len(), { snapshot.rightHolders?.get($0) },
                { Self.holder($0, version: snapshot.version) }
            )
            return next.holders.apply(
                reset: true,
                edits: [.init(start: 0, removed: 0, added: holders.count)],
                count: holders.count,
                edges: .init(totalCount: holders.count)
            ) { holders[$0] }
        }
        lock.withLock { changeId = screen?.change?.id }
        return screen
    }

    private static func role(_ role: SdkSidecarTeamOwnRole) -> TeamOwnRoleScreen.Role {
        .init(
            id: role.key, name: role.name, isForPeople: role.forPeople, isForDevices: role.forDevices,
            rangeSize: role.rangeSize,
            rangeSizes: (0..<(role.rangeSizes?.len() ?? 0)).compactMap { role.rangeSizes?.get($0) },
            isNew: role.newMark, nameErrorId: role.nameErrorId, followsGroup: role.followsGroup
        )
    }

    private static func holder(_ holder: SdkSidecarTeamRightHolder, version: Int64) -> TeamOwnRoleScreen.Holder {
        .init(
            id: holder.memberId, version: version, email: holder.email, isMe: holder.me, isInRole: holder.inRole,
            isOn: holder.on, isChosen: holder.chosen, hasAccessOnly: holder.hasAccessOnly, reasonId: holder.reasonId
        )
    }

    private static func rightsChange(_ change: SdkSidecarTeamRightsChange) -> TeamOwnRoleScreen.RightsChange {
        .init(
            id: change.id_, stateId: change.stateId, before: change.rightsBefore.map(sidecarStrings) ?? [],
            after: change.rightsAfter.map(sidecarStrings) ?? [], people: moves(change.people),
            signaturesNeeded: change.signaturesNeeded, needsOwner: change.needsOwner,
            replacesWaiting: change.replacesWaiting,
            followsGroup: change.followsGroup,
            endsAt: sidecarDate(millis: change.endsMillis), signatureId: change.signatureId,
            errorId: change.errorId, presenceId: change.presenceId
        )
    }

    /// A change that waits for another admin has the same.
    static func moves(_ people: SdkSidecarTeamRightsPersonList?) -> [TeamOwnRoleScreen.Move] {
        sidecarValues(people?.len(), { people?.get($0) }) {
            .init(
                memberId: $0.memberId, email: $0.email, isMe: $0.me, roleId: $0.roleId,
                devices: TeamRulesController.names($0.devices), addressId: $0.addressId,
                gains: $0.gains.map(sidecarStrings) ?? [], loses: $0.loses.map(sidecarStrings) ?? []
            )
        }
    }

    private static func turnOn(_ turnOn: SdkSidecarTeamRolesTurnOn) -> TeamOwnRoleScreen.TurnOn {
        .init(
            id: turnOn.id_, stateId: turnOn.stateId, devices: TeamRulesController.subjects(turnOn.devices),
            deviceCount: turnOn.deviceCount, hasMoreDevices: turnOn.moreDevices, errorId: turnOn.errorId,
            presenceId: turnOn.presenceId
        )
    }

    // MARK: its access, in the draft. Each returns at once

    func refresh() { role.refresh() }
    func name(_ name: String) { role.setName(name) }
    func open(toPeople isOn: Bool) { role.setForPeople(isOn) }
    func open(toDevices isOn: Bool) { role.setForDevices(isOn) }
    /// 0 for none
    func keep(addresses size: Int64) { role.setRangeSize(size) }
    func remove() { role.removeRole() }
    func restore() { role.restoreRole() }

    func discardDraft() {
        lock.withLock { discards.begin() }
        role.discardDraft()
    }
    func review() { role.review() }
    func confirm(_ change: TeamRulesScreen.Change) { role.confirmChange(change.id) }
    func close(_ change: TeamRulesScreen.Change) { role.closeChange(change.id) }
    func understand(_ change: TeamRulesScreen.Change, isUnderstood: Bool) {
        role.setChangeUnderstood(change.id, understood: isUnderstood)
    }
    func removeTest(_ id: String, from change: TeamRulesScreen.Change) { role.removeCheck(change.id, key: id) }
    func dropDeparted(from change: TeamRulesScreen.Change) { role.dropDeparted(change.id) }

    /// Back from the review.
    func closeOpen() {
        if let changeId = lock.withLock({ changeId }) {
            role.closeChange(changeId)
        }
    }

    // MARK: its rights. Only a confirmed change signs

    func choose(_ right: TeamOwnRoleScreen.Right, isOn: Bool) { role.setRight(right.id, on: isOn) }
    func choose(_ holder: TeamOwnRoleScreen.Holder, isOn: Bool) { role.setRightHolder(holder.id, on: isOn) }
    func reviewRights() { role.openRightsChange() }
    func confirm(_ change: TeamOwnRoleScreen.RightsChange) { role.confirmRightsChange(change.id) }
    func close(_ change: TeamOwnRoleScreen.RightsChange) { role.cancelRightsChange(change.id) }

    // MARK: turning own roles on

    func confirm(_ turnOn: TeamOwnRoleScreen.TurnOn) { role.confirmTurn(on: turnOn.id) }
    func close(_ turnOn: TeamOwnRoleScreen.TurnOn) { role.cancelTurn(on: turnOn.id) }
}

/// The controller's listener, on an sdk thread.
private final class TeamOwnRoleChanges: NSObject, SdkSidecarTeamRoleEditViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamRoleEditChanged() {
        changed()
    }
}
