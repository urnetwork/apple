//
//  TeamRoleChangeSheet.swift
//  URnetwork
//
//  Changing a person's built-in role (DESIGN-UI TM1): the roles to choose from,
//  what the chosen one does, and then what became of it. The sdk works all of
//  it out, and nothing is signed before the person agrees to it.
//

import SwiftUI
import URnetworkSdk

struct TeamRoleChangeSheet: View {
    let change: TeamPeopleScreen.RoleChange
    let controller: TeamPeopleController?

    private var isSending: Bool { change.stateId == SdkSidecarTeamStepSending }
    private var isDone: Bool { change.stateId == SdkSidecarTeamStepDone }
    private var isFailed: Bool { change.stateId == SdkSidecarTeamStepFailed }

    var body: some View {
        KitSheet(heading: heading, request: change.asked.map { AnyHashable($0) }) {
            KitPageNote(TeamWords.personId(change.email, id: change.memberId))
            KitPageNote(TeamWords.devices(change.devices))
            if !change.addressId.isEmpty, !isDone {
                KitSection { KitMessage(text: sidecarText("team_address_unconfirmed"), isInCard: true) }
            }
            if isDone {
                TeamSigned(signatureId: change.signatureId, done: done, endsAt: change.endsAt)
            } else {
                // they stay after a refusal too: another one may go through
                choices
                effects
            }
        } foot: {
            if isDone || isFailed {
                TeamDone { controller?.close(change) }
            } else {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !isSending) {
                        controller?.close(change)
                    },
                    primary: KitAction(
                        label: sidecarText("team_role_change"),
                        isEnabled: change.canConfirm,
                        needsAll: true
                    ) { controller?.confirm(change) },
                    isBusy: isSending
                )
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(isSending)
        .privacySensitive()
        .kitOnChange(of: change.stateId) { _ in
            if isDone {
                KitAnnouncement.say(TeamSignatureWords.outcome(change.signatureId, done: done))
            } else if isFailed {
                KitAnnouncement.say(refusal)
            }
        }
    }

    /// Whose role it is; for a person without an address, whose id stands under
    /// it, what is done.
    private var heading: String {
        change.email.isEmpty ? sidecarText("team_role_change") : TeamWords.person(change.email)
    }

    private var done: String { sidecarText("team_role_change_done") }
    private var refusal: String { TeamSignatureWords.refusal(change.errorId, presenceId: change.presenceId) }

