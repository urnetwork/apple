//
//  FilePageOver.swift
//  URnetwork
//
//  What lies over a page while something is selected over its rows: the bar with
//  Cut, Copy, Paste and Delete, a finger's handles, and the field that nobody
//  sees and that has the keys then.
//

import SwiftUI
import URnetworkSdk

struct FilePageOver: View {
    @Environment(\.layoutDirection) private var layoutDirection

    @ObservedObject var selecting: FilePageSelecting
    @ObservedObject var marks: FilePageMarks
    let isEditable: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            FilePageKeys(selecting: selecting, takes: selecting.takesKeys, isEditable: isEditable)
                .frame(width: 1, height: 1)
                // a screen reader has the bar
                .accessibilityHidden(true)
            if let range = selecting.range {
                #if os(iOS)
                FilePageHandle(selecting: selecting, marks: marks, range: range, isEnd: false)
                FilePageHandle(selecting: selecting, marks: marks, range: range, isEnd: true)
                #endif
                if marks.isAtRest { bar(range) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        // a place on the page is from the left in every language
        .environment(\.layoutDirection, .leftToRight)
    }

    @ViewBuilder
    private func bar(_ range: FilePageRange) -> some View {
        let actions = actions(range)
        if !actions.isEmpty {
            FilePageBarLayout(start: marks.start, end: marks.end) {
                FilePageBar(actions: actions)
                    .environment(\.layoutDirection, layoutDirection)
            }
        }
    }

    private func actions(_ range: FilePageRange) -> [KitAction] {
        var actions: [KitAction] = []
        if isEditable, !range.isEmpty { actions.append(KitAction(label: sidecarText("file_doc_cut")) { selecting.cut() }) }
        if !range.isEmpty { actions.append(KitAction(label: sidecarText("file_doc_copy")) { selecting.copy() }) }
        if isEditable { actions.append(KitAction(label: sidecarText("file_doc_paste")) { selecting.paste() }) }
        if isEditable, !range.isEmpty {
            actions.append(KitAction(label: sidecarText("file_doc_delete")) { selecting.replace("") })
        }
        return actions
    }
}

#if os(iOS)
/// One end of a selection: a line with a round end, that a finger can take.
private struct FilePageHandle: View {
    let selecting: FilePageSelecting
    @ObservedObject var marks: FilePageMarks
    let range: FilePageRange
    let isEnd: Bool

    /// goes back by itself, also when the system takes the finger away
    @GestureState private var isHeld = false

    private static let round: CGFloat = 12
    /// It stays while its row is out of sight, or the finger would lose it.
    private static let nowhere = CGRect(x: -1000, y: -1000, width: 0, height: 0)

    private var line: CGRect { (isEnd ? marks.end : marks.start) ?? Self.nowhere }
    private var middle: CGPoint {
        CGPoint(x: line.midX, y: isEnd ? line.maxY + Self.round / 2 : line.minY - Self.round / 2)
    }
    /// where nothing is selected at rest, one is enough
    private var isShown: Bool { isEnd || !range.isEmpty || isHeld }

    var body: some View {
        ZStack {
            Rectangle()
                .frame(width: 2, height: line.height)
                .position(x: line.midX, y: line.midY)
            Circle()
                .frame(width: Self.round, height: Self.round)
                .position(middle)
        }
        .foregroundColor(ThemePalette.accentMarkColor)
        .opacity(isShown ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        Color.clear
            .frame(width: KitSpace.target, height: KitSpace.target)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(FilePageView.space))
                    .updating($isHeld) { _, isHeld, _ in isHeld = true }
                    .onChanged { drag in
                        if drag.translation == .zero {
                            selecting.holdEnd(range, isEnd: isEnd, above: CGSize(
                                width: line.midX - drag.location.x, height: line.midY - drag.location.y
                            ))
                        } else {
                            selecting.drag(to: drag.location)
                        }
                    }
            )
            .allowsHitTesting(isShown)
            .position(middle)
            .accessibilityHidden(true)
            .kitOnChange(of: isHeld) { if !$0 { selecting.settle() } }
    }
}
#endif

private struct FilePageBar: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let actions: [KitAction]

    var body: some View {
        let theme = themeManager.currentTheme
        let shape = RoundedRectangle(cornerRadius: KitRadius.small)
        ViewThatFits(in: .horizontal) {
            row
            ScrollView(.horizontal, showsIndicators: false) { row }
        }
        .background(theme.tintedBackgroundBase, in: shape)
        .overlay(shape.strokeBorder(theme.borderEmphasisColor, lineWidth: KitSpace.hairline))
        .clipShape(shape)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var row: some View {
        HStack(spacing: 0) {
            ForEach(actions) { action in
                Button(action: action.run) {
                    Text(verbatim: action.label)
                        .font(themeManager.currentTheme.kitBodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, KitSpace.m)
                        .frame(minWidth: KitSpace.target, minHeight: KitSpace.target)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Stands the bar by the selection's ends, within the page.
private struct FilePageBarLayout: Layout {
    let start: CGRect?
    let end: CGRect?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for bar in subviews {
            let room = ProposedViewSize(width: max(bounds.width - 2 * KitSpace.edge, 0), height: nil)
            let origin = FilePageBarPlace.origin(
                start: start, end: end, bar: bar.sizeThatFits(room), room: bounds.size
            )
            bar.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: room)
        }
    }
}
