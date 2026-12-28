//
//  ReferralGoldPanel.swift
//  URnetwork
//
//  The ur.io referral panel (react/src/components/ReferralPanel.jsx, its
//  narrow layout) in SwiftUI: a gold-washed rounded surface with a pulsing
//  aura, the bobbing king frog, kicker / heading / detail copy, the dashed
//  code pill with its gold copy button, a gold share button and a status
//  line. Under the share button sits the progress bar toward the code's cap
//  with "joined / cap" beneath it, then the status line. Once the network has
//  a referral the panel is crowned: royal heading, brighter border, faster
//  pulse and the crown line. Shown on the onboarding referral page and on
//  Account › Referrals, in the same order as the Android panel.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The code slot, the progress bar and the friends line draw the sdk's load
/// state of the code and its counts (`load`): the code and the figures once
/// read, a spinner while the read is out, an error with a retry once it
/// failed (a spinner there would never end). A count that was not read is
/// never drawn as 0.
struct ReferralGoldPanel: View {

    let referralCode: String
    let totalReferrals: Int
    /// the GiB/day the referrals earn, the sdk's
    let earnedGiBPerDay: Int
    let terms: ReferralTerms
    let load: SectionLoad
    var onRetry: (() -> Void)? = nil

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var crowned: Bool { totalReferrals > 0 }