    private var choices: some View {
        KitSection {
            KitGroup {
                ForEach(change.choices, id: \.self) { roleId in
                    KitRow(
                        title: TeamWords.role(roleId),
                        end: .choice(isChosen: roleId == change.toRoleId),
                        isEnabled: !isSending && controller != nil,
                        isWhole: true,
                        action: { controller?.choose(roleId: roleId, for: change) }
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var effects: some View {
        if change.stateId == SdkSidecarTeamStepChecking {
            KitSection { KitSkeleton(count: 1) }
        } else if isFailed {
            KitSection { KitPlainText(text: refusal) }
        } else if change.asked != nil {
            KitSection {
                KitGroup { KitFacts(facts: [TeamRoleChangeWords.fact(change)]) }
            }
            TeamFollowsGroup(role: TeamWords.role(change.toRoleId), group: change.followsGroup)
            ForEach(TeamRoleChangeWords.notes(change), id: \.self) { KitPageNote($0) }
            TeamKeysLoss(
                keys: change.keys, yes: sidecarText("team_role_change_anyway"),
                isEnabled: !isSending && controller != nil
            ) { controller?.setLosesKeys($0, by: change) }
        }
    }
}

/// A role that follows a group at the provider and is given by hand: whoever has
/// left the group loses it again. Nothing where it follows none.
struct TeamFollowsGroup: View {
    /// in the words of the person's language, or as its people wrote it
    let role: String
    let group: String

    var body: some View {
        if !group.isEmpty {
            KitSection {
                KitNote(text: sidecarText("team_role_change_follows_group", role, sidecarName(group)), tone: .caution)
            }
        }
    }
}

/// What a signature made here did: the change is in force, or it waits for other
/// admins or for a connection.
struct TeamSigned: View {
    let signatureId: String
    /// said once it is in force
    let done: String
    var endsAt: Date?

    var body: some View {
        KitSection { KitPlainText(text: TeamSignatureWords.outcome(signatureId, done: done)) }
        KitPageNote(TeamSignatureWords.ends(signatureId, at: endsAt))
    }
}

/// What Change role does, each only where it holds.
enum TeamRoleChangeWords {
    static func fact(_ change: TeamPeopleScreen.RoleChange) -> KitFact {
        KitFact(
            label: sidecarText("team_change_role"),
            value: sidecarText(
                "team_change_from_to", TeamWords.role(change.fromRoleId), TeamWords.role(change.toRoleId)
            )
        )
    }

    static func notes(_ change: TeamPeopleScreen.RoleChange) -> [String] {
        [
            1 < change.signaturesNeeded
                ? sidecarText("team_role_change_signatures", change.signaturesNeeded.formatted()) : nil,
            change.needsOwner ? sidecarText("team_sign_owner_needed") : nil,
            change.endsInvites ? sidecarText("team_role_change_invites") : nil,
            change.replacesWaiting ? sidecarText("team_role_change_replaces") : nil,
            change.needed.map {
                sidecarText("team_role_change_needed", $0.before.formatted(), $0.after.formatted())
            },
        ].compactMap { $0 }
    }
}

/// What an admin's signature came to, on a person's page and on a waiting
/// change's.
enum TeamSignatureWords {
    static func outcome(_ signatureId: String, done: String) -> String {
        switch signatureId {
        case SdkSidecarTeamSignatureProposed: return sidecarText("team_sign_waits")
        case SdkSidecarTeamSignaturePending: return sidecarText("team_sign_pending")
        default: return done
        }
    }

    /// When a change that waits for other admins ends by itself.
    static func ends(_ signatureId: String, at date: Date?) -> String? {
        guard signatureId == SdkSidecarTeamSignatureProposed else { return nil }
        return date.map { sidecarText("team_change_ends", $0.formatted(date: .abbreviated, time: .shortened)) }
    }

    /// Why nothing was signed. What the core said is for its log, and never
    /// here.
    static func refusal(_ errorId: String, presenceId: String) -> String {
        switch errorId {
        case SdkSidecarTeamErrorRole: return sidecarText("team_reason_role")
        case SdkSidecarTeamErrorLastOwner: return sidecarText("team_role_change_last_owner")
        case SdkSidecarTeamErrorMemberFirst: return sidecarText("team_role_change_member_first")
        case SdkSidecarTeamErrorNoDevice: return sidecarText("team_role_change_no_device")
        case SdkSidecarTeamErrorAddressUnconfirmed: return sidecarText("team_address_unconfirmed")
        case SdkSidecarTeamErrorTooFewAdmins: return sidecarText("team_role_change_too_few")
        case SdkSidecarTeamErrorPresence:
            return PresenceWords.text(presenceId) ?? sidecarText("approval_key_failed")
        // this device is offline, or the server doesn't take own roles yet
        case SdkSidecarTeamRolesOnNotYet: return sidecarText("sidecar_state_unavailable")
        case SdkSidecarTeamAccessUpgrade: return sidecarText("team_roles_upgrade")
        case SdkSidecarTeamRoleNotAdmitted: return sidecarText("team_role_not_let_in")
        case SdkSidecarViewNotBuilt: return sidecarText("sidecar_state_unavailable")
        case SdkSidecarViewUpdateRequired: return sidecarText("ur_older_than_app")
        // no answer came, so it may be signed all the same. The question shows
        // the change that was asked for, not what is saved
        case SdkSidecarTeamErrorUnknown: return sidecarText("connections_check")
        default: return TeamRefusal(id: errorId, message: "")?.words ?? sidecarText("storage_act_refused")
        }
    }
}
