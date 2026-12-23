//
//  SidecarGuestSettings.swift
//  URnetwork
//
//  Settings for a guest, while the sidecar's tabs show. What Account's own
//  list has for a guest without them is here now, and opens: Widgets,
//  Extenders, Check my IP and Review URnetwork, with the sidecar's rows. The
//  rest of Settings asks for an account, as all of it does without the tabs.
//

import SwiftUI

struct SidecarGuestSettings: View {
    @EnvironmentObject private var sidecarShell: SidecarShell
    @Environment(\.openURL) private var openURL
    @State private var isPresentedCreateAccount = false

    let urApiService: UrApiServiceProtocol
    let navigate: (AccountNavigationPath) -> Void

    /// A part of Settings that needs an account, by its title there.
    private struct Part: Identifiable {
        let title: String

        var id: String { title }
    }

    /// In the order of the platform's form (SettingsForm).
    private var parts: [Part] {
        #if os(macOS)
        let titles = [
            String(localized: "Sign-In Methods"),
            String(localized: "System"),
            String(localized: "Account"),
            String(localized: "Device"),
            String(localized: "Connections"),
            String(localized: "Sharing limits"),
            String(localized: "Notifications"),
            String(localized: "Stay in touch"),
        ]
        #else
        let titles = [
            String(localized: "Sign-In Methods"),
            String(localized: "Account"),
            String(localized: "Device"),
            String(localized: "Connections"),
            String(localized: "Sharing limits"),
            String(localized: "Stay in touch"),
            String(localized: "General"),
        ]
        #endif
        return titles.map { Part(title: $0) }
    }

    var body: some View {
        KitScreen(title: String(localized: "Settings")) {
            ForEach(sidecarShell.screen.knownSettingsGroups) { group in
                KitSection(title: SidecarSettingsGroup(rawValue: group.id)?.title) {
                    KitRows(rows: group.rows) { row in
                        if let known = SidecarSettingsRow(rawValue: row.id) {
                            KitRow(title: known.title, end: .go(), isEnabled: row.isEnabled) {
                                SidecarSettingsOpen(navigate: navigate, openURL: openURL)(known)
                            }
                        }
                    }
                }
            }
            KitSection {
                KitRows(rows: parts) { part in
                    KitRow(title: part.title, end: .go()) {
                        isPresentedCreateAccount = true
                    }
                }
            }
        }
        .asksForAccount($isPresentedCreateAccount, urApiService: urApiService)
    }
}
