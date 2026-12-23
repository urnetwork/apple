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
}

struct TeamArea: View {
    let route: TeamRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            SidecarComing(title: sidecarText("account_team"), line: sidecarText("coming_team_line"))
        }
    }
}
