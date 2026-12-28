//
//  SplitTunnelAppsSection.swift
//  URnetwork
//
//  macOS 15 and later: the Apps section of the split rules screen. The rows,
//  the modes this Mac offers (bypass) and whether a rule takes effect are the
//  sdk's AppSplitViewController (AppSplitStore); apps picked from
//  /Applications get a bypass rule there, and the split tunnel system
//  extension keeps them off the VPN (SplitTunnelEnforcementFollower,
//  SplitTunnelProxyController).
//

#if os(macOS)

import AppKit
import SwiftUI
import URnetworkSdk

/// The split rules screen's Apps section: the status line, the add row and
/// the excluded apps.
@available(macOS 15.0, *)
struct SplitTunnelAppsSection: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var appSplitStore: AppSplitStore
    @EnvironmentObject var splitTunnelProxyController: SplitTunnelProxyController

    /// nil until the first scan of /Applications lands
    @State private var applications: [InstalledApplication]? = nil
    @State private var isPresentingPicker = false

    var body: some View {
        Section(
            header: Text("Apps")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .textCase(nil)
        ) {

            Text("Apps listed here bypass the VPN.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .listRowBackground(Color.clear)

            statusRow

            addAppRow

            ForEach(appSplitStore.ruledRows) { row in
                SplitTunnelAppRuleRow(row: row, applications: applications ?? [])
                    .contextMenu {
                        Button(role: .destructive) {
                            appSplitStore.setAppMode(appId: row.id, mode: SdkSplitModeDefault)
                        } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                    .listRowBackground(Color.clear)
            }
            .onDelete { indexSet in
                let rows = appSplitStore.ruledRows
                for index in indexSet where index < rows.count {
                    appSplitStore.setAppMode(appId: rows[index].id, mode: SdkSplitModeDefault)
                }
            }
        }
        .task {
            await scanApplications()
        }
        .sheetOffTheFold(isPresented: $isPresentingPicker) {
            SplitTunnelAppPickerView(applications: applications)
                .environmentObject(ThemeManager.sheet)
                .environmentObject(appSplitStore)
                .frame(minWidth: KitSpace.dialogWide, minHeight: 460)
        }
    }

    /// What needs the user before the excluded apps can bypass the VPN.
    @ViewBuilder
    private var statusRow: some View {
        switch splitTunnelProxyController.status {
        case .needsApproval:
            statusMessage(
                "To keep these apps off the VPN, allow the URnetwork Split Tunnel extension in System Settings.",
                action: "Open System Settings"
            ) {
                splitTunnelProxyController.openSystemSettings()
            }
        case .failed:
            statusMessage(
                "These apps can't bypass the VPN right now. Retry, and allow the proxy configuration if macOS asks.",
                action: "Retry"
            ) {
                splitTunnelProxyController.retry()
            }
        case .off, .pending, .ready, .active:
            EmptyView()
        }
    }

    /// A status line with the one action that resolves it.
    private func statusMessage(
        _ message: LocalizedStringKey,
        action: LocalizedStringKey,
        perform: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            Text(message)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(Color.urAmber)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: perform) {
                Text(action)
                    .font(themeManager.currentTheme.secondaryBodyFont)
            }
        }
        .listRowBackground(Color.clear)
    }

    /// Opens the picker; disabled until the store can vouch for the rule list.
    @ViewBuilder
    private var addAppRow: some View {
        Button(action: {
            isPresentingPicker = true
        }) {
            HStack(spacing: KitSpace.s) {
                Image(systemName: "plus.circle.fill")
                    .foregroundColor(
                        appSplitStore.canAddRule
                            ? .urGreen
                            : ThemePalette.faintDecorationColor
                    )
                Text("Add an app")
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(
                        appSplitStore.canAddRule
                            ? themeManager.currentTheme.textColor
                            : ThemePalette.faintDecorationColor
                    )
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!appSplitStore.canAddRule)
        .listRowBackground(Color.clear)
    }

    /// Reads /Applications off the main actor (a signature read per bundle),
    /// and gives the sdk the list for the rows' names.
    private func scanApplications() async {
        let scanned = await Task.detached(priority: .userInitiated) {
            InstalledApplicationScanner.scan()
        }.value
        applications = scanned
        appSplitStore.setInstalledApps(scanned)
    }
}

/// An app with a rule: its icon and name when it is installed, else the
/// identifier the rule stores (the sdk's row name); a bypass reads Local like
/// a site rule, highlighted while it takes effect.
@available(macOS 15.0, *)
private struct SplitTunnelAppRuleRow: View {

    @EnvironmentObject var themeManager: ThemeManager

    let row: SplitAppItem
    let applications: [InstalledApplication]

    var body: some View {
        let application = InstalledApplicationCatalog.application(for: row.id, in: applications)
        HStack(spacing: KitSpace.s) {
            HStack(spacing: KitSpace.s) {
                if let application {
                    Image(nsImage: InstalledApplicationScanner.icon(for: application))
                        .resizable()
                        .frame(width: 20, height: 20)
                } else {
                    Image(systemName: "app.dashed")
                        .frame(width: 20, height: 20)
                        .foregroundColor(themeManager.currentTheme.textFaintColor)
                }
                Text(row.name)
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if row.mode == SdkSplitModeBypass {
                StateChip(text: "Local", color: .urGreen, highlighted: row.active)
            }
        }
        .padding(.vertical, KitSpace.xs)
    }
}

/// Picks one app from /Applications to keep off the VPN.
@available(macOS 15.0, *)
struct SplitTunnelAppPickerView: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var appSplitStore: AppSplitStore
    @Environment(\.dismiss) private var dismiss

    /// nil while /Applications is still being read
    let applications: [InstalledApplication]?

    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            HStack {
                Text("Add an app")
                    .font(themeManager.currentTheme.toolbarTitleFont)
                    .foregroundColor(themeManager.currentTheme.textColor)

                Spacer()

                Button(action: { dismiss() }) {
                    Image(systemName: "xmark")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .buttonStyle(.plain)
            }
            .padding(KitSpace.l)

            TextField("Search apps", text: $query)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .padding(.horizontal, KitSpace.l)
                .padding(.bottom, KitSpace.s)

            List {
                if let applications {
                    let results = InstalledApplicationCatalog.search(applications, query: query)
                    if results.isEmpty {
                        Text("No apps found")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textFaintColor)
                            .listRowBackground(Color.clear)
                    } else {
                        ForEach(results) { application in
                            applicationRow(application)
                        }
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)

        }
        .background(themeManager.currentTheme.backgroundColor)
    }

    /// One app: picking it gives it a bypass rule and closes the sheet; an
    /// app with a rule already is checked and cannot be picked again.
    private func applicationRow(_ application: InstalledApplication) -> some View {
        let excluded = appSplitStore.ruledRows.contains {
            SdkSplitAppIdMatches(SdkSplitAppIdKindAppleSigningId, $0.id, application.identifier)
        }
        return Button(action: {
            appSplitStore.setAppMode(appId: application.identifier, mode: SdkSplitModeBypass)
            dismiss()
        }) {
            HStack(spacing: KitSpace.s) {
                Image(nsImage: InstalledApplicationScanner.icon(for: application))
                    .resizable()
                    .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    Text(application.name)
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    Text(application.identifier)
                        .font(themeManager.currentTheme.kitCaptionFont)
                        .foregroundColor(themeManager.currentTheme.textFaintColor)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                if excluded {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.urGreen)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(excluded || !appSplitStore.canAddRule)
        .listRowBackground(Color.clear)
    }
}

#endif
