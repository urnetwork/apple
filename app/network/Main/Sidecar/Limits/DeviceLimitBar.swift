//
//  DeviceLimitBar.swift
//  URnetwork
//
//  The one line above the sidecar's tabs while the network has as many devices
//  connected as its plan allows, so that this one isn't: how many of how many,
//  and what helps. It goes by itself once there is room.
//

import SwiftUI

extension View {
    /// Keeps the line over this tab. Connect says the same limit in its own
    /// words (ClientLimitNotice).
    func deviceLimitBar(over tab: MainNavigationTab) -> some View {
        modifier(DeviceLimitBarSlot(tab: tab))
    }
}

private struct DeviceLimitBarSlot: ViewModifier {
    @EnvironmentObject private var sidecarShell: SidecarShell

    let tab: MainNavigationTab

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if let limit = sidecarShell.screen.deviceLimit(over: tab) {
                    SidecarTopLine(text: limit.text)
                }
            }
    }
}

extension SidecarShellScreen {
    func deviceLimit(over tab: MainNavigationTab) -> LimitLine? {
        tab == .connect || tab == .leaderboard ? nil : deviceLimit
    }
}
