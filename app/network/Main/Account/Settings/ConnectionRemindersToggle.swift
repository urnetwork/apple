//
//  ConnectionRemindersToggle.swift
//  URnetwork
//
//  "Connection reminders", in Settings on iOS and macOS: the sdk's switch for
//  the local reminders after 14 and 30 days without a connection
//  (Reengagement), on until the user turns it off. A change plans the
//  reminders again at once.
//

import SwiftUI

struct ConnectionRemindersToggle: View {

    @EnvironmentObject var themeManager: ThemeManager
    @ObservedObject private var reengagement = Reengagement.shared

    var body: some View {
        #if os(iOS)
        UrSwitchToggle(isOn: isOn) {
            label
        }
        #else
        Toggle(isOn: isOn) {
            label
        }
        #endif
    }

    private var isOn: Binding<Bool> {
        Binding(
            get: { reengagement.remindersEnabled },
            set: { reengagement.setRemindersEnabled($0) }
        )
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text("Connection reminders")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            Text("A notification after 14 and 30 days without a connection, then nothing until you connect again.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
