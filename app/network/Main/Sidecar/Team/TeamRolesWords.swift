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

    private static func unread(_ errorId: String) -> String? {
        switch errorId {
        case SdkSidecarTeamAccessNotHeld: return sidecarText("team_roles_not_held")
        case SdkSidecarTeamAccessUpgrade: return sidecarText("team_roles_upgrade")
        case SdkSidecarTeamAccessForked: return sidecarText("team_roles_forked")
        case SdkSidecarTeamErrorSignedOut: return sidecarText("sidecar_state_not_signed_in")
        default: return nil
        }
    }

    static func isBuiltIn(_ role: TeamRolesScreen.Role) -> Bool { role.kindId == SdkSidecarTeamAccessBuiltIn }

    /// A built-in role by the app's word for it, a group or a tag by its own
    /// name.
    static func title(_ role: TeamRolesScreen.Role) -> String {
        isBuiltIn(role) ? TeamWords.role(role.roleId) : role.name
    }

    /// Over the groups and tags; the built-in roles stand first and need none.
    static func group(_ role: TeamRolesScreen.Role) -> String {
        isBuiltIn(role) ? "" : sidecarText("team_roles_policy_groups")
    }

    /// Under its name: what it is, who keeps it, and how many hold it.
    static func facts(_ role: TeamRolesScreen.Role) -> String? {
        KitRules.facts([
            kind(role),
            role.isFromDirectory ? sidecarText("team_role_directory") : nil,
            role.kindId == SdkSidecarTeamAccessTag ? nil : sidecarText("burner_group_people", role.personCount),
            sidecarText("team_roles_devices", role.deviceCount),
            sidecarText("team_roles_rule_count", role.ruleCount),
        ])
    }

    private static func kind(_ role: TeamRolesScreen.Role) -> String? {
        switch role.kindId {
        case SdkSidecarTeamAccessGroup: return sidecarText("approval_field_group")
        case SdkSidecarTeamAccessTag: return sidecarText("team_role_tag")
        default: return nil
        }
    }

    /// No role has a range of its own yet, and one of a newer sdk isn't guessed.
    static func range(_ rangeId: String) -> String? {
        rangeId == SdkSidecarTeamRangeNone ? sidecarText("team_roles_range_none") : nil
    }

    /// The Team's block, with the part that stays with its services apart.
    static func addresses(_ addresses: TeamRolesScreen.Addresses) -> [KitFact] {
        [
            KitFact(label: sidecarText("team_roles_block"), value: sidecarAddress(addresses.block)),
            addresses.services.isEmpty ? nil : KitFact(
                label: sidecarText("team_roles_block_services"), value: sidecarAddress(addresses.services)
            ),
        ].compactMap { $0 }
    }

    static func taken(_ addresses: TeamRolesScreen.Addresses) -> String {
        sidecarText("team_roles_block_taken", addresses.taken.formatted(), addresses.limit.formatted())
    }

    /// A search is there once the list is longer than what a person sees whole,
    /// and as long as it narrows the list.
    static func hasSearch<Row: SidecarRow>(_ rows: SidecarRows<Row>, query: String) -> Bool {
        !query.isEmpty || ![.empty, .small].contains(KitRules.tier(count: rows.edges.totalCount ?? rows.rows.count))
    }

    // MARK: one role

    static func holders(_ role: TeamRolesScreen.Role) -> String {
        switch role.kindId {
        case SdkSidecarTeamAccessGroup: return sidecarText("team_role_group_people")
        case SdkSidecarTeamAccessTag: return sidecarText("team_role_tag_devices")
        default: return sidecarText("team_role_people")
        }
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

    static func title(_ rule: TeamRolesScreen.Rule) -> String {
        rule.name.isEmpty ? sidecarText("team_role_rule_number", rule.number.formatted()) : rule.name
    }

    /// What the rule lets its holders do. Everything that narrows it is said.
    static func facts(_ rule: TeamRolesScreen.Rule) -> [KitFact] {
        let reaches = KitRules.facts([
            rule.to.joined(separator: ", "),
            rule.allow.joined(separator: ", "),
            // the policy's own word for the way there
            rule.via.isEmpty ? nil : "via " + rule.via.joined(separator: ", "),
        ])
        return [
            reaches.map { KitFact(label: sidecarText("approval_field_reaches"), value: sidecarAddress($0)) },
            rule.ports.isEmpty ? nil : KitFact(
                label: sidecarText("approval_field_ports"), value: sidecarAddress(rule.ports.joined(separator: ", "))
            ),
        ].compactMap { $0 }
    }

    /// When it counts, and what its writer noted.
    static func notes(_ rule: TeamRolesScreen.Rule) -> [String] {
        [
            rule.kindId == SdkSidecarTeamAccessRuleRequest ? sidecarText("team_role_rule_request") : nil,
            rule.isExpired
                ? String(localized: "Expired")
                : rule.until.map { sidecarText("bot_thr_until", $0.formatted(date: .abbreviated, time: .shortened)) },
            rule.note.isEmpty ? nil : rule.note,
        ].compactMap { $0 }
    }

    /// Where the page has only the first of them.
    static func more(shown: Int, of total: Int64) -> String? {
        shown < total
            ? sidecarText("team_role_rules_shown", Int64(shown).formatted(), total.formatted()) : nil
    }

    // MARK: who holds it

    /// A person by their address, a device by its name.
    static func title(_ holder: TeamRolesScreen.Holder) -> String {
        holder.isPerson || holder.deviceName.isEmpty ? TeamWords.person(holder.email) : holder.deviceName
    }

    static func facts(_ holder: TeamRolesScreen.Holder) -> String? {
        let me = holder.isMe ? sidecarText("team_people_you") : nil
        guard holder.isPerson else {
            return KitRules.facts([
                holder.deviceName.isEmpty ? TeamWords.shortId(holder.id) : nil,
                holder.address.isEmpty ? nil : sidecarAddress(holder.address),
                me ?? (holder.email.isEmpty || holder.deviceName.isEmpty ? nil : sidecarAddress(holder.email)),
                holder.isTemporary ? sidecarText("team_key_ephemeral") : nil,
                state(holder.stateId),
            ])
        }
        return KitRules.facts([
            me,
            TeamWords.personId(holder.email, id: holder.memberId),
            holder.isInTeam ? sidecarText("team_roles_devices", holder.deviceCount) : sidecarText("team_role_not_in_team"),
            holder.isInTeam && !holder.isInForce ? sidecarText("team_role_not_in_force") : nil,
        ])
    }

    private static func state(_ id: String) -> String? {
        switch id {
        case "": return nil
        case SdkSidecarTeamAccessDeviceSuspended: return sidecarText("connections_suspended")
        case SdkSidecarTeamAccessDeviceParked: return sidecarText("bot_wait_parked")
        case SdkSidecarTeamAccessDeviceExpired: return String(localized: "Expired")
        // it may not be used, and this app can't say why
        default: return sidecarText("sidecar_state_unavailable")
        }
    }
}
