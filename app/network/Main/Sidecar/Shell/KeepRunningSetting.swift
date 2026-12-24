//
//  KeepRunningSetting.swift
//  URnetwork
//
//  "Keep running in the background" (DESIGN-UI, Settings' System group on a
//  computer): ur stays when the app closes, so scheduled programs run and mail
//  arrives. ur keeps the setting, and says whether this build has it.
//

#if os(macOS)
import SwiftUI

extension SidecarBackground {
    /// The line under the switch: what it does, or who else keeps ur running.
    var line: String {
        isOwnUr ? sidecarText("settings_keep_running_own_ur") : sidecarText("settings_keep_running_line")
    }

    /// Why the last change did nothing.
    var error: String? {
        switch errorId {
        case "":
            return nil
        case SidecarDaemonName.backgroundErrorIndexer:
            return sidecarText("settings_keep_running_indexer")
        default:
            return sidecarText("extension_setting_not_saved")
        }
    }
}

/// The switch in the Mac's own Settings. A page asks `isShown` before it makes
/// room for it.
struct KeepRunningSetting: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var host: SidecarHost

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Toggle(isOn: Binding(get: { host.background.isOn }, set: { host.setBackground($0) })) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: SidecarSettingsRow.keepRunning.title)
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    Text(verbatim: host.background.line)
                        .font(themeManager.currentTheme.kitDetailFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .disabled(!host.background.canChange)
            if let error = host.background.error {
                Text(verbatim: error)
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.dangerColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .onAppear { KitAnnouncement.say(error) }
                    .onChange(of: error) { KitAnnouncement.say($0) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // it may have been changed in a terminal since ur was last asked
        .onAppear { host.perform(.retry) }
    }

    @MainActor static func isShown(_ shell: SidecarShell, _ host: SidecarHost) -> Bool {
        shell.screen.hasSetting(.keepRunning) && host.background.isShown
    }
}

/// The same switch in a guest's Settings, which are drawn with the kit.
struct KeepRunningSection: View {
    @EnvironmentObject private var sidecarShell: SidecarShell
    @EnvironmentObject private var host: SidecarHost

    var body: some View {
        if KeepRunningSetting.isShown(sidecarShell, host) {
            KitSection(title: SidecarSettingsGroup.system.title) {
                KitRow(
                    title: SidecarSettingsRow.keepRunning.title,
                    supporting: host.background.error ?? host.background.line,
                    end: .toggle(isOn: host.background.isOn, onChange: { host.setBackground($0) }),
                    isEnabled: host.background.canChange
                )
            }
            .onAppear { host.perform(.retry) }
            .onChange(of: host.background.errorId) { _ in
                if let error = host.background.error {
                    KitAnnouncement.say(error)
                }
            }
        }
    }
}
#endif
