//
//  TeamGroupRolesWords.swift
//  URnetwork
//
//  The words of Groups and roles.
//

import Foundation
import URnetworkSdk

enum TeamGroupRolesWords {
    static func role(_ role: TeamRulesScreen.Choice?) -> String {
        role.map(TeamRulesWords.title) ?? sidecarText("team_groups_no_role")
    }

    /// Under a group's name: how many people it has, and the role that follows
    /// it.
    static func facts(_ group: TeamGroupRolesScreen.Group) -> String? {
        KitRules.facts([
            people(group),
            role(group.role),
        ])
    }

    static func people(_ group: TeamGroupRolesScreen.Group) -> String {
        sidecarText("team_groups_people", Int(group.personCount))
    }

    /// What stands against it, shown without a tap.
    static func cautions(_ group: TeamGroupRolesScreen.Group) -> [String] {
        [
            group.isGone ? sidecarText("team_groups_gone") : nil,
            group.isUnsigned ? sidecarText("team_groups_unsigned") : nil,
        ].compactMap { $0 }
    }

    /// Under a person who waits or leaves: the role, the group, why there is
    /// nothing to press, and until when they keep the role.
    static func facts(_ person: TeamGroupRolesScreen.Person) -> String? {
        let facts = KitRules.facts([
            person.role.map(TeamRulesWords.title),
            person.group.isEmpty ? nil : sidecarName(person.group),
            reason(person.reasonId),
        ])
        return lines([facts, keysUntil(person)])
    }

    /// Under somebody who loses the role with a press: why they keep it, or until
    /// when.
    static func losing(_ person: TeamGroupRolesScreen.Person) -> String? {
        lines([reason(person.reasonId), keysUntil(person)])
    }

    private static func keysUntil(_ person: TeamGroupRolesScreen.Person) -> String? {
        person.keysUntil.map {
            sidecarText("team_groups_keys_until", $0.formatted(date: .abbreviated, time: .shortened))
        }
    }

    private static func lines(_ lines: [String?]) -> String? {
        let lines = lines.compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    static func reason(_ reasonId: String) -> String? {
        switch reasonId {
        case SdkSidecarTeamGroupNoDevice: return sidecarText("team_groups_reason_no_device")
        case SdkSidecarTeamGroupWaits: return sidecarText("team_groups_reason_waits")
        case SdkSidecarTeamGroupSignatures: return sidecarText("team_groups_reason_signatures")
        case SdkSidecarTeamGroupOwner: return sidecarText("team_groups_reason_owner")
        case SdkSidecarTeamGroupOtherRole: return sidecarText("team_groups_reason_other_role")
        default: return TeamKeyWords.accessReason(reasonId)
        }
    }

    static func title(_ change: TeamGroupRolesScreen.Change) -> String {
        switch change.actId {
        case SdkSidecarTeamGroupFollow:
            return sidecarText("team_groups_follow_title", role(change.role), sidecarName(change.group))
        case SdkSidecarTeamGroupUnfollow:
            return sidecarText("team_groups_unfollow_title", role(change.role), sidecarName(change.group))
        case SdkSidecarTeamGroupGive: return sidecarText("team_groups_give_title")
        case SdkSidecarTeamGroupTake: return sidecarText("team_groups_take_title")
        default: return sidecarText("team_groups_title")
        }
    }

    /// What it does, each only where it holds.
    static func effects(_ change: TeamGroupRolesScreen.Change) -> [String] {
        let effect: String?
        switch change.actId {
        case SdkSidecarTeamGroupFollow: effect = sidecarText("team_groups_follow_effect")
        case SdkSidecarTeamGroupUnfollow: effect = sidecarText("team_groups_unfollow_effect")
        case SdkSidecarTeamGroupTake: effect = sidecarText("team_groups_take_effect")
        // the people by name say it
        default: effect = nil
        }
        return [
            effect,
            change.isManaging ? sidecarText("team_groups_follow_manages") : nil,
        ].compactMap { $0 }
    }

    /// Under who loses the role: who doesn't have it, who keeps it, and how many
    /// signatures it takes.
    static func counts(_ change: TeamGroupRolesScreen.Change) -> [String] {
        [
            0 < change.lackCount ? sidecarText("team_groups_follow_lack", Int(change.lackCount)) : nil,
            0 < change.besideCount ? sidecarText("team_groups_follow_beside", Int(change.besideCount)) : nil,
            1 < change.neededCount ? sidecarText("team_groups_signatures", Int(change.neededCount)) : nil,
        ].compactMap { $0 }
    }

    /// How many lose the role at once, nil for nobody.
    static func losingCount(_ losing: TeamGroupRolesScreen.Losing) -> String? {
        losing.people.isEmpty ? nil : sidecarText("team_groups_follow_losing", Int64(losing.people.count))
    }

    /// All that a yes agrees to of it.
    static func lines(_ losing: TeamGroupRolesScreen.Losing) -> [String] {
        [losingCount(losing), losing.isBySignIn ? sidecarText("team_groups_follow_by_sign_in") : nil].compactMap { $0 }
            + losing.people.map { [$0.id, $0.email, Self.losing($0) ?? ""].joined(separator: "\n") }
    }

    /// Why it wasn't done, nil for nothing.
    static func refusal(_ change: TeamGroupRolesScreen.Change) -> String? {
        switch change.errorId {
        case "": return nil
        case SdkSidecarTeamGroupErrorPolicy: return sidecarText("team_groups_error_policy")
        default:
            return change.errorMessage.isEmpty
                ? TeamSignatureWords.refusal(change.errorId, presenceId: change.presenceId) : change.errorMessage
        }
    }

    /// The button of the question.
    static func act(_ change: TeamGroupRolesScreen.Change) -> String {
        switch change.actId {
        case SdkSidecarTeamGroupGive: return sidecarText("team_groups_give", Int64(change.people.count))
        case SdkSidecarTeamGroupTake: return sidecarText("team_groups_take")
        default: return String(localized: "Save")
        }
    }
}
