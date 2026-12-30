//
//  IntroductionView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 9/25/25.
//

import SwiftUI
// StoreKit is not linked in the direct-download build (Stripe billing; see BillingDistribution)
#if !DIRECT_DOWNLOAD
import StoreKit
#endif
import URnetworkSdk

enum IntroductionRoute: Hashable {
    case usage
    case participate
    case refer
    case quickConnect
    /// The welcome offer, the last page everyone reaches (Skip lands here too).
    case offer
}

struct IntroductionRouteState: Equatable {
    var path: [IntroductionRoute] = []

    mutating func advance(to route: IntroductionRoute) {
        let expectedRoute: IntroductionRoute?
        switch path.last {
        case nil:
            expectedRoute = .usage
        case .usage:
            expectedRoute = .participate
        case .participate:
            expectedRoute = .refer
        case .refer:
            expectedRoute = .quickConnect
        case .quickConnect:
            expectedRoute = .offer
        case .offer:
            expectedRoute = nil
        }

        guard route == expectedRoute else { return }
        path.append(route)
    }

    /// Skip from any earlier page lands on the offer page, once: the offer
    /// page's own controls leave the flow, so a second skip is impossible.
    mutating func skipToOffer() {
        guard path.last != .offer else { return }
        path.append(.offer)
    }

    var isOnOffer: Bool {
        path.last == .offer
    }

    mutating func back() {
        _ = path.popLast()
    }
}


