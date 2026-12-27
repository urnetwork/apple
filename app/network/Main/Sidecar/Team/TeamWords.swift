//
//  TeamWords.swift
//  URnetwork
//
//  What the Team's pages say alike: roles, plans, why a thing can't be done,
//  and what a refusal says. The rules are the sdk's (sidecar_team_rights.go).
//

import Foundation
import URnetworkSdk

/// Why the server or the core refused: its id, and its own words where it
/// gave some.
struct TeamRefusal: Equatable {
    let id: String
    let message: String
    /// an SdkSidecarPresenceKey*, of SdkSidecarTeamErrorPresence alone
    let presenceId: String

    init?(id: String, message: String, presenceId: String = "") {
        guard !id.isEmpty else { return nil }
        self.id = id
        self.message = message
        self.presenceId = presenceId
    }

    /// The server's words, else the app's own.
    var words: String {
        // opened again, the removal names what it loses and asks for a yes to it
        if id == SdkSidecarTeamErrorInboxKeys { return sidecarText("team_error_changed") }
        // the person's own unlock wasn't given or failed. What the core said of
        // it is for its log
        if id == SdkSidecarTeamErrorPresence { return TeamSignatureWords.refusal(id, presenceId: presenceId) }
        guard message.isEmpty else { return message }
        switch id {
        case SdkSidecarTeamErrorUnknown:
            return String(localized: "We couldn't confirm the change. This shows what's saved.")
        case SdkSidecarTeamErrorChanged:
            return sidecarText("team_error_changed")
        case SdkSidecarTeamErrorSignedOut:
            return sidecarText("sidecar_state_not_signed_in")
        case _ where SdkSidecarUnlockKindOf(id) != SdkSidecarUnlockKindNone:
            // letting a device in asks for this Mac's own unlock. Closing the
            // prompt is no refusal
            return UnlockWords.outcome(id) ?? sidecarText("storage_act_refused")
        default:
            return sidecarText("storage_act_refused")
        }
    }
}

extension TeamJoinScreen {
    /// Where every seat was taken, the person is in the Team and has no access
    /// yet.
    var joinedWords: String {
        if isWaitingForSeat { return sidecarText("team_seat_waiting_self") }
        return wasMember ? sidecarText("team_invitation_already_member") : sidecarText("team_join_done")
    }
}

enum TeamWords {
    /// A page's read, where the app's own sign-in can be what is missing.
    static func read(
        _ shown: KitShown,
        empty: String = "",
        failed: String = sidecarText("team_failed"),
        notAllowed: String = sidecarText("team_reason_role")
    ) -> KitReadWords {
        .page(
            empty: empty,
            failed: failed,
            unavailable: unavailable(shown.errorId),
            notAllowed: notAllowed
        )
    }

    private static func unavailable(_ errorId: String) -> String? {
        switch errorId {
        case SdkSidecarTeamErrorSignedOut: return sidecarText("sidecar_state_not_signed_in")
        case SdkSidecarViewNotBuilt: return sidecarText("sidecar_state_unavailable")
        case SdkSidecarViewUpdateRequired: return sidecarText("ur_older_than_app")
        default: return nil
        }
    }

    /// Why a thing can't be done now; nil where nothing is in the way.
    static func reason(_ id: String) -> String? {
        switch id {
        case "": return nil
        case SdkSidecarTeamNotRole: return sidecarText("team_reason_role")
        case SdkSidecarTeamNotUnsigned: return sidecarText("team_reason_unsigned")
        case SdkSidecarTeamNotOffline: return sidecarText("bot_agent_status_offline")
        // the plan isn't read yet, which the page's own read says
        case SdkSidecarTeamNotUnread: return nil
        case SdkSidecarViewNotBuilt: return sidecarText("sidecar_state_unavailable")
        case SdkSidecarViewUpdateRequired: return sidecarText("ur_older_than_app")
        default: return sidecarText("sidecar_state_unavailable")
        }
    }

    /// A person's name: their address, else that there is none. It is never an
    /// id, which stands in the second line (`personId`).
    static func person(_ email: String) -> String {
        email.isEmpty ? sidecarText("team_person_no_email") : sidecarAddress(email)
    }

