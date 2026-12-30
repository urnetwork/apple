//
//  MainNavigationSplitView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2025/02/08.
//

import SwiftUI
import URnetworkSdk

#if os(macOS)
struct MainNavigationSplitView: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var stripeSubscriptionStore: StripeSubscriptionStore
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    @EnvironmentObject var connectViewModel: ConnectViewModel
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @Environment(\.presentationActive) private var presentationActive
    @Environment(\.displayScale) private var displayScale

    @State private var selectedTab: MainNavigationTab = .connect
    // where the sidecar's tabs stand, over the tabs: a tab's screens are built
    // again on each visit
    @StateObject private var sidecarNavigators = SidecarNavigators()
    @EnvironmentObject var sidecarShell: SidecarShell
    @EnvironmentObject var deepLinkRouter: DeepLinkRouter
    @State private var displayIntroduction: Bool
    // an email's offer link: the welcome offer on its own, while it is active
    @State private var presentOnboardingOffer = false
    
    let api: SdkApi
    let urApiService: UrApiServiceProtocol
    let device: SdkDeviceRemote
    // the signed-in session's claims and capture the flag lines: the app's
    // (EarningsSessions), which every window shares, so a claim started in
    // one window shows in each and holds Claim in each until Done. The
    // sidebar's switch builds the Account screens again on each visit; the
    // session outlives them, until a sign-out ends it
    let earningsSession: EarningsSession
    let logout: () -> Void
    let isPro: Bool
    // owned by ContentView; finishing the introduction writes it back
    let introductionComplete: Binding<Bool>
    /// the plan is known and isn't Pro
    private let introductionCanShow: Bool
    private let introductionReturn = IntroductionReturn()

    var iconWidth: CGFloat = 16
    
    // can probably pass this down from MainView
    @StateObject var providerListSheetViewModel: ProviderListSheetViewModel = ProviderListSheetViewModel()
    
    @StateObject var networkUserViewModel: NetworkUserViewModel
    @StateObject var referralLinkViewModel: ReferralLinkViewModel
    
    @ObservedObject var providerListStore: ProviderListStore

    @StateObject private var networkReliabilityStore: NetworkReliabilityStore

    init(
        api: SdkApi,
        urApiService: UrApiServiceProtocol,
        device: SdkDeviceRemote,
        networkId: SdkId?,
        earningsSession: EarningsSession,
        logout: @escaping () -> Void,
        providerListStore: ProviderListStore,
        introductionComplete: Binding<Bool>,
        // a balance read failed: the plan is not known, so the introduction,
        // which sells a plan, waits (as on iOS, MainTabView)
        errorFetchingSubscriptionBalance: Bool = false,
        isPro: Bool
    ) {
        self.api = api
        self.urApiService = urApiService
        self.logout = logout
        self.device = device
        self.earningsSession = earningsSession
        self.providerListStore = providerListStore
        _networkUserViewModel = StateObject(wrappedValue: NetworkUserViewModel(api: api, networkId: networkId?.idStr))
        
        // the sdk's referral controller, on this signed-in device
        _referralLinkViewModel = StateObject(wrappedValue: ReferralLinkViewModel(device: device))
        
        _networkReliabilityStore = StateObject(wrappedValue: NetworkReliabilityStore(api: urApiService))

        self.isPro = isPro
        self.introductionComplete = introductionComplete
        self.introductionCanShow = IntroductionGate.shouldDisplay(
            introductionComplete: false,
            isPro: isPro,
            balanceUnavailable: errorFetchingSubscriptionBalance
        )

        /**
         * Prompt introduction (mirrors iOS MainTabView gating)
         */
        self.displayIntroduction = IntroductionGate.shouldDisplay(
            introductionComplete: introductionComplete.wrappedValue,
            isPro: isPro,
            balanceUnavailable: errorFetchingSubscriptionBalance
        )
    }
    
    var body: some View {

        ZStack {

        NavigationSplitView {
            List(selection: Binding(
                get: { selectedTab },
                set: { newValue in
                    if newValue == .connect {
                        selectConnectTab()
                    } else {
                        selectTab(newValue)
                    }
                }
            )) {
                
                // the shipped app's four, or the sidecar's five, as the sdk's
                // shell says
                ForEach(sidecarShell.screen.tabs) { tab in
                    HStack {

                        switch tab.id {
                        case .bot, .burner:
                            MovingTabIcon(tab: tab.id, isWorking: tab.isWorking && presentationActive, width: iconWidth)
                                .overlay(alignment: .topTrailing) {
                                    if tab.needsYou {
                                        MainNavigationTabDot(width: iconWidth)
                                    }
                                }
                        case .connect, .account, .leaderboard, .support:
                            tab.id.image(isSelected: selectedTab == tab.id, width: iconWidth, scale: displayScale)
                                .resizable()
                                .renderingMode(.template)
                                .frame(width: iconWidth, height: iconWidth)
                        }

                        tab.id.title(isWorking: tab.isWorking, needsYou: tab.needsYou)

                    }
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .badge(tab.badge.map { Text(verbatim: $0) })
                    .tag(tab.id)
                }

            }
        }
        detail: {
            
            page
                .migrationBar()
                .deviceLimitBar(over: selectedTab)
                .updateRequiredBar(over: selectedTab)
                .deviceClockBar()
                .readsDeviceClock()
        }
        // the screens' objects handed to the sheet (signedInSheet), the Pro
        // celebration's included, which this list had left out
        .signedInSheet(
            isPresented: $displayIntroduction,
            onDismiss: introductionClosed
        ) {
            IntroductionView(
                close: {
                    // finished or skipped: persist it before the sheet goes
                    // away, so a rebuilt split view never re-prompts
                    finishIntroduction()
                    displayIntroduction = false
                },
                totalReferrals: referralLinkViewModel.totalReferrals,
                referralCode: referralLinkViewModel.referralCode ?? "",
                meanReliabilityWeight: networkReliabilityStore.reliabilityWindow?.meanReliabilityWeight ?? 0,
                api: urApiService,
                referralTerms: referralLinkViewModel.terms,
                referralLoad: referralLinkViewModel.load,
                referralEarnedGiBPerDay: referralLinkViewModel.earnedGiBPerDay,
                retryReferralCode: {
                    referralLinkViewModel.retry()
                }
            )
            .frame(minWidth: 600, minHeight: 700)
        }
        .onAppear {
            setPresentationActive(presentationActive)
            if isPro {
                introductionReturn.hasPro(networkId: networkId)
            }
            if introductionCanShow, introductionReturn.isDue(networkId: networkId) {
                displayIntroduction = true
            }
        }
        .onChange(of: isPro) { isPro in
            if isPro {
                introductionReturn.hasPro(networkId: networkId)
            }
        }
        // a widget tap lands on the connect tab. The dashboard widget does
        // exactly what the Connect sidebar item does; the providers and
        // contracts widgets select the tab and the connect view takes their
        // sheet from there
        .onReceive(deepLinkRouter.$pending) { destination in
            guard let destination else { return }
            if destination == .connect {
                selectConnectTab()
            } else {
                selectedTab = .connect
            }
        }
        // an onboarding email's link: the connect tab, Account > Widgets, the
        // offer on its own, or Support with the one-tap answer filled in
        .onReceive(deepLinkRouter.$pendingOnboarding) { destination in
            guard destination != nil, let destination = deepLinkRouter.consumeOnboarding() else { return }
            switch destination {
            case .connect:
                selectConnectTab()
            case .widgets:
                selectedTab = .account
                deepLinkRouter.pushAccount(.widgets)
            case .offer:
                // the offer on its own while it is active (and, on the direct
                // download, redeemable through Stripe); otherwise the regular
                // upgrade sheet
                let offerOnItsOwn = WelcomeOfferSurface.sheetEnabled(
                    distribution: .current,
                    offerIssued: subscriptionBalanceViewModel.onboardingOffer != nil,
                    stripeOfferEligible: stripeSubscriptionStore.offerEligible
                )
                if offerOnItsOwn {
                    presentOnboardingOffer = true
                } else {
                    openUpgradeSheet(.emailLink)
                }
            case .feedback(let rating, let reason, let token):
                deepLinkRouter.open(.survey)
                deepLinkRouter.prefillFeedback(FeedbackPrefill(rating: rating, reason: reason, token: token))
            }
        }
        // X handing a claim on a network name back: Account opens the page Name,
        // which reads it
        .onReceive(deepLinkRouter.$pendingNameReturn) { returned in
            if returned != nil {
                selectedTab = .account
            }
        }
        // the ur.io Top 200 page's app link: Account > Sign fleet binding with
        // the binding filled in (never signed)
        .onReceive(deepLinkRouter.$pendingTop200Sign) { link in
            guard link != nil, let link = deepLinkRouter.consumeTop200Sign() else { return }
            selectedTab = .account
            deepLinkRouter.pushAccount(.top200Sign(link))
        }
        // the Protocol leaderboard's Claim on Earnings: Account › Earnings at
        // its Top 200 tile
        .onReceive(deepLinkRouter.$pendingEarningsTop200) { pending in
            guard pending, deepLinkRouter.consumeEarningsTop200() else { return }
            selectedTab = .account
        }
        // Back up first, and the key reminder's notification: Account ›
        // Earnings, its Key screen open
        .onReceive(deepLinkRouter.$pendingEarningsKey) { pending in
            guard pending, deepLinkRouter.consumeEarningsKey() else { return }
            selectedTab = .account
        }
        // the claim's notification: the Top 200 screen, on Account
        .onReceive(Top200ClaimReminderTaps.shared.$pending) { pending in
            guard pending, Top200ClaimReminderTaps.shared.consume() else { return }
            selectedTab = .account
            deepLinkRouter.pushAccount(.top200Claim)
        }
        // the trial reminder's notification: Account, whose plan card shows
        // the trial and Manage subscription
        .onReceive(TrialReminderTaps.shared.$pending) { pending in
            guard pending, TrialReminderTaps.shared.consume() else { return }
            selectedTab = .account
        }
        // a hotspot proxy join notification, tapped: the Hotspot proxy screen
        // of Settings, opened on Account as the other links open theirs, which
        // shows the notification's device first (HotspotProxyLinks)
        .onReceive(HotspotProxyLinks.shared.$pendingScreen) { pending in
            guard pending, HotspotProxyLinks.shared.consumeScreen() else { return }
            selectedTab = .account
            deepLinkRouter.pushAccount(.hotspotProxy)
        }
        // the Earnings Top 200 tile's "See the Protocol leaderboard"
        .onReceive(deepLinkRouter.$pendingProtocolLeaderboard) { pending in
            guard pending, deepLinkRouter.consumeProtocolLeaderboard() else { return }
            deepLinkRouter.open(.leaderboard)
        }
        // a link to one of the sidecar's screens
        .landsSidecarLinks(sidecarNavigators) { tab, _ in
            selectedTab = tab
        }
        .onChange(of: sidecarShell.screen.tabs.map(\.id)) { tabs in
            if !tabs.contains(selectedTab) {
                selectedTab = sidecarShell.tab(afterGateChange: selectedTab)
            }
        }
        // a Stripe checkout handing control back from the browser (the
        // direct-download build's hosted fallback): the store reports a
        // confirmed return to the server, and it starts the confirmation poll
        .onReceive(deepLinkRouter.$pendingBilling) { link in
            guard link != nil, let link = deepLinkRouter.consumeBilling() else { return }
            guard BillingDistribution.current == .direct else { return }
            if stripeSubscriptionStore.handle(link) {
                subscriptionBalanceViewModel.startPolling()
            }
        }
        // the screens' objects handed to the sheet (signedInSheet), the ones
        // the guest gate reads included, which this list had left out
        .signedInSheet(isPresented: $presentOnboardingOffer) {
            // a legacy guest adds a sign-in method to this network first
            GuestPurchaseGate(urApiService: urApiService) {
                OnboardingOfferSheet(dismiss: { presentOnboardingOffer = false })
            }
            .frame(minWidth: 560, minHeight: 700)
        }
        // little data left (the sdk's LowDataWarningForBalance)
        .modifier(LowDataWarningAlert(openUpgrade: { connectViewModel.openOutOfDataUpsell(.lowData) }))
        // the data running out: Pro first on the free plan (the welcome
        // offer, else the trial), data packs on Pro; the Pro end the connect
        // screen's banner reads; and the Pro-ending Renew for a store
        // subscription with renewal off, which opens Account, whose plan card
        // shows Manage subscription (SPEC D2 to D4)
        .modifier(OutOfDataUpsellPresenter(
            api: api,
            urApiService: urApiService,
            openUpgradeSheet: { entry, outOfData in
                selectedTab = .connect
                connectViewModel.presentUpgradeSheet(entry, outOfDataUpsell: outOfData)
            },
            openAccount: { selectedTab = .account }
        ))
        .onChange(of: presentationActive) { active in
            setPresentationActive(active)
        }
        .onDisappear {
            setPresentationActive(false)
        }

        /**
         * Referral celebrations: the first referral gets the full-screen
         * crowning overlay; later ones get the gold snackbar. Detected by
         * the referral poll against the per-network celebrated baseline.
         */
        if let celebration = referralLinkViewModel.pendingCelebration, celebration.isFirst {
            ReferralCelebrationOverlay(
                joinedCount: celebration.joined,
                referralCode: referralLinkViewModel.referralCode,
                referralLinkViewModel: referralLinkViewModel,
                onDismiss: {
                    referralLinkViewModel.clearCelebration()
                }
            )
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }

        }
        .animation(.easeInOut(duration: 0.3), value: referralLinkViewModel.pendingCelebration)
        .onChange(of: referralLinkViewModel.pendingCelebration) { celebration in
            guard let celebration = celebration, !celebration.isFirst else {
                return
            }
            snackbarManager.showSnackbar(
                message: String.localizedStringWithFormat(
                    String(localized: "%1$lld friends joined with your code! +%2$lld GiB/day each, for life."),
                    celebration.joined,
                    referralLinkViewModel.terms.bonusGiBPerDay
                )
            )
            referralLinkViewModel.clearCelebration()
        }
        // the welcome-back sheet, the Connect On Demand offer and the
        // product-updates prompt (Reengagement), never over the introduction
        // or the welcome offer
        .reengagementPrompts(
            suppressed: displayIntroduction || presentOnboardingOffer,
            connect: {
                selectConnectTab()
                connectViewModel.connect()
            },
            openFeedback: { deepLinkRouter.open(.survey) },
            openProductUpdatesSettings: {
                selectedTab = .account
                deepLinkRouter.openProductUpdatesSettings()
            }
        )
    }

    /// The chosen tab's screens.
    @ViewBuilder
    private var page: some View {
        switch selectedTab {
        case .connect:
            ConnectView_macOS(
                api: api,
                urApiService: urApiService,
                providerStore: providerListStore,
                promptMoreDataFlow: { displayIntroduction = true },
                meanReliabilityWeight: networkReliabilityStore.reliabilityWindow?.meanReliabilityWeight ?? 0,
                referralLinkViewModel: referralLinkViewModel,
                isPro: isPro
            )
        case .account:
            AccountNavStackView(
                api: api,
                urApiService: urApiService,
                device: device,
                earningsSession: earningsSession,
                logout: logout,
                networkUserViewModel: networkUserViewModel,
                referralLinkViewModel: referralLinkViewModel,
                networkReliabilityWindow: networkReliabilityStore.reliabilityWindow,
                fetchNetworkReliability: networkReliabilityStore.getNetworkReliability,
                isPro: isPro,
                // the device list's Get Pro is its Pro features notice's: SOCKS,
                // WireGuard and OpenVPN proxies (it was tagged client_limit)
                openUpgradeSheet: { openUpgradeSheet(.featureGate(SdkPaywallFeatureProxyProtocol)) },
                providerListStore: providerListStore,
                openConnect: { selectedTab = .connect }
            )
        case .leaderboard:
            LeaderboardView(api: urApiService, device: device)
        case .burner, .bot, .support:
            // the tabs change before the selection follows them
            if let tab = sidecarShell.screen.tabs.first(where: { $0.id == selectedTab }) {
                SidecarTabPage(
                    tab: tab,
                    navigators: sidecarNavigators,
                    urApiService: urApiService
                )
                .background(themeManager.currentTheme.backgroundColor)
            }
        }
    }

    /// A click on a sidebar item other than Connect's: the tab, and back to
    /// its first screen where it already shows.
    private func selectTab(_ tab: MainNavigationTab) {
        let tap = sidecarShell.tap(on: tab, selected: selectedTab, isAtHome: sidecarNavigators.isAtHome(tab))
        if tap == .popToHome {
            sidecarNavigators.popToHome(tab)
        }
        selectedTab = tab
    }

    /// The connect screen's upgrade sheet, from another section: the connect
    /// screen, where the sheet presents, with the sheet. An email's offer link
    /// without an offer, and the Account device list's Get Pro, from `entry`.
    private func openUpgradeSheet(_ entry: PaywallEntry) {
        selectedTab = .connect
        connectViewModel.presentUpgradeSheet(entry)
    }

    /// What a click on the Connect sidebar item does: select the tab. The
    /// sidebar item and the dashboard widget both go through here so the two
    /// cannot diverge.
    private func selectConnectTab() {
        selectedTab = .connect
    }

    private var networkId: String? {
        deviceManager.parsedJwt?.networkId?.idStr
    }

    private func finishIntroduction() {
        introductionReturn.clear()
        IntroductionGate.finish(
            introductionComplete: introductionComplete,
            persist: deviceManager.completeIntroFunnel
        )
    }

    private func introductionClosed() {
        let closing = introductionReturn.closed(
            networkId: networkId,
            introductionComplete: introductionComplete.wrappedValue
        )
        switch closing {
        case .nothing:
            break
        case .returns:
            // for this start only: nothing is persisted
            introductionComplete.wrappedValue = true
        case .finishes:
            finishIntroduction()
        }
    }

    private func setPresentationActive(_ active: Bool) {
        referralLinkViewModel.setActive(active)
        networkReliabilityStore.setActive(active)
    }
}

//#Preview {
//    MainNavigationSplitView()
//}

#endif
