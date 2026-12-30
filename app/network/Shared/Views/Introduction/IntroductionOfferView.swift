//
//  IntroductionOfferView.swift
//  URnetwork
//
//  The last onboarding page, reached by everyone who is not in the holdout,
//  Skip included: the welcome offer, once, as an honest soft paywall. The
//  headline states the offer (25% off the first year), the line under it what
//  Pro adds, the card leads with the amount billed (no badge), the deadline
//  is a static date, the trial timeline says when the charge happens, one
//  primary button starts the trial, and the free plan is one tap away
//  underneath. No countdown, no second offer on decline.
//
//  Also presented on its own from an email's offer link (`standalone`), with
//  a close control instead of the onboarding chrome, and when the free plan's
//  data runs out (surface out_of_data, OutOfDataUpsell), under a line that
//  says so.
//

import SwiftUI
import URnetworkSdk

struct IntroductionOfferView: View {

    @EnvironmentObject var themeManager: ThemeManager

    /// The prices, with the offer when this build can redeem one. Without an
    /// offer (the App Store build's fallback, WelcomeOfferSurface.pageEnabled)
    /// the page is the plain yearly plan and shows no offer headline.
    let presentation: PlanPresentation
    /// Keeps the free plan and finishes the flow (the link, and Skip).
    let continueFree: () -> Void
    /// Goes back a page; nil when the view stands alone.
    var back: (() -> Void)? = nil
    /// Starts the trial with the offer.
    let startTrial: () -> Void
    /// Buys the year with the offer at once, without the trial.
    let payNow: () -> Void
    var isPurchasing: Bool = false
    var purchaseError: String? = nil
    /// Try again under the error, which starts the trial by card again: the
    /// error is a card the server refused (the direct download's Stripe
    /// purchase, SubscriptionStore.purchaseRetryPlan), and the remedy is a
    /// new payment form.
    var retryOffered: Bool = false
    /// That purchase was one without the trial, and so is Try again's.
    var retrySkipsTrial: Bool = false
    /// Presented from an email link rather than as an onboarding page.
    var standalone: Bool = false
    /// The surface named on the events.
    var surface: String = SdkOfferSurfaceFinalScreen
    /// The free plan's data ran out (OutOfDataUpsell): what happened and what
    /// Pro adds, above the offer.
    var outOfDataHeader: Bool = false
    var experimentId: String = ""
    var experimentVariant: String = ""
    /// The method row above the button (the direct-download build, crypto-pay
    /// CONTRACT §6.1); Card alone shows none.
    var methodRow: PaymentMethodRowState = .card
    /// A pick on the method row.
    var chooseMethod: (PaymentMethod) -> Void = { _ in }
    /// Pays for the offer's year with the selected coin (the welcome offer's
    /// plan, yearly_onboarding).
    var payWithCoin: (PaymentMethod) -> Void = { _ in }

    /// The button: the offer's call to action for Card, "Pay with {method}" for a coin.
    private var ctaTitle: String {
        #if DIRECT_DOWNLOAD
        if methodRow.selected.isCoin {
            return CryptoPayCopy.payButton(methodRow.selected)
        }
        #endif
        return presentation.ctaTitle(for: .yearly)
    }

    /// The offer card's lines: no renewal or trial line while a coin is the
    /// method (crypto-pay CONTRACT §6.1); the price stays the first year's.
    private var offerCardLines: [String] {
        #if DIRECT_DOWNLOAD
        if methodRow.selected.isCoin {
            return presentation.yearlyLines(oneTime: true)
        }
        #endif
        return presentation.yearlyLines
    }

    /// The offer card keeps its Card height on the direct-download build, so
    /// it does not jump when a coin hides lines.
    private var offerCardReservedLineCount: Int {
        #if DIRECT_DOWNLOAD
        return presentation.yearlyLines.count
        #else
        return 0
        #endif
    }

    /// Try again under a refused card's error: the button's Card path, by
    /// card whatever the method row shows, since the card is what was refused.
    private func retryTrialByCard() {
        if retrySkipsTrial {
            payNowByCard()
            return
        }
        #if DIRECT_DOWNLOAD
        ClientEvents.shared.offerCtaTapped(plan: SdkPlanYearly, store: PaymentMethod.card.eventStore)
        #else
        ClientEvents.shared.offerCtaTapped(plan: SdkPlanYearly)
        #endif
        startTrial()
    }

    private func payNowByCard() {
        #if DIRECT_DOWNLOAD
        ClientEvents.shared.offerCtaTapped(plan: SdkPlanYearly, store: PaymentMethod.card.eventStore)
        #endif
        payNow()
    }

    /// The line under the button: the offer's terms for Card, a coin's fine print.
    private var termsLine: String? {
        #if DIRECT_DOWNLOAD
        if methodRow.selected.isCoin {
            return CryptoPayCopy.finePrintYearly
        }
        #endif
        return presentation.termsLine(for: .yearly)
    }

