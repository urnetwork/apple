//
//  DataPlanAlertsToggle.swift
//  URnetwork
//
//  "Data and plan alerts" in Settings, on by default (owner 2026-12-15, SPEC
//  D4): the notifications when today's free data is nearly used and when a
//  year of Pro that does not renew is about to end (DataPlanAlertNotice).
//  The connect screen's banners show either way. It asks for no permission:
//  the app's notification switch does.
//

import SwiftUI

struct DataPlanAlertsToggle: View {

    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject private var preference = DataPlanAlertsPreference.shared

    var body: some View {
        let isOn = Binding(
            get: { preference.enabled },
            set: { preference.setEnabled($0) }
        )
        #if os(iOS)
        UrSwitchToggle(isOn: isOn) {
            label
        }
        .accessibilityIdentifier("acceptance.settings.dataPlanAlerts")
        #else
        Toggle(isOn: isOn) {
            label
        }
        .accessibilityIdentifier("acceptance.settings.dataPlanAlerts")
        #endif
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text("Data and plan alerts")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            Text("Notify me when today's free data is nearly used, or when a year of Pro is about to end.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
