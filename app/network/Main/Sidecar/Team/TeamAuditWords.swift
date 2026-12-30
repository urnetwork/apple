//
//  TeamAuditWords.swift
//  URnetwork
//
//  What an event of the Team's audit log was, by the sdk's word for it
//  (sidecar_team_audit_words.go), and who did it.
//

import Foundation
import URnetworkSdk

enum TeamAuditWords {
    /// What it was in words, else the server's own word.
    static func title(of event: TeamAuditScreen.Event) -> String {
        word(event.wordId) ?? sidecarAddress(event.actionId)
    }

    /// A person by their address, and what is no person by what it is.
    static func actor(_ actor: TeamAuditScreen.Party) -> String? {
        switch actor.kindId {
        case SdkSidecarTeamAuditActorSystem: return String(localized: "URnetwork")
        case SdkSidecarTeamAuditActorDirectory: return sidecarText("team_sync")
        case SdkSidecarTeamAuditActorApiKey: return String(localized: "API key")
        case SdkSidecarTeamAuditActorClient, SdkSidecarTeamAuditActorSidecar: return String(localized: "Device")
        default: return party(actor)
        }
    }

    /// An address, else the start of the id.
    static func party(_ party: TeamAuditScreen.Party) -> String? {
        party.email.isEmpty ? TeamWords.shortId(party.id) : sidecarAddress(party.email)
    }

    /// When it was, as much of it as its day over the group doesn't say.
    static func time(_ at: Date, day: String) -> String {
        switch day {
        case SdkSidecarDayToday, SdkSidecarDayYesterday:
            return at.formatted(date: .omitted, time: .shortened)
        case SdkSidecarDayWeek:
            return at.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        default:
            return at.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        }
    }

    /// Nil for one this app doesn't know.
    private static func word(_ id: String) -> String? {
        guard let eventWordsId = wordsIds[id] else { return nil }
        return sidecarText(eventWordsId)
    }

