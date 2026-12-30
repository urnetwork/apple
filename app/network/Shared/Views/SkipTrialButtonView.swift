//
//  SkipTrialButtonView.swift
//  URnetwork
//
//  "Skip the trial and pay now" with today's charge under it (SkipTrialButton),
//  outlined: the page keeps its one filled button. While the button isn't there its
//  room stays empty, so nothing on the page moves.
//

import SwiftUI

struct SkipTrialButtonView: View {

    @EnvironmentObject var themeManager: ThemeManager

    let presentation: PlanPresentation
    let presence: SkipTrialButton.Presence
    var enabled: Bool = true
    /// Buys the yearly plan at once.
    let payNow: () -> Void

    var body: some View {
        if presence != .none {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                UrButton(
                    text: "Skip the trial and pay now",
                    action: payNow,
                    style: .secondary,
                    enabled: enabled && presence == .shown,
                    accessibilityIdentifier: "acceptance.plans.skipTrial"
                )

                Text(verbatim: presentation.billedTodayLine)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, KitSpace.l)
            // the room alone is seen, reached and read aloud by nobody
            .opacity(presence == .shown ? 1 : 0)
            .allowsHitTesting(presence == .shown)
            .accessibilityHidden(presence != .shown)
        }
    }
}
