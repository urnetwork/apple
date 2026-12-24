//
//  SidecarGuestSettings.swift
//  URnetwork
//
//  Settings for a guest, while the sidecar's tabs show: the way to an account,
//  then the pages that work without one. Widgets, Extenders, Check my IP and
//  Review URnetwork are among them, which Account's list has for a guest
//  without the tabs. It reads nothing of an account.
//

import SwiftUI

struct SidecarGuestSettings: View {
    @EnvironmentObject private var sidecarShell: SidecarShell
    @Environment(\.openURL) private var openURL
    @Environment(\.sidecarEnter) private var enter
    @State private var isPresentedCreateAccount = false

    let urApiService: UrApiServiceProtocol
    let navigate: (AccountNavigationPath) -> Void

    var body: some View {
        KitScreen(title: String(localized: "Settings")) {
            KitSection {
                KitRow(title: String(localized: "Create an account"), end: .go()) {
                    isPresentedCreateAccount = true
                }
            }
            ForEach(sidecarShell.screen.knownSettingsGroups) { group in
                KitSection(title: SidecarSettingsGroup(rawValue: group.id)?.title) {
                    KitRows(rows: group.rows) { row in
                        if let known = SidecarSettingsRow(rawValue: row.id) {
                            KitRow(title: known.title, end: .go(), isEnabled: row.isEnabled) {
                                SidecarSettingsOpen(navigate: navigate, openURL: openURL, enter: enter)(known)
                            }
                        }
                    }
                }
            }
            #if os(macOS)
            StartAtSignInSection()
            #endif
        }
        .asksForAccount($isPresentedCreateAccount, urApiService: urApiService)
    }
}
