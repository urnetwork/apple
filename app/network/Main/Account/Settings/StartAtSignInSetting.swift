//
//  StartAtSignInSetting.swift
//  URnetwork
//
//  "Launch URnetwork on system startup" in a Mac's Settings (StartAtSignIn).
//  With the sidecar's tabs it says too what only goes on while the app runs.
//

#if os(macOS)
import ServiceManagement
import SwiftUI

private enum StartAtSignInWords {
    static var title: String { String(localized: "Launch URnetwork on system startup") }

    @MainActor static func line(_ shell: SidecarShell) -> String? {
        shell.screen.hasSetting(.keepRunning) ? sidecarText("settings_startup_sidecar_line") : nil
    }

    /// What macOS keeps it from.
    static var refused: String { sidecarText("settings_startup_login_items") }
    static var open: String { sidecarText("settings_open_login_items") }
}

struct StartAtSignInSetting: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var sidecarShell: SidecarShell
    @ObservedObject private var start = StartAtSignIn.shared

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Toggle(isOn: Binding(get: { start.isOn }, set: { start.set($0) })) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: StartAtSignInWords.title)
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    if let line = StartAtSignInWords.line(sidecarShell) {
                        Text(verbatim: line)
                            .font(themeManager.currentTheme.kitDetailFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(UrSwitchToggleStyle())
            if start.isRefused {
                Text(verbatim: StartAtSignInWords.refused)
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.dangerColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .onAppear { KitAnnouncement.say(StartAtSignInWords.refused) }
                Button(StartAtSignInWords.open) {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .reads(start)
    }
}

/// The same switch in a guest's Settings, which are drawn with the kit.
struct StartAtSignInSection: View {
    @EnvironmentObject private var sidecarShell: SidecarShell
    @ObservedObject private var start = StartAtSignIn.shared

    var body: some View {
        KitSection(title: SidecarSettingsGroup.system.title) {
            KitRow(
                title: StartAtSignInWords.title,
                supporting: start.isRefused ? StartAtSignInWords.refused : StartAtSignInWords.line(sidecarShell),
                end: .toggle(isOn: start.isOn, onChange: { start.set($0) })
            )
            if start.isRefused {
                KitRow(title: StartAtSignInWords.open, end: .go()) {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
        }
        .reads(start)
        .onChange(of: start.isRefused) { isRefused in
            if isRefused {
                KitAnnouncement.say(StartAtSignInWords.refused)
            }
        }
    }
}

private extension View {
    /// The person may come back from System Settings.
    func reads(_ start: StartAtSignIn) -> some View {
        onAppear { start.read() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                start.read()
            }
    }
}
#endif
