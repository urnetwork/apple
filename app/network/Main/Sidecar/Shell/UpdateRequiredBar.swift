//
//  UpdateRequiredBar.swift
//  URnetwork
//
//  The one line above the sidecar's tabs while the network uses something that
//  this version of the app doesn't know, with the way to update (decision
//  1264). The core holds until then, and the sdk's shell controller says so.
//  It closes nothing: what works goes on working under it.
//

import SwiftUI

extension View {
    /// Keeps the line over this tab. Connect and the leaderboard need nothing
    /// that waits for the update.
    func updateRequiredBar(over tab: MainNavigationTab) -> some View {
        modifier(UpdateRequiredBarSlot(tab: tab))
    }
}

private struct UpdateRequiredBarSlot: ViewModifier {
    @EnvironmentObject private var sidecarShell: SidecarShell

    let tab: MainNavigationTab

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if sidecarShell.screen.isUpdateRequired(over: tab) {
                    UpdateRequiredBar()
                }
            }
    }
}

extension SidecarShellScreen {
    func isUpdateRequired(over tab: MainNavigationTab) -> Bool {
        updateRequired && tab != .connect && tab != .leaderboard
    }
}

#if DIRECT_DOWNLOAD
/// The direct download updates itself: the button does the updater's next
/// step, as Settings does, and once it was asked the line says how far it is.
private struct UpdateRequiredBar: View {
    @EnvironmentObject private var directUpdater: DirectUpdater

    var body: some View {
        let phase = directUpdater.phase
        let action = DirectUpdaterCopy.action(for: phase)
        SidecarTopLine(
            text: sidecarText("sidecar_update_required"),
            detail: phase == .idle ? nil : DirectUpdaterCopy.status(for: phase),
            action: KitAction(label: action?.title ?? String(localized: "Update")) {
                switch action {
                case .check: directUpdater.checkNow()
                case .install: directUpdater.install()
                case .reveal: directUpdater.revealDownload()
                case nil: break
                }
            },
            isBusy: phase.isBusy
        )
    }
}
#else
/// The App Store has the update.
private struct UpdateRequiredBar: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        SidecarTopLine(
            text: sidecarText("sidecar_update_required"),
            action: KitAction(label: String(localized: "Update")) {
                if let url = AccountOutsidePage.update.url {
                    openURL(url)
                }
            }
        )
    }
}
#endif

/// One line over a tab, whole at every text size, and its one button.
struct SidecarTopLine: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    var detail: String?
    var action: KitAction?
    var isBusy = false

    var body: some View {
        HStack(spacing: KitSpace.s) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: text)
                    .foregroundColor(themeManager.currentTheme.textColor)
                if let detail {
                    Text(verbatim: detail)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            .font(themeManager.currentTheme.kitDetailFont)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let action {
                KitButton(action: action, weight: .text, isBusy: isBusy)
            }
        }
        .padding(.leading, KitSpace.edge)
        .padding(.trailing, KitSpace.s)
        .padding(.vertical, action == nil ? KitSpace.s : 0)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(themeManager.currentTheme.borderBaseColor)
                .frame(height: KitSpace.hairline)
        }
    }
}
