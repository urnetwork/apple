//
//  MigrationBar.swift
//  URnetwork
//
//  The one line above every tab while the network's repos have to move, move
//  or were skipped (DESIGN-UI ST1): how much, where to, and its one button.
//  The sdk's shell controller decides when it shows; the storage screens do
//  the moving.
//

import SwiftUI

extension View {
    /// Keeps the migration bar over this tab. Without a bar it takes no room,
    /// and the tab lies as it did.
    func migrationBar() -> some View {
        modifier(MigrationBarSlot())
    }
}

private struct MigrationBarSlot: ViewModifier {
    @EnvironmentObject private var sidecarShell: SidecarShell
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if let bar = sidecarShell.screen.bar {
                    MigrationBar(bar: bar) { screenId in
                        guard let page = AccountNavigationPath(screenId: screenId) else { return }
                        deepLinkRouter.open(.place(.account([page])))
                    }
                }
            }
    }
}

struct MigrationBar: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let bar: SidecarMigrationBar
    /// opens the screen of this name
    let open: (String) -> Void

    var body: some View {
        HStack(spacing: KitSpace.s) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(bar.words, id: \.self) { words in
                    Text(verbatim: words)
                        .font(themeManager.currentTheme.kitDetailFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
            if let label = bar.actionLabel {
                KitButton(action: KitAction(label: label) { open(bar.screenId) }, weight: .text)
            }
        }
        .padding(.leading, KitSpace.edge)
        .padding(.trailing, KitSpace.s)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(themeManager.currentTheme.borderBaseColor)
                .frame(height: KitSpace.hairline)
        }
    }
}