    /// Every word of the sdk's, with the key of its sentence.
    static let wordsIds = [
        SdkSidecarTeamAuditTeamCreated: "team_audit_team_created",
        SdkSidecarTeamAuditNetworkRenamed: "team_audit_network_renamed",
        SdkSidecarTeamAuditNetworkNameReturned: "team_audit_network_name_returned",
        SdkSidecarTeamAuditNetworkAliasChanged: "team_audit_network_alias_changed",
        SdkSidecarTeamAuditNameClaimed: "team_audit_name_claimed",
        SdkSidecarTeamAuditNameClaimWithdrawn: "team_audit_name_claim_withdrawn",
        SdkSidecarTeamAuditNameClaimObjected: "team_audit_name_claim_objected",
        SdkSidecarTeamAuditNameMoved: "team_audit_name_moved",
        SdkSidecarTeamAuditNameCaseAnswered: "team_audit_name_case_answered",
        SdkSidecarTeamAuditNameCaseAppealed: "team_audit_name_case_appealed",
        SdkSidecarTeamAuditPersonInvited: "team_audit_person_invited",
        SdkSidecarTeamAuditInviteRevoked: "team_audit_invite_revoked",
        SdkSidecarTeamAuditDeviceRefused: "team_audit_device_refused",
        SdkSidecarTeamAuditPersonAdded: "team_audit_person_added",
        SdkSidecarTeamAuditPersonApproved: "team_audit_person_approved",
        SdkSidecarTeamAuditPersonRemoved: "team_audit_person_removed",
        SdkSidecarTeamAuditPersonLeft: "team_audit_person_left",
        SdkSidecarTeamAuditPersonAsked: "team_audit_person_asked",
        SdkSidecarTeamAuditPersonWithdrawn: "team_audit_person_withdrawn",
        SdkSidecarTeamAuditGroupChanged: "team_audit_group_changed",
        SdkSidecarTeamAuditRolesChanged: "team_audit_roles_changed",
        SdkSidecarTeamAuditRoleFollow: "team_audit_role_follow",
        SdkSidecarTeamAuditRoleLeave: "team_audit_role_leave",
        SdkSidecarTeamAuditProviderKeyMade: "team_audit_provider_key_made",
        SdkSidecarTeamAuditProviderKeyUsed: "team_audit_provider_key_used",
        SdkSidecarTeamAuditRemovalSigned: "team_audit_removal_signed",
        SdkSidecarTeamAuditPersonAccessEnded: "team_audit_person_access_ended",
        SdkSidecarTeamAuditPersonSuspended: "team_audit_person_suspended",
        SdkSidecarTeamAuditPersonRestored: "team_audit_person_restored",
        SdkSidecarTeamAuditPersonDeadlineCleared: "team_audit_person_deadline_cleared",
        SdkSidecarTeamAuditDeviceAccessEnded: "team_audit_device_access_ended",
        SdkSidecarTeamAuditAccessSuspended: "team_audit_access_suspended",
        SdkSidecarTeamAuditDeviceOwnerChanged: "team_audit_device_owner_changed",
        SdkSidecarTeamAuditPreapprovalAdded: "team_audit_preapproval_added",
        SdkSidecarTeamAuditPreapprovalRemoved: "team_audit_preapproval_removed",
        SdkSidecarTeamAuditChangeProposed: "team_audit_change_proposed",
        SdkSidecarTeamAuditChangeSigned: "team_audit_change_signed",
        SdkSidecarTeamAuditChangeDue: "team_audit_change_due",
        SdkSidecarTeamAuditCheckoutOpened: "team_audit_checkout_opened",
        SdkSidecarTeamAuditSeatsAdded: "team_audit_seats_added",
        SdkSidecarTeamAuditSeatsRemoved: "team_audit_seats_removed",
        SdkSidecarTeamAuditChargesOn: "team_audit_charges_on",
        SdkSidecarTeamAuditChargesOff: "team_audit_charges_off",
        SdkSidecarTeamAuditAppDisconnected: "team_audit_app_disconnected",
        SdkSidecarTeamAuditAuthKeyCreated: "team_audit_auth_key_created",
        SdkSidecarTeamAuditAuthKeyRevoked: "team_audit_auth_key_revoked",
        SdkSidecarTeamAuditApiKeyCreated: "team_audit_api_key_created",
        SdkSidecarTeamAuditApiKeyDeleted: "team_audit_api_key_deleted",
        SdkSidecarTeamAuditOauthClientCreated: "team_audit_oauth_client_created",
        SdkSidecarTeamAuditOauthClientRevoked: "team_audit_oauth_client_revoked",
        SdkSidecarTeamAuditProviderAdded: "team_audit_provider_added",
        SdkSidecarTeamAuditProviderSecretChanged: "team_audit_provider_secret_changed",
        SdkSidecarTeamAuditProviderRemoved: "team_audit_provider_removed",
        SdkSidecarTeamAuditSignInRequired: "team_audit_sign_in_required",
        SdkSidecarTeamAuditSignInNotRequired: "team_audit_sign_in_not_required",
        SdkSidecarTeamAuditSignInRepaired: "team_audit_sign_in_repaired",
        SdkSidecarTeamAuditPersonLetBackIn: "team_audit_person_let_back_in",
        SdkSidecarTeamAuditSyncTokenCreated: "team_audit_sync_token_created",
        SdkSidecarTeamAuditSyncTurnedOff: "team_audit_sync_turned_off",
        SdkSidecarTeamAuditWebhookAdded: "team_audit_webhook_added",
        SdkSidecarTeamAuditWebhookRemoved: "team_audit_webhook_removed",
        SdkSidecarTeamAuditWebhookSkipped: "team_audit_webhook_skipped",
        SdkSidecarTeamAuditDomainAdded: "team_audit_domain_added",
        SdkSidecarTeamAuditDomainVerified: "team_audit_domain_verified",
        SdkSidecarTeamAuditDomainRemoved: "team_audit_domain_removed",
        SdkSidecarTeamAuditDomainDropped: "team_audit_domain_dropped",
        SdkSidecarTeamAuditWebNameAdded: "team_audit_web_name_added",
        SdkSidecarTeamAuditWebNameRemoved: "team_audit_web_name_removed",
        SdkSidecarTeamAuditWebNameChecked: "team_audit_web_name_checked",
        SdkSidecarTeamAuditRecordsChanged: "team_audit_records_changed",
        SdkSidecarTeamAuditRecordsPaused: "team_audit_records_paused",
        SdkSidecarTeamAuditRecordsResumed: "team_audit_records_resumed",
        SdkSidecarTeamAuditRecordsRestored: "team_audit_records_restored",
        SdkSidecarTeamAuditCertificateChanged: "team_audit_certificate_changed",
        SdkSidecarTeamAuditCertificateDue: "team_audit_certificate_due",
        SdkSidecarTeamAuditMailOff: "team_audit_mail_off",
        SdkSidecarTeamAuditMailOn: "team_audit_mail_on",
        SdkSidecarTeamAuditMailRecordsChanged: "team_audit_mail_records_changed",
        SdkSidecarTeamAuditMailRecordsFault: "team_audit_mail_records_fault",
        SdkSidecarTeamAuditMailRecordsFixed: "team_audit_mail_records_fixed",
        SdkSidecarTeamAuditMailRecordsAsked: "team_audit_mail_records_asked",
        SdkSidecarTeamAuditProjectNotRestored: "team_audit_project_not_restored",
        SdkSidecarTeamAuditProjectPartlyRestored: "team_audit_project_partly_restored",
        SdkSidecarTeamAuditRestrictionAdded: "team_audit_restriction_added",
        SdkSidecarTeamAuditRestrictionLifted: "team_audit_restriction_lifted",
        SdkSidecarTeamAuditIndexerRestarted: "team_audit_indexer_restarted",
    ]
}

