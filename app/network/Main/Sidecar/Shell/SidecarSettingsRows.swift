//
//  SidecarSettingsRows.swift
//  URnetwork
//
//  The rows the sidecar adds to Settings while its tabs show: which, in what
//  order and under which title is the sdk's shell controller's, what they are
//  called and open is here.
//

import SwiftUI

/// A row by its sdk name (SdkSidecarShellRow…).
enum SidecarSettingsRow: String, CaseIterable {
    case pendingApprovals = "pending_approvals"
    case automaticApprovals = "automatic_approvals"
    case modelProviders = "model_providers"
    case privacy
    case disclosures
    case otherDevices = "other_devices"
    case connectedServices = "connected_services"
    case calendars
    case agents
    case models
    case memory
    case defaultMentor = "default_mentor"
    case survey

    var title: String {
        switch self {
        case .pendingApprovals:
            return sidecarText("settings_pending_approvals")
        case .automaticApprovals:
            return sidecarText("settings_auto_approval_title")
        case .modelProviders:
            return sidecarText("overrun_title")
        case .privacy:
            return sidecarText("private_title")
        case .disclosures:
            return sidecarText("disclosures_title")
        case .otherDevices:
            return sidecarText("other_device_title")
        case .connectedServices:
            return sidecarText("settings_connected_services")
        case .calendars:
            return sidecarText("calendar_links_title")
        case .agents:
            return sidecarText("bot_agents_title")
        case .models:
            return sidecarText("models_title")
        case .memory:
            return sidecarText("amp_memory")
        case .defaultMentor:
            return sidecarText("amp_default")
        case .survey:
            return sidecarText("settings_rate_urnetwork")
        }
    }

    var page: SidecarAccountRoute {
        switch self {
        case .pendingApprovals:
            return .approvals(.pending)
        case .automaticApprovals:
            return .approvals(.automatic)
        case .modelProviders:
            return .models(.providers)
        case .privacy:
            return .privacy(.privacy)
        case .disclosures:
            return .privacy(.disclosures)
        case .otherDevices:
            return .otherDevices(.home)
        case .connectedServices:
            return .connectedServices(.home)
        case .calendars:
            return .calendars(.home)
        case .agents:
            return .agents(.home)
        case .models:
            return .models(.models)
        case .memory:
            return .memory(.memory)
        case .defaultMentor:
            return .memory(.defaultMentor)
        case .survey:
            return .survey
        }
    }
}

/// The title over a group's rows (SdkSidecarShellGroup…).
enum SidecarSettingsGroup: String, CaseIterable {
    case approvals
    case privacy
    case devices
    case agents

    var title: String {
        switch self {
        case .approvals:
            return sidecarText("settings_group_approvals")
        case .privacy:
            return sidecarText("private_title")
        case .devices:
            return sidecarText("settings_group_devices")
        case .agents:
            return sidecarText("bot_agents_title")
        }
    }
}

/// The sidecar's rows in Settings, in the form's own look on each platform.
/// Nothing while its tabs don't show.
struct SidecarSettingsRows: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var sidecarShell: SidecarShell

    let navigate: (AccountNavigationPath) -> Void

    var body: some View {
        ForEach(groups) { group in
            let title = SidecarSettingsGroup(rawValue: group.id)?.title
            #if os(iOS)
            Section {
                ForEach(group.rows) { row in
                    link(row)
                }
            } header: {
                if let title {
                    Text(verbatim: title)
                }
            }
            #else
            if let title {
                Text(verbatim: title)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(group.rows) { row in
                    if row.id != group.rows.first?.id {
                        Divider()
                    }
                    link(row)
                        .padding(.vertical, KitSpace.l)
                }
            }
            .padding(.horizontal)
            .background(themeManager.currentTheme.tintedBackgroundBase)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Spacer().frame(height: KitSpace.xxl)
            #endif
        }
    }

    /// A row this build doesn't know has no page to open, and is left out.
    private var groups: [SidecarShellScreen.Group] {
        sidecarShell.screen.settingsGroups.compactMap { group in
            let rows = group.rows.filter { SidecarSettingsRow(rawValue: $0.id) != nil }
            return rows.isEmpty ? nil : SidecarShellScreen.Group(id: group.id, rows: rows)
        }
    }

    @ViewBuilder
    private func link(_ row: SidecarShellScreen.Row) -> some View {
        if let known = SidecarSettingsRow(rawValue: row.id) {
            Button {
                navigate(.sidecar(known.page))
            } label: {
                HStack {
                    Text(verbatim: known.title)
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(
                            row.isEnabled ? themeManager.currentTheme.textColor : themeManager.currentTheme.textMutedColor
                        )
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!row.isEnabled)
        }
    }
}
