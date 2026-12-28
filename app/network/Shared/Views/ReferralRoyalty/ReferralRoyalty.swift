//
//  ReferralRoyalty.swift
//  URnetwork
//
//  The referral king-frog gold system, matching the ur.io referral panel:
//  the crowned frog mascot, a pulsing gold aura, the gold code pill and gold
//  gradient buttons. Used only for the referral celebration moments, so gold
//  here always reads as "referral royalty" (distinct from the Pro gold ring).
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/**
 * The crowned frog, gently bobbing like on ur.io (translate + slight tilt).
 */
struct ReferralFrogView: View {

    var size: CGFloat = 108
    var bob: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bobbing = false

    var body: some View {
        Image("ReferralFrog")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .offset(y: bobbing ? -5 : 0)
            .rotationEffect(.degrees(bobbing ? 1 : -1))
            .onAppear {
                guard bob && !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) {
                    bobbing = true
                }
            }
    }
}

/**
 * Soft pulsing gold aura drawn behind its content.
 */
struct GoldAura<Content: View>: View {

    var size: CGFloat
    var pulseSeconds: Double = 5
    @ViewBuilder var content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.urReferralGold.opacity(pulsing ? 0.26 : 0.15),
                            Color.urReferralGold.opacity(0),
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: size / 2
                    )
                )
                .frame(width: size, height: size)
                .scaleEffect(pulsing ? 1.06 : 1.0)

            content
        }
        .frame(width: size, height: size)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: pulseSeconds / 2).repeatForever(autoreverses: true)) {
                pulsing = true
            }
        }
    }
}

/**
 * The referral code in a dark pill with a dashed gold border (the site's
 * code pill). Tapping copies the code.
 */
struct ReferralGoldCodePill: View {

    let code: String

    @State private var copied = false

