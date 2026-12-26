//
//  MainTabView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/10.
//

import SwiftUI
import URnetworkSdk

#if os(iOS)
struct MainTabView: View {
    
    let api: SdkApi
    let urApiService: UrApiServiceProtocol
    let device: SdkDeviceRemote
    // the signed-in session's claims and capture the flag lines, which the
    // Account screens draw: the app's (EarningsSessions), which a sign-out
    // ends
    let earningsSession: EarningsSession
    let logout: () -> Void
    let introductionComplete: Binding<Bool>
    let isPro: Bool
    
    @State private var opacity: Double = 0
    @StateObject var providerListSheetViewModel: ProviderListSheetViewModel = ProviderListSheetViewModel()
    
    @StateObject var networkUserViewModel: NetworkUserViewModel
    @StateObject var referralLinkViewModel: ReferralLinkViewModel
    @StateObject private var networkReliabilityStore: NetworkReliabilityStore

    @ObservedObject var providerListStore: ProviderListStore

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @EnvironmentObject var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var connectViewModel: ConnectViewModel
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    @EnvironmentObject var sidecarShell: SidecarShell
    @Environment(\.presentationActive) private var presentationActive

    @State private var selectedTab: MainNavigationTab = .connect
    // where the sidecar's tabs stand, over the tabs
    @StateObject private var sidecarNavigators = SidecarNavigators()
    // Bot's and Burner's icons turn while there is work
    @StateObject private var movingTabIcons = MovingTabIcons()
    @State private var displayIntroduction: Bool
    // an email's offer link: the welcome offer on its own, while it is active
    @State private var presentOnboardingOffer = false
    // increments when the connect tab is tapped while already selected,
    // which collapses the connect drawer
    @State private var connectTabReselectCount = 0
    
    init(
        api: SdkApi,
        urApiService: UrApiServiceProtocol,
        device: SdkDeviceRemote,
        earningsSession: EarningsSession,
        logout: @escaping () -> Void,
        providerStore: ProviderListStore,
        introductionComplete: Binding<Bool>,
//        currentPlan: Plan?,
        errorFetchingSubscriptionBalance: Bool,
        isPro: Bool
    ) {
        self.api = api
        self.urApiService = urApiService
        self.logout = logout
        self.device = device
        self.earningsSession = earningsSession

        self.providerListStore = providerStore
        self.isPro = isPro
        _networkUserViewModel = StateObject(wrappedValue: NetworkUserViewModel(api: api))
        
        // the sdk's referral controller, on this signed-in device
        _referralLinkViewModel = StateObject(wrappedValue: ReferralLinkViewModel(device: device))
        
        _networkReliabilityStore = StateObject(wrappedValue: NetworkReliabilityStore(api: urApiService))

        self.introductionComplete = introductionComplete

        /**
         * Prompt introduction
         */
        self.displayIntroduction = IntroductionGate.shouldDisplay(
            introductionComplete: introductionComplete.wrappedValue,
            isPro: isPro,
            balanceUnavailable: errorFetchingSubscriptionBalance
        )
        
        setupTabBar()
    }
    
