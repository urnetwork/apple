//
//  SidecarDeveloperSection.swift
//  URnetwork
//

import SwiftUI

/// The Developer screen's part on the sidecar, in a build that has the switch
/// (SidecarShellBuild): the switch that opens the shell by hand, and how the
/// host stands. English only, like the rest of that screen's tools.
struct SidecarDeveloperSection: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var sidecarShell: SidecarShell
    @EnvironmentObject private var sidecarHost: SidecarHost

    var body: some View {
        if SidecarShellBuild.hasDeveloperSwitch {
            Section {
                Toggle(isOn: Binding(
                    get: { sidecarShell.isDeveloperShellOn },
                    set: { sidecarShell.setDeveloperShell($0) }
                )) {
                    Text(verbatim: "Sidecar tabs")
                        .font(themeManager.currentTheme.kitBodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                }
                .toggleStyle(UrSwitchToggleStyle())
                HStack(spacing: KitSpace.s) {
                    Text(verbatim: sidecarHost.state.words)
                        .font(themeManager.currentTheme.kitDetailFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                    Spacer()
                    if sidecarHost.state.action == .retry {
                        Button("Retry") {
                            sidecarHost.retry()
                        }
                    }
                }
            } header: {
                Text(verbatim: "Sidecar")
            }
        }
    }
}