/// What a row says of a change that a shortened log decided.
enum TeamAuditDecidedWords {
    static func title(_ row: TeamAuditScreen.Decided) -> String {
        let device = named(row.deviceName, row.deviceId)
        switch row.kindId {
        case SdkSidecarTeamDecidedAddDevice: return sidecarText("team_audit_decided_add_device", device)
        case SdkSidecarTeamDecidedConfirmDevice: return sidecarText("team_audit_decided_confirm_device", device)
        case SdkSidecarTeamDecidedRemoveDevice: return sidecarText("team_audit_decided_remove_device", device)
        case SdkSidecarTeamDecidedRemovePerson:
            return sidecarText("team_audit_decided_remove_person", named(row.personName, row.personId))
        default: return sidecarText("team_audit_decided_other")
        }
    }

    /// Whether it took effect, who signed it, and whose list says so.
    static func lines(_ row: TeamAuditScreen.Decided) -> String {
        [
            sidecarText(row.isTaken ? "team_audit_decided_took" : "team_audit_decided_not"),
            signed(row),
            row.listedAt.map {
                sidecarText(
                    "team_audit_decided_list",
                    named(
                        row.listPersonName.isEmpty ? row.listDeviceName : row.listPersonName,
                        row.listPersonId.isEmpty ? row.listDeviceId : row.listPersonId
                    ),
                    $0.formatted(date: .abbreviated, time: .omitted)
                )
            },
        ].compactMap { $0 }.joined(separator: "\n")
    }

    private static func signed(_ row: TeamAuditScreen.Decided) -> String {
        guard !row.signerDeviceId.isEmpty || !row.signerPersonId.isEmpty else {
            return sidecarText("team_audit_decided_recovery")
        }
        return sidecarText(
            "team_audit_decided_signed",
            named(
                row.signerPersonName.isEmpty ? row.signerDeviceName : row.signerPersonName,
                row.signerPersonId.isEmpty ? row.signerDeviceId : row.signerPersonId
            )
        )
    }

    /// A name, else the start of the id, as the log's rows do.
    private static func named(_ name: String, _ id: String) -> String {
        name.isEmpty ? TeamWords.shortId(id) ?? "" : sidecarName(name)
    }
}
