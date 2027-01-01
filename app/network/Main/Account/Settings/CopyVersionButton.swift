//
//  CopyVersionButton.swift
//  URnetwork
//

import SwiftUI

/**
 * Copy at the end of the version row (SettingsForm_iOS, SettingsForm_macOS):
 * a report of a problem has to name the version. The row itself opens the
 * release notes, so Copy is a button beside it, and it copies the version as
 * the row shows it.
 */
struct CopyVersionButton: View {

    let version: String
    let copyToPasteboard: (_ value: String) -> Void

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager

    var body: some View {
        Button(action: {
            copyToPasteboard(version)

            snackbarManager.showSnackbar(message: String(localized: "Copied!"))
        }) {
            Image(systemName: "document.on.document")
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                // a larger target than the icon, in the same room
                .padding(KitSpace.m)
                .contentShape(Rectangle())
                .padding(-KitSpace.m)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Copy"))
        .accessibilityValue(Text(verbatim: version))
    }
}
