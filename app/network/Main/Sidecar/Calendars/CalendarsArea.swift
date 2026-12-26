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
    /// the page, with the calendar of that key being set up again
    case setAgain(key: String)
}

struct CalendarsArea: View {
    let route: CalendarsRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            CalendarsView(open: open)
        case .setAgain(let key):
            CalendarsView(open: open, setAgainKey: key)
        }
    }
}
