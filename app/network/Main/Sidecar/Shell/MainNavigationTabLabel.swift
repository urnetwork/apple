//
//  MainNavigationTabLabel.swift
//  URnetwork
//

import SwiftUI

/// A tab's icon and title, in the bar on iOS and in the sidebar on macOS.
extension MainNavigationTab {

    var title: Text {
        switch self {
        case .connect:
            return Text("Connect")
        case .account:
            return Text("Account")
        case .leaderboard:
            return Text("Leaderboard")
        case .support:
            return Text("Support")
        case .burner:
            return Text(verbatim: sidecarText("tab_burner"))
        case .bot:
            return Text(verbatim: sidecarText("tab_bot"))
        }
    }

    /// `width` points wide on a screen with `scale` pixels to a point: the
    /// bar's on iOS, unless they are given.
    func image(isSelected: Bool, width: Double = 32, scale: Double = 2) -> Image {
        switch self {
        case .leaderboard:
            return Image(systemName: "chart.line.uptrend.xyaxis")
        default:
            return Image(MainNavigationTabIcon.name(self, isSelected: isSelected, width: width, scale: scale))
        }
    }
}
