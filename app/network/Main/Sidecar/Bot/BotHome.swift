//
//  BotHome.swift
//  URnetwork
//
//  The Bot tab's first page: the run (DESIGN-UI T1), and in a wide window the
//  agents' feed (T5) after it.
//

import SwiftUI

struct BotHome<Run: View, Feed: View>: View {
    @EnvironmentObject private var themeManager: ThemeManager
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    /// the feed stands beside the run, for what would open its page
    @Binding var isFeedBeside: Bool
    @ViewBuilder let run: Run
    @ViewBuilder let feed: Feed

    var body: some View {
        GeometryReader { geometry in
            let panes = panes(size: geometry.size, fold: geometry.windowFold.flatMap { $0.isVertical ? $0 : nil })
            HStack(spacing: 0) {
                // the same view alone and beside the feed, so it keeps its
                // place and what was typed as the window grows or folds
                run
                    .frame(width: panes?.firstEnd)
                if let panes {
                    Rectangle()
                        .fill(themeManager.currentTheme.borderBaseColor)
                        .frame(width: KitSpace.hairline)
                        .ignoresSafeArea()
                        .padding(.leading, panes.secondStart - panes.firstEnd)
                    feed
                        .environment(\.kitIsBesideList, true)
                        .frame(maxWidth: .infinity)
                }
            }
            .onAppear { isFeedBeside = panes != nil }
            .onChange(of: panes != nil) { isFeedBeside = $0 }
        }
    }

    private func panes(size: CGSize, fold: WindowFold?) -> SplitPanes? {
        #if os(iOS)
        // a phone on its side is wide and still a phone
        guard horizontalSizeClass == .regular else { return nil }
        #endif
        return BotHomePanes.panes(size: size, fold: fold)
    }
}

enum BotHomePanes {
    /// Nil under the width of two panes. The feed takes the lesser share, or
    /// its side of a fold that divides the window.
    static func panes(size: CGSize, fold: WindowFold?) -> SplitPanes? {
        guard SplitLayout.sideBySideMinWidth <= size.width else { return nil }
        let plain = SplitLayout.panes(size: size, sideBySide: true, fold: nil)
        let split = SplitLayout.panes(size: size, sideBySide: true, fold: fold)
        guard split == plain else { return split }
        let runEnd = size.width - plain.firstEnd
        return SplitPanes(firstEnd: runEnd, secondStart: runEnd)
    }
}
