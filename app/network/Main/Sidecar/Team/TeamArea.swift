//
//  TeamArea.swift
//  URnetwork
//
//  The team: its people, devices, roles and domain (DESIGN-UI TM1 to TM11,
//  A4).
//

import SwiftUI

enum TeamRoute: Hashable {
    case home
    case people
    /// the roles, and the groups and tags of the policy
    case roles
    /// the access rules, at first those of the role with this key alone, or
    /// "" for all
    case rules(roleKey: String)
    /// who is in the group with this key
    case group(roleKey: String)
    /// making a role of the Team's own, with "", or changing the one with this
    /// key
    case ownRole(roleKey: String)
    /// what that role's people may manage
    case rights(roleKey: String)
    /// the Team plan: buying it, its seats, and who bills them (A4)
    case plan
    /// the person's networks, to go to another
    case networks
    /// Join a Team, from a network of the person's own
    case join
    case add
    /// the invitations that nobody has used yet
    case invites
    case authKeys
    case oauthClients
    /// the devices that wait for an approval
    case waiting
    /// the repositories that the Team's people show each other
    case projects
    /// the sessions that they let each other use
    case sessions
    /// the identity provider and the directory sync
    case signIn
    /// the provider's groups and the roles that follow them
    case groupRoles
    case domains
    case audit
    /// where the audit log is sent
    case webhooks
}

struct TeamArea: View {
    let route: TeamRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            TeamView(open: open)
        case .people:
            TeamPeopleView()
        case .roles:
            TeamRolesView(open: open)
        case .rules(let roleKey):
            TeamRulesView(roleKey: roleKey, open: open)
        case .group(let roleKey):
            TeamGroupView(roleKey: roleKey)
        case .ownRole(let roleKey):
            TeamOwnRoleView(roleKey: roleKey)
        case .rights(let roleKey):
            TeamRoleRightsView(roleKey: roleKey)
        case .plan:
            TeamPlanView(open: open)
        case .networks:
            TeamNetworksView()
        case .join:
            TeamJoinView()
        case .add:
            TeamAddView(open: open)
        case .invites:
            TeamInvitesView()
        case .authKeys:
            TeamAuthKeysView()
        case .oauthClients:
            TeamOauthClientsView()
        case .waiting:
            TeamWaitingView()
        case .projects:
            TeamProjectsView(open: open)
        case .sessions:
            TeamSessionsView(open: open)
        case .signIn:
            TeamSignInView(open: open)
        case .groupRoles:
            TeamGroupRolesView(open: open)
        case .domains:
            TeamDomainsView()
        case .audit:
            TeamAuditView(open: open)
        case .webhooks:
            TeamWebhooksView()
        }
    }
}
