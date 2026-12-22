//
//  BotArea.swift
//  URnetwork
//
//  The Bot tab: its screens and where each opens (DESIGN-UI T1 to T72).
//

import SwiftUI
import URnetworkSdk

/// The screens under the list of sessions.
enum BotRoute: SidecarRoute {
    /// what waits on the person, across the network's devices
    case needsYou

    init?(screenId: String) {
        switch screenId {
        case SdkSidecarShellScreenNeedsYou:
            self = .needsYou
        default:
            return nil
        }
    }
}

struct BotArea: View {
    let navigator: SidecarNavigator<BotRoute>

    var body: some View {
        NavigationStack {
            SidecarComing(title: sidecarText("tab_bot"), line: sidecarText("coming_bot_line"))
        }
    }
}
