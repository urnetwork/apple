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

    /// The title. A screen reader says with it that there is work, as the
    /// icon shows by turning, and that an agent waits, as its dot shows.
    func title(isWorking: Bool, needsYou: Bool) -> Text {
        guard let name = spokenName(isWorking: isWorking, needsYou: needsYou) else { return title }
        return title.accessibilityLabel(Text(verbatim: name))
    }

    /// nil where the title says it all.
    func spokenName(isWorking: Bool, needsYou: Bool) -> String? {
        guard isWorking || needsYou, self == .bot || self == .burner else { return nil }
        return [
            sidecarText(self == .bot ? "tab_bot" : "tab_burner"),
            isWorking ? sidecarText("program_status_working") : nil,
            needsYou ? sidecarText("programs_group_needs_you") : nil,
        ].compactMap { $0 }.joined(separator: ", ")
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

#if os(macOS)
/// The bar's badge without a number, on an icon in the sidebar, whose own
/// badges are words after the title. The tab's name says it to a screen reader.
struct MainNavigationTabDot: View {
    @EnvironmentObject private var themeManager: ThemeManager

    /// the icon's
    let width: CGFloat

    var body: some View {
        Circle()
            .fill(themeManager.currentTheme.dangerColor)
            .frame(width: width * 0.36, height: width * 0.36)
            .offset(x: width * 0.12, y: -width * 0.12)
            .accessibilityHidden(true)
    }
}
#endif
