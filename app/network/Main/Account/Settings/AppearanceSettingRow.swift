//
//  AppearanceSettingRow.swift
//  URnetwork
//
//  The Appearance setting: Dark, the default, Light, or Auto, which follows
//  the device's light or dark setting (owner, 2026-12-07). The choice is
//  ThemeManager's, kept by the sdk, and applies to every window at once. The
//  picker is the app's segmented control, as the connect drawer's connection
//  mode. The account screen's profile menu offers the same setting
//  (AccountMenu).
//

import SwiftUI

struct AppearanceSettingRow: View {

    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            Text("Appearance")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)

            Picker("Appearance", selection: Binding(
                get: { themeManager.appearance },
                set: { themeManager.setAppearance($0) }
            )) {
                Text("Dark").tag(AppearanceMode.dark)
                Text("Light").tag(AppearanceMode.light)
                Text("Auto").tag(AppearanceMode.auto)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("settings.appearance.picker")

            Text("Auto follows your device's light or dark setting.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
