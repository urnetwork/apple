//
//  SidecarAreaView.swift
//  URnetwork
//
//  An area's screens in as many columns as its window has room for (DESIGN-UI
//  "Window classes"): one stack on a phone, the home beside the thing chosen
//  from it in a wider window, and the list between them in a wide one. The
//  path is one for all of them (SidecarNavigator), so a fold, a rotation or a
//  resize keeps the screen and its place. This is the kit's KitPanes.
//

import SwiftUI

/// What a screen opens others with, handed to it by its area. Opening a row
/// replaces whatever the screen had open before.
struct SidecarOpen<Route: SidecarRoute> {
    let navigator: SidecarNavigator<Route>
    /// the screen itself, nil for the area's home
    let origin: Route?
    /// what the screen has open beside it, for its row's selected look; nil
    /// where that covers it
    let selected: Route?
    /// the area's home is in view beside this screen, with what it offers
    let isHomeBeside: Bool

    func callAsFunction(_ route: Route) {
        navigator.open(route, from: origin)
    }

    /// Leaves this screen, for the ones that end: a thing deleted, a form sent.
    func close() {
        if let origin {
            navigator.close(origin)
        }
    }
}

struct SidecarAreaView<Route: SidecarRoute, Home: View, Page: View>: View {
    @EnvironmentObject private var themeManager: ThemeManager
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @ObservedObject var navigator: SidecarNavigator<Route>
    /// the area has screens of SidecarPane.list
    var hasLists = false
    /// the tab's asset, in the last column of a wider window while nothing is
    /// chosen
    let tabIcon: String
    @ViewBuilder let home: (SidecarOpen<Route>) -> Home
    @ViewBuilder let page: (Route, SidecarOpen<Route>) -> Page

    private let settings = SidecarPaneSettings.default()

    init(
        navigator: SidecarNavigator<Route>,
        hasLists: Bool = false,
        tabIcon: String,
        @ViewBuilder home: @escaping (SidecarOpen<Route>) -> Home,
        @ViewBuilder page: @escaping (Route, SidecarOpen<Route>) -> Page
    ) {
        self.navigator = navigator
        self.hasLists = hasLists
        self.tabIcon = tabIcon
        self.home = home
        self.page = page
    }

    var body: some View {
        GeometryReader { geometry in
            let fold = geometry.windowFold.flatMap { $0.isVertical ? $0 : nil }
            let count = columnCount(width: geometry.size.width, hasVerticalFold: fold != nil)
            let columns = SidecarColumns(path: navigator.path, count: count)
            let widths = widths(size: geometry.size, fold: fold, count: count, hasList: columns.middle != nil)

            HStack(spacing: 0) {
                // the first column is the same view at every width, so the
                // home keeps its place through a resize
                NavigationStack(path: rest(of: columns.leading, after: [])) {
                    home(open(from: nil, count: count))
                        .navigationDestination(for: Route.self) { route in
                            page(route, open(from: route, count: count))
                        }
                }
                .frame(width: widths.home)

                if let list = columns.middle?.first {
                    line
                    stack(columns.middle ?? [], root: list, after: columns.leading, count: count)
                        .frame(width: widths.list)
                }
                if 1 < count {
                    line
                        .padding(.leading, widths.gap)
                    Group {
                        if let thing = columns.trailing.first {
                            stack(
                                columns.trailing,
                                root: thing,
                                after: columns.leading + (columns.middle ?? []),
                                count: count
                            )
                        } else {
                            KitEmptyPane(icon: tabIcon)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
    }

    // MARK: the columns

    private func columnCount(width: CGFloat, hasVerticalFold: Bool) -> Int {
        #if os(iOS)
        // a phone on its side is wide and still a phone
        guard horizontalSizeClass == .regular else { return 1 }
        #endif
        return settings.count(width: width, hasVerticalFold: hasVerticalFold, hasLists: hasLists)
    }

    private struct Widths {
        /// nil takes the whole window
        var home: CGFloat?
        var list: CGFloat = 0
        /// what a partly folded device keeps clear
        var gap: CGFloat = 0
    }

    private func widths(size: CGSize, fold: WindowFold?, count: Int, hasList: Bool) -> Widths {
        switch count {
        case 1:
            return Widths()
        case 2 where settings.isHomeFixed:
            return Widths(home: settings.homeWidth)
        case 2:
            let panes = SplitLayout.panes(size: size, sideBySide: true, fold: fold)
            return Widths(home: panes.firstEnd, gap: panes.secondStart - panes.firstEnd)
        default:
            return Widths(home: settings.homeWidth, list: settings.listWidth(width: size.width))
        }
    }

    /// A column after the first: its screen, and what that opened over it. It
    /// is another view for another screen, which starts at its top.
    private func stack(_ routes: [Route], root: Route, after before: [Route], count: Int) -> some View {
        NavigationStack(path: rest(of: Array(routes.dropFirst()), after: before + [root])) {
            page(root, open(from: root, count: count))
                .navigationDestination(for: Route.self) { route in
                    page(route, open(from: route, count: count))
                }
        }
        .id(root)
    }

    private var line: some View {
        Rectangle()
            .fill(themeManager.currentTheme.borderBaseColor)
            .frame(width: KitSpace.hairline)
            .ignoresSafeArea()
    }

    /// The path of one stack. The system writes it only to go back, and then
    /// what the screens it left had open in later columns goes too.
    private func rest(of routes: [Route], after before: [Route]) -> Binding<[Route]> {
        Binding(
            get: { routes },
            set: { next in
                if next != routes {
                    navigator.set(before + next)
                }
            }
        )
    }

    private func open(from origin: Route?, count: Int) -> SidecarOpen<Route> {
        var selected: Route?
        var isHomeBeside = false
        if 1 < count {
            let path = navigator.path
            isHomeBeside = origin != nil && SidecarColumns(path: path, count: count).leading.isEmpty
            if let origin {
                selected = path.lastIndex(of: origin).flatMap { path.indices.contains($0 + 1) ? path[$0 + 1] : nil }
            } else {
                selected = path.first
            }
        }
        return SidecarOpen(navigator: navigator, origin: origin, selected: selected, isHomeBeside: isHomeBeside)
    }
}
