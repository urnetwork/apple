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
    /// the person's networks, to go to another
    case networks
    /// Join a Team, from a network of the person's own
    case join
    case add
    case authKeys
    case oauthClients
    /// the devices that wait for an approval
    case waiting
    /// the identity provider and the directory sync
    case signIn
    case domains
}

struct TeamArea: View {
    let route: TeamRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home, .waiting:
            SidecarComing(title: sidecarText("account_team"), line: sidecarText("coming_team_line"))
        case .networks:
            TeamNetworksView()
        case .join:
            TeamJoinView()
        case .add:
            TeamAddView(open: open)
        case .authKeys:
            TeamAuthKeysView()
        case .oauthClients:
            TeamOauthClientsView()
        case .signIn:
            TeamSignInView()
        case .domains:
            TeamDomainsView()
        }
    }
}