    @State private var shownAt: Date? = nil
    #if os(macOS)
    @State private var isDeclined = false
    #endif

    private var elapsedMillis: Int64 {
        guard let shownAt else { return 0 }
        return max(0, Int64(Date().timeIntervalSince(shownAt) * 1000))
    }

    private func decline(_ control: String, then action: () -> Void) {
        #if os(macOS)
        // a second Escape while the sheet goes
        guard !isDeclined else { return }
        isDeclined = true
        #endif
        ClientEvents.shared.offerDeclined(control: control, elapsedMillis: elapsedMillis)
        action()
    }

    /// The trial timeline; empty when no trial may be promised (see planFreeTrialDays).
    private var timeline: [(label: String, text: String)] {
        #if DIRECT_DOWNLOAD
        // a coin buys the year once: no trial (crypto-pay CONTRACT §6.1)
        if methodRow.selected.isCoin {
            return []
        }
        #endif
        guard let days = presentation.trialDays else {
            return []
        }
        let firstYear = presentation.firstYearPrice?.display ?? presentation.yearly.display
        return [
            (String(localized: "Today"), String(localized: "Free trial starts")),
            (String(format: String(localized: "Day %lld"), max(days - 2, 1)), String(localized: "Reminder before the charge")),
            (String(format: String(localized: "Day %lld"), days), String(format: String(localized: "%@ for the year, cancel anytime before"), firstYear)),
        ]
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {

                    if standalone {
                        HStack {
                            Spacer()
                            Button(action: { decline(SdkOfferDeclineControlBack, then: continueFree) }) {
                                Image(systemName: "xmark")
                                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Close")
                        }
                    } else {
                        IntroductionTopBar(
                            step: IntroStep.offer.rawValue + 1,
                            onSkip: { decline(SdkOfferDeclineControlFreePlanLink, then: continueFree) },
                            onBack: back.map { back in { decline(SdkOfferDeclineControlBack, then: back) } }
                        )
                    }

                    Spacer().frame(height: KitSpace.l)

                    if outOfDataHeader {
                        OutOfDataFreeHeader()

                        Spacer().frame(height: KitSpace.xl)
                    }

                    if let offer = presentation.offer {
                        Text("Welcome offer")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(ThemePalette.proGoldLightTextColor)
                            .textCase(.uppercase)
                            .tracking(1.2)

                        Spacer().frame(height: KitSpace.s)

                        // the headline is the offer itself, so no sub-line repeats it
                        Text(PlanPresentation.percentOffHeadline(offer.percentOff))
                            .font(themeManager.currentTheme.secondaryTitleFont)
                    } else {
                        // no offer this build can redeem (none issued, or the
                        // App Store build without its offer code): the card
                        // below is the plain yearly plan at its full price, so
                        // no discount is promised above it
                        Text("Get Pro")
                            .font(themeManager.currentTheme.secondaryTitleFont)
                    }

                    // what Pro adds, as on every Get Pro sheet; the
                    // out-of-data header above already says it
                    if !outOfDataHeader {
                        Spacer().frame(height: KitSpace.s)

                        ProBenefitsText()
                    }

                    // room for the card's halo
                    Spacer().frame(height: KitSpace.xxl)

                    ProductOptionCard(
                        title: presentation.yearlyTitle,
                        lines: offerCardLines,
                        select: { ClientEvents.shared.offerCardTapped(plan: SdkPlanYearly) },
                        isSelected: true,
                        reservedLineCount: offerCardReservedLineCount,
                        bestValue: true,
                        deadline: presentation.availableUntilLine()
                    )

                    Spacer().frame(height: KitSpace.xl)

                    // the trial timeline: when the charge happens, and that it can be stopped before
                    VStack(alignment: .leading, spacing: KitSpace.m) {
                        ForEach(Array(timeline.enumerated()), id: \.offset) { index, row in
                            HStack(alignment: .top, spacing: KitSpace.m) {
                                Circle()
                                    .fill(index == 0 ? introProGold : ThemePalette.faintDecorationColor)
                                    .frame(width: 10, height: 10)
                                    .padding(.top, KitSpace.xs)
                                VStack(alignment: .leading, spacing: KitSpace.xs) {
                                    Text(row.label)
                                        .font(themeManager.currentTheme.secondaryBodyFont)
                                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                                    Text(row.text)
                                        .font(themeManager.currentTheme.bodyFont)
                                        .foregroundColor(themeManager.currentTheme.textColor)
                                }
                            }
                        }
                    }

                    if let purchaseError {
                        Spacer().frame(height: KitSpace.l)
                        Text(purchaseError)
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.dangerColor)

                        if retryOffered {
                            Spacer().frame(height: KitSpace.s)
                            Button(action: retryTrialByCard) {
                                Text("Try again")
                                    .font(themeManager.currentTheme.secondaryBodyFont)
                            }
                            .buttonStyle(.plain)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .underline()
                            .disabled(isPurchasing)
                        }
                    }

                    Spacer(minLength: KitSpace.xl)

                    #if DIRECT_DOWNLOAD
                    if methodRow.isShown {
                        PaymentMethodRowView(row: methodRow, choose: chooseMethod)

                        Spacer().frame(height: KitSpace.m)
                    }
                    #endif

                    UrButton(
                        text: LocalizedStringKey(ctaTitle),
                        action: {
                            #if DIRECT_DOWNLOAD
                            // the events name the method's store: stripe for
                            // Card, the coin's market otherwise
                            let method = methodRow.selected
                            ClientEvents.shared.offerCtaTapped(plan: SdkPlanYearly, store: method.eventStore)
                            if method.isCoin {
                                payWithCoin(method)
                                return
                            }
                            #else
                            ClientEvents.shared.offerCtaTapped(plan: SdkPlanYearly)
                            #endif
                            startTrial()
                        },
                        enabled: !isPurchasing,
                        isProcessing: isPurchasing,
                        accessibilityIdentifier: "acceptance.introduction.offer.start"
                    )

                    if let terms = termsLine {
                        Spacer().frame(height: KitSpace.s)
                        Text(terms)
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }

                    // one free trial per account and per card, or that this one was used
                    if !methodRow.selected.isCoin, let note = presentation.trialNote(for: .yearly) {
                        Spacer().frame(height: KitSpace.s)

                        Text(verbatim: note)
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    SkipTrialButtonView(
                        presentation: presentation,
                        presence: presentation.skipTrialButton.presence(.yearly, card: !methodRow.selected.isCoin),
                        enabled: !isPurchasing,
                        payNow: payNowByCard
                    )

                    // the terms of use and the privacy policy, linked on every
                    // surface that sells the subscription (as on the upgrade sheet)
                    Spacer().frame(height: KitSpace.s)
                    Text("By subscribing, you agree to URnetwork's [Terms and Services](https://ur.io/terms) and [Privacy Policy](https://ur.io/privacy)")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)

                    Spacer().frame(height: KitSpace.s)

                    // always visible: the free plan, one tap, no second offer
                    Button(action: { decline(SdkOfferDeclineControlFreePlanLink, then: continueFree) }) {
                        Text("Continue with the free plan")
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundStyle(themeManager.currentTheme.textMutedColor)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("acceptance.introduction.offer.free")
                }
                .padding(KitSpace.l)
                .tabletReadableColumn()
                .frame(minHeight: proxy.size.height)
            }
        }
        .navigationBarBackButtonHidden(true)
        // closing the page keeps the free plan, as its link does
        .onSheetClose {
            decline(SdkOfferDeclineControlSystemDismiss, then: continueFree)
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .onAppear {
            #if os(macOS)
            isDeclined = false
            #endif
            guard shownAt == nil else { return }
            shownAt = Date()
            // the onboarding's last page, or the same page an email's offer
            // link or the free data running out opens on its own
            // (OnboardingOfferSheet)
            ClientEvents.shared.paywallShown(
                entry: Self.paywallEntry(surface: surface),
                offer: presentation.offer != nil
            )
            let price = presentation.firstYearPrice ?? presentation.yearly
            ClientEvents.shared.offerScreenShown(
                surface: surface,
                experiment: experimentId,
                variant: experimentVariant,
                tier: presentation.tier.name,
                priceShown: NSDecimalNumber(decimal: price.amount).doubleValue,
                currency: presentation.yearly.currencyCode,
                expiresInSeconds: presentation.offer.map { Int64($0.expiresAt.timeIntervalSinceNow) } ?? 0
            )
        }
    }

    /// The paywall.shown entry point for the surface the page shows on.
    static func paywallEntry(surface: String) -> PaywallEntry {
        switch surface {
        case SdkOfferSurfaceEmailLink:
            return .emailLink
        case OutOfDataUpsell.offerSurface:
            return .outOfData
        default:
            return .onboardingOffer
        }
    }
}

#Preview {
    IntroductionOfferView(
        presentation: .resolve(
            tier: .standard,
            offer: PlanOffer(percentOff: 25, monthsFree: 3, expiresAt: Date().addingTimeInterval(5 * 86400), appleOfferCode: "ONBOARD25"),
            storeMonthly: nil,
            storeYearly: nil,
            trialDays: 14,
            equivalent: PlanEquivalent(monthlyEquivalent: 3.34, showEquivalent: true, savingPercent: 33)
        ),
        continueFree: {},
        back: {},
        startTrial: {},
        payNow: {}
    )
    .background(Color.urBlack)
    .environmentObject(ThemeManager.shared)
    .environmentObject(IntroConnectorState())
}
