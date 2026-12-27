//
//  TeamRolesController.swift
//  URnetwork
//
//  The Team's roles, the groups and tags of its policy, and one of them
//  (DESIGN-UI TM5, TM6), as the sdk's controller has them
//  (sidecar_team_roles_view_controller.go): what this device last verified,
//  with what the person's draft makes of it.
//

import Foundation
import URnetworkSdk

struct TeamRolesScreen: SidecarScreenValue {
    struct Role: SidecarRow {
        let id: String
        let version: Int64
        /// SdkSidecarTeamAccessOwn, SdkSidecarTeamAccessBuiltIn,
        /// SdkSidecarTeamAccessGroup or SdkSidecarTeamAccessTag
        let kindId: String
        /// a built-in role's SdkSidecarTeamRole*, else ""
        let roleId: String
        /// the Team's own role's, a group's or a tag's, written by a person,
        /// else ""
        let name: String
        let isFromDirectory: Bool
        let personCount: Int64
        let deviceCount: Int64
        /// the rules that let its holders reach something
        let ruleCount: Int64
        let rangeId: String
        /// its own addresses, "" for none, and how many of them devices have
        let range: String
        let rangeSize: Int64
        let rangeTaken: Int64
        /// what the draft does to it, an SdkSidecarTeamRulesMark*, "" for
        /// nothing
        let markId: String
    }

    /// A person, or a device of a tag.
    struct Holder: SidecarRow {
        let id: String
        let version: Int64
        let isPerson: Bool
        let memberId: String
        /// the person's, or of whom the device is
        let email: String
        let isMe: Bool
        let isInTeam: Bool
        /// the rules in force count them already
        let isInForce: Bool
        let deviceCount: Int64
        let deviceId: String
        /// a device's, written by a person
        let deviceName: String
        let address: String
        let isTemporary: Bool
        /// an SdkSidecarTeamAccessDevice*, "" for one that may be used
        let stateId: String
        /// a device's: what let it in, nil where this device can't tell
        var letIn: DeviceLetIn?
    }

    /// The role whose page is open.
    struct Open {
        let id: String
        /// nil once the policy has it no more
        let role: Role?
        /// SdkSidecarTeamManages* of a built-in role, SdkSidecarTeamRight* of the
        /// Team's own
        let manages: [String]
        /// who may give the tag, as the policy writes them
        let owners: [String]
        /// it can follow a group at the sign-in provider
        let canFollow: Bool
        /// the first of `role.ruleCount`
        let rules: [TeamRule]
    }

    /// The Team's own block of addresses.
    struct Addresses {
        let block: String
        let services: String
        let taken: Int64
        let limit: Int64
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// when the policy shown was signed
    var signedAt: Date?
    /// somebody wrote the policy, else it is the one every Team starts with
    var hasPolicy = false
    /// nil where this device can't read them
    var addresses: Addresses?
    var query = ""
    var roles = SidecarRows<Role>()
    var open: Open?
    var holderQuery = ""
    var holders = SidecarRows<Holder>()
    /// why the roles can't be changed here, "" where they can
    var editReasonId = SdkSidecarViewNotBuilt
    var draft = TeamRulesDraft()
    /// the review of the draft
    var change: TeamRulesScreen.Change?
}

final class TeamRolesController: SidecarScreenController, TeamRulesDrafting {
    private let roles: SdkSidecarTeamRolesViewController
    // the review that was read last, for the page's Back
    private let lock = NSLock()
    private var changeId: Int64?

    init?(_ source: SidecarSource) {
        guard let roles = source.sidecar.openTeamRolesViewController(source.api) else { return nil }
        self.roles = roles
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = roles.add(TeamRolesChanges(changed))
        return { sub?.close() }
    }

    func start() { roles.start() }
    func stop() { roles.stop() }
    func close() { roles.close() }