    var body: some View {
        VStack(alignment: .center, spacing: 0) {

            ReferralFrogView(size: 108)

            Spacer().frame(height: KitSpace.l)

            Text("Referrals")
                .textCase(.uppercase)
                .font(Theme.standard.kitCaptionFont)
                .kerning(1.5)
                .foregroundColor(.urReferralGold)

            Spacer().frame(height: KitSpace.s)

            Group {
                if crowned {
                    Text("You're referral royalty!")
                } else {
                    Text("Refer a friend and you both get free data")
                }
            }
            .font(themeManager.currentTheme.toolbarTitleFont)
            .foregroundColor(.white)
            .multilineTextAlignment(.center)

            Spacer().frame(height: KitSpace.s)

            Text("Every verified referral gives each of you \(terms.bonusGiBPerDay) GiB/day for free, for life.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(ThemePalette.lightBlueOnDarkColor.opacity(0.85))
                .multilineTextAlignment(.center)

            Spacer().frame(height: KitSpace.l)

            switch load {
            case .loaded:

                Text("Your referral code")
                    .textCase(.uppercase)
                    .font(Theme.standard.kitCaptionFont)
                    .kerning(1)
                    .foregroundColor(ThemePalette.lightBlueOnDarkColor.opacity(0.6))

                Spacer().frame(height: KitSpace.s)

                ReferralGoldCodeCopyPill(code: referralCode)

                Spacer().frame(height: KitSpace.m)

                ShareLink(
                    item: ReferralShare.text(code: referralCode, networkSpace: deviceManager.networkSpace),
                    subject: Text("URnetwork Referral Code")
                ) {
                    GoldShareLabel()
                }
                .buttonStyle(.plain)
            case .loading:
                ProgressView()
                    .tint(.urReferralGoldLight)
            case .failed:
                Text("Your referral code could not be loaded.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(ThemePalette.lightBlueOnDarkColor.opacity(0.85))
                    .multilineTextAlignment(.center)

                if let onRetry {
                    Spacer().frame(height: KitSpace.s)

                    Button("Retry", action: onRetry)
                        .buttonStyle(.plain)
                        .font(Theme.standard.kitDetailFont)
                        .foregroundColor(.urReferralGoldLight)
                }
            }

            if load == .loaded {
                Spacer().frame(height: KitSpace.l)

                ReferralProgressBar(count: totalReferrals, maxReferrals: terms.maxReferrals)

                Spacer().frame(height: KitSpace.m)

                if crowned {
                    HStack(spacing: KitSpace.s) {
                        Text("👑")
                            .font(.system(size: 18))
                        Text(
                            String.localizedStringWithFormat(
                                String(localized: "%1$lld friends have joined — you're earning +%2$lld GiB/day, for life."),
                                totalReferrals,
                                earnedGiBPerDay
                            )
                        )
                        .font(Theme.standard.kitDetailFont)
                        .foregroundColor(.urReferralGoldLight)
                    }
                    .multilineTextAlignment(.center)
                } else {
                    Text("No friends yet. Share your code and watch the crown appear. 👑")
                        .font(Theme.standard.kitDetailFont)
                        .foregroundColor(ThemePalette.lightBlueOnDarkColor.opacity(0.7))
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(.horizontal, KitSpace.xl)
        .padding(.vertical, KitSpace.xl)
        .frame(maxWidth: .infinity)
        .background(ReferralGoldPanelBackground(crowned: crowned))
    }
}

/// The panel's ground: the site's gold wash, the pulsing aura and the gold border.
private struct ReferralGoldPanelBackground: View {

    let crowned: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: KitRadius.group)
        ZStack {
            shape.fill(ThemePalette.inkColor)
            shape.fill(Color.urReferralGold.opacity(0.04))
            shape.fill(
                RadialGradient(
                    colors: [Color.urReferralGold.opacity(0.16), Color.urReferralGold.opacity(0)],
                    center: UnitPoint(x: 0.12, y: 0),
                    startRadius: 0,
                    endRadius: 520
                )
            )
            // the site's aura: opacity .55 -> .9 and scale 1 -> 1.06 over 5s (3.4s crowned)
            TimelineView(.animation(paused: reduceMotion)) { timeline in
                let period = crowned ? 3.4 : 5.0
                let t = timeline.date.timeIntervalSinceReferenceDate
                let pulse = reduceMotion ? 0.5 : 0.5 + 0.5 * sin(t / period * 2 * .pi)
                shape.fill(
                    RadialGradient(
                        colors: [
                            Color.urReferralGold.opacity(0.22 * (0.55 + 0.35 * pulse)),
                            Color.urReferralGold.opacity(0),
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: 360 * (1 + 0.06 * pulse)
                    )
                )
            }
            shape.strokeBorder(Color.urReferralGold.opacity(crowned ? 0.75 : 0.4), lineWidth: 1)
        }
        .shadow(color: Color.urReferralGold.opacity(0.35), radius: 24, y: 8)
    }
}

/**
 * The site's code pill: the code in a dark dashed-gold pill with the gold
 * gradient Copy button inside it. Tapping either copies; the button turns
 * green and reads "Copied!" for a moment.
 */
struct ReferralGoldCodeCopyPill: View {

    let code: String

    @State private var copied = false

    var body: some View {
        Button(action: copy) {
            HStack(spacing: KitSpace.s) {
                Text(code)
                    .font(Theme.standard.kitCodeFont)
                    .foregroundColor(.urReferralGoldLight)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 0)

                HStack(spacing: KitSpace.s) {
                    Image(systemName: copied ? "checkmark" : "document.on.document")
                        .font(Theme.standard.kitCaptionFont)
                    if copied {
                        Text("Copied!")
                    } else {
                        Text("Copy")
                    }
                }
                .font(Theme.standard.kitDetailFont)
                .foregroundColor(copied ? Color(red: 0.03, green: 0.14, blue: 0.06) : .urReferralGoldInk)
                .padding(.horizontal, KitSpace.l)
                .padding(.vertical, KitSpace.s)
                .background(
                    LinearGradient(
                        colors: copied
                            ? [Color(red: 0.72, green: 0.97, blue: 0.78), ThemePalette.greenOnDarkColor]
                            : [.urReferralGoldPale, .urReferralGold],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: Capsule()
                )
            }
            .padding(.leading, KitSpace.l)
            .padding(.trailing, KitSpace.s)
            .padding(.vertical, KitSpace.s)
            .background(Color.black.opacity(0.35), in: Capsule())
            .overlay(
                Capsule().strokeBorder(
                    Color.urReferralGold.opacity(0.55),
                    style: StrokeStyle(lineWidth: 1, dash: [5, 5])
                )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func copy() {
        #if canImport(UIKit)
        UIPasteboard.general.string = code
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        #endif
        copied = true
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            copied = false
        }
    }
}

/**
 * Referrals toward the code's cap (the referral terms, never a literal): a
 * thin gold track that fills per friend, with "joined / cap" under it, and
 * the used-up line once the cap is reached. Sits under the share button and
 * above the crown line, the same place the Android panel puts it.
 */
struct ReferralProgressBar: View {

    let count: Int
    let maxReferrals: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var cap: Int { max(1, maxReferrals) }
    private var joined: Int { min(max(0, count), cap) }
    private var capped: Bool { cap <= joined }
    private var fraction: CGFloat { CGFloat(joined) / CGFloat(cap) }

    var body: some View {
        VStack(spacing: KitSpace.s) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.urReferralGold.opacity(0.18))
                    if fraction > 0 {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [.urReferralGold, .urReferralGoldLight],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: proxy.size.width * fraction)
                    }
                }
            }
            .frame(height: 6)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: fraction)

            Group {
                if capped {
                    Text("This code has been used up")
                        .foregroundColor(.urReferralGoldLight)
                } else {
                    Text(verbatim: "\(joined) / \(cap)")
                        .foregroundColor(ThemePalette.lightBlueOnDarkColor.opacity(0.7))
                }
            }
            .font(Theme.standard.kitCaptionFont)
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    let previewTerms = ReferralTerms(maxReferrals: 20, bonusGiBPerDay: 3, referredBonusGiBPerDay: 3)
    ScrollView {
        VStack(spacing: KitSpace.xl) {
            ReferralGoldPanel(referralCode: "TZ1TJX", totalReferrals: 0, earnedGiBPerDay: 0, terms: previewTerms, load: .loaded)
            ReferralGoldPanel(referralCode: "TZ1TJX", totalReferrals: 4, earnedGiBPerDay: 12, terms: previewTerms, load: .loaded)
        }
        .padding(KitSpace.l)
    }
    .background(Color.urBlack)
    .environmentObject(ThemeManager.shared)
    .environmentObject(DeviceManager())
}
