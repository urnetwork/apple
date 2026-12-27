//
//  TeamRowPage.swift
//  URnetwork
//
//  The pages behind the rows of the Team's page. The sdk names every row that
//  the person's role has (sidecar_team_view_controller.go), also one whose page
//  this app doesn't have: such a row isn't drawn, and never under the name of
//  another.
//

import Foundation
import URnetworkSdk

struct TeamRowPage {
    enum Opens: Equatable {
        case team(TeamRoute)
        /// the network's devices, which Account has
        case devices
    }

    let title: String
    let opens: Opens

    /// `rowId` is an SdkSidecarTeamRow*. Nil for one that opens no page here.
    init?(_ rowId: String) {
        switch rowId {
        case SdkSidecarTeamRowPeople: self.init(sidecarText("team_people"), .team(.people))
        case SdkSidecarTeamRowDevices: self.init(String(localized: "Devices"), .devices)
        case SdkSidecarTeamRowWaiting: self.init(String(localized: "Waiting for approval"), .team(.waiting))
        case SdkSidecarTeamRowProjects: self.init(sidecarText("git_repositories"), .team(.projects))
        case SdkSidecarTeamRowAgents: self.init(sidecarText("agent_access_title"), .team(.sessions))
        case SdkSidecarTeamRowAuthKeys: self.init(sidecarText("team_auth_keys"), .team(.authKeys))
        case SdkSidecarTeamRowOauthClients: self.init(sidecarText("team_oauth_clients"), .team(.oauthClients))
        case SdkSidecarTeamRowRoles: self.init(sidecarText("team_roles"), .team(.roles))
        case SdkSidecarTeamRowAccessRules: self.init(sidecarText("team_scope_policy"), .team(.rules(roleKey: "")))
        case SdkSidecarTeamRowIdentityProvider: self.init(sidecarText("team_identity_provider"), .team(.signIn))
        case SdkSidecarTeamRowCustomDomain: self.init(sidecarText("team_custom_domain"), .team(.domains))
        case SdkSidecarTeamRowAuditLog: self.init(sidecarText("team_audit_log"), .team(.audit))
        case SdkSidecarTeamRowBilling: self.init(sidecarText("team_billing"), .team(.plan))
        default: return nil
        }
    }

    private init(_ title: String, _ opens: Opens) {
        self.title = title
        self.opens = opens
    }
}

extension TeamScreen {
    /// What waits for the person, without what this app has no page for.
    var shownWaits: [Waits] {
        waits.filter {
            [SdkSidecarTeamAttentionRemovals, SdkSidecarTeamAttentionWaiting, SdkSidecarTeamAttentionChanges]
                .contains($0.id)
        }
    }

    /// The sections as the page draws them: without the rows that open nothing
    /// here, and without a section that has none left.
    var shownSections: [Section] {
        sections.compactMap { section in
            let rows = section.rows.filter {
                switch $0.id {
                case SdkSidecarTeamRowCharges: return charges != nil
                case SdkSidecarTeamRowOwnKeys: return ownKeys != nil
                default: return TeamRowPage($0.id) != nil
                }
            }
            return rows.isEmpty ? nil : Section(id: section.id, rows: rows)
        }
    }
}
