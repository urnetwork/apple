//
//  BurnerArea.swift
//  URnetwork
//
//  The Burner tab: its screens and where each opens (DESIGN-UI B1 to B26).
//

import SwiftUI

/// The screens under the inbox.
enum BurnerRoute: SidecarRoute {
    init?(screenId: String) {
        nil
    }
}

struct BurnerArea: View {
    let navigator: SidecarNavigator<BurnerRoute>

    var body: some View {
        NavigationStack {
            SidecarComing(title: sidecarText("tab_burner"))
        }
    }
}
