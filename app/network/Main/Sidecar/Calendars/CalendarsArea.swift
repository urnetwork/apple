//
//  CalendarsArea.swift
//  URnetwork
//
//  The links that show a calendar elsewhere (DESIGN-UI B19; Settings).
//

import SwiftUI

enum CalendarsRoute: Hashable {
    case home
}

struct CalendarsArea: View {
    let route: CalendarsRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            SidecarComing(title: sidecarText("calendar_links_title"))
        }
    }
}
