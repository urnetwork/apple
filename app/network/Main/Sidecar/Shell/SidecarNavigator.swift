//
//  SidecarNavigator.swift
//  URnetwork
//
//  Where a sidecar area stands: one path of routes for every window, so a
//  fold, a rotation or a resize keeps the screen and its place. How many
//  columns show it is SidecarColumns' rule; drawing them is SidecarAreaView's.
//

import Combine
import Foundation

/// The column a wide window shows a screen in, beside the area's home.
enum SidecarPane: Equatable {
    /// a list the home opens: a folder's messages, a program's threads
    case list
    /// one thing, or anything opened from one
    case detail
}

/// The screens of one area below its home. Each area declares its own, in its
/// own folder.
protocol SidecarRoute: Hashable {
    var pane: SidecarPane { get }

    /// The screen a link names (SidecarShellLanding.screenIds), or nil for one
    /// this area doesn't have.
    init?(screenId: String)

    /// The same for a screen that opens at one item (SidecarShellLanding.itemId).
    init?(screenId: String, itemId: String)
}

extension SidecarRoute {
    var pane: SidecarPane { .detail }

    init?(screenId: String, itemId: String) {
        self.init(screenId: screenId)
    }
}

/// A path laid out in columns. The routes stay in the path's order, leading
/// to trailing, so writing a column back is replacing its part of the path.
struct SidecarColumns<Route: SidecarRoute>: Equatable {
    /// pushed over the home, in the first column
    var leading: [Route] = []
    /// the lists, in a column of their own; nil without one
    var middle: [Route]?
    /// the last column's screen and what it opened
    var trailing: [Route] = []

    var path: [Route] {
        leading + (middle ?? []) + trailing
    }

    /// - One column has the whole path.
    /// - Two have the home beside the list it opened, and then that list
    ///   beside the thing opened from it.
    /// - Three have the home, the list and the thing; without a list the home
    ///   is beside the thing, in two.
    init(path: [Route], count: Int) {
        guard 1 < count else {
            leading = path
            return
        }
        let firstDetail = path.firstIndex { $0.pane == .detail } ?? path.count
        let lists = Array(path[..<firstDetail])
        let details = Array(path[firstDetail...])
        if 3 <= count, !lists.isEmpty {
            middle = lists
            trailing = details
        } else if details.isEmpty {
            trailing = lists
        } else {
            leading = lists
            trailing = details
        }
    }
}

final class SidecarNavigator<Route: SidecarRoute>: ObservableObject {
    @Published private(set) var path: [Route] = []

    /// Opens a screen from the one that shows it, nil the home: whatever that
    /// one had open goes. A second tap on the same row changes nothing.
    func open(_ route: Route, from origin: Route?) {
        guard let origin else {
            set([route])
            return
        }
        guard let index = path.lastIndex(of: origin) else {
            // its screen is gone: a tap that came too late
            return
        }
        set(Array(path[...index]) + [route])
    }

    /// Leaves a screen and whatever it had open.
    func close(_ route: Route) {
        guard let index = path.lastIndex(of: route) else { return }
        set(Array(path[..<index]))
    }

    /// A link's screens, over the home, the last one at `itemId`. `isOnce` keeps
    /// the path where its last screen already shows.
    func land(_ screenIds: [String], itemId: String = "", isOnce: Bool = false) {
        // a screen this area doesn't have ends the walk, so the person lands
        // on the last one it does
        var next: [Route] = []
        for screenId in screenIds {
            guard let route = Route(screenId: screenId, itemId: itemId) else { break }
            next.append(route)
        }
        if isOnce, let last = next.last, path.last == last {
            return
        }
        set(next)
    }

    func popToHome() {
        set([])
    }

    /// The system's back: a stack writes what it still shows. An unchanged
    /// path publishes nothing, so the write back can't loop.
    func set(_ next: [Route]) {
        if next != path {
            path = next
        }
    }
}

/// The window classes a sidecar area, and Account with it, lays out by
/// (DESIGN-UI "Window classes" and "Sizes").
struct SidecarPaneSettings {
    /// from here two columns
    var twoPaneMinWidth: Double
    /// from here three, where the area has lists
    var threePaneMinWidth: Double
    var homeWidth: Double
    /// the home keeps `homeWidth` in two columns as in three, rather than its
    /// share of the window (SplitLayout.panes)
    var isHomeFixed: Bool
    /// the list's share of what the home leaves
    var listFraction: Double
    var listMinWidth: Double
    var listMaxWidth: Double

    static func `default`() -> SidecarPaneSettings {
        #if os(macOS)
        return desktop()
        #else
        return touch()
        #endif
    }

    /// iPhone's and iPad's.
    static func touch() -> SidecarPaneSettings {
        SidecarPaneSettings(
            twoPaneMinWidth: 600,
            // a home and a list of 300 each and a thing of 360. Android's
            // 1,040 counts its rail, which the tab bar keeps outside the area
            threePaneMinWidth: 960,
            homeWidth: 300,
            isHomeFixed: false,
            listFraction: 0.4,
            listMinWidth: 300,
            listMaxWidth: 400
        )
    }

    /// The Mac's, as Windows' and Linux's: a list is 280 wide, and a page is
    /// at least 400, which the Mac's shipped pages need. The sidebar is
    /// outside the area.
    static func desktop() -> SidecarPaneSettings {
        SidecarPaneSettings(
            twoPaneMinWidth: 680,
            threePaneMinWidth: 960,
            homeWidth: 280,
            isHomeFixed: true,
            listFraction: 0.4,
            listMinWidth: 280,
            listMaxWidth: 280
        )
    }

    /// The columns of a window this wide. A fold that runs top to bottom
    /// divides it in two, wherever it is; an area without lists never has
    /// three.
    func count(width: Double, hasVerticalFold: Bool, hasLists: Bool) -> Int {
        if hasVerticalFold {
            return 2
        }
        if width < twoPaneMinWidth {
            return 1
        }
        return hasLists && threePaneMinWidth <= width ? 3 : 2
    }

    /// The list column's width beside the home's, in three.
    func listWidth(width: Double) -> Double {
        min(listMaxWidth, max(listMinWidth, (width - homeWidth) * listFraction)).rounded()
    }
}
