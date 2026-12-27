//
//  TeamKeyWords.swift
//  URnetwork
//
//  The words of the Team's auth keys: what one lets in, and what ending it
//  does.
//

import Foundation
import URnetworkSdk

enum TeamKeyWords {
    /// What the Team calls it. One without a name goes by that, and its id
    /// stands in the second line.
    static func title(_ key: TeamAddScreen.AuthKey) -> String {
        key.name.isEmpty ? sidecarText("team_key_unnamed") : sidecarName(key.name)
    }

    static func line(_ key: TeamAddScreen.AuthKey) -> String? {
        KitRules.facts([
            key.name.isEmpty ? sidecarAddress(key.id) : nil,
            key.role.map(TeamRulesWords.title),
            key.isMine ? sidecarText("team_people_you") : nil,
            sidecarText("team_key_used", key.uses, key.maxUses),
            lettingIn(key),
            key.expiresAt.map { String(localized: "Expires") + " " + sidecarWhen($0) },
            key.isEphemeral ? sidecarText("team_key_ephemeral") : nil,
        ])
    }

    private static func lettingIn(_ key: TeamAddScreen.AuthKey) -> String? {
        if let until = key.admitsUntil {
            return sidecarText("team_key_lets_in_left", Int(key.letInLeft), sidecarWhen(until))
        }
        return key.isPreApproved ? sidecarText("team_key_lets_in_short") : nil
    }

    /// Under the switches: what the key does once it is used. Never behind a
    /// tap.
    static func note(_ form: TeamAddScreen.Form) -> String {
        guard form.isPreApproved else { return sidecarText("team_key_still_waits") }
        let days = TeamWords.days(form.expireSeconds / TeamWords.daySeconds)
        return sidecarText("team_key_lets_in_note", Int(form.uses), days)
    }

    /// Why it can't let devices in by itself.
    static func preApprovedReason(_ reasonId: String) -> String? {
        switch reasonId {
        case SdkSidecarTeamKeyNeedsRole: return sidecarText("team_key_lets_in_needs_role")
        case SdkSidecarTeamKeyNoStorage: return sidecarText("team_key_lets_in_no_storage")
        default: return accessReason(reasonId)
        }
    }

    /// Why the access pages can't say or do it.
    static func accessReason(_ reasonId: String) -> String? {
        TeamRolesWords.unread(reasonId) ?? TeamWords.reason(reasonId)
    }

    static func effect(of end: TeamAddScreen.End) -> String {
        guard end.isKey else { return sidecarText("team_oauth_client_end_effect") }
        return sidecarText(end.isLettingIn ? "team_key_end_lets_in" : "team_auth_key_end_effect")
    }
}
