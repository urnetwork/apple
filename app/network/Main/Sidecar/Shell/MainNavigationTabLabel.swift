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

    func image(isSelected: Bool) -> Image {
        switch self {
        case .leaderboard:
            return Image(systemName: "chart.line.uptrend.xyaxis")
        default:
            return Image("ur.symbols.tab.\(rawValue)" + (isSelected ? ".fill" : ""))
        }
    }
}
