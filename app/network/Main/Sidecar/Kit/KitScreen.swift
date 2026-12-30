//
//  KitScreen.swift
//  URnetwork
//
//  A page of a sidecar area: its bar, its one scrolling column, and the one
//  primary action at its foot. A page is always inside a NavigationStack
//  (SidecarAreaView, or Account's), which gives it Back.
//

import SwiftUI

/// A page with one scrolling column of sections. The foot stays in view, so
/// what it does is never under the fold.
struct KitScreen<Content: View>: View {
    /// four words or fewer
    let title: String
    var action: KitAction?
    var menu: [KitAction] = []
    var primary: KitAction?
    /// the primary's change is on its way
    var isBusy = false
    @ViewBuilder let content: Content

    var body: some View {
        KitColumn {
            content
        }
        .kitPage(title: title, action: action, menu: menu, primary: primary, isBusy: isBusy)
    }
}

extension View {
    /// The bar and the foot of a page whose content scrolls by itself, such as
    /// a KitWindowList.
    func kitPage(
        title: String,
        action: KitAction? = nil,
        menu: [KitAction] = [],
        primary: KitAction? = nil,
        isBusy: Bool = false
    ) -> some View {
        modifier(KitPage(title: title, action: action, menu: menu, primary: primary, isBusy: isBusy))
    }
}

private struct KitPage: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.kitIsBesideList) private var isBesideList

    let title: String
    let action: KitAction?
    let menu: [KitAction]
    let primary: KitAction?
    let isBusy: Bool

    func body(content: Content) -> some View {
        if isBesideList {
            // the window's bar is the list's, so this page's is over its column
            page(content)
                .safeAreaInset(edge: .top, spacing: 0) { columnBar }
        } else {
            page(content)
                .navigationTitle(Text(verbatim: title))
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        actions
                    }
                }
        }
    }

    private func page(_ content: Content) -> some View {
        content
            .kitType()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let primary {
                    KitButton(action: primary, weight: .primary, isFullWidth: true, isBusy: isBusy)
                        .padding(KitSpace.edge)
                        .tabletReadableColumn()
                        .background(themeManager.currentTheme.backgroundColor)
                }
            }
            .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
    }

    private var columnBar: some View {
        HStack(spacing: KitSpace.s) {
            Text(verbatim: title)
                .font(themeManager.currentTheme.kitHeadingFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
        .padding(.horizontal, KitSpace.edge)
        .frame(minHeight: KitSpace.row)
        .tabletReadableColumn()
        .background(themeManager.currentTheme.backgroundColor)
    }

    @ViewBuilder
    private var actions: some View {
        if let action {
            Button(action: action.run) {
                if let systemImage = action.systemImage {
                    Image(systemName: systemImage)
                } else {
                    Text(verbatim: action.label)
                }
            }
            .disabled(!action.isEnabled)
            .accessibilityLabel(Text(verbatim: action.label))
            .help(Text(verbatim: action.label))
        }
        if !menu.isEmpty {
            KitMenuButton(actions: menu, label: sidecarText("burner_more"))
        }
    }
}

private struct KitBesideListKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The page stands beside the list it was opened from, under the window's
    /// one bar, which has that list's title.
    var kitIsBesideList: Bool {
        get { self[KitBesideListKey.self] }
        set { self[KitBesideListKey.self] = newValue }
    }
}

/// The empty side of a tab's home that always has two: the tab's icon, faint,
/// and no words. `icon` is the asset's name.
struct KitEmptyPane: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let icon: String

    var body: some View {
        Image(icon)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: KitSpace.emptyIcon, height: KitSpace.emptyIcon)
            .foregroundColor(themeManager.currentTheme.textFaintColor)
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
    }
}

