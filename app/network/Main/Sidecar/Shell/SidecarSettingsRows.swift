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
    case lastingApprovals = "lasting_approvals"
    case modelProviders = "model_providers"
    case privacy
    /// a phone's alone: a computer has no closed app to wake
    case notices
    case disclosures
    case otherDevices = "other_devices"
    case recoveryCode = "recovery_code"
    case connectedServices = "connected_services"
    case calendars
    case agents
    case assistants
    case models
    case memory
    case skills
    case defaultMentor = "default_mentor"
    // in Account's list while the tabs don't show
    case widgets
    case extenders
    case checkIp = "check_ip"
    case review
    // on a computer the switch that starts the app, which has a row of its own
    // (StartAtSignInSetting)
    case keepRunning = "keep_running"
    case survey

    /// What a row opens (SidecarSettingsOpen).
    enum Destination: Equatable {
        case page(AccountNavigationPath)
        /// outside the app
        case outside(AccountOutsidePage)
        /// a page over the window
        case entry(SidecarEntryPage)
        /// nothing: the row itself is the setting
        case here
    }

    /// Whether it opens something.
    var isOpenable: Bool { destination != .here }

    var title: String {
        switch self {
        case .pendingApprovals:
            return sidecarText("settings_pending_approvals")
        case .automaticApprovals:
            return sidecarText("settings_auto_approval_title")
        case .lastingApprovals:
            return sidecarText("approvals_lasting_title")
        case .modelProviders:
            return sidecarText("overrun_title")
        case .privacy:
            return sidecarText("private_title")
        case .notices:
            return sidecarText("sidecar_notices_title")
        case .disclosures:
            return sidecarText("disclosures_title")
        case .otherDevices:
            return sidecarText("other_device_title")
        case .recoveryCode:
            return sidecarText("recovery_code")
        case .connectedServices:
            return sidecarText("settings_connected_services")
        case .calendars:
            return sidecarText("calendar_links_title")
        case .agents:
            return sidecarText("bot_harness_title")
        case .assistants:
            return sidecarText("assistants_title")
        case .models:
            return sidecarText("models_title")
        case .memory:
            return sidecarText("amp_memory")
        case .skills:
            return sidecarText("skills_kind_skills")
        case .defaultMentor:
            return sidecarText("amp_default")
        case .widgets:
            return String(localized: "Widgets")
        case .extenders:
            return String(localized: "Extenders")
        case .checkIp:
            return String(localized: "Check my IP")
        case .review:
            return String(localized: "Review URnetwork")
        case .keepRunning:
            return String(localized: "Launch URnetwork on system startup")
        case .survey:
            return sidecarText("settings_rate_urnetwork")
        }
    }

    var destination: Destination {
        switch self {
        case .pendingApprovals:
            return .page(.sidecar(.approvals(.pending)))
        case .automaticApprovals:
            return .page(.sidecar(.approvals(.automatic)))
        case .lastingApprovals:
            return .page(.sidecar(.approvals(.lasting)))
        case .modelProviders:
            return .page(.sidecar(.models(.providers)))
        case .privacy:
            return .page(.sidecar(.privacy(.privacy)))
        case .notices:
            #if os(iOS)
            return .page(.sidecar(.privacy(.notices)))
            #else
            return .here
            #endif
        case .disclosures:
            return .page(.sidecar(.privacy(.disclosures)))
        case .otherDevices:
            return .page(.sidecar(.otherDevices(.home)))
        case .recoveryCode:
            return .entry(.setUp)
        case .connectedServices:
            return .page(.sidecar(.connectedServices(.home)))
        case .calendars:
            return .page(.sidecar(.calendars(.home)))
        case .agents:
            return .page(.sidecar(.agents(.home)))
        case .assistants:
            return .page(.sidecar(.agents(.assistants)))
        case .models:
            return .page(.sidecar(.models(.models)))
        case .memory:
            return .page(.sidecar(.memory(.memory)))
        case .skills:
            return .page(.sidecar(.agents(.skills)))
        case .defaultMentor:
            return .page(.sidecar(.memory(.defaultMentor)))
        case .widgets:
            return .page(.widgets)
        case .extenders:
            return .page(.extenders)
        case .checkIp:
            return .outside(.checkIp)
        case .review:
            return .outside(.review)
        case .keepRunning:
            return .here
        case .survey:
            return .page(.sidecar(.survey))
        }
    }
}

