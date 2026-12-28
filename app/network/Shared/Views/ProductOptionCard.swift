//
//  ProductOptionCard.swift
//  URnetwork
//

import SwiftUI

/// One plan card: the radio dot, the price line and the lines under it, centered
/// vertically next to the dot; the recommended plan wears the gold dress. No card
/// carries a badge: the yearly card's "Save 33%" pill, and its "Best value"
/// fallback, were removed (owner).
struct ProductOptionCard: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    /// The price line ("$39.99/year", "$29.99 for your first year").
    let title: String
    /// The lines under the price: the per-month equivalent, the renewal price, the trial.
    var lines: [String] = []
    let select: () -> Void
    let isSelected: Bool
    /// A card with fewer lines reserves the height of the other card's, so the two
    /// plan cards are equal height at any text size, with the visible lines centered
    /// in that space, level with the radio dot.
    var reservedLineCount: Int = 0
    /// The recommended plan: the Pro-gold dress.
    var bestValue: Bool = false
    /// The line under the trial line on the offer card: the static deadline.
    var deadline: String? = nil
    /// False greys the card out and ignores taps (the direct-download build's
    /// monthly plan while a coin is the payment method: "Monthly is card only").
    var isEnabled: Bool = true

    private var accent: Color {
        bestValue ? ThemePalette.proGoldTextColor : .accent
    }

    private var priceFont: Font {
        Theme.standard.toolbarTitleFont
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(bestValue ? ThemePalette.proGoldLightTextColor : themeManager.currentTheme.textMutedColor)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(title)
                .font(priceFont)
            ForEach(lines, id: \.self) { text in
                line(text)
            }
            if let deadline {
                Text(deadline)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .padding(.top, KitSpace.xs)
            }
        }
    }

    var body: some View {

        ZStack {

            VStack(alignment: .leading) {

                HStack {

                    // selected indicator
                    Circle()
                        .fill(isSelected ? accent : Color.clear)
                        .frame(width: 12, height: 12)
                        .overlay(
                            Circle()
                                .stroke(isSelected ? accent : themeManager.currentTheme.textMutedColor, lineWidth: 2)
                        )

                    Spacer().frame(width: KitSpace.l)

                    if reservedLineCount > lines.count {
                        // the other card's lines, invisible, size this card; the
                        // visible lines sit in the middle of that space
                        ZStack(alignment: .leading) {
                            VStack(alignment: .leading, spacing: KitSpace.xs) {
                                Text(title)
                                    .font(priceFont)
                                ForEach(0..<reservedLineCount, id: \.self) { _ in
                                    line(" ")
                                }
                            }
                            .hidden()
                            .accessibilityHidden(true)
                            content
                        }
                    } else {
                        content
                    }

                    Spacer()

                }

            }
            .frame(maxWidth: .infinity)
            // taller than wide: the plan lines get room to breathe
            .padding(.horizontal, KitSpace.l)
            .padding(.vertical, KitSpace.xl)
            .background(
                Group {
                    if bestValue {
                        Color.clear
                    } else {
                        RoundedRectangle(cornerRadius: KitRadius.small)
                            .stroke(isSelected ? .accent : themeManager.currentTheme.borderEmphasisColor, lineWidth: 2)
                    }
                }
            )
            .modifier(OptionalGoldDress(enabled: bestValue, selected: isSelected))
            .animation(.easeInOut, value: isSelected)
            
        }
        .opacity(isEnabled ? 1 : 0.4)
        .contentShape(Rectangle())
        .onTapGesture {
            if isEnabled {
                select()
            }
        }
        .disabled(!isEnabled)
    }
}

/// The gold dress when the card is the recommended plan, nothing otherwise. When that plan is
/// the selected one the dress blends in the purple selection language, so the pick reads as
/// selected and not only through the radio dot.
private struct OptionalGoldDress: ViewModifier {
    let enabled: Bool
    let selected: Bool
    func body(content: Content) -> some View {
        if enabled {
            // no clip here: the halo spills past the card on purpose
            content.goldPlanDress(selected: selected, blendSelection: selected)
        } else {
            content.cornerRadius(KitRadius.small)
        }
    }
}

#Preview {
    VStack(spacing: KitSpace.xxl) {
        ProductOptionCard(
            title: "$39.99/year",
            lines: ["≈ $3.34/month · billed once a year", "Includes 14 day free trial"],
            select: {},
            isSelected: true,
            bestValue: true
        )
        ProductOptionCard(title: "$4.99/month", lines: ["Billed monthly · cancel anytime"], select: {}, isSelected: false, reservedLineCount: 2)
    }
    .padding(KitSpace.xl)
    .background(Color.urBlack)
    .environmentObject(ThemeManager.shared)
}