    var body: some View {
        Button(action: {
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
        }) {
            HStack {
                Text(code)
                    .font(Theme.standard.kitCodeFont)
                    .foregroundColor(.urReferralGoldLight)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()

                if copied {
                    Text("Copied!")
                        .font(Theme.standard.kitDetailFont)
                        .foregroundColor(.urReferralGoldLight)
                } else {
                    Image(systemName: "document.on.document")
                        .foregroundColor(.urReferralGoldLight)
                }
            }
            .padding(.horizontal, KitSpace.l)
            .padding(.vertical, KitSpace.m)
            .background(Color.black.opacity(0.35))
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(
                        Color.urReferralGold.opacity(0.55),
                        style: StrokeStyle(lineWidth: 1, dash: [5, 5])
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

/**
 * Gold gradient capsule label for share buttons (the site's gold button).
 * Wrap it in a ShareLink / ReferralShareLink.
 */
struct GoldShareLabel: View {

    var body: some View {
        HStack {
            Spacer()

            Text("Share")
                .font(Theme.standard.kitBodyFont)
                .foregroundColor(.urReferralGoldInk)

            Image(systemName: "square.and.arrow.up")
                .font(Theme.standard.kitDetailFont)
                .foregroundColor(.urReferralGoldInk)

            Spacer()
        }
        .padding(.vertical, KitSpace.m)
        .background(
            LinearGradient(
                colors: [.urReferralGoldPale, .urReferralGold],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .clipShape(Capsule())
    }
}

/**
 * The "royal welcome" moment shown inside the referral sheets when a code is
 * accepted: frog in a gold aura plus confirmation copy.
 */
struct RoyalWelcomeContent: View {

    @EnvironmentObject var themeManager: ThemeManager

    /// the GiB/day the referred network gets, and the GiB/day its friend gets
    /// for the referral: the server's terms, through the sdk's referral
    /// snapshot
    let referredBonusGiBPerDay: Int
    let bonusGiBPerDay: Int

    var body: some View {
        VStack(alignment: .center) {

            GoldAura(size: 160, pulseSeconds: 3.4) {
                ReferralFrogView(size: 108)
            }

            Spacer().frame(height: KitSpace.s)

            Text("A royal welcome!")
                .font(themeManager.currentTheme.titleCondensedFont)
                .foregroundColor(ThemePalette.referralGoldTextColor)
                .multilineTextAlignment(.center)

            Spacer().frame(height: KitSpace.s)

            Text("Referral confirmed — you get +\(referredBonusGiBPerDay) GiB/day and your friend gets +\(bonusGiBPerDay) GiB/day of free data, for life.")
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

/**
 * Small gold confirmation chip shown in the signup forms once a referral
 * code has been applied.
 */
struct ReferralAppliedChip: View {

    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        HStack {
            ReferralFrogView(size: 24, bob: false)

            Spacer().frame(width: KitSpace.s)

            Text("Referral Bonus applied")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(ThemePalette.referralGoldTextColor)
        }
        .padding(.horizontal, KitSpace.m)
        .padding(.vertical, KitSpace.s)
        .background(Color.urReferralGold.opacity(0.12))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.urReferralGold.opacity(0.4), lineWidth: 1)
        )
    }
}

/**
 * One-time crowning celebration for the referrer: shown the first time a
 * friend joins with their code (later referrals get the gold snackbar).
 */
struct ReferralCelebrationOverlay: View {

    let joinedCount: Int
    let referralCode: String?
    let referralLinkViewModel: ReferralLinkViewModel
    let onDismiss: () -> Void

    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        ZStack {

            ThemePalette.inkColor
                .ignoresSafeArea()
                // absorb touches so taps cannot fall through to the screen
                // behind the overlay
                .onTapGesture {
                    #if os(macOS)
                    onDismiss()
                    #endif
                }

            ScrollView {
                VStack(alignment: .center) {

                    Spacer().frame(height: KitSpace.xxl)

                    GoldAura(size: 240, pulseSeconds: 3.4) {
                        ReferralFrogView(size: 144)
                    }

                    Spacer().frame(height: KitSpace.l)

                    Text("You're referral royalty!")
                        .font(themeManager.currentTheme.titleCondensedFont)
                        .foregroundColor(.urReferralGoldLight)
                        .multilineTextAlignment(.center)

                    Spacer().frame(height: KitSpace.l)

                    Text(
                        String.localizedStringWithFormat(
                            String(localized: "%1$lld friends just joined URnetwork with your code. Each one earns you +%2$lld GiB a day of free data — for life."),
                            joinedCount,
                            referralLinkViewModel.terms.bonusGiBPerDay
                        )
                    )
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)

                    Spacer().frame(height: KitSpace.xxl)

                    if let referralCode = referralCode, !referralCode.isEmpty {

                        ReferralGoldCodePill(code: referralCode)

                        Spacer().frame(height: KitSpace.l)

                        ReferralShareLink(referralLinkViewModel: referralLinkViewModel) {
                            GoldShareLabel()
                        }
                    }
                }
                .padding(KitSpace.xl)
                .frame(maxWidth: 400)
                #if os(macOS)
                // a click on the column stays in it
                .contentShape(Rectangle())
                .onTapGesture {}
                #endif
                .frame(maxWidth: .infinity)
            }
            #if os(macOS)
            // beside the column is outside: it closes, as the x and Escape do
            .contentShape(Rectangle())
            .onTapGesture {
                onDismiss()
            }
            #endif
            // the column keeps to one pane while a fold divides the window
            // (apple/DUO.md item 11); the backdrop still covers it all
            .overlayOffTheFold()

            VStack {
                HStack {
                    Spacer()
                    Button(action: { onDismiss() }) {
                        Image(systemName: "xmark")
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                    #if os(macOS)
                    .keyboardShortcut(.cancelAction)
                    #endif
                    .padding(KitSpace.l)
                }
                Spacer()
            }
        }
    }
}
