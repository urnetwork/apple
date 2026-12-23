//
//  PlansArea.swift
//  URnetwork
//
//  The person's own model plans (DESIGN-UI A6).
//

import SwiftUI

enum PlansRoute: Hashable {
    case home
}

struct PlansArea: View {
    let route: PlansRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home:
            SidecarComing(title: sidecarText("account_plans"), line: sidecarText("coming_plans_line"))
        }
    }
}