/// The page's one lazy column at the readable width. Give it KitSections, and
/// the gaps between them are the kit's.
struct KitColumn<Content: View>: View {
    @State private var isWidePane = false

    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(.horizontal, KitSpace.edge)
            .padding(.bottom, KitSpace.xl)
            .tabletReadableColumn()
            // where a new request is read from (kitFoot(request:))
            .id(KitRequestEnd.Place.top)
        }
        .environment(\.kitIsWidePane, isWidePane)
        .background(
            GeometryReader { pane in
                Color.clear
                    .onAppear { isWidePane = KitSpace.widePane <= pane.size.width }
                    .onChange(of: pane.size.width) { isWidePane = KitSpace.widePane <= $0 }
            }
        )
    }
}

/// One block of a page: a name where the page needs one, what it holds, and
/// a note under it. A long list in it stays lazy: put KitRows in it.
struct KitSection<Content: View>: View {
    var title: String?
    var action: KitAction?
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        if let title {
            KitSectionTitle(text: title, action: action)
                .padding(.top, gap(after: .card, before: .title))
                .padding(.bottom, gap(after: .title, before: .card))
        } else {
            Color.clear
                .frame(height: gap(after: .card, before: .card))
                .accessibilityHidden(true)
        }
        content
        if let note {
            KitNote(text: note)
                .padding(.top, gap(after: .card, before: .note))
        }
    }

    private func gap(after previous: KitBlock, before next: KitBlock) -> CGFloat {
        KitSpace.gap(KitRules.gap(after: previous, before: next))
    }
}

/// A choice, a review or a short form over a page: its heading and its foot
/// stay in view and the middle scrolls, so a price or a warning is never under
/// the button that agrees to it. Present it with `sheetOffTheFold` or
/// `signedInSheet`, which give it a sheet's colors.
struct KitSheet<Content: View, Foot: View>: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let heading: String
    /// what the foot agrees to, all of it, nil for nothing: an action there
    /// with `needsAll` waits until the end of the content was on the screen
    var request: AnyHashable?
    @ViewBuilder let content: Content
    @ViewBuilder let foot: Foot

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: heading)
                .font(themeManager.currentTheme.kitHeadingFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, KitSpace.edge)
                .padding(.top, KitSpace.xl)
            if let request {
                KitColumn {
                    content
                    KitRequestEnd()
                }
                .kitFoot(request: request) { foot }
            } else {
                KitColumn {
                    content
                }
                foot
                    .padding(KitSpace.edge)
            }
        }
        // a dialog's edge is wider than a page's
        .padding(.horizontal, KitSpace.dialogEdge - KitSpace.edge)
        .frame(maxWidth: KitSpace.dialogWide)
        .frame(maxWidth: .infinity)
        .kitType()
        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
        #if os(macOS)
        .frame(minWidth: KitSpace.dialog, idealWidth: KitSpace.dialogWide, minHeight: 320)
        #endif
    }
}

/// What can't be undone or costs money, asked first.
struct KitConfirmation {
    /// asks: "Delete limiter-fix?"
    let title: String
    /// what goes and what stays, in full
    let message: String
    /// names the act, never "OK"
    let action: KitAction
    /// where leaving things as they are has words of its own and tells the
    /// sdk: it is what Escape and back do too
    var cancel: KitAction?
}

extension View {
    /// Asks before `confirmation`'s act, Cancel first. The item is what it was
    /// asked about: the act it carries is of that one, whatever the page shows
    /// by then.
    func kitConfirmation(_ confirmation: Binding<KitConfirmation?>) -> some View {
        alert(
            Text(verbatim: confirmation.wrappedValue?.title ?? ""),
            isPresented: Binding(
                get: { confirmation.wrappedValue != nil },
                set: { isPresented in
                    if !isPresented {
                        confirmation.wrappedValue = nil
                    }
                }
            ),
            presenting: confirmation.wrappedValue
        ) { asked in
            Button(role: .cancel) {
                asked.cancel?.run()
            } label: {
                Text(verbatim: asked.cancel?.label ?? String(localized: "Cancel"))
            }
            Button(role: asked.action.isDanger ? .destructive : nil, action: asked.action.run) {
                Text(verbatim: asked.action.label)
            }
        } message: { asked in
            Text(verbatim: asked.message)
        }
    }
}
