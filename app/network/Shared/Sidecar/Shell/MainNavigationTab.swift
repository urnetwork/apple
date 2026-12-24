//
//  MainNavigationTab.swift
//  URnetwork
//

import Foundation

/// A tab of the app: the bar's on iOS, the sidebar's on macOS. The names are
/// the sdk's (SdkSidecarShellTab…), whose shell says which show and in what
/// order.
enum MainNavigationTab: String, CaseIterable, Identifiable {
    case connect
    case account
    case leaderboard
    case support
    case burner
    case bot

    var id: String { rawValue }
}

/// The drawings of the tabs' icons (DESIGN-ICON.md 1 and 4), assets of the app.
enum MainNavigationTabIcon {
    /// under so many real pixels Bot's spiral and Burner's faces run together,
    /// and a simpler drawing takes their place
    private static let leastPixelCount = 30.0

    /// The asset for `tab`, drawn `width` points wide on a screen with `scale`
    /// pixels to a point. Bot and Burner have no filled one: their tint shows
    /// that the tab is selected.
    static func name(_ tab: MainNavigationTab, isSelected: Bool = false, width: Double, scale: Double) -> String {
        let name = "ur.symbols.tab.\(tab.rawValue)"
        switch tab {
        case .bot, .burner:
            return width * scale < leastPixelCount ? name + ".tiny" : name
        case .connect, .account, .leaderboard, .support:
            return isSelected ? name + ".fill" : name
        }
    }
}
