//
//  CalendarsArea.swift
//  URnetwork
//
//  The calendars the person's agents may use, and what is in them (DESIGN-UI
//  B18; Settings).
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
            CalendarsView(open: open)
        }
    }
}
