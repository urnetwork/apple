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

    private var standing: String {
        // a Mac's connection in the sdk's own ids, since its words are only
        // for where there is none
        if case .daemon(let daemon) = sidecarHost.state {
            return ["ur", daemon.daemonVersion, daemon.state, daemon.reason, daemon.busy]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
        }
        return sidecarHost.state.words
    }

    var body: some View {
        if SidecarShellBuild.hasDeveloperSwitch {
            Section {
                Toggle(isOn: Binding(
                    get: { sidecarShell.isDeveloperShellOn },
                    set: { sidecarShell.setDeveloperShell($0) }
                )) {
                    Text(verbatim: "Sidecar tabs")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                }
                HStack {
                    Text(verbatim: standing)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                    Spacer()
                    if sidecarHost.state.action == .retry {
                        Button("Retry") {
                            sidecarHost.perform(.retry)
                        }
                    }
                }
            } header: {
                Text(verbatim: "Sidecar")
            }
        }
    }
}
