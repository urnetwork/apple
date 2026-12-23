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
    /// how the calls to a provider's models leave (T24), "" for every one
    case exits(provider: String)
}

struct ModelsArea: View {
    let route: ModelsRoute
    let open: SidecarAccountOpen

    var body: some View {
        switch route {
        case .providers:
            SidecarComing(title: sidecarText("overrun_title"))
        case .models:
            // the models' track draws the rest of the page around this row
            KitScreen(title: sidecarText("models_title")) {
                KitSection {
                    KitGroup {
                        KitRow(title: sidecarText("models_exits_row"), end: .go()) {
                            open(.models(.exits(provider: "")))
                        }
                    }
                }
            }
        case .exits(let provider):
            ModelExitsView(provider: provider)
        }
    }
}
