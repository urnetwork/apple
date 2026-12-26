//
//  ComputeBarView.swift
//  URnetwork
//
//  The compute balance bar, which stands under the transfer balance bar
//  wherever the app shows that one (UsageBar draws both). It is that bar once
//  more, in dollars, and the whole of it is one button to the compute
//  balance's page, where it was spent and what was added.
//

import SwiftUI

struct ComputeBarView: View {
    @ObservedObject var bar: ComputeBar

    /// the transfer bar's read failed, whose Retry stands over this one
    let transferOffersRetry: Bool
    let open: () -> Void

    var body: some View {
        ComputeBarDrawing(
            screen: bar.drawn,
            transferOffersRetry: transferOffersRetry,
            open: open,
            retry: bar.refresh
        )
    }
}

/// The bar of one screen, or nothing and no room where it isn't shown.
struct ComputeBarDrawing: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let screen: ComputeBarScreen
    var transferOffersRetry = false
    let open: () -> Void
    var retry: () -> Void = {}

    /// the size of the amount that comes
    private static let sampleNanoUsd: Int64 = 10_000_000_000

    var body: some View {
        if screen.isShown {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 0) {
                    BalanceBarLayout {
                        track
                        legend
                    }
                    Spacer().frame(height: KitSpace.l)
                    line
                }
                .frame(maxWidth: .infinity, minHeight: KitSpace.target, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: ComputeBarWords.label(screen)))
            .accessibilityValue(screen.isLoading ? Text("Loading...") : Text(verbatim: ""))
            .accessibilityIdentifier("acceptance.usageBar.compute")
            .help(Text(verbatim: ComputeBarWords.since(screen) ?? ""))
            // inside the condition, so that no bar leaves no gap
            .padding(.top, KitSpace.s)

            if screen.offersRetry(transferOffersRetry: transferOffersRetry) {
                SectionLoadFailedView(retry: retry)
            }
        }
    }

    // what is available is the track itself, so an empty bar is one too
    private var track: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                part(screen.usedPoints, ThemePalette.computeUsedColor, of: proxy.size.width)
                part(screen.setAsidePoints, ThemePalette.computeSetAsideColor, of: proxy.size.width)
                Spacer(minLength: 0)
            }
        }
        .background(ThemePalette.faintDecorationColor)
        .clipShape(RoundedRectangle(cornerRadius: UsageBar.cornerRadius))
    }

    private func part(_ points: Int64, _ color: Color, of width: CGFloat) -> some View {
        Rectangle()
            .fill(color)
            .frame(width: width * CGFloat(points) / CGFloat(ComputeBarScreen.allPoints))
    }

    /// In one line, or where the names don't fit it, each on its own.
    private var legend: some View {
        ViewThatFits(in: .horizontal) {
            ZStack(alignment: .leading) {
                // the '?' of the transfer bar's legend, which can be higher
                // than the names: the two bars are of one height
                Image(systemName: "questionmark.circle")
                    .imageScale(.small)
                    .hidden()
                HStack(spacing: KitSpace.m) {
                    names
                }
            }
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                names
            }
        }
    }

    @ViewBuilder
    private var names: some View {
        BalanceBarName(name: String(localized: "Used"), color: ThemePalette.computeUsedColor)
        BalanceBarName(name: sidecarText("compute_reserved"), color: ThemePalette.computeSetAsideColor)
        BalanceBarName(name: String(localized: "Available"), color: ThemePalette.faintDecorationColor)
    }

    private var line: some View {
        let amount = ComputeBarWords.amount(screen)
        return KitSplitLayout(gap: KitSpace.s) {
            Text(verbatim: ComputeBarWords.name)
                .foregroundStyle(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: KitSpace.s) {
                // an amount's room is there before the amount, and the spinner
                // over it, so nothing moves when it comes
                Text(verbatim: amount ?? KitMoney.text(nanoUsd: Self.sampleNanoUsd, form: .balance))
                    .foregroundStyle(amountColor)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .opacity(amount == nil ? 0 : 1)
                    .overlay(alignment: .trailing) {
                        if screen.isLoading {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                Image(systemName: "chevron.forward")
                    .font(themeManager.currentTheme.kitCaptionFont)
                    .foregroundStyle(themeManager.currentTheme.textMutedColor)
            }
        }
        .font(themeManager.currentTheme.secondaryBodyFont)
    }

    private var amountColor: Color {
        screen.availableNanoUsd < 0 ? KitTone.danger.textColor : themeManager.currentTheme.textMutedColor
    }
}

/// A balance bar over its legend, in the height the two share: the legend
/// takes its lines and the bar the rest. Text too large for that makes the two
/// higher, and never the bar nothing.
struct BalanceBarLayout: Layout {
    static let height: CGFloat = 32
    static let gap: CGFloat = 8
    static let leastBar: CGFloat = 6

    static func height(legend: CGFloat) -> CGFloat {
        max(height, legend + gap + leastBar)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let legend = subviews[1].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? legend.width
        return CGSize(width: width, height: Self.height(legend: legend.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let whole = ProposedViewSize(width: bounds.width, height: nil)
        let legend = subviews[1].sizeThatFits(whole).height
        subviews[0].place(
            at: bounds.origin,
            proposal: ProposedViewSize(width: bounds.width, height: max(0, bounds.height - Self.gap - legend))
        )
        subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.maxY - legend), proposal: whole)
    }
}

/// One part of a bar in its legend: its dot and its name.
struct BalanceBarName: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let name: String
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(verbatim: name)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundStyle(themeManager.currentTheme.textMutedColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

#if DEBUG
#Preview {
    VStack(spacing: KitSpace.xl) {
        ComputeBarDrawing(screen: ComputeBarScreen(), open: {})
        ComputeBarDrawing(
            screen: ComputeBarScreen(
                version: 1, shown: KitShown(body: .content), sinceDay: "2026-12-14", usedNanoUsd: 3_100_000_000,
                setAsideNanoUsd: 4_320_000_000, availableNanoUsd: 12_400_000_000, usedPoints: 1564,
                setAsidePoints: 2180, availablePoints: 6256
            ),
            open: {}
        )
        ComputeBarDrawing(
            screen: ComputeBarScreen(
                version: 1, shown: KitShown(body: .content), usedNanoUsd: 9_000_000_000,
                availableNanoUsd: -1_200_000_000, usedPoints: 10_000
            ),
            open: {}
        )
        ComputeBarDrawing(screen: ComputeBarScreen(version: 1, shown: KitShown(body: .empty)), open: {})
        ComputeBarDrawing(
            screen: ComputeBarScreen(version: 1, shown: KitShown(body: .failed, canRetry: true)), open: {}
        )
    }
    .padding()
    .background(ThemeManager.shared.currentTheme.backgroundColor)
    .environmentObject(ThemeManager.shared)
}
#endif