struct IntroductionView: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var subscriptionManager: AppStoreSubscriptionManager
    @EnvironmentObject var stripeSubscriptionStore: StripeSubscriptionStore
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    @EnvironmentObject var connectViewModel: ConnectViewModel
    /// The Pro celebration: launched once when the server confirms the onboarding purchase.
    @EnvironmentObject var proCelebration: ProCelebrationState
    @State private var celebratedPurchase: Bool = false
    /// The compute balance's page, over the step whose bar was tapped.
    @State private var isPresentedComputeBalance = false
    #if DIRECT_DOWNLOAD
    /// The direct-download build's crypto invoice (the method row's coins).
    @EnvironmentObject var cryptoInvoiceStore: CryptoInvoiceStore
    #endif

    /// Who sells Pro in this build: StoreKit on the App Store, Stripe on the
    /// direct download (see BillingDistribution). The plans, the purchase and
    /// the per-attempt state all come from it.
    private var subscriptionStore: any SubscriptionStore {
        makeSubscriptionStore(for: .current, appStore: subscriptionManager, stripe: stripeSubscriptionStore, connection: connectViewModel)
    }

    private func celebrateIfConfirmed() {
        if succeeded && purchaseConfirmed && !celebratedPurchase {
            celebratedPurchase = true
            proCelebration.launch()
        }
    }

    /// Pro says the purchase arrived, unless the account had it before.
    private var purchaseConfirmed: Bool {
        subscriptionStore.purchaseConfirmed(isPro: deviceManager.isPro)
    }

    /// The store's purchase, or (the direct-download build) a crypto invoice, went through.
    private var succeeded: Bool {
        #if DIRECT_DOWNLOAD
        return subscriptionStore.purchaseSuccess || cryptoInvoiceStore.purchaseSucceeded
        #else
        return subscriptionStore.purchaseSuccess
        #endif
    }

    /// The success view's line while the server confirms.
    private var confirmingMessage: String? {
        #if DIRECT_DOWNLOAD
        if !subscriptionStore.purchaseSuccess && cryptoInvoiceStore.purchaseSucceeded {
            return CryptoPayCopy.confirmingMessage
        }
        #endif
        return subscriptionStore.purchaseConfirmingMessage
    }

    /// A paid crypto invoice's refund code, which the success view shows
    /// again (the direct-download build); "" for every other success.
    private var successRefundCode: String {
        #if DIRECT_DOWNLOAD
        return cryptoInvoiceStore.successRefundCode
        #else
        return ""
        #endif
    }

    /// The crypto invoice shows over the flow (the direct-download build).
    private var showsCryptoInvoice: Bool {
        #if DIRECT_DOWNLOAD
        return cryptoInvoiceStore.isPresented
        #else
        return false
        #endif
    }

    /// The method row (the direct-download build): Card, and the coins the
    /// server lists for the plan a coin buys here.
    private var methodRow: PaymentMethodRowState {
        #if DIRECT_DOWNLOAD
        return cryptoInvoiceStore.methodRow(
            tabs: subscriptionBalanceViewModel.cryptoPaymentTabs(offerActive: presentation.offer != nil)
        )
        #else
        return .card
        #endif
    }

    /// The failed attempt's words: the store's, else a refused crypto start's.
    private var failureMessage: String? {
        #if DIRECT_DOWNLOAD
        return subscriptionStore.purchaseError ?? cryptoInvoiceStore.refusal.map(CheckoutRefusal.refusal)
        #else
        return subscriptionStore.purchaseError
        #endif
    }

    private func chooseMethod(_ method: PaymentMethod) {
        #if DIRECT_DOWNLOAD
        cryptoInvoiceStore.choose(method)
        #endif
    }

    #if DIRECT_DOWNLOAD
    /// Pays with a coin: the invoice over the flow, never the store, and the
    /// VPN stays up (the wallet pays outside the app). The welcome offer's
    /// year while the offer shows; `offerCtaRecorded` when the offer page
    /// already recorded the tap.
    private func payWithCoin(_ method: PaymentMethod, offerCtaRecorded: Bool) {
        if purchaseEntry != .checkout {
            openGuestConversion()
            return
        }
        let offerActive = presentation.offer != nil
        if offerActive && !offerCtaRecorded {
            ClientEvents.shared.offerCtaTapped(plan: SdkPlanYearly, store: method.eventStore)
        }
        cryptoInvoiceStore.startInvoice(
            method,
            plan: PaymentMethodRules.coinPlan(offerActive: offerActive),
            storefrontCountry: subscriptionBalanceViewModel.storefrontCountry
        )
    }
    #endif
    
    let close: () -> Void
    let totalReferrals: Int
    let referralCode: String
    let meanReliabilityWeight: Double
    let api: UrApiServiceProtocol
    let referralTerms: ReferralTerms
    // the sdk's load state of the code and its counts, and the GiB/day the
    // referrals earn
    let referralLoad: SectionLoad
    let referralEarnedGiBPerDay: Int
    let retryReferralCode: (() -> Void)?
    
    init(
        close: @escaping () -> Void,
        totalReferrals: Int,
        referralCode: String,
        meanReliabilityWeight: Double,
        api: UrApiServiceProtocol,
        referralTerms: ReferralTerms,
        referralLoad: SectionLoad,
        referralEarnedGiBPerDay: Int,
        retryReferralCode: (() -> Void)? = nil
    ) {
        self.close = close
        self.totalReferrals = totalReferrals
        self.referralCode = referralCode
        self.meanReliabilityWeight = meanReliabilityWeight
        self.api = api
        self.referralTerms = referralTerms
        self.referralLoad = referralLoad
        self.referralEarnedGiBPerDay = referralEarnedGiBPerDay
        self.retryReferralCode = retryReferralCode
    }
    
    /// A purchase through the build's store (the welcome offer on the yearly
    /// plan, or a plain plan), then the usual confirmation poll: the server
    /// only believes the store's webhook. Errors render inline through the
    /// store's purchaseError.
    private func start(_ purchase: OnboardingPurchase) {
        if purchaseEntry != .checkout {
            openGuestConversion()
            return
        }
        let subscriptionStore = self.subscriptionStore
        Task {
            switch purchase {
            case .redeemOffer(let offer):
                await subscriptionStore.redeemOffer(offer, onSuccess: {
                    subscriptionBalanceViewModel.startPolling()
                })
            case .purchase(let plan):
                await subscriptionStore.purchase(plan: plan, onSuccess: {
                    subscriptionBalanceViewModel.startPolling()
                })
            case .withoutTrial:
                await subscriptionStore.purchaseWithoutTrial(shown: presentation, onSuccess: {
                    subscriptionBalanceViewModel.startPolling()
                })
            }
        }
    }

    /// The plan step's yearly plan by card at once, without its free trial.
    private func payNow() {
        #if DIRECT_DOWNLOAD
        if presentation.hasOffer {
            ClientEvents.shared.offerCtaTapped(plan: SdkPlanYearly, store: PaymentMethod.card.eventStore)
        }
        #endif
        start(.withoutTrial)
    }

    /// The plan step's purchase through the store (the card, on the direct
    /// download): the active welcome offer on the yearly plan goes through
    /// the store's offer path (the App Store offer code, step 5; the Stripe
    /// coupon); the rest is a plain purchase. A plan whose product has not
    /// arrived is the store's to report.
    private func startByCard(_ option: PaymentOption) {
        let purchase = OnboardingPurchase.forSelection(option, offer: presentation.offer)
        if case .redeemOffer = purchase {
            #if DIRECT_DOWNLOAD
            // the events name the method's store: stripe for Card
            ClientEvents.shared.offerCtaTapped(plan: SdkPlanYearly, store: PaymentMethod.card.eventStore)
            #else
            ClientEvents.shared.offerCtaTapped(plan: SdkPlanYearly)
            #endif
        }
        start(purchase)
    }

    /// Where the plan step's purchase leads (GuestAccount.purchaseEntry), by
    /// the rule the upgrade sheet's GuestPurchaseGate follows.
    private var purchaseEntry: GuestAccount.PurchaseEntry {
        GuestAccount.purchaseEntry(
            isGuest: GuestAccount.isGuest(
                guestModeClaim: deviceManager.parsedJwt?.guestMode,
                serverGuest: subscriptionBalanceViewModel.isGuest
            ),
            guestCanPay: subscriptionBalanceViewModel.guestCanPay
        )
    }

    /// Where the server refuses a guest's payment, a legacy guest adds a
    /// sign-in method to this network first: the upgrade sheet's gate opens the
    /// conversion (GuestPurchaseGate).
    private func openGuestConversion() {
        close()
        connectViewModel.presentUpgradeSheet(.other)
    }

    private func restorePurchases() {
        let subscriptionStore = self.subscriptionStore
        Task {
            if await subscriptionStore.restorePurchases() == .restored {
                subscriptionBalanceViewModel.startPolling()
            }
        }
    }


    @State var selectedPaymentOption: PaymentOption = .yearly

    /// The plan cards on page 1: the store's plans (the Stripe prices on the
    /// direct download), or the tier's prices, the StoreKit products when
    /// loaded and the welcome offer once it is issued.
    private var presentation: PlanPresentation {
        subscriptionStore.presentation(
            tier: subscriptionBalanceViewModel.priceTier,
            offer: subscriptionBalanceViewModel.onboardingOffer,
            storefrontCountryName: subscriptionBalanceViewModel.storefrontCountryName
        ) ?? .current(
            monthly: subscriptionManager.monthlySubscription,
            yearly: subscriptionManager.yearlySubscription,
            tier: subscriptionBalanceViewModel.priceTier,
            offer: subscriptionBalanceViewModel.onboardingOffer,
            storefrontCountryName: subscriptionBalanceViewModel.storefrontCountryName,
            yearlyTrialDays: subscriptionManager.yearlyTrialDays
        )
    }

    @State var presentRedeemBalanceCodeSheet: Bool = false
    @State var balanceCodeRedeemed: Bool = false
    @State var redeemedBalanceCode = RedeemedBalanceCode(addedByteCount: 0)
    @State private var routeState = IntroductionRouteState()
    // the connector mark that flies from page 1's route line into the header.
    // Held, not observed: its slots report their frames on every scroll step,
    // and only the mark's own views draw from it, never this whole flow.
    @State private var introConnector = IntroConnectorState()
    // the step the last route change skipped from, so it is not also counted as completed
    @State private var skippedStep: IntroStep? = nil
    @State private var introOfferShownReported = false
    /// paywall.shown went out for page 1, the plan picker.
    @State private var introPaywallShownReported = false
    @State private var offerDecisionRecorded = false

    /// The onboarding's welcome offer decision, recorded once per run in every
    /// arm as soon as the plan response has assigned the in-app offer, the
    /// holdout included, where it would have seen the offer
    /// (offer.screen.eligible): the in-app offer experiments read their
    /// exposure from it. Keyed on the assignment, never on whether the offer
    /// shows, so neither arm records it later than the other.
    private func recordOfferDecisionIfNeeded() {
        guard !offerDecisionRecorded, subscriptionBalanceViewModel.offerExperimentAssigned else { return }
        offerDecisionRecorded = true
        ClientEvents.shared.offerScreenEligible(
            surface: SdkOfferSurfaceIntroStep,
            experiment: subscriptionBalanceViewModel.offerExperimentId,
            variant: subscriptionBalanceViewModel.offerExperimentVariant,
            available: subscriptionBalanceViewModel.offerExperimentAssigned
        )
    }

    /// Whether this run has the offer page: everyone outside the in-app holdout;
    /// on the direct download only once the Stripe prices say the welcome
    /// offer is redeemable (see WelcomeOfferSurface).
    private var offerEnabled: Bool {
        WelcomeOfferSurface.pageEnabled(
            distribution: .current,
            offerScreenEnabled: subscriptionBalanceViewModel.offerScreenEnabled,
            offerIssued: subscriptionBalanceViewModel.onboardingOffer != nil,
            stripeOfferEligible: stripeSubscriptionStore.offerEligible
        )
    }

    private var currentStep: IntroStep {
        routeState.path.last.flatMap(IntroStep.init(route:)) ?? .welcome
    }

    /// Skip from any page: the offer page, once, for everyone who has one; out of
    /// the flow for the holdout and from the offer page itself.
    private func skip() {
        let step = currentStep
        ClientEvents.shared.stepSkipped(step)
        if offerEnabled && !routeState.isOnOffer {
            skippedStep = step
            routeState.skipToOffer()
        } else {
            close()
        }
    }

    /// The end of the community pages: the offer page, or out for the holdout.
    private func finishCommunityPages() {
        if offerEnabled {
            routeState.advance(to: .offer)
        } else {
            ClientEvents.shared.stepCompleted(.quickConnect)
            close()
        }
    }
    
    var body: some View {
        
        // the store's per-attempt state, read once per render
        let subscriptionStore = self.subscriptionStore

        ZStack {

            if (succeeded) {

                // the store's success is not entitlement: the copy stays
                // processing-shaped until the confirmation poll flips isPro,
                // and says so if the poll gives up (finding A2)
                PurchaseSuccessView(
                    phase: purchaseConfirmed
                        ? .confirmed
                        : (subscriptionBalanceViewModel.purchaseConfirmationTimedOut ? .delayed : .confirming),
                    restore: restorePurchases,
                    isRestoring: subscriptionStore.isRestoringPurchases,
                    restoreMessage: subscriptionStore.restoreResultMessage,
                    confirmingTitle: subscriptionStore.purchaseConfirmingTitle,
                    confirmingMessage: confirmingMessage,
                    networkName: deviceManager.parsedJwt?.networkName,
                    refundCode: successRefundCode,
                    dismiss: close
                )
                    .onSheetClose(close)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity)
                    .ignoresSafeArea()
                    .modifier(GuestSignInAfterPurchase(urApiService: api))

            } else if showsCryptoInvoice {

                #if DIRECT_DOWNLOAD
                // the crypto invoice swaps in over the flow, like the checkout
                // page; closing it keeps it (the account screen reopens it)
                CryptoInvoiceView(store: cryptoInvoiceStore)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity)
                #endif

            } else if let checkout = subscriptionStore.checkoutView {

                // the direct download's Stripe checkout page swaps in over the
                // flow while it is open (its own header carries the close)
                checkout
                    .transition(.opacity)
                    .frame(maxWidth: .infinity)

            } else if (balanceCodeRedeemed) {

                BalanceCodeRedeemedView(redeemed: redeemedBalanceCode, dismiss: close)
                    .onSheetClose(close)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity)
                    .ignoresSafeArea()

            } else {
        
                NavigationStack(path: $routeState.path) {
                    
                    welcomePage
                    .navigationBarBackButtonHidden(true)
                    #if os(iOS)
                    .toolbar(.hidden, for: .navigationBar)
                    #endif
                    .sheetOffTheFold(isPresented: $presentRedeemBalanceCodeSheet) {
                        VStack {
                         
                            RedeemBalanceCodeSheet(
                                closeSheet: {
                                    presentRedeemBalanceCodeSheet = false
                                },
                                onSuccess: { redeemed in
                                    
                                    presentRedeemBalanceCodeSheet = false
                                    
                                    // the balance and the plan, read once: a gift
                                    // code's year of Pro reaches the plan and the
                                    // jwt from here. Never the purchase confirmation
                                    // poll: the redeem itself granted.
                                    Task { await subscriptionBalanceViewModel.fetchSubscriptionBalance() }
                                    
                                    Task {
                                        // Wait approx. 300ms for the sheet to animate out and keyboard to dismiss
                                        try? await Task.sleep(for: .milliseconds(300))
                                        self.redeemedBalanceCode = redeemed
                                        self.balanceCodeRedeemed = true
                                    }
                                },
                                api: api
                            )
                            
                        }
                        .background(themeManager.currentTheme.backgroundColor)
                        // handed on: a presentation of the iOS app on a Mac
                        // gets no environment objects of its own
                        .environmentObject(ThemeManager.sheet)
                    }
                    .navigationDestination(for: IntroductionRoute.self) { route in
                        switch route {
                        case .usage:
                            IntroductionUsageBar(
                                close: skip,
                                back: { routeState.back() },
                                totalReferrals: totalReferrals,
                                referralCode: referralCode,
                                meanReliabilityWeight: meanReliabilityWeight,
                                openCompute: { isPresentedComputeBalance = true },
                                continueAction: {
                                    routeState.advance(to: .participate)
                                }
                            )
                        case .participate:
                            IntroductionParticipateSettingsView(
                                close: skip,
                                back: { routeState.back() },
                                totalReferrals: totalReferrals,
                                referralCode: referralCode,
                                meanReliabilityWeight: meanReliabilityWeight,
                                continueAction: {
                                    routeState.advance(to: .refer)
                                }
                            )
                        case .refer:
                            ParticipateReferView(
                                close: skip,
                                back: { routeState.back() },
                                totalReferrals: totalReferrals,
                                referralCode: referralCode,
                                terms: referralTerms,
                                referralLoad: referralLoad,
                                referralEarnedGiBPerDay: referralEarnedGiBPerDay,
                                retryReferralCode: retryReferralCode,
                                continueAction: {
                                    routeState.advance(to: .quickConnect)
                                }
                            )
                        case .quickConnect:
                            IntroductionQuickConnectView(
                                close: skip,
                                back: { routeState.back() },
                                openCompute: { isPresentedComputeBalance = true },
                                continueAction: finishCommunityPages
                            )
                        case .offer:
                            IntroductionOfferView(
                                presentation: presentation,
                                continueFree: close,
                                back: { routeState.back() },
                                startTrial: {
                                    // the offer, or when it could not be issued the
                                    // plain yearly purchase (the trial on the App Store)
                                    start(.forSelection(.yearly, offer: presentation.offer))
                                },
                                payNow: { start(.withoutTrial) },
                                isPurchasing: subscriptionStore.isPurchasing,
                                purchaseError: failureMessage,
                                retryOffered: subscriptionStore.purchaseRetryPlan != nil,
                                retrySkipsTrial: subscriptionStore.purchaseRetrySkipsTrial,
                                experimentId: subscriptionBalanceViewModel.offerExperimentId,
                                experimentVariant: subscriptionBalanceViewModel.offerExperimentVariant,
                                methodRow: methodRow,
                                chooseMethod: chooseMethod,
                                payWithCoin: { method in
                                    #if DIRECT_DOWNLOAD
                                    payWithCoin(method, offerCtaRecorded: true)
                                    #endif
                                }
                            )
                            .onAppear {
                                // the page restates the offer issued on page 1; a user who
                                // skipped page 1 before it was issued gets it here
                                Task { await subscriptionBalanceViewModel.issueOnboardingOffer(surface: SdkOfferSurfaceFinalScreen) }
                            }
                        }
                    }
                }

                FloatingIntroConnector(state: introConnector)
                
            }
            
        }
        .coordinateSpace(name: IntroConnectorState.coordinateSpace)
        .environmentObject(introConnector)
        .environment(\.introConnector, introConnector)
        .environment(\.introductionTotalSteps, offerEnabled ? introductionStepCount : introductionStepCount - 1)
        .computeBalanceSheet(isPresented: $isPresentedComputeBalance, urApiService: api, leaves: false)
        .closesForTeamPlan(subscriptionManager.proSaleGate, close: close)
        .onChange(of: routeState.path) { [previousPath = routeState.path] path in
            let inHeader = !path.isEmpty
            if introConnector.inHeader != inHeader {
                introConnector.inHeader = inHeader
            }
            // the step events: forward = the page before completed (unless it was
            // skipped) and the new page shown; back = the page shown again
            let previous = previousPath.last.flatMap(IntroStep.init(route:)) ?? .welcome
            let current = path.last.flatMap(IntroStep.init(route:)) ?? .welcome
            if path.count > previousPath.count {
                if skippedStep == previous {
                    skippedStep = nil
                } else {
                    ClientEvents.shared.stepCompleted(previous)
                }
            }
            ClientEvents.shared.stepShown(current)
        }
        .onAppear {
            ClientEvents.shared.stepShown(.welcome)
            // page 1 is the onboarding's plan picker: one paywall impression
            // per presentation. The welcome offer is issued as it renders, so
            // its own exposure is offer.screen.shown
            if !introPaywallShownReported {
                introPaywallShownReported = true
                ClientEvents.shared.paywallShown(entry: .onboardingPlan, offer: presentation.offer != nil)
            }
            recordOfferDecisionIfNeeded()
            // page 1 shows the welcome offer: issue it for everyone outside the holdout
            Task { await subscriptionBalanceViewModel.issueOnboardingOffer(surface: SdkOfferSurfaceIntroStep) }
        }
        .onChange(of: subscriptionBalanceViewModel.offerExperimentAssigned) { _ in
            // the balance can land after page 1 appeared, in either arm
            recordOfferDecisionIfNeeded()
        }
        .onChange(of: subscriptionBalanceViewModel.onboardingOffer) { _ in
            reportIntroOfferShownIfNeeded()
        }
        .onChange(of: subscriptionManager.yearlyTrialDays) { _ in
            // the App Store shows the offer once StoreKit says the trial applies
            reportIntroOfferShownIfNeeded()
        }
        .onChange(of: subscriptionBalanceViewModel.offerScreenEnabled) { _ in
            // the balance can land after page 1 appeared
            Task { await subscriptionBalanceViewModel.issueOnboardingOffer(surface: SdkOfferSurfaceIntroStep) }
        }
        .animation(.easeIn(duration: 0.25), value: succeeded)
        .animation(.easeIn(duration: 0.25), value: balanceCodeRedeemed)
        // Over the onboarding cover, which sits above the app root. Same clear
        // overlay as the root: the body below carries a NavigationStack, which
        // is UIKit-backed on iOS and so cannot be rendered into the raster
        // layer the pixelation needs. A fresh install is the first thing that
        // hits this path.
        .overlay(
            Color.clear
                .proCelebrationLayer()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        )
        .onChange(of: purchaseConfirmed) { _ in
            celebrateIfConfirmed()
        }
        .onChange(of: subscriptionStore.purchaseSuccess) { success in
            if !success {
                celebratedPurchase = false
            }
            celebrateIfConfirmed()
        }
        .onChange(of: stripeSubscriptionStore.guestSignInRequiredSequence) { _ in
            // the server refused the purchase for a guest network the app did
            // not know was one (StripeSubscriptionStore.refuseForGuest)
            openGuestConversion()
        }
        #if DIRECT_DOWNLOAD
        .onChange(of: cryptoInvoiceStore.guestSignInRequiredSequence) { _ in
            // the same refusal for a crypto invoice
            openGuestConversion()
        }
        .onChange(of: cryptoInvoiceStore.purchaseSucceeded) { success in
            if !success {
                celebratedPurchase = false
            }
            celebrateIfConfirmed()
        }
        .onAppear {
            // a crypto invoice in progress shows before the plans
            if cryptoInvoiceStore.resume() {
                cryptoInvoiceStore.presentInvoice()
            }
        }
        .onDisappear {
            // the success state describes one purchase, and a checkout ends
            // with the sheet
            cryptoInvoiceStore.resetPurchaseState()
            subscriptionStore.resetPurchaseState()
        }
        #endif
        
    }

    /// The offer on page 1 counts as shown once, when it is on screen there:
    /// the presentation's offer, which on the App Store needs the trial
    /// eligibility (WelcomeOfferSurface.shownOffer), not merely an issued one.
    private func reportIntroOfferShownIfNeeded() {
        guard let offer = presentation.offer, !introOfferShownReported, routeState.path.isEmpty else { return }
        introOfferShownReported = true
        let price = presentation.firstYearPrice ?? presentation.yearly
        ClientEvents.shared.offerScreenShown(
            surface: SdkOfferSurfaceIntroStep,
            experiment: subscriptionBalanceViewModel.offerExperimentId,
            variant: subscriptionBalanceViewModel.offerExperimentVariant,
            tier: presentation.tier.name,
            priceShown: NSDecimalNumber(decimal: price.amount).doubleValue,
            currency: presentation.yearly.currencyCode,
            expiresInSeconds: Int64(offer.expiresAt.timeIntervalSinceNow)
        )
    }

    // MARK: Page 1

    private var welcomePage: some View {
        GeometryReader { proxy in
            ScrollView {
                
                VStack(alignment: .leading, spacing: 0) {

                    IntroductionTopBar(step: 1, onSkip: skip)

                    Spacer().frame(height: KitSpace.l)

                    IntroTraveller()

                    Spacer().frame(height: KitSpace.xl)
                    
                    Text("Welcome to URnetwork")
                        .font(themeManager.currentTheme.secondaryTitleFont)
                    
                    Spacer().frame(height: KitSpace.l)
                    
                    Text("Encryption for everyday use.")
                        .font(themeManager.currentTheme.toolbarTitleFont)
                    
                    // room for the plan box's halo, and air between it and the tagline
                    Spacer().frame(height: KitSpace.xxl)
                    
                    /**
                     * Upgrade prompt
                     */
                    VStack(alignment: .leading) {
                        
                            
                            SubscriptionPlanPicker(
                                presentation: presentation,
                                selectedPaymentOption: $selectedPaymentOption,
                                purchase: {

                                #if DIRECT_DOWNLOAD
                                // a coin: the invoice, never the store
                                if methodRow.selected.isCoin {
                                    payWithCoin(methodRow.selected, offerCtaRecorded: false)
                                    return
                                }
                                #endif
                                startByCard(selectedPaymentOption)

                            },
                            payNow: payNow,
                            onCardTapped: { option in
                                if presentation.hasOffer {
                                    ClientEvents.shared.offerCardTapped(
                                        plan: option == .monthly ? SdkPlanMonthly : SdkPlanYearly
                                    )
                                }
                            },
                            methodRow: methodRow,
                            chooseMethod: chooseMethod,
                            planNote: { subscriptionBalanceViewModel.planNote($0, card: $1) })

                            // the terms of use and the privacy policy, linked on every
                            // surface that sells the subscription (as on the upgrade sheet)
                            Spacer().frame(height: KitSpace.s)

                            Text("By subscribing, you agree to URnetwork's [Terms and Services](https://ur.io/terms) and [Privacy Policy](https://ur.io/privacy)")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)

                            /**
                             * A failed attempt renders its reason
                             * inline (finding A5), with the manual
                             * resync beside it (finding A3).
                             */
                            if let purchaseError = failureMessage {

                                Spacer().frame(height: KitSpace.m)

                                Text(purchaseError)
                                    .font(themeManager.currentTheme.secondaryBodyFont)
                                    .foregroundColor(themeManager.currentTheme.dangerColor)

                                Spacer().frame(height: KitSpace.s)

                                if let retryPlan = subscriptionStore.purchaseRetryPlan,
                                   purchaseError == subscriptionStore.purchaseError {

                                    // a card the server refused (its CVC check
                                    // failed): nothing was bought to restore, and
                                    // the remedy is a new payment form
                                    Button(action: {
                                        selectedPaymentOption = retryPlan
                                        if subscriptionStore.purchaseRetrySkipsTrial {
                                            payNow()
                                        } else {
                                            startByCard(retryPlan)
                                        }
                                    }) {
                                        Text("Try again")
                                            .font(themeManager.currentTheme.secondaryBodyFont)
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                                    .underline()
                                    .disabled(subscriptionStore.isPurchasing)

                                } else {

                                    Button(action: restorePurchases) {
                                        if subscriptionStore.isRestoringPurchases {
                                            KitSpinner()
                                        } else {
                                            Text("Restore purchases")
                                                .font(themeManager.currentTheme.secondaryBodyFont)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                                    .underline()

                                    if let restoreMessage = subscriptionStore.restoreResultMessage {
                                        Spacer().frame(height: KitSpace.s)

                                        Text(restoreMessage)
                                            .font(themeManager.currentTheme.secondaryBodyFont)
                                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                                    }
                                }
                            }

                        if subscriptionStore.plansLoadFailed {

                            // the store did not answer; the plans still render from
                            // their list prices, and this offers a retry
                            Spacer().frame(height: KitSpace.m)

                            Text("Couldn't load subscription options. Check your connection and retry.")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)

                            Spacer().frame(height: KitSpace.s)

                            Button(action: {
                                subscriptionStore.retryLoadPlansIfNeeded(storefrontCountry: subscriptionBalanceViewModel.storefrontCountry)
                            }) {
                                Text("Retry")
                                    .font(themeManager.currentTheme.secondaryBodyFont)
                            }
                            .buttonStyle(.plain)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .underline()
                        }

                    }
                    .onAppear {
                        // the intro funnel can't spin forever on a product
                        // fetch that failed at app init; on the direct
                        // download this is what loads the Stripe prices
                        subscriptionStore.retryLoadPlansIfNeeded(storefrontCountry: subscriptionBalanceViewModel.storefrontCountry)
                    }
                    
                    Spacer(minLength: KitSpace.xl)

                    /**
                     * The other ways in, as quiet links at the bottom: the
                     * screen is about starting the free trial.
                     */
                    VStack(alignment: .center, spacing: KitSpace.xs) {

                        Button(action: {
                            routeState.advance(to: .usage)
                        }) {
                            Text("Community Edition")
                                .font(themeManager.currentTheme.bodyFont)
                                .foregroundStyle(themeManager.currentTheme.textMutedColor)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("acceptance.introduction.community")

                        Button(action: {
                            presentRedeemBalanceCodeSheet = true
                        }) {
                            Text("Redeem Balance Code")
                                .font(themeManager.currentTheme.bodyFont)
                                .foregroundStyle(themeManager.currentTheme.textMutedColor)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(KitSpace.l)
                // tablets: a readable centered column, not the full width
                .tabletReadableColumn()
                .frame(minHeight: proxy.size.height)
            }
        }
    }
}



#Preview {
    IntroductionView(
        close: {},
        totalReferrals: 4,
        referralCode: "ABC123",
        meanReliabilityWeight: 2.0,
        api: MockUrApiService(),
        referralTerms: ReferralTerms(maxReferrals: 20, bonusGiBPerDay: 3, referredBonusGiBPerDay: 3),
        referralLoad: .loaded,
        referralEarnedGiBPerDay: 12,
    )
}
