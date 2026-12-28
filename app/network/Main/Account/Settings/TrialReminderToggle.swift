//
//  TrialReminderToggle.swift
//  URnetwork
//
//  "Trial reminder" in Settings, on by default: the local notification 2
//  days before a free trial ends (see TrialReminderNotice). Turned off, the
//  scheduled reminder is canceled; turned on, the next plan schedules it.
//  It asks for no permission: the app's notification switch does.
//

import SwiftUI

struct TrialReminderToggle: View {

    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject private var preference = TrialReminderPreference.shared

    var body: some View {
        let isOn = Binding(
            get: { preference.enabled },
            set: { preference.setEnabled($0) }
        )
        #if os(iOS)
        UrSwitchToggle(isOn: isOn) {
            label
        }
        .accessibilityIdentifier("acceptance.settings.trialReminder")
        #else
        Toggle(isOn: isOn) {
            label
        }
        .accessibilityIdentifier("acceptance.settings.trialReminder")
        #endif
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text("Trial reminder")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            Text("Notify me 2 days before my free trial ends")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
