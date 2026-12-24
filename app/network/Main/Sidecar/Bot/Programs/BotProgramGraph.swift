//
//  BotProgramGraph.swift
//  URnetwork
//
//  A program's agents drawn (DESIGN-UI T14): a box for each, a solid line for
//  a launch and a dashed one for messages. The sdk lays it out for every app
//  (sidecar_program_graph.go), its places and sizes in cells from the start
//  and the top. This says how many cells fit and how high one is, and draws.
//

import SwiftUI
import URnetworkSdk

struct BotProgramGraph {
    /// An agent, or with a `foldedCount` those that are folded under it.
    struct Box: Identifiable {
        struct ID: Hashable {
            let name: String
            let isFold: Bool
        }

        let name: String
        let foldedCount: Int
        let foldedRunningCount: Int
        let at: CGPoint

        var isFold: Bool { 0 < foldedCount }
        var id: ID { ID(name: name, isFold: isFold) }
    }

    struct Line {
        let isLaunch: Bool
        /// the arrow is at the last
        let corners: [CGPoint]
    }

    let version: Int64
    let size: CGSize
    let boxSize: CGSize
    let boxes: [Box]
    let lines: [Line]
}

extension BotProgramGraph {
    /// Nil for one without a size, which nothing can be drawn in.
    init?(_ graph: SdkSidecarProgramGraph) {
        guard 0 < graph.width, 0 < graph.height, 0 < graph.boxWidth, 0 < graph.boxHeight else { return nil }
        self.init(
            version: graph.version,
            size: CGSize(width: graph.width, height: graph.height),
            boxSize: CGSize(width: graph.boxWidth, height: graph.boxHeight),
            boxes: sidecarValues(graph.boxes?.len(), { graph.boxes?.get($0) }) {
                Box(
                    name: $0.name, foldedCount: $0.foldedCount, foldedRunningCount: $0.foldedRunningCount,
                    at: CGPoint(x: $0.x, y: $0.y)
                )
            },
            lines: sidecarValues(graph.lines?.len(), { graph.lines?.get($0) }) { line in
                Line(
                    isLaunch: line.launches,
                    corners: sidecarValues(line.points?.len(), { line.points?.get($0) }) { CGPoint(x: $0.x, y: $0.y) }
                )
            }
        )
    }

    /// How many cells of at least `least` fit side by side.
    static func columns(width: CGFloat, least: CGFloat) -> Int {
        max(1, Int(width / least))
    }

    /// Whom an agent launches and whom it sends messages, a fact for each.
    static func lines(of name: String, in edges: [BotProgramScreen.Edge]) -> [String] {
        edges.filter { $0.from == name }.map {
            $0.isLaunch
                ? sidecarText("programs_node_launches", sidecarName($0.to))
                : sidecarText("programs_node_messages", sidecarName($0.to))
        }
    }
}

/// The drawing in the width there is. A box says what the agent's row says and
/// opens the agent; a fold draws more of those it holds. A screen reader hears
/// an agent's lines with the agent.
struct BotProgramGraphView: View {
    /// the least a cell takes, wider with the person's text
    @ScaledMetric(relativeTo: .body) private var leastCell: CGFloat = 152

    let graph: BotProgramGraph?
    let nodes: [BotProgramScreen.Node]
    let edges: [BotProgramScreen.Edge]
    let onColumns: (Int) -> Void
    let onFold: (_ name: String) -> Void
    let onAgent: (_ name: String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            // the width decides how many fit, before there is a drawing
            GeometryReader { pane in
                let columns = BotProgramGraph.columns(width: pane.size.width, least: max(152, leastCell))
                Color.clear
                    .onAppear { onColumns(columns) }
                    .onChange(of: columns, perform: onColumns)
            }
            .frame(height: 0)
            if let graph {
                BotProgramGraphLayout(graph: graph) {
                    BotProgramGraphLines(graph: graph)
                    ForEach(graph.boxes) { box in
                        if box.isFold {
                            fold(box)
                        } else {
                            agent(box.name)
                        }
                    }
                }
            } else {
                KitSkeleton(count: 2)
            }
        }
    }

    private func agent(_ name: String) -> some View {
        let node = nodes.first { $0.name == name }
        let lines = KitRules.facts(BotProgramGraph.lines(of: name, in: edges))
        return BotProgramGraphBox(
            title: name,
            detail: node.flatMap { KitRules.facts([$0.role, $0.model, $0.place.map(BotProgramWords.place)]) },
            dot: node.flatMap { BotWorkWords.dot($0.activityId) },
            state: node.flatMap { BotWorkWords.state($0.activityId) },
            action: { onAgent(name) }
        )
        .accessibilityValue(Text(verbatim: lines ?? ""))
    }

    private func fold(_ box: BotProgramGraph.Box) -> some View {
        BotProgramGraphBox(
            title: sidecarText("bot_harnesses_agents", box.foldedCount),
            detail: nil,
            dot: box.foldedRunningCount == 0 ? nil : .working,
            state: box.foldedRunningCount == 0
                ? nil : sidecarText("program_status_agents_running", box.foldedRunningCount),
            action: { onFold(box.name) }
        )
    }
}

