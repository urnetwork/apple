//
//  TeamRolesController.swift
//  URnetwork
//
//  The Team's roles, the groups and tags of its policy, and one of them
//  (DESIGN-UI TM5, TM6), as the sdk's controller has them
//  (sidecar_team_roles_view_controller.go): what this device last verified.
//  Nothing is changed here.
//

import Foundation
import URnetworkSdk

struct TeamRolesScreen: SidecarScreenValue {
    struct Role: SidecarRow {
        let id: String
        let version: Int64
        /// SdkSidecarTeamAccessBuiltIn, SdkSidecarTeamAccessGroup or
        /// SdkSidecarTeamAccessTag
        let kindId: String
        /// a built-in role's SdkSidecarTeamRole*, else ""
        let roleId: String
        /// a group's or a tag's, written by a person, else ""
        let name: String
        let isFromDirectory: Bool
        let personCount: Int64
        let deviceCount: Int64
        /// the rules that let its holders reach something
        let ruleCount: Int64
        let rangeId: String
    }

    /// A rule as the policy writes it: selectors, action names and ports.
    struct Rule {
        /// SdkSidecarTeamAccessRuleGrant or SdkSidecarTeamAccessRuleRequest
        let kindId: String
        let number: Int64
        /// written by a person, "" for none
        let name: String
        let note: String
        let to: [String]
        let allow: [String]
        /// none for every port
        let ports: [String]
        let via: [String]
        let until: Date?
        let isExpired: Bool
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
        /// a device's, written by a person
        let deviceName: String
        let address: String
        let isTemporary: Bool
        /// an SdkSidecarTeamAccessDevice*, "" for one that may be used
        let stateId: String
    }

    /// The role whose page is open.
    struct Open {
        let id: String
        /// nil once the policy has it no more
        let role: Role?
        /// SdkSidecarTeamManages* of a built-in role
        let manages: [String]
        /// who may give the tag, as the policy writes them
        let owners: [String]
        /// the first of `role.ruleCount`
        let rules: [Rule]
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
}

final class TeamRolesController: SidecarScreenController {
    private let roles: SdkSidecarTeamRolesViewController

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
        sidecarRead(after: held, from: TeamRolesScreen(), since: roles.getSnapshotSince) { next, snapshot in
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
            let hasRoles = next.roles.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(Self.role)
            }
            let hasHolders = next.holders.apply(snapshot.holders) { index in
                snapshot.holderRows?.get(index).map(Self.holder)
            }
            return hasRoles && hasHolders
        }
    }

    private static func open(_ page: SdkSidecarTeamAccessRolePage) -> TeamRolesScreen.Open {
        .init(
            id: page.key,
            role: page.row.map(role),
            manages: page.manages.map(sidecarStrings) ?? [],
            owners: page.owners.map(sidecarStrings) ?? [],
            rules: sidecarValues(page.rules?.len(), { page.rules?.get($0) }, rule)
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
            rangeId: row.rangeId
        )
    }

    private static func rule(_ row: SdkSidecarTeamAccessRuleRow) -> TeamRolesScreen.Rule {
        .init(
            kindId: row.kindId,
            number: row.number,
            name: row.name,
            note: row.note,
            to: row.to.map(sidecarStrings) ?? [],
            allow: row.allow.map(sidecarStrings) ?? [],
            ports: row.ports.map(sidecarStrings) ?? [],
            via: row.via.map(sidecarStrings) ?? [],
            until: sidecarDate(millis: row.expiresMillis),
            isExpired: row.expired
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
            deviceName: row.deviceName,
            address: row.address,
            isTemporary: row.ephemeral,
            stateId: row.stateId
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { roles.refresh() }
    func loadOlder() { roles.loadOlder() }
    func search(_ query: String) { roles.setQuery(query) }
    func open(_ role: TeamRolesScreen.Role) { roles.openRole(role.id) }
    func closeRole() { roles.closeRole() }
    func loadOlderHolders() { roles.loadOlderHolders() }
    func search(holders query: String) { roles.setHolderQuery(query) }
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
