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
