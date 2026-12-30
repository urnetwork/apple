//
//  KitRequestEnd.swift
//  URnetwork
//
//  Where a request is longer than its place: "More below" at the cut, the mark
//  at the end of a page's request, and what its buttons read to know whether
//  they still wait (KitRequestSeen).
//

import SwiftUI

private struct KitIsEndSeenKey: EnvironmentKey {
    static let defaultValue = true
}

private struct KitIsRequestLongKey: EnvironmentKey {
    static let defaultValue = false
}

private struct KitRequestPageKey: EnvironmentKey {
    static let defaultValue: KitRequestPage? = nil
}

/// A page that asks to approve something, for the mark at the end of it.
struct KitRequestPage {
    static let space = "KitRequestPage"

    let request: AnyHashable
    /// where its foot begins, nil until that is measured
    let bottom: CGFloat?
}

extension EnvironmentValues {
    /// The end of what these buttons decide was on the screen, or nothing of
    /// it is ever out of sight. An action with `needsAll` waits for it.
    var kitIsEndSeen: Bool {
        get { self[KitIsEndSeenKey.self] }
        set { self[KitIsEndSeenKey.self] = newValue }
    }

    /// In a page's foot: what it decides is longer than the page.
    var kitIsRequestLong: Bool {
        get { self[KitIsRequestLongKey.self] }
        set { self[KitIsRequestLongKey.self] = newValue }
    }

    var kitRequestPage: KitRequestPage? {
        get { self[KitRequestPageKey.self] }
        set { self[KitRequestPageKey.self] = newValue }
    }
}

/// The request whose end is on the screen.
struct KitRequestEnded: PreferenceKey {
    static let defaultValue: AnyHashable? = nil

    static func reduce(value: inout AnyHashable?, nextValue: () -> AnyHashable?) {
        value = value ?? nextValue()
    }
}

/// Stands after the last line of what a page with `kitFoot(request:)` asks.
/// Without it nothing there can be approved.
struct KitRequestEnd: View {
    enum Place: Hashable {
        /// the page's first line, which KitColumn names
        case top
        case end
    }

    @Environment(\.kitRequestPage) private var page

    /// false where more of it is still to be read
    var isLast = true

    var body: some View {
        Color.clear
            .frame(height: 1)
            .background {
                if isLast, let page, let bottom = page.bottom {
                    GeometryReader { mark in
                        let isInView = mark.frame(in: .named(KitRequestPage.space)).maxY <= bottom + 1
                        Color.clear
                            .preference(key: KitRequestEnded.self, value: isInView ? page.request : nil)
                    }
                }
            }
            .accessibilityHidden(true)
            .id(Place.end)
    }
}

/// Over the last lines of a request that show: it goes on, and a press goes to
/// its end.
struct KitMoreBelow: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @AccessibilityFocusState private var isRead: Bool

    let onPress: () -> Void
    /// a screen reader is at it, past the last line
    let onReached: () -> Void

    var body: some View {
        Button(action: onPress) {
            HStack(spacing: KitSpace.xs) {
                Text(verbatim: sidecarText("approval_more_below"))
                Image(systemName: "chevron.down")
                    .accessibilityHidden(true)
            }
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.accentTextColor)
            .frame(maxWidth: .infinity, minHeight: KitSpace.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityFocused($isRead)
        .onChange(of: isRead) { isRead in
            if isRead {
                onReached()
            }
        }
    }
}

extension View {
    /// Counts what shows of `request` once it stood for a moment.
    func kitCounts(_ seen: Binding<KitRequestSeen<AnyHashable>>, of request: AnyHashable) -> some View {
        modifier(KitCounting(seen: seen, request: request))
    }
}

private struct KitCounting: ViewModifier {
    private struct Shown: Equatable {
        let request: AnyHashable
        let sight: KitSight
    }

    private static var moment: UInt64 { 300_000_000 }

    @Binding var seen: KitRequestSeen<AnyHashable>
    let request: AnyHashable

    func body(content: Content) -> some View {
        content.task(id: Shown(request: request, sight: seen.sight(of: request))) {
            guard seen.sight(of: request) != .unknown,
                  (try? await Task.sleep(nanoseconds: Self.moment)) != nil else { return }
            seen.stood(request)
        }
    }
}
