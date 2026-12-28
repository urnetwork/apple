//
//  OptimizeLineView.swift
//  URnetwork
//
//  The Optimize line as drawn: a quiet caption with its mark, a button while
//  the sdk lets it be tapped, the ring of the speed check with the overall
//  progress during a run, then the result. Its place under the status line is
//  always kept, empty or not, and one size in every state: the connect canvas
//  is sized to the room the status block leaves, so a line that came and went
//  would move the shape.
//

import SwiftUI
import URnetworkSdk

/// The line of the device's sdk panel. It observes the store itself, so the
/// ring's progress redraws only the line and not the connect screen.
struct OptimizeLineHost: View {

    @EnvironmentObject private var optimizeStore: OptimizeStore

    /// The status line above says something of the app's own in place of the
    /// connection (the tunnel to reconnect, a purchase being confirmed),
    /// which the sdk's line would be read as belonging to: it stays empty.
    let covered: Bool

    var body: some View {
        OptimizeLineView(line: covered ? nil : optimizeStore.line, optimize: optimizeStore.optimize)
    }
}

struct OptimizeLineView: View {

    #if os(iOS)
    static let height: CGFloat = 44
    #else
    static let height: CGFloat = 28
    #endif

    /// The tap reaches this far past the words on each side.
    private static let sidePadding: CGFloat = 14

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let line: OptimizeLine?
    let optimize: () -> Void

    @ScaledMetric(relativeTo: .body) private var markSide: CGFloat = 16
    @State private var hovered = false
    // a run asked for with this line, until the run shows
    @State private var tapped = false

    private var canTap: Bool {
        line?.canTap == true
    }

