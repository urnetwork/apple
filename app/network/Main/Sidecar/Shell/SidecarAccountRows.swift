//
//  SidecarAccountRows.swift
//  URnetwork
//
//  The rows the sidecar adds to Account and Settings while its shell is open
//  (DESIGN-UI A1): which show and in what order is the sdk's shell
//  controller's, what they are called and open is here.
//

import SwiftUI

/// A row by its sdk name (SdkSidecarShellRow…).
enum SidecarAccountRow: String, CaseIterable {
    case leaderboard
    case computeBalance = "compute_balance"
    case team
    case bridge
    case connectedApps = "connected_apps"
    case plans
    case storage

    case pendingApprovals = "pending_approvals"
    case modelProviders = "model_providers"
    case automaticApprovals = "automatic_approvals"
    case privacy
    case personalDisclosures = "personal_disclosures"
    case networkDisclosures = "network_disclosures"
    case otherDevices = "other_devices"
    case calendars
    case models
    case memory
    case defaultMentor = "default_mentor"
    case connectedServices = "connected_services"
    case agents
    case survey

    var title: String {
        switch self {
        case .leaderboard:
            return String(localized: "Leaderboard")
        case .computeBalance:
            return sidecarText("account_compute_balance")
        case .team:
            return sidecarText("account_team")
        case .bridge:
            return sidecarText("account_bridge")
        case .connectedApps:
            return sidecarText("account_connected_apps")
        case .plans:
            return sidecarText("account_plans")
        case .storage:
            return sidecarText("account_storage")
        case .pendingApprovals:
            return sidecarText("settings_pending_approvals")
        case .modelProviders:
            return sidecarText("overrun_title")
        case .automaticApprovals:
            return sidecarText("settings_auto_approval_title")
        case .privacy:
            return sidecarText("private_title")
        case .personalDisclosures:
            return sidecarText("settings_personal_disclosures")
        case .networkDisclosures:
            return sidecarText("network_disclosures_title")
        case .otherDevices:
            return sidecarText("other_device_title")
        case .calendars:
            return sidecarText("calendar_links_title")
        case .models:
            return sidecarText("models_title")
        case .memory:
            return sidecarText("amp_memory")
        case .defaultMentor:
            return sidecarText("amp_default")
        case .connectedServices:
            return sidecarText("settings_connected_services")
        case .agents:
            return sidecarText("bot_agents_title")
        case .survey:
            return sidecarText("settings_rate_urnetwork")
        }
    }

    var page: SidecarAccountRoute {
        switch self {
        case .leaderboard:
            return .leaderboard
        case .computeBalance:
            return .computeBalance(.home)
        case .team:
            return .team(.home)
        case .bridge:
            return .bridge(.home)
        case .connectedApps:
            return .connectedApps(.home)
        case .plans:
            return .plans(.home)
        case .storage:
            return .storage(.home)
        case .pendingApprovals:
            return .approvals(.pending)
        case .modelProviders:
            return .models(.providers)
        case .automaticApprovals:
            return .approvals(.automatic)
        case .privacy:
            return .privacy(.privacy)
        case .personalDisclosures:
            return .privacy(.personalDisclosures)
        case .networkDisclosures:
            return .privacy(.networkDisclosures)
        case .otherDevices:
            return .otherDevices(.home)
        case .calendars:
            return .calendars(.home)
        case .models:
            return .models(.models)
        case .memory:
            return .memory(.memory)
        case .defaultMentor:
            return .memory(.defaultMentor)
        case .connectedServices:
            return .connectedServices(.home)
        case .agents:
            return .agents(.home)
        case .survey:
            return .survey
        }
    }

    /// An SF Symbol, for the rows on top of Account; Settings has none.
    var systemImage: String {
        switch self {
        case .leaderboard:
            return "chart.line.uptrend.xyaxis"
        case .computeBalance:
            return "creditcard"
        case .team:
            return "person.3"
        case .bridge:
            return "point.3.connected.trianglepath.dotted"
        case .connectedApps:
            return "square.grid.2x2"
        case .plans:
            return "rectangle.stack.person.crop"
        case .storage:
            return "externaldrive"
        default:
            return "gearshape"
        }
    }
}

/// The amount or the rank after a row's name, which its area reads.
struct SidecarAccountRowValue: View {
    let row: SidecarAccountRow

    var body: some View {
        switch row {
        case .leaderboard:
            LeaderboardRowValue()
        case .computeBalance:
            ComputeBalanceRowValue()
        default:
            EmptyView()
        }
    }
}

/// The sidecar's rows in Settings, in the form's own look on each platform.
/// Nothing while the shell is closed.
struct SidecarSettingsRows: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var sidecarShell: SidecarShell

    let navigate: (AccountNavigationPath) -> Void

    var body: some View {
        // a row this app doesn't know yet is left out
        let rows = sidecarShell.screen.settingsRows.filter { SidecarAccountRow(rawValue: $0.id) != nil }
        if !rows.isEmpty {
            #if os(iOS)
            Section {
                ForEach(rows) { row in
                    link(row)
                }
            }
            #else
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { row in
                    if row.id != rows.first?.id {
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

    @ViewBuilder
    private func link(_ row: SidecarShellScreen.Row) -> some View {
        if let known = SidecarAccountRow(rawValue: row.id) {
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
