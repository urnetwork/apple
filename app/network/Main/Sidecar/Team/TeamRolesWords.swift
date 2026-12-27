//
//  TeamRolesWords.swift
//  URnetwork
//
//  What the pages of the Team's roles say. A group or a tag is never called a
//  role, and what the policy writes stays as it is written: its selectors, its
//  action names and its ports.
//

import Foundation
import URnetworkSdk

enum TeamRolesWords {
    /// The page's read, with why this device can't tell what the policy says.
    static func read(_ shown: KitShown) -> KitReadWords {
        let why = unread(shown.errorId)
        return .page(
            empty: "",
            failed: why ?? sidecarText("team_failed"),
            unavailable: why ?? TeamWords.reason(shown.errorId),
            notAllowed: sidecarText("team_reason_role")
        )
    }

    /// Nil where the policy can be read.
    static func unread(_ errorId: String) -> String? {
        switch errorId {
        case SdkSidecarTeamAccessNotHeld: return sidecarText("team_roles_not_held")
        case SdkSidecarTeamAccessUpgrade: return sidecarText("team_roles_upgrade")
        case SdkSidecarTeamAccessForked: return sidecarText("team_roles_forked")
        case SdkSidecarTeamErrorSignedOut: return sidecarText("sidecar_state_not_signed_in")
        default: return nil
        }
    }

    static func isBuiltIn(_ role: TeamRolesScreen.Role) -> Bool { role.kindId == SdkSidecarTeamAccessBuiltIn }

    /// One that the Team made itself.
    static func isOwn(_ role: TeamRolesScreen.Role) -> Bool { role.kindId == SdkSidecarTeamAccessOwn }

    static func isKnown(_ role: TeamRolesScreen.Role) -> Bool {
        [
            SdkSidecarTeamAccessOwn, SdkSidecarTeamAccessBuiltIn, SdkSidecarTeamAccessGroup, SdkSidecarTeamAccessTag,
        ].contains(role.kindId)
    }

    /// A built-in role by the app's word for it, any other by its own name.
    static func title(_ role: TeamRolesScreen.Role) -> String {
        isBuiltIn(role) ? TeamWords.role(role.roleId) : role.name
    }

    /// Over the Team's own roles, and over the groups and tags. The built-in
    /// ones need a heading only where the Team's own stand above them.
    static func group(_ role: TeamRolesScreen.Role, hasOwn: Bool) -> String {
        switch role.kindId {
        case SdkSidecarTeamAccessOwn: return sidecarText("team_own_roles")
        case SdkSidecarTeamAccessBuiltIn: return hasOwn ? sidecarText("team_roles_built_in") : ""
        default: return sidecarText("team_roles_policy_groups")
        }
    }

    /// Under its name: what isn't saved of it, how many hold it, a tag's
    /// devices, what it reaches, and who keeps it.
    static func facts(_ role: TeamRolesScreen.Role) -> String? {
        let isTag = role.kindId == SdkSidecarTeamAccessTag
        return KitRules.facts([
            TeamRuleEditorWords.mark(role.markId),
            isTag ? sidecarText("team_role_tag") : nil,
            isTag
                ? sidecarText("team_roles_devices", role.deviceCount)
                : sidecarText("burner_group_people", role.personCount),
            isOwn(role) ? sidecarText("team_roles_devices", role.deviceCount) : nil,
            sidecarText("team_roles_rule_count", role.ruleCount),
            role.isFromDirectory ? sidecarText("team_role_directory") : nil,
        ])
    }

    /// The role's own addresses; those of a newer sdk aren't guessed.
    static func range(_ role: TeamRolesScreen.Role) -> String? {
        switch role.rangeId {
        case SdkSidecarTeamRangeNone: return sidecarText("team_roles_range_none")
        case SdkSidecarTeamRangeSet:
            return KitRules.facts([sidecarAddress(role.range), taken(role.rangeTaken, of: role.rangeSize)])
        default: return nil
        }
    }

    static func taken(_ taken: Int64, of total: Int64) -> String {
        sidecarText("team_roles_block_taken", taken.formatted(), total.formatted())
    }

    /// A large list has a search, and it stays as long as it narrows the list.
    static func hasSearch<Row: SidecarRow>(_ rows: SidecarRows<Row>, query: String) -> Bool {
        guard query.isEmpty else { return true }
        // the sdk doesn't count one that has no end yet
        return rows.edges.totalCount.map { KitRules.tier(count: $0) == .large } ?? rows.edges.hasOlder
    }