    var body: some View {

        ZStack {

        TabView(selection: Binding(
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
            // shell says. A tab that stays keeps its place through a change
            ForEach(sidecarShell.screen.tabs) { tab in
                page(tab)
                    .migrationBar()
                    .updateRequiredBar(over: tab.id)
                    .background(themeManager.currentTheme.backgroundColor)
                    .tabItem {
                        VStack {
                            movingTabIcons.image(tab.id, isSelected: selectedTab == tab.id)
                                .renderingMode(.template)

                            tab.id.title(isWorking: tab.isWorking)
                        }
                        .foregroundColor(themeManager.currentTheme.textColor)
                    }
                    .badge(tab.badge.map { Text(verbatim: $0) })
                    .tag(tab.id)
            }

        }
        .opacity(opacity)
        .movesTabIcons(movingTabIcons, tabs: sidecarShell.screen.tabs, isShown: presentationActive)
        // a widget tap lands on the connect tab. The dashboard widget does
        // exactly what the Connect tab item does; the providers and contracts
        // widgets select the tab and the connect view takes their sheet from
        // there
        .onReceive(deepLinkRouter.$pending) { destination in
            guard let destination else { return }
            if destination == .connect {
                selectConnectTab()
            } else {
                selectedTab = .connect
            }
        }
        // a widget's compute balance bar: the page, on Account
        .onReceive(deepLinkRouter.$pendingComputeBalance) { pending in
            guard pending, deepLinkRouter.consumeComputeBalance() else { return }
            selectedTab = .account
        }
        // an onboarding email's link: the connect tab, Account > Widgets, the
        // offer on its own, or Support with the one-tap answer filled in
        .onReceive(deepLinkRouter.$pendingOnboarding) { destination in
            guard destination != nil, let destination = deepLinkRouter.consumeOnboarding() else { return }
            routeOnboarding(destination)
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
        .landsSidecarLinks(sidecarNavigators) { tab, isTap in
            if isTap, tab == .connect {
                selectConnectTab()
            } else {
                selectedTab = tab
            }
        }
        .onChange(of: sidecarShell.screen.tabs.map(\.id)) { tabs in
            if !tabs.contains(selectedTab) {
                selectedTab = sidecarShell.tab(afterGateChange: selectedTab)
            }
        }
        // the screens' objects handed to the sheet (signedInSheet): the iOS
        // app on a Mac presents without them
        .signedInSheet(isPresented: $presentOnboardingOffer) {
            // a legacy guest adds a sign-in method to this network first
            GuestPurchaseGate(urApiService: urApiService) {
                OnboardingOfferSheet(dismiss: { presentOnboardingOffer = false })
            }
        }
        // little data left (the sdk's LowDataWarningForBalance): Get Pro is
        // the out-of-data upsell's Pro offer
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
        .onAppear {
            setPresentationActive(presentationActive)
            withAnimation(.easeOut(duration: 1.0)) {
                opacity = 1
            }
        }
        .onChange(of: presentationActive) { active in
            setPresentationActive(active)
        }
        .onDisappear {
            setPresentationActive(false)
        }
        // the screens' objects handed to the cover (signedInFullScreenCover):
        // the iOS app on a Mac presented it at launch without them, and
        // IntroductionView stopped on the first it read (TestFlight crash
        // feedback, builds 2026.8.19 and 2026.9.4)
        .signedInFullScreenCover(isPresented: $displayIntroduction) {

            ZStack {

                IntroductionView(
                    close: {
                        // finished or skipped: persist it before the cover
                        // goes away, so a rebuilt tab view never re-prompts
                        IntroductionGate.finish(
                            introductionComplete: introductionComplete,
                            persist: deviceManager.completeIntroFunnel
                        )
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

                UrSnackBar(
                    message: snackbarManager.message,
                    isVisible: snackbarManager.isVisible,
                    onTap: snackbarManager.dismiss
                )
                .padding(.bottom, 50)
                .overlayOffTheFold()

            }
            .presentationBackgroundIfAvailable(themeManager.currentTheme.backgroundColor)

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
                selectedTab = .connect
                connectViewModel.connect()
            },
            openFeedback: { deepLinkRouter.open(.survey) },
            openProductUpdatesSettings: {
                selectedTab = .account
                deepLinkRouter.openProductUpdatesSettings()
            }
        )

    }

    @ViewBuilder
    private func page(_ tab: SidecarShellScreen.Tab) -> some View {
        switch tab.id {
        case .connect:
            ConnectView_iOS(
                api: api,
                urApiService: urApiService,
                logout: logout,
                device: device,
                providerListSheetViewModel: providerListSheetViewModel,
                referralLinkViewModel: referralLinkViewModel,
                providerStore: self.providerListStore,
                promptMoreDataFlow: {
                    self.displayIntroduction = true
                },
                meanReliabilityWeight: networkReliabilityStore.reliabilityWindow?.meanReliabilityWeight ?? 0,
                isPro: isPro,
                collapseDrawerSignal: connectTabReselectCount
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
            LeaderboardView(
                api: urApiService,
                device: device
            )
        case .burner, .bot, .support:
            SidecarTabPage(
                tab: tab,
                navigators: sidecarNavigators,
                api: api,
                urApiService: urApiService,
                device: device
            )
        }
    }

    /// A tap on a tab other than Connect's: the tab, and back to its first
    /// screen where it already shows. The system does that for the shipped
    /// tabs' own stacks.
    private func selectTab(_ tab: MainNavigationTab) {
        let tap = sidecarShell.tap(on: tab, selected: selectedTab, isAtHome: sidecarNavigators.isAtHome(tab))
        if tap == .popToHome {
            sidecarNavigators.popToHome(tab)
        }
        selectedTab = tab
    }

    private func routeOnboarding(_ destination: OnboardingDestination) {
        switch destination {
        case .connect:
            selectConnectTab()
        case .widgets:
            selectedTab = .account
            deepLinkRouter.pushAccount(.widgets)
        case .offer:
            if subscriptionBalanceViewModel.onboardingOffer != nil {
                presentOnboardingOffer = true
            } else {
                // no active offer: the regular upgrade sheet
                openUpgradeSheet(.emailLink)
            }
        case .feedback(let rating, let reason, let token):
            deepLinkRouter.open(.survey)
            deepLinkRouter.prefillFeedback(FeedbackPrefill(rating: rating, reason: reason, token: token))
        }
    }

    /// The connect screen's upgrade sheet, from another tab: the connect tab,
    /// where the sheet presents, with the sheet. An email's offer link without
    /// an offer, and the Account device list's Get Pro, from `entry`.
    private func openUpgradeSheet(_ entry: PaywallEntry) {
        selectedTab = .connect
        connectViewModel.presentUpgradeSheet(entry)
    }

    /// What a tap on the Connect tab item does: select the tab, and when it
    /// is already selected, collapse the connect drawer. The tab item and the
    /// dashboard widget both go through here so the two cannot diverge.
    private func selectConnectTab() {
        if selectedTab == .connect {
            connectTabReselectCount += 1
        }
        selectedTab = .connect
    }

    private func setPresentationActive(_ active: Bool) {
        referralLinkViewModel.setActive(active)
        networkReliabilityStore.setActive(active)
    }
    
    // used for adding a border above the tab bar. The bar is the page
    // #101010 with a white hairline, light #E9EBEF with the #101010 one. The
    // selected item is the accent, the pink #A417B4 under the light
    // appearance where the other apps' active tab is #C320D9: the system
    // tints the label with the icon, and the label must read at 4.5:1 (5.2:1
    // on the bar). The other items are the secondary #989898 under the dark
    // appearance (6.6:1 on the bar; it was the system's gray) and the muted
    // #4A4D52 under the light one (7.1:1), where the system's gray read at
    // about 2.5:1.
    private func setupTabBar() {
        let appearance = UITabBarAppearance()
        appearance.shadowColor = UIColor(
            dark: UIColor(white: 1.0, alpha: 0.12),
            light: UIColor(red: 0x10 / 255.0, green: 0x10 / 255.0, blue: 0x10 / 255.0, alpha: 0.16)
        )
        let unselected = UIColor(
            dark: UIColor(red: 0x98 / 255.0, green: 0x98 / 255.0, blue: 0x98 / 255.0, alpha: 1),
            light: UIColor(red: 0x4A / 255.0, green: 0x4D / 255.0, blue: 0x52 / 255.0, alpha: 1)
        )
        for itemAppearance in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {
            itemAppearance.normal.iconColor = unselected
            itemAppearance.normal.titleTextAttributes = [.foregroundColor: unselected]
        }
        // appearance.shadowImage = UIImage(named: "tab-shadow")?.withRenderingMode(.alwaysTemplate)
        // appearance.backgroundColor = UIColor(hex: "#101010")
        
        appearance.backgroundColor = UIColor(
            dark: UIColor(red: 0x10 / 255.0, green: 0x10 / 255.0, blue: 0x10 / 255.0, alpha: 1),
            light: UIColor(red: 0xE9 / 255.0, green: 0xEB / 255.0, blue: 0xEF / 255.0, alpha: 1)
        )
        
        
        UITabBar.appearance().scrollEdgeAppearance = appearance
        UITabBar.appearance().standardAppearance = appearance
    
    }
    
}
#endif

//#Preview {
//    MainTabView(
//        api: SdkBringYourApi(), // TODO: need to mock this
//        device: SdkBringYourDevice(), // TODO: need to mock
//        logout: {}
//    )
//    .environmentObject(ThemeManager.shared)
//}
