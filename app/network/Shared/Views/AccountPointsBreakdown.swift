//
//  AccountPointsBreakdown.swift
//  URnetwork
//
//  The points headline of the Earnings screen: the total earned, the
//  providing / referral / reliability breakdown and the Seeker multiplier
//  row, then how and when SN payouts happen. Points are URnetwork's own
//  system and never depend on a wallet.
//

import SwiftUI

struct AccountPointsBreakdown: View {

    @EnvironmentObject var themeManager: ThemeManager

    var netPoints: Double
    var providingPoints: Double
    var referralPoints: Double
    var multiplierPoints: Double
    var reliabilityPoints: Double
    /// the points are shown only once loaded; a failed fetch is not 0 points
    var load: SectionLoad = .loaded
    var retry: () -> Void = {}
    /// how and when the provider is paid on the UR subnet, at the foot of
    /// the card whatever the points load did
    var payoutLine: SnPayoutLine? = nil
    var claim: () -> Void = {}
    var setColdkey: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            UrLabel(text: "Points earned")
            switch load {
            case .loaded:
                points
            case .loading:
                Spacer().frame(height: KitSpace.s)
                ProgressView()
            case .failed:
                Spacer().frame(height: KitSpace.s)
                SectionLoadFailedView(retry: retry)
            }

            if let payoutLine {
                Spacer().frame(height: KitSpace.m)
                Divider()
                Spacer().frame(height: KitSpace.m)
                SnPayoutLineView(line: payoutLine, claim: claim, setColdkey: setColdkey)
            }
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
    }

    @ViewBuilder
    private var points: some View {
        Text(verbatim: SnAlpha.formatPoints(netPoints))
            .font(themeManager.currentTheme.titleCondensedFont)
            .foregroundColor(themeManager.currentTheme.textColor)
            .padding(.bottom, -4)

        Spacer().frame(height: KitSpace.l)
        Divider()
        Spacer().frame(height: KitSpace.m)

        HStack {
            column("Providing", providingPoints)
            Spacer()
            column("Referral", referralPoints)
            Spacer()
            column("Reliability", reliabilityPoints)
        }

        if multiplierPoints > 0 {
            Spacer().frame(height: KitSpace.m)
            Divider()
            Spacer().frame(height: KitSpace.m)
            HStack(alignment: .center) {
                Image("2x")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 32, height: 32)
                Spacer().frame(width: KitSpace.l)
                VStack(alignment: .leading) {
                    Text("Seeker Token Verified!")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    Text("Doubles your points, free daily data and referral data.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                Spacer()
                Text(verbatim: "+\(SnAlpha.formatPoints(multiplierPoints))")
                    .font(themeManager.currentTheme.titleCondensedFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
            }
        }
    }

    private func column(_ label: LocalizedStringKey, _ points: Double) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            UrLabel(text: label)
            Text(verbatim: SnAlpha.formatPoints(points))
                .font(themeManager.currentTheme.titleCondensedFont)
                .foregroundColor(themeManager.currentTheme.textColor)
        }
    }
}

#Preview {
    let themeManager = ThemeManager.shared
    AccountPointsBreakdown(
        netPoints: 12_345.5,
        providingPoints: 9_000,
        referralPoints: 2_000,
        multiplierPoints: 345.5,
        reliabilityPoints: 1_000
    )
    .environmentObject(themeManager)
    .padding(KitSpace.l)
    .background(themeManager.currentTheme.backgroundColor)
}