/// The first of its views is the lines, under the boxes and as large as all of
/// it. The boxes are as high as the one that says the most.
private struct BotProgramGraphLayout: Layout {
    let graph: BotProgramGraph

    private func cell(_ subviews: Subviews, width: CGFloat) -> CGSize {
        let cellWidth = width / graph.size.width
        let box = ProposedViewSize(width: cellWidth * graph.boxSize.width, height: nil)
        let boxHeight = subviews.dropFirst().map { $0.sizeThatFits(box).height }.max() ?? 0
        return CGSize(width: cellWidth, height: boxHeight / graph.boxSize.height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: cell(subviews, width: width).height * graph.size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cell = cell(subviews, width: bounds.width)
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
        for (box, subview) in zip(graph.boxes, subviews.dropFirst()) {
            subview.place(
                at: CGPoint(x: bounds.minX + box.at.x * cell.width, y: bounds.minY + box.at.y * cell.height),
                anchor: .topLeading,
                proposal: ProposedViewSize(
                    width: cell.width * graph.boxSize.width, height: cell.height * graph.boxSize.height
                )
            )
        }
    }
}

private struct BotProgramGraphBox: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let title: String
    let detail: String?
    let dot: KitDot?
    let state: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                Text(verbatim: title)
                    .font(themeManager.currentTheme.kitBodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .lineLimit(2)
                if let detail {
                    Text(verbatim: detail)
                        .font(themeManager.currentTheme.kitDetailFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .lineLimit(3)
                }
                if let dot, let state {
                    KitStatus(dot: dot, words: state)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(KitSpace.m)
            .frame(maxWidth: .infinity, minHeight: KitSpace.target, maxHeight: .infinity, alignment: .leading)
            .background(
                themeManager.currentTheme.tintedBackgroundBase, in: RoundedRectangle(cornerRadius: KitRadius.group)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The lines, which cross no box.
private struct BotProgramGraphLines: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.layoutDirection) private var layoutDirection

    let graph: BotProgramGraph

    var body: some View {
        let color = themeManager.currentTheme.textMutedColor
        Canvas { context, size in
            // a canvas draws left to right whatever the language reads
            if layoutDirection == .rightToLeft {
                context.translateBy(x: size.width, y: 0)
                context.scaleBy(x: -1, y: 1)
            }
            for line in graph.lines {
                let corners = line.corners.map {
                    CGPoint(x: $0.x * size.width / graph.size.width, y: $0.y * size.height / graph.size.height)
                }
                context.stroke(
                    Self.way(corners),
                    with: .color(color),
                    style: StrokeStyle(
                        lineWidth: KitSpace.hairline * 1.5, lineCap: .round,
                        dash: line.isLaunch ? [] : [KitSpace.xs, KitSpace.xs]
                    )
                )
                context.fill(Self.arrow(corners), with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }

    private static func way(_ corners: [CGPoint]) -> Path {
        Path { path in
            guard let first = corners.first, let last = corners.last else { return }
            path.move(to: first)
            for index in corners.indices.dropFirst().dropLast() {
                path.addArc(tangent1End: corners[index], tangent2End: corners[index + 1], radius: KitSpace.xs)
            }
            path.addLine(to: last)
        }
    }

    /// Its point is where the line meets the box.
    private static func arrow(_ corners: [CGPoint]) -> Path {
        Path { path in
            guard let end = corners.last, let before = corners.dropLast().last else { return }
            let way = CGVector(dx: end.x - before.x, dy: end.y - before.y)
            let length = hypot(way.dx, way.dy)
            guard 0 < length else { return }
            let back = CGVector(dx: way.dx / length * KitSpace.xs * 1.5, dy: way.dy / length * KitSpace.xs * 1.5)
            path.move(to: end)
            path.addLine(to: CGPoint(x: end.x - back.dx - back.dy / 1.5, y: end.y - back.dy + back.dx / 1.5))
            path.addLine(to: CGPoint(x: end.x - back.dx + back.dy / 1.5, y: end.y - back.dy - back.dx / 1.5))
            path.closeSubpath()
        }
    }
}
