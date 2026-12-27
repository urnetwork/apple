//
//  AccountView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/10.
//

import SwiftUI
import URnetworkSdk

struct AccountNavStackView: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @StateObject private var viewModel: ViewModel = ViewModel()
    @EnvironmentObject var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    // the main screen's notice of the network's Pro features in use, read
    // again when the device list closes
    @EnvironmentObject var proFeaturesNoticeStore: ProFeaturesNoticeStore
    @EnvironmentObject var sidecarShell: SidecarShell
    // a regular-width window shows the list beside the chosen screen
    @Environment(\.isRegularWidth) private var isRegularWidth
    
    // what the sidecar's pages have open, through a resize that moves them
    // between the two layouts
    @StateObject private var sidecarPages = SidecarPages()
    @StateObject var accountPreferencesViewModel: AccountPreferencesViewModel
    @StateObject var earningsViewModel: EarningsViewModel
    @StateObject var accountPointsStore: AccountPointsStore
    
    @ObservedObject var networkUserViewModel: NetworkUserViewModel
    @ObservedObject var referralLinkViewModel: ReferralLinkViewModel
    
    let api: SdkApi
    let urApiService: UrApiServiceProtocol
    let device: SdkDeviceRemote
    let logout: () -> Void
    let networkReliabilityWindow: NetworkReliabilityReading?
    let fetchNetworkReliability: () async -> Void
    let isPro: Bool
    // Get Pro on an Account screen (the device list's Pro features notice, and
    // the hosted proxies row in Settings): the connect screen's upgrade sheet
    let openUpgradeSheet: () -> Void
    // the sidecar's Network page: the list it shows, and the Connect tab a
    // choice there leads to
    let providerListStore: ProviderListStore
    let openConnect: () -> Void
    private let sidecarPanes = SidecarPaneSettings.default()
    
    /// `earningsSession`: the signed-in session's claims and capture the flag
    /// lines, which outlive these screens (on macOS leaving Account drops
    /// them) and which every window shares: the app holds the session
    /// (EarningsSessions), and each window's Account screens build a view
    /// model on it
    init(
        api: SdkApi,
        urApiService: UrApiServiceProtocol,
        device: SdkDeviceRemote,
        earningsSession: EarningsSession,
        logout: @escaping () -> Void,
        networkUserViewModel: NetworkUserViewModel,
        referralLinkViewModel: ReferralLinkViewModel,
        networkReliabilityWindow: NetworkReliabilityReading?,
        fetchNetworkReliability: @escaping () async -> Void,
        isPro: Bool,
        openUpgradeSheet: @escaping () -> Void,
        providerListStore: ProviderListStore,
        openConnect: @escaping () -> Void
    ) {
        self.api = api
        _accountPreferencesViewModel = StateObject.init(wrappedValue: AccountPreferencesViewModel(
                api: api,
                // the earnings email row's controller opens on it
                device: device
            )
        )
        _earningsViewModel = StateObject(wrappedValue: EarningsViewModel(session: earningsSession))
        _accountPointsStore = StateObject.init(wrappedValue: AccountPointsStore(api: api))
        
        self.networkUserViewModel = networkUserViewModel
        
        self.device = device
        self.logout = logout
        self.referralLinkViewModel = referralLinkViewModel
        self.urApiService = urApiService
        self.networkReliabilityWindow = networkReliabilityWindow
        self.fetchNetworkReliability = fetchNetworkReliability
        self.isPro = isPro
        self.openUpgradeSheet = openUpgradeSheet
        self.providerListStore = providerListStore
        self.openConnect = openConnect
    }
    
    var body: some View {
        
        let parsedJwt = deviceManager.parsedJwt
        let networkName = parsedJwt?.networkName ?? ""

        Group {
            #if os(macOS)
            // the Mac's list is beside the page while the sidecar's tabs
            // show, in a window with room for both
            if sidecarShell.screen.isOpen {
                GeometryReader { geometry in
                    let columns = sidecarPanes.count(width: geometry.size.width, hasVerticalFold: false, hasLists: false)
                    if columns == 2 {
                        listDetail(networkName: networkName)
                    } else {
                        stack(networkName: networkName)
                    }
                }
            } else {
                stack(networkName: networkName)
            }
            #else
            if isRegularWidth {
                listDetail(networkName: networkName)
            } else {
                stack(networkName: networkName)
            }
            #endif
        }
        .environment(\.sidecarPages, sidecarPages)
        // a sidecar link that lands on pages of Account, in place of the ones
        // it showed
        .onReceive(deepLinkRouter.$pendingAccountLanding) { paths in
            guard paths != nil, let paths = deepLinkRouter.consumeAccountLanding() else { return }
            viewModel.land(paths)
        }
        .onReceive(sidecarShell.computeBar.$isOn) { isOn in
            if !isOn {
                viewModel.leaveComputeBalance()
            }
        }
        // a claim on a name comes back from X, in the build whose browser is
        // the default one: to its page, which reads it
        .onReceive(deepLinkRouter.$pendingNameReturn) { returned in
            if returned != nil {
                viewModel.open(.names(.home))
            }
        }
        // an onboarding email's widgets link lands on Account > Widgets, a
        // Top 200 sign link on Account > Sign fleet binding
        .onReceive(deepLinkRouter.$pendingAccountPath) { path in
            guard path != nil, let path = deepLinkRouter.consumeAccountPath() else { return }
            if opensLinksAlone {
                viewModel.select(path)
            } else {
                viewModel.open(path)
            }
        }
    }

    /// A link's page is the one chosen from the list, in place of the others.
    private var opensLinksAlone: Bool {
        #if os(macOS)
        return sidecarShell.screen.isOpen
        #else
        return isRegularWidth
        #endif
    }

    /// Without a way to sign in the network still has the name it was given, and
    /// its first own one holds back no old one (NetworkNameEditSheet).
    private var isNameGiven: Bool {
        guard let networkUser = networkUserViewModel.networkUser else { return false }
        let ways = ["email", "phone", "google", "apple", "microsoft", "x", "solana"]
        return !ways.contains { authTypesContains(networkUser.authTypes, $0) }
    }

    private var isGuest: Bool {
        GuestAccount.isGuest(
            guestModeClaim: deviceManager.parsedJwt?.guestMode,
            serverGuest: subscriptionBalanceViewModel.isGuest
        )
    }

    /// The phone's layout: the list, and each screen pushed over it.
    private func stack(networkName: String) -> some View {
        NavigationStack(
            path: $viewModel.navigationPath
        ) {
            
            accountRoot(networkName: networkName, navigate: viewModel.navigate, selection: nil)
                .navigationDestination(for: AccountNavigationPath.self) { path in
                    destination(path, networkName: networkName)
                }
        }
    }

    /**
     * A regular-width window: the list on the left and the chosen screen on
     * the right, split at the fold of a foldable, else 40/60, or beside the
     * Mac's list of one width. The screens the chosen one opens push over it
     * on the right.
     */
    private func listDetail(networkName: String) -> some View {
        GeometryReader { geometry in

            let panes = sidecarPanes.isHomeFixed
                ? SplitPanes(firstEnd: sidecarPanes.homeWidth, secondStart: sidecarPanes.homeWidth)
                : SplitLayout.panes(size: geometry.size, sideBySide: true, fold: geometry.windowFold)

            ZStack {

                NavigationStack {
                    accountRoot(networkName: networkName, navigate: viewModel.select, selection: viewModel.selection)
                }
                .frame(width: panes.firstEnd)
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(themeManager.currentTheme.borderBaseColor)
                        .frame(width: 1)
                        .ignoresSafeArea()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                NavigationStack(path: $viewModel.detailPath) {
                    Group {
                        if let selection = viewModel.selection {
                            destination(selection, networkName: networkName)
                        } else {
                            // nothing chosen yet
                            KitEmptyPane(icon: "ur.symbols.tab.account")
                        }
                    }
                    .navigationDestination(for: AccountNavigationPath.self) { path in
                        destination(path, networkName: networkName)
                    }
                }
                .frame(width: geometry.size.width - panes.secondStart)
                .frame(maxWidth: .infinity, alignment: .trailing)

            }
        }
    }

    /// The list: the plan, points and the Account screens.
    /// `selection` is the page beside it, nil where a page covers it.
    private func accountRoot(
        networkName: String,
        navigate: @escaping (AccountNavigationPath) -> Void,
        selection: AccountNavigationPath?
    ) -> some View {
        AccountRootView(
            navigate: navigate,
            logout: logout,
            api: api, // todo - deprecate
            urApiService: urApiService,
            referralLinkViewModel: referralLinkViewModel,
            accountPointsStore: accountPointsStore,
            networkName: networkName,
            meanReliabilityWeight: networkReliabilityWindow?.meanReliabilityWeight ?? 0,
            isPro: isPro,
            selection: selection
        )
        .navigationTitle("Account")
        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
    }

    @ViewBuilder
    private func destination(_ path: AccountNavigationPath, networkName: String) -> some View {
        switch path {

        case .beta:
            BetaScreen(
                api: api,
                device: device,
                deviceManager: deviceManager,
                balance: subscriptionBalanceViewModel,
                urApiService: urApiService,
                networkName: networkName
            )
            .id(ObjectIdentifier(device))
            .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())

        case .profile:
            ProfileView(
                api: api,
                back: viewModel.back,
                networkName: networkName,
                userAuth: networkUserViewModel.networkUser.flatMap(passwordResetUserAuth),
                openName: { viewModel.navigate(.names(.home)) }
            )
            .background(themeManager.currentTheme.backgroundColor)
            .navigationTitle("Profile")

        case .names(let route):
            NamesArea(route: route, api: api, isNameGiven: isNameGiven) { viewModel.navigate(.names($0)) }

        case .sessions:

            // the account's signed-in sessions, built on the account
            // api (the controller needs no device)
            SessionsView(api: api)
                .navigationTitle("Sessions")
                .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())

        case .apiKeys:

            // the network's API keys, on the account api (no device)
            ApiKeysView(api: api)
                .navigationTitle("API keys")
                .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())

        case .settings:
            if sidecarShell.screen.isOpen && isGuest {
                SidecarGuestSettings(urApiService: urApiService, navigate: viewModel.navigate)
            } else {
                SettingsView(
                    api: urApiService,
                    clientId: device.getClientId(),
                    accountPreferencesViewModel: accountPreferencesViewModel,
                    navigate: viewModel.navigate,
                    openUpgradeSheet: openUpgradeSheet,
                    networkUserViewModel: networkUserViewModel
                )
                .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
                .navigationTitle("Settings")
            }

        case .earnings:
            EarningsView(
                navigate: viewModel.navigate,
                accountPointsStore: accountPointsStore,
                networkReliabilityWindow: networkReliabilityWindow,
                fetchNetworkReliability: fetchNetworkReliability,
                viewModel: earningsViewModel,
                consentClient: NetworkConsentSdkClient(api: api),
                isGuest: isGuest,
                makeKeyFlow: { [api, networkId = deviceManager.parsedJwt?.networkId?.idStr] in
                    SdkBittensorKeyFlow(api: api, networkId: networkId, store: .shared)
                },
                makeConvert: { [device] in
                    SdkBittensorConvert(device: device, store: .shared)
                }
            )
            .navigationTitle("Earnings")
            .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())

        case .top200Claim:
            Top200ClaimView()
                .navigationTitle("Top 200")
                .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())

        case .top200Sign(let link):
            Top200SignView(
                device: Top200SdkSignDevice(device: device),
                link: link
            )
            .navigationTitle("Sign fleet binding")
            .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())

        case .referrals:
            ReferralsView(
                referralLinkViewModel: referralLinkViewModel,
                accountPointsStore: accountPointsStore
            )
            .navigationTitle("Invite friends")
            .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())

        case .widgets:
            WidgetsView(openCompute: { viewModel.navigate(.sidecar(.computeBalance(.home))) })
                .navigationTitle("Widgets")
                .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())

        case .extenders:

            ExtendersView()
                .navigationTitle("Extenders")
                .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())

        case .vless:

            VlessSettingsView()
                .navigationTitle("VLESS")
                .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())

        case .hotspotProxy:

            HotspotProxyView()
                .navigationTitle("Hotspot proxy")
                .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())

        case .manageDevices:

            // the network's devices and hosted proxies, each removable to
            // free a slot of the plan's devices connected at once; the sdk
            // controller is this device's (ManageDevicesStore). Once it goes
            // the main screen's Pro features notice is read again, as a
            // removal can take the last SOCKS or WireGuard proxy
            ManageDevicesView(store: ManageDevicesStore.forDevice(device), openUpgrade: openUpgradeSheet)
                .navigationTitle("Manage devices")
                .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
                .onDisappear {
                    proFeaturesNoticeStore.refresh()
                }

        case .blockedLocations:

            BlockedLocationsView(
                api: urApiService
            )
            .navigationTitle("Blocked Locations")
            .background(themeManager.currentTheme.backgroundColor)

        case .excludedExitLocations:

            ExcludedExitLocationsView(api: urApiService)
                .navigationTitle("Excluded exit locations")
                .background(themeManager.currentTheme.backgroundColor)

        case .transferBalanceCodes:

            TransferBalanceCodesView(api: urApiService)
                .navigationTitle("Balance Codes")
                .background(themeManager.currentTheme.backgroundColor)

        case .providerContracts:

            ContractDetailsView(mode: .provider)
                .navigationTitle("Provider contracts")
                .background(themeManager.currentTheme.backgroundColor)

        case .providerIdentities:

            ProviderIdentitiesView()
                .navigationTitle("Provider Identities")
                .background(themeManager.currentTheme.backgroundColor)

        case .developer:

            DeveloperView()
                .navigationTitle("Developer")
                .background(themeManager.currentTheme.backgroundColor)

        case .logViewer:

            LogViewerView()
                .navigationTitle("View Logs")
                .background(themeManager.currentTheme.backgroundColor)

        case .licenses:

            LicensesView(device: device, navigate: viewModel.navigate)
                .navigationTitle("Licenses")
                .background(themeManager.currentTheme.backgroundColor)

        case .licenseDetail(let entry):

            LicenseDetailView(entry: entry)
                .navigationTitle(entry.name)
                .background(themeManager.currentTheme.backgroundColor)

        case .sidecar(let route):

            SidecarAccountPage(
                route: route,
                open: SidecarAccountOpen(page: viewModel.navigate, back: viewModel.back),
                urApiService: urApiService,
                device: device,
                providerListStore: providerListStore,
                openConnect: openConnect
            )

        }
    }

}

//#Preview {
//    AccountNavStackView(
//        api: SdkApi(),
//        device: SdkDeviceRemote(),
//        provideWhileDisconnected: .constant(true),
//        logout: {},
//        networkUserViewModel: NetworkUserViewModel(api: SdkApi())
//    )
//    .environmentObject(ThemeManager.shared)
//}
