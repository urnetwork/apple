//
//  BalanceBarView.swift
//  URnetwork
//
//  The dashboard widget's transfer balance bar. Compiled into the app and
//  the widget extension: the app's Account > Widgets screen draws the
//  widget preview with this very view.
//

import SwiftUI

/// The three-segment transfer balance bar, as the app's UsageBar draws it:
/// used, pending, available out of the daily start balance. Segments are
/// clamped to a minimum width so a small one still shows.
struct BalanceBarView: View {

    let balance: WidgetBalanceSnapshot?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("Balance")
                    .font(WidgetTheme.caption)
                    .foregroundStyle(WidgetTheme.textMuted)
                Spacer()
                Text(summary)
                    .font(WidgetTheme.label)
                    .foregroundStyle(WidgetTheme.text)
                    .lineLimit(1)
            }
            BalanceBar(balance: balance)
        }
    }

    private var summary: String {
        guard let balance else {
            return "—"
        }
        let available = formatBalanceBytes(Int(clamping: balance.balanceByteCount))
        let start = formatBalanceBytes(Int(clamping: balance.startBalanceByteCount))
        return "\(available) / \(start)"
    }
}

/// The compute balance under the transfer balance, as the app's ComputeBarView
/// draws it: the same bar in dollars, after the storage that the plan includes,
/// with what is available. A widget draws it in a link to the compute balance's
/// page.
struct WidgetComputeBarView: View {

    let compute: WidgetComputeSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: compute.name)
                    .font(WidgetTheme.caption)
                    .foregroundStyle(WidgetTheme.textMuted)
                Spacer()
                Text(verbatim: compute.amount)
                    .font(WidgetTheme.label)
                    .foregroundStyle(compute.isBelowZero ? WidgetTheme.belowZero : WidgetTheme.text)
            }
            .lineLimit(1)
            WidgetComputeBar(compute: compute)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: compute.label))
    }
}

/// The compute bar alone, as BalanceBar is the transfer bar's.
struct WidgetComputeBar: View {

    let compute: WidgetComputeSnapshot
    var height: CGFloat = 8

    private static let gap: CGFloat = 2

    var body: some View {
        let parts = compute.parts
        GeometryReader { geometry in
            HStack(spacing: Self.gap) {
                if parts.isEmpty {
                    WidgetTheme.balanceAvailable.opacity(0.5)
                }
                ForEach(parts) { part in
                    Rectangle()
                        .fill(color(part.id))
                        .frame(width: width(part, of: parts, in: geometry.size.width))
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: height)
    }

    private func width(
        _ part: WidgetComputeSnapshot.Part, of parts: [WidgetComputeSnapshot.Part], in width: CGFloat
    ) -> CGFloat {
        let usable = max(0, width - CGFloat(parts.count - 1) * Self.gap)
        return usable * CGFloat(part.points) / CGFloat(WidgetComputeSnapshot.allPoints)
    }

    private func color(_ kind: WidgetComputeSnapshot.Part.Kind) -> Color {
        switch kind {
        case .storage: return WidgetTheme.computeStorage
        case .storageLeft: return WidgetTheme.computeStorageLeft
        case .used: return WidgetTheme.computeUsed
        case .setAside: return WidgetTheme.computeSetAside
        case .available: return WidgetTheme.balanceAvailable
        }
    }
}

/// The bar alone, which the overview widget's balance tile draws under its
/// own figure.
struct BalanceBar: View {

    let balance: WidgetBalanceSnapshot?
    var height: CGFloat = 8

    private static let minimumFraction = 0.015

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 2) {
                ForEach(segments(width: geometry.size.width), id: \.id) { segment in
                    Rectangle()
                        .fill(segment.color)
                        .frame(width: segment.width)
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: height)
    }

    private struct Segment {
        let id: Int
        let color: Color
        let width: CGFloat
    }

    private func segments(width: CGFloat) -> [Segment] {
        guard let balance, 0 < balance.startBalanceByteCount else {
            return [Segment(id: 0, color: WidgetTheme.balanceAvailable.opacity(0.5), width: width)]
        }
        let total = Double(balance.startBalanceByteCount)
        let raw: [(Color, Double)] = [
            (WidgetTheme.balanceUsed, Double(balance.usedByteCount) / total),
            (WidgetTheme.balancePending, Double(balance.openTransferByteCount) / total),
            (WidgetTheme.balanceAvailable, Double(balance.balanceByteCount) / total),
        ]
        // clamp non-zero segments up to the minimum, then renormalize
        var fractions = raw.map { $0.1 <= 0 ? 0 : max($0.1, Self.minimumFraction) }
        let sum = fractions.reduce(0, +)
        if 0 < sum {
            fractions = fractions.map { $0 / sum }
        }
        let gaps = CGFloat(max(0, fractions.filter { 0 < $0 }.count - 1)) * 2
        let usable = max(0, width - gaps)
        return raw.enumerated().compactMap { index, item in
            let fraction = fractions[index]
            guard 0 < fraction else { return nil }
            return Segment(id: index, color: item.0, width: usable * CGFloat(fraction))
        }
    }
}
