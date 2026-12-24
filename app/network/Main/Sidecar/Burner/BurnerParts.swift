//
//  BurnerParts.swift
//  URnetwork
//
//  What several of Burner's screens draw beside the kit's parts.
//

import SwiftUI

extension View {
    /// What stands at a page's foot, always in view, where that isn't one
    /// primary button (`kitPage`): a notice, a message's actions, a choice. It
    /// takes no room while `isShown` is false.
    func burnerFoot<Foot: View>(isShown: Bool, @ViewBuilder _ foot: () -> Foot) -> some View {
        modifier(BurnerFoot(isShown: isShown, foot: foot()))
    }
}

private struct BurnerFoot<Foot: View>: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager

    let isShown: Bool
    let foot: Foot

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isShown {
                    foot
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, KitSpace.edge)
                        .padding(.vertical, KitSpace.s)
                        .tabletReadableColumn()
                        .background(themeManager.currentTheme.backgroundColor)
                }
            }
    }
}

/// The rows past the end of a list that grows as the person reads on: their
/// outline while they come, or why they didn't. Put it after the list's rows,
/// in the page's column, which draws it as it is scrolled to.
struct BurnerMore: View {
    let edges: SidecarListEdges
    /// how many rows are here: another number asks again
    let count: Int
    var failed = String(localized: "Couldn't load. Check your connection and try again.")
    let onMore: () -> Void

    var body: some View {
        if edges.hasOlder {
            if edges.older == .failed {
                KitMessage(
                    text: failed,
                    action: KitAction(label: String(localized: "Retry"), run: onMore),
                    isInCard: true
                )
                .padding(.top, KitSpace.gap(.tight))
            } else {
                KitSkeleton(count: 2)
                    .padding(.top, KitSpace.gap(.tight))
                    .onAppear(perform: onMore)
                    .id(count)
            }
        }
    }
}

/// Words that may be many over what must stay in reach: as tall as they are,
/// and scrolled from `maxHeight` on.
struct BurnerCapped<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content

    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { height = proxy.size.height }
                            .onChange(of: proxy.size.height) { height = $0 }
                    }
                )
        }
        .frame(height: min(maxHeight, height))
    }
}

/// Words in one tone, a line that says how a thing stands.
struct BurnerLine: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    var tone = KitTone.neutral

    var body: some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(tone.textColor)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension BurnerDirection {
    var layout: LayoutDirection { self == .rightToLeft ? .rightToLeft : .leftToRight }
}

extension View {
    /// Draws a sender's own words the way they read (MessageText.swift). It
    /// adds no marks to them, so a copy is the words alone.
    func burnerDirection(of words: String) -> some View {
        environment(\.layoutDirection, BurnerDirection(of: words).layout)
    }
}