/// Opens what a row of Settings leads to.
struct SidecarSettingsOpen {
    let navigate: (AccountNavigationPath) -> Void
    let openURL: OpenURLAction
    /// nil outside the signed-in window
    let enter: ((SidecarEntryPage) -> Void)?

    func callAsFunction(_ row: SidecarSettingsRow) {
        switch row.destination {
        case .page(let page):
            navigate(page)
        case .outside(let page):
            if let url = page.url {
                openURL(url)
            }
        case .entry(let page):
            enter?(page)
        case .here:
            break
        }
    }
}

extension SidecarShellScreen {
    /// Settings' groups of rows that open something. A row this build doesn't
    /// know has no page to open, and is left out.
    var knownSettingsGroups: [Group] {
        settingsGroups.compactMap { group in
            let rows = group.rows.filter { row in
                SidecarSettingsRow(rawValue: row.id)?.isOpenable ?? false
            }
            return rows.isEmpty ? nil : Group(id: group.id, rows: rows)
        }
    }

    func hasSetting(_ row: SidecarSettingsRow) -> Bool {
        settingsGroups.contains { $0.rows.contains { $0.id == row.rawValue } }
    }
}

/// The title over a group's rows (SdkSidecarShellGroup…), nil for none.
enum SidecarSettingsGroup: String, CaseIterable {
    case approvals
    case privacy
    case devices
    case agents
    case more
    case system

    var title: String? {
        switch self {
        case .approvals:
            return sidecarText("settings_group_approvals")
        case .privacy:
            return sidecarText("private_title")
        case .devices:
            return sidecarText("settings_group_devices")
        case .agents:
            return sidecarText("bot_agents_title")
        case .more:
            return nil
        case .system:
            return String(localized: "System")
        }
    }
}

/// The sidecar's rows in Settings, in the form's own look on each platform.
/// Nothing while its tabs don't show.
struct SidecarSettingsRows: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var sidecarShell: SidecarShell
    @Environment(\.openURL) private var openURL
    @Environment(\.sidecarEnter) private var enter
    @Environment(\.settingsToConfirmCount) private var toConfirmCount

    let navigate: (AccountNavigationPath) -> Void

    var body: some View {
        let groups = sidecarShell.screen.knownSettingsGroups
        // first, and only while the page has something
        if let toConfirmCount, !groups.isEmpty {
            #if os(iOS)
            Section { toConfirm(toConfirmCount) }
            #else
            toConfirm(toConfirmCount)
                .padding(.vertical, KitSpace.l)
                .padding(.horizontal, KitSpace.edge)
                .background(themeManager.currentTheme.tintedBackgroundBase)
                .clipShape(RoundedRectangle(cornerRadius: KitRadius.group, style: .continuous))

            Spacer().frame(height: KitSpace.xxl)
            #endif
        }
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
                    .font(themeManager.currentTheme.kitDetailFont)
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
            .padding(.horizontal, KitSpace.edge)
            .background(themeManager.currentTheme.tintedBackgroundBase)
            .clipShape(RoundedRectangle(cornerRadius: KitRadius.group, style: .continuous))

            Spacer().frame(height: KitSpace.xxl)
            #endif
        }
    }

    @ViewBuilder
    private func link(_ row: SidecarShellScreen.Row) -> some View {
        if let known = SidecarSettingsRow(rawValue: row.id) {
            Button {
                SidecarSettingsOpen(navigate: navigate, openURL: openURL, enter: enter)(known)
            } label: {
                HStack(spacing: KitSpace.s) {
                    Text(verbatim: known.title)
                        .font(themeManager.currentTheme.kitBodyFont)
                        .foregroundColor(
                            row.isEnabled ? themeManager.currentTheme.textColor : themeManager.currentTheme.textMutedColor
                        )
                    if known == .extenders {
                        HelpButton(topic: .extender)
                    }
                    Spacer()
                    chevron
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!row.isEnabled)
        }
    }

    /// The settings that wait for the person, with their number.
    private func toConfirm(_ count: Int) -> some View {
        Button {
            navigate(.sidecar(.settingsToConfirm))
        } label: {
            HStack(spacing: KitSpace.s) {
                Text(verbatim: sidecarText("settings_confirm_title"))
                    .font(themeManager.currentTheme.kitBodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                Spacer()
                if 0 < count {
                    Text(verbatim: count.formatted())
                        .font(themeManager.currentTheme.kitBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                chevron
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .foregroundColor(themeManager.currentTheme.textMutedColor)
    }
}
