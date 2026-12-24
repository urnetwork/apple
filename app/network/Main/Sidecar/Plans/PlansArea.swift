//
//  PlansArea.swift
//  URnetwork
//
//  The person's own model plans (DESIGN-UI A6).
//

import SwiftUI

enum PlansRoute: Hashable {
    case home
    /// where Google AI runs (T61)
    case google
}

struct PlansArea: View {
    let route: PlansRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home: PlansView()
        case .google: GooglePlanView(onBack: open.back)
        }
    }
}
