//
//  ModelsArea.swift
//  URnetwork
//
//  The models the network may run and who serves them (DESIGN-UI T49, T60 to
//  T62; Settings).
//

import SwiftUI

enum ModelsRoute: Hashable {
    case providers
    case models
}

struct ModelsArea: View {
    let route: ModelsRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .providers:
            SidecarComing(title: sidecarText("overrun_title"))
        case .models:
            SidecarComing(title: sidecarText("models_title"))
        }
    }
}