    var body: some View {
        ZStack {
            // the place of every text the line can show
            ForEach(OptimizeLine.everyText(), id: \.self) { words in
                row(words: words) { Color.clear }
            }
            .hidden()

            if let line, let words = line.words {
                Button(action: tap) {
                    row(words: words) { mark(line.mark) }
                        .foregroundColor(hovered && canTap ? themeManager.currentTheme.textColor : themeManager.currentTheme.textMutedColor)
                        // a result fades in; the rest changes in place
                        .id(line.state)
                        .transition(
                            line.state == SdkOptimizeStateDone && !reduceMotion
                                ? .asymmetric(insertion: .opacity, removal: .identity)
                                : .identity
                        )
                        .padding(.horizontal, Self.sidePadding)
                        .frame(minHeight: Self.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(canTap)
                .onHover { hovering in
                    hovered = hovering
                }
                // gone from under the pointer, it is not told that it left
                .onDisappear { hovered = false }
                .padding(.horizontal, -Self.sidePadding)
                .modifier(OptimizeTooltip(shown: canTap))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: words))
                .accessibilityValue(accessibilityProgress)
                .accessibilityHint(canTap ? Text("Tests the connected providers and removes slow ones.") : Text(verbatim: ""))
                .accessibilityAddTraits(canTap ? .isButton : .updatesFrequently)
                .accessibilityAction(.default, tap)
                .accessibilityIdentifier("acceptance.connect.optimize")
            }
        }
        .frame(minHeight: Self.height)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: line?.state)
        .onChange(of: line) { [line] next in
            if let words = OptimizeLine.announcement(from: line, to: next, tapped: tapped) {
                ProductUpdatesRow.announce(words)
            }
            if next?.canTap != true {
                tapped = false
            }
        }
    }

    private func tap() {
        guard canTap else {
            return
        }
        tapped = true
        optimize()
    }

    /// "40%" while it runs, as the speed check's rows read their progress.
    private var accessibilityProgress: Text {
        if case .ring(let progress)? = line?.mark {
            return Text(progress, format: .percent.precision(.fractionLength(0)))
        }
        return Text(verbatim: "")
    }

    private func row<Mark: View>(words: String, @ViewBuilder mark: () -> Mark) -> some View {
        HStack(spacing: KitSpace.s) {
            mark()
                .frame(width: markSide, height: markSide)
                // a gauge and a check read the same way in every language
                .environment(\.layoutDirection, .leftToRight)
            Text(verbatim: words)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func mark(_ mark: OptimizeMark) -> some View {
        switch mark {
        case .gauge:
            OptimizeMarkShape.gauge
                .stroke(style: StrokeStyle(lineWidth: 1.5 * markSide / 16, lineCap: .round, lineJoin: .round))
        case .ring(let progress):
            // the speed check's ring, whose 2 pt margin is left out here; a
            // run that has just begun shows its first bit
            AdvancedSpeedCheckRing(progress: max(0.02, progress))
                .padding(-1)
        case .check:
            OptimizeMarkShape.check
                .stroke(
                    ThemePalette.connectAddedColor,
                    style: StrokeStyle(lineWidth: 1.8 * markSide / 16, lineCap: .round, lineJoin: .round)
                )
        case .notice:
            OptimizeMarkShape.notice
                .stroke(style: StrokeStyle(lineWidth: 1.5 * markSide / 16, lineCap: .round, lineJoin: .round))
        }
    }
}

/// The Mac's tooltip, only while the line can be tapped: what it does. With no
/// branch over the button, which stays the same one, with its focus, as a tap
/// starts the run.
private struct OptimizeTooltip: ViewModifier {

    let shown: Bool

    func body(content: Content) -> some View {
        #if os(macOS)
        content.help(shown ? Text("Tests the connected providers and removes slow ones.") : Text(verbatim: ""))
        #else
        content
        #endif
    }
}

/// The marks, drawn on a 16 pt square, the same in every app.
enum OptimizeMarkShape: Shape {
    case gauge
    case check
    case notice

    func path(in rect: CGRect) -> Path {
        var path = Path()
        switch self {
        case .gauge:
            // three quarters of a dial, open at the bottom, and its needle
            path.addArc(
                center: CGPoint(x: 8, y: 8), radius: 6.5,
                startAngle: .degrees(135), endAngle: .degrees(45), clockwise: false
            )
            path.move(to: CGPoint(x: 8, y: 8.6))
            path.addLine(to: CGPoint(x: 10.6, y: 5.6))
        case .check:
            path.move(to: CGPoint(x: 3, y: 8.6))
            path.addLine(to: CGPoint(x: 6.2, y: 11.8))
            path.addLine(to: CGPoint(x: 13, y: 5))
        case .notice:
            path.addEllipse(in: CGRect(x: 1.5, y: 1.5, width: 13, height: 13))
            path.move(to: CGPoint(x: 8, y: 4.8))
            path.addLine(to: CGPoint(x: 8, y: 8.6))
            path.move(to: CGPoint(x: 8, y: 11.1))
            path.addLine(to: CGPoint(x: 8, y: 11.2))
        }
        return path.applying(
            CGAffineTransform(translationX: rect.minX, y: rect.minY)
                .scaledBy(x: rect.width / 16, y: rect.height / 16)
        )
    }
}

#Preview {
    VStack(spacing: 0) {
        OptimizeLineView(line: nil, optimize: {})
        OptimizeLineView(
            line: OptimizeLine(shown: true, state: SdkOptimizeStateReady, canTap: true, textKey: "connect_optimize"),
            optimize: {}
        )
        OptimizeLineView(
            line: OptimizeLine(shown: true, state: SdkOptimizeStateRunning, progress: 0.4, textKey: "connect_optimizing"),
            optimize: {}
        )
        OptimizeLineView(
            line: OptimizeLine(
                shown: true, state: SdkOptimizeStateDone, result: SdkOptimizeResultRemoved,
                removedCount: 3, textKey: "connect_optimize_removed"
            ),
            optimize: {}
        )
    }
    .environmentObject(ThemeManager.shared)
}