    func read(after held: TeamRolesScreen?) -> TeamRolesScreen? {
        let screen = sidecarRead(after: held, from: TeamRolesScreen(), since: roles.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.signedAt = sidecarDate(millis: snapshot.asOfMillis)
            next.hasPolicy = snapshot.hasPolicy
            next.addresses = snapshot.addresses.map {
                .init(block: $0.block, services: $0.services, taken: $0.takenCount, limit: $0.deviceLimit)
            }
            next.query = snapshot.query
            next.holderQuery = snapshot.holderQuery
            next.open = snapshot.role.map(Self.open)
            next.editReasonId = snapshot.editReasonId
            next.draft = TeamRulesDraft(snapshot.draft)
            next.change = snapshot.change.map(TeamRulesController.change)
            let hasRoles = next.roles.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(Self.role)
            }
            let hasHolders = next.holders.apply(snapshot.holders) { index in
                snapshot.holderRows?.get(index).map(Self.holder)
            }
            return hasRoles && hasHolders
        }
        lock.withLock { changeId = screen?.change?.id }
        return screen
    }

    private static func open(_ page: SdkSidecarTeamAccessRolePage) -> TeamRolesScreen.Open {
        .init(
            id: page.key,
            role: page.row.map(role),
            manages: page.manages.map(sidecarStrings) ?? [],
            owners: page.owners.map(sidecarStrings) ?? [],
            canFollow: page.canFollow,
            rules: sidecarValues(page.rules?.len(), { page.rules?.get($0) }, TeamRule.init)
        )
    }

    private static func role(_ row: SdkSidecarTeamAccessRoleRow) -> TeamRolesScreen.Role {
        .init(
            id: row.key,
            version: row.version,
            kindId: row.kindId,
            roleId: row.roleId,
            name: row.name,
            isFromDirectory: row.directory,
            personCount: row.personCount,
            deviceCount: row.deviceCount,
            ruleCount: row.ruleCount,
            rangeId: row.rangeId,
            range: row.range,
            rangeSize: row.rangeSize,
            rangeTaken: row.rangeTaken,
            markId: row.markId
        )
    }

    private static func holder(_ row: SdkSidecarTeamAccessHolderRow) -> TeamRolesScreen.Holder {
        .init(
            id: row.key,
            version: row.version,
            isPerson: row.isPerson,
            memberId: row.memberId,
            email: row.email,
            isMe: row.me,
            isInTeam: row.inTeam,
            isInForce: row.inForce,
            deviceCount: row.deviceCount,
            deviceId: row.deviceId,
            deviceName: row.deviceName,
            address: row.address,
            isTemporary: row.ephemeral,
            stateId: row.stateId,
            letIn: row.letIn.map { DeviceLetIn($0) }
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { roles.refresh() }
    func loadOlder() { roles.loadOlder() }
    func search(_ query: String) { roles.setQuery(query) }
    /// Beside the list, a review makes room for it.
    func open(_ role: TeamRolesScreen.Role) {
        closeReview()
        roles.openRole(role.id)
    }
    /// Back from the review, or else from the role.
    func closeOpen() {
        if lock.withLock({ changeId }) == nil {
            roles.closeRole()
        } else {
            closeReview()
        }
    }
    private func closeReview() {
        if let changeId = lock.withLock({ changeId }) {
            roles.closeChange(changeId)
        }
    }
    func loadOlderHolders() { roles.loadOlderHolders() }
    func search(holders query: String) { roles.setHolderQuery(query) }

    func discardDraft() { roles.discardDraft() }
    func review() { roles.review() }
    func confirm(_ change: TeamRulesScreen.Change) { roles.confirmChange(change.id) }
    func close(_ change: TeamRulesScreen.Change) { roles.closeChange(change.id) }
    func understand(_ change: TeamRulesScreen.Change, isUnderstood: Bool) {
        roles.setChangeUnderstood(change.id, understood: isUnderstood)
    }
    func removeTest(_ id: String, from change: TeamRulesScreen.Change) { roles.removeCheck(change.id, key: id) }
    func dropDeparted(from change: TeamRulesScreen.Change) { roles.dropDeparted(change.id) }
}

/// The controller's listener, on an sdk thread.
private final class TeamRolesChanges: NSObject, SdkSidecarTeamRolesViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamRolesChanged() {
        changed()
    }
}