    // MARK: one role

    static func holders(_ role: TeamRolesScreen.Role) -> String {
        switch role.kindId {
        case SdkSidecarTeamAccessGroup: return sidecarText("team_role_group_people")
        case SdkSidecarTeamAccessTag: return sidecarText("team_role_tag_devices")
        default: return sidecarText("team_role_people")
        }
    }

    /// Over a person or a device of the Team's own role, which can have both.
    static func holders(_ role: TeamRolesScreen.Role, like holder: TeamRolesScreen.Holder) -> String {
        isOwn(role) && !holder.isPerson ? String(localized: "Devices") : holders(role)
    }

    static func nobody(_ role: TeamRolesScreen.Role) -> String {
        switch role.kindId {
        case SdkSidecarTeamAccessGroup: return sidecarText("team_role_group_empty")
        case SdkSidecarTeamAccessTag: return sidecarText("team_role_tag_empty")
        default: return sidecarText("team_role_empty")
        }
    }

    static func searchHolders(_ role: TeamRolesScreen.Role) -> String {
        role.kindId == SdkSidecarTeamAccessTag
            ? sidecarText("bridge_search_devices") : sidecarText("team_people_search")
    }

    /// Nil for one that this app has no word for, which is then left out.
    static func manages(_ id: String) -> String? {
        switch id {
        case SdkSidecarTeamManagesPeople: return sidecarText("team_people")
        case SdkSidecarTeamManagesDevices: return String(localized: "Devices")
        case SdkSidecarTeamManagesAccessRules: return sidecarText("team_scope_policy")
        case SdkSidecarTeamManagesAuthKeys: return sidecarText("team_auth_keys")
        case SdkSidecarTeamManagesSignIn: return sidecarText("team_identity_provider")
        case SdkSidecarTeamManagesDomains: return sidecarText("team_custom_domain")
        case SdkSidecarTeamManagesBilling: return sidecarText("team_billing")
        case SdkSidecarTeamManagesAuditLog: return sidecarText("team_audit_log")
        case SdkSidecarTeamManagesAuditSending: return sidecarText("team_webhooks")
        case SdkSidecarTeamManagesDeletion: return sidecarText("team_delete_action")
        default: return nil
        }
    }

    /// Where the page has only the first of them.
    static func more(shown: Int, of total: Int64) -> String? {
        shown < total
            ? sidecarText("team_role_rules_shown", Int64(shown).formatted(), total.formatted()) : nil
    }

    // MARK: who holds it

    /// A person by their address, a device by its name, else by its id.
    static func title(_ holder: TeamRolesScreen.Holder) -> String {
        guard !holder.isPerson else { return TeamWords.person(holder.email) }
        guard holder.deviceName.isEmpty else { return sidecarName(holder.deviceName) }
        return TeamWords.shortId(holder.deviceId) ?? sidecarText("approval_field_device")
    }

    static func facts(_ holder: TeamRolesScreen.Holder) -> String? {
        guard holder.isPerson else {
            let facts = KitRules.facts([
                holder.address.isEmpty ? nil : sidecarAddress(holder.address),
                holder.email.isEmpty ? nil : sidecarAddress(holder.email),
                holder.isTemporary ? sidecarText("team_role_temporary_device") : nil,
                state(holder.stateId),
            ])
            // what let it in is a sentence, on a line of its own
            let lines = [facts, holder.letIn?.words].compactMap { $0 }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        }
        return KitRules.facts([
            holder.isMe ? sidecarText("team_people_you") : nil,
            TeamWords.personId(holder.email, id: holder.memberId),
            0 < holder.deviceCount ? sidecarText("team_roles_devices", holder.deviceCount) : nil,
            !holder.isInTeam
                ? sidecarText("team_role_not_in_team")
                : holder.isInForce ? nil : sidecarText("team_role_not_in_force"),
        ])
    }

    private static func state(_ id: String) -> String? {
        switch id {
        case "": return nil
        case SdkSidecarTeamAccessDeviceSuspended: return sidecarText("bridge_device_suspended")
        // somebody has to let it in anew
        case SdkSidecarTeamAccessDeviceParked: return String(localized: "Waiting for approval")
        case SdkSidecarTeamAccessDeviceExpired: return String(localized: "Expired")
        // it may not be used, and this app can't say why
        default: return sidecarText("sidecar_state_unavailable")
        }
    }
}
