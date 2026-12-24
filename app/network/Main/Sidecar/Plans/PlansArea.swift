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
    /// one of the person's own provider keys (A8)
    case key(String)
}

struct PlansArea: View {
    let route: PlansRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .home: PlansView(onExits: openExits)
        case .google: GooglePlanView(onBack: open.back)
        case .key(let keyId): ProviderKeyView(keyId: keyId, onExits: openExits)
        }
    }

    /// How the calls that a key pays for leave.
    private func openExits(keyId: String) {
        open(.models(.exits(ModelExitsAt(provider: keyId))))
    }
}
