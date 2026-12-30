//
//  KitFoot.swift
//  URnetwork
//
//  The foot of a page that has more to decide than its one primary: two
//  buttons, or one that is no step forward.
//

import SwiftUI

extension View {
    /// Keeps `foot` in view under the page, in its column. With a `request`, what
    /// approves it there (KitAction.needsAll) waits until the KitRequestEnd in
    /// the page was on the screen, and "More below" stands over the foot until
    /// then.
    func kitFoot<Foot: View>(
        isShown: Bool = true, request: AnyHashable? = nil, @ViewBuilder _ foot: @escaping () -> Foot
    ) -> some View {
        modifier(KitPageFoot(isShown: isShown, request: request, foot: foot))
    }
}

/// Whether a foot has room for words over its buttons. A foot doesn't scroll:
/// with the largest text sizes, or on an iPhone held sideways, a few sentences in
/// it would reach out of the screen. They stand then as the last lines of the
/// request, over the KitRequestEnd that the approval waits for.
struct KitFootRoom: DynamicProperty {
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.verticalSizeClass) private var height
    #endif

    var isTight: Bool {
        #if os(iOS)
        return Self.isTight(typeSize, isLow: height == .compact)
        #else
        return Self.isTight(typeSize, isLow: false)
        #endif
    }

    static func isTight(_ typeSize: DynamicTypeSize, isLow: Bool) -> Bool {
        isLow || typeSize.isAccessibilitySize
    }
}

private struct KitPageFoot<Foot: View>: ViewModifier {
    private struct Shown: Equatable {
        let request: AnyHashable
        let sight: KitSight
    }

    @EnvironmentObject private var themeManager: ThemeManager
    @State private var seen = KitRequestSeen<AnyHashable>()
    /// the request whose end is on the screen
    @State private var ended: AnyHashable?
    /// where the foot begins
    @State private var top: CGFloat?

    let isShown: Bool
    let request: AnyHashable?
    @ViewBuilder let foot: () -> Foot

    func body(content: Content) -> some View {
        if let request {
            let shown = Shown(request: request, sight: top == nil ? .unknown : ended == request ? .end : .cut)
            ScrollViewReader { scroll in
                content
                    .environment(\.kitRequestPage, KitRequestPage(request: request, bottom: isShown ? top : nil))
                    // what was asked changed under the person: from its top
                    .kitOnChange(of: request) { _ in scroll.scrollTo(KitRequestEnd.Place.top, anchor: .top) }
                    .overlay(alignment: .bottom) {
                        // not while a short page only measures itself
                        if isShown, shown.sight == .cut, seen.isLong(request) {
                            more(request, scroll)
                        }
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if isShown {
                            column
                                .environment(\.kitIsEndSeen, seen.allows(request))
                                .environment(\.kitIsRequestLong, seen.isLong(request))
                                .background(position)
                        }
                    }
            }
            .coordinateSpace(name: KitRequestPage.space)
            .onPreferenceChange(KitRequestEnded.self) { ended = $0 }
            .onAppear { seen.see(shown.sight, of: shown.request) }
            .onChange(of: shown) { seen.see($0.sight, of: $0.request) }
            .kitCounts($seen, of: request)
        } else {
            content
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if isShown {
                        column
                    }
                }
        }
    }

    private var column: some View {
        foot()
            .padding(KitSpace.edge)
            .tabletReadableColumn()
            .background(themeManager.currentTheme.backgroundColor)
    }

    private var position: some View {
        GeometryReader { held in
            let top = held.frame(in: .named(KitRequestPage.space)).minY
            Color.clear
                .onAppear { self.top = top }
                .onChange(of: top) { self.top = $0 }
        }
    }

    /// Over the foot, on the last lines that show.
    private func more(_ request: AnyHashable, _ scroll: ScrollViewProxy) -> some View {
        KitMoreBelow(
            onPress: { withAnimation { scroll.scrollTo(KitRequestEnd.Place.end, anchor: .bottom) } },
            onReached: { seen.reached(request) }
        )
        .padding(.horizontal, KitSpace.edge)
        .tabletReadableColumn()
        .background(themeManager.currentTheme.backgroundColor)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(themeManager.currentTheme.borderBaseColor)
                .frame(height: KitSpace.hairline)
                .accessibilityHidden(true)
        }
    }
}