    /// Why nobody was removed yet, nil for a refusal that says so itself.
    static func removalWaits(_ errorId: String) -> String? {
        switch errorId {
        case SdkSidecarTeamErrorAdminsUnsigned: return sidecarText("team_remove_waits_unsigned")
        case SdkSidecarTeamErrorTooFewAdmins: return sidecarText("team_remove_waits_too_few")
        case SdkSidecarTeamErrorLogUnread: return sidecarText("team_remove_waits_log")
        default: return nil
        }
    }

    /// What a removal to sign says, with what hangs on it for the Team.
    static func removalOwed(_ standingId: String) -> String {
        let owed = sidecarText("team_removal_owed")
        guard standingId == SdkSidecarTeamAdminsOneLeft else { return owed }
        return "\(owed)\n\(sidecarText("team_admins_one_left"))"
    }

    /// The start of the id of a person without an address, which tells two of
    /// them apart; nil for one with an address.
    static func personId(_ email: String, id: String) -> String? {
        email.isEmpty ? shortId(id) : nil
    }

    /// Whose they are said beside an address, which alone could be somebody
    /// else's. Nil for none that has a name.
    static func devices(_ names: [String]) -> String? {
        let names = names.filter { !$0.isEmpty }.map(sidecarName)
        return names.isEmpty ? nil : "\(String(localized: "Devices")): \(names.joined(separator: ", "))"
    }

    /// An id as a line of facts has room for it; nil for none.
    static func shortId(_ id: String) -> String? {
        guard !id.isEmpty else { return nil }
        let start = String(id.prefix(8))
        return String(localized: "ID \(start)")
    }

    /// One that no device has verified is said to be unavailable, never
    /// guessed.
    static func role(_ id: String) -> String {
        switch id {
        case SdkSidecarTeamRoleOwner: return sidecarText("team_people_role_owner")
        case SdkSidecarTeamRoleAdmin: return sidecarText("team_people_role_admin")
        case SdkSidecarTeamRoleNetworkAdmin: return sidecarText("team_people_role_network_admin")
        case SdkSidecarTeamRoleItAdmin: return sidecarText("team_people_role_it_admin")
        case SdkSidecarTeamRoleBillingAdmin: return sidecarText("team_people_role_billing_admin")
        case SdkSidecarTeamRoleAuditor: return sidecarText("team_people_role_auditor")
        case SdkSidecarTeamRoleMember: return sidecarText("team_people_role_member")
        default: return sidecarText("team_people_role_unavailable")
        }
    }

    /// A plan's name; nil for one that isn't known.
    static func tier(_ id: String) -> String? {
        switch id {
        case "free": return String(localized: "Free")
        case "pro": return String(localized: "Pro")
        case teamTier: return sidecarText("account_team")
        default: return nil
        }
    }

    static let teamTier = "team"

    /// A way into the Team (TM2), which is also the title of its form.
    static func way(_ id: String) -> String {
        switch id {
        case SdkSidecarTeamWayInvite: return sidecarText("team_invite_email")
        case SdkSidecarTeamWayQrCode: return sidecarText("team_qr_code")
        case SdkSidecarTeamWayAuthKey: return sidecarText("team_auth_keys")
        case SdkSidecarTeamWayMdmProfile: return sidecarText("team_mdm_profile")
        case SdkSidecarTeamWayOauthClient: return sidecarText("team_oauth_clients")
        case SdkSidecarTeamWayIdentityProvider: return sidecarText("team_identity_provider")
        default: return String(localized: "Waiting for approval")
        }
    }

    /// What an OAuth client may do.
    static func scope(_ id: String) -> String {
        switch id {
        case SdkSidecarTeamScopeDevices: return String(localized: "Devices")
        case SdkSidecarTeamScopeAuthKeys: return sidecarText("team_auth_keys")
        case SdkSidecarTeamScopePolicy: return sidecarText("team_scope_policy")
        case SdkSidecarTeamScopeLogs: return sidecarText("team_audit_log")
        default: return sidecarText("team_scope_all")
        }
    }

    /// What is wrong with a field the person has left; nil for nothing.
    static func field(_ errorId: String) -> String? {
        errorId.isEmpty ? nil : sidecarText("bridge_field_invalid")
    }

    /// "7 days"
    static func days(_ days: Int64) -> String {
        Duration.seconds(days * daySeconds).formatted(.units(allowed: [.days], width: .wide))
    }

    static let daySeconds: Int64 = 24 * 60 * 60
}
