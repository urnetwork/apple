//
//  ConnectView-macOS.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2025/02/11.
//

import SwiftUI
import URnetworkSdk

#if os(macOS)
    struct ConnectView_macOS: View {

        @EnvironmentObject var themeManager: ThemeManager
        @EnvironmentObject var deviceManager: DeviceManager
        @EnvironmentObject var snackbarManager: UrSnackbarManager
        @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
        @EnvironmentObject var subscriptionManager: AppStoreSubscriptionManager
        @EnvironmentObject var stripeSubscriptionStore: StripeSubscriptionStore
        #if DIRECT_DOWNLOAD
        // no App Store review prompt outside the App Store (StoreKit is not linked)
        private func requestReview() {}
        #else
        @Environment(\.requestReview) private var requestReview
        #endif

        /// Who sells Pro in this build: StoreKit on the App Store, Stripe on the
        /// direct download (see BillingDistribution).
        private var subscriptionStore: any SubscriptionStore {
            makeSubscriptionStore(for: .current, appStore: subscriptionManager, stripe: stripeSubscriptionStore, connection: connectViewModel)
        }

        @EnvironmentObject var connectViewModel: ConnectViewModel
        @EnvironmentObject var deepLinkRouter: DeepLinkRouter
        // the network's hosted proxies hold SOCKS or WireGuard without Pro
        @EnvironmentObject var proFeaturesNoticeStore: ProFeaturesNoticeStore
        @EnvironmentObject var advancedSettingsStore: AdvancedSettingsStore

        @State var isLoading: Bool = false

        @State private var isProviderTableVisible: Bool = false

        @ObservedObject private var providerListStore: ProviderListStore
        // the data and plan alerts' banner: the Pro end it reads, and its
        // dismissals (SPEC D4)
        @ObservedObject private var dataPlanAlerts = DataPlanAlertsModel.shared
        @ObservedObject private var dataPlanAlertsPreference = DataPlanAlertsPreference.shared

        @State var displayReconnectTunnel: Bool = false
        @State private var presentedStatsSheet: ConnectStatsSheet? = nil
        
        /// Presents the sheet a widget tap asked for, if one is pending.
        private func presentWidgetDestination() {
            guard let destination = deepLinkRouter.consume() else { return }
            switch destination {
            case .providers:
                presentedStatsSheet = .providerLocations
            case .contracts:
                presentedStatsSheet = .clientContracts
            case .connect, .compute:
                break
            }
        }
        
        let promptMoreDataFlow: () -> Void
        let meanReliabilityWeight: Double
        let isPro: Bool
        let api: SdkApi
        let urApiService: UrApiServiceProtocol
        @ObservedObject var referralLinkViewModel: ReferralLinkViewModel
        // the one Referrals screen, presented from the drawer's referral row
        @State private var isPresentedReferrals = false
        @State private var isPresentedDataInfo = false
        // the compute balance's page, from its bar under the usage bar
        @State private var isPresentedComputeBalance = false
        // the device list, presented from the client limit notice and the Pro
        // features notice, and whether its Get Pro asked for the upgrade sheet
        @State private var isPresentedManageDevices = false
        @State private var opensUpgradeAfterManageDevices = false
        // the Advanced editor, and the upgrade its Pro switches open once it
        // has closed
        @State private var isPresentedAdvanced = false
        @State private var upgradeAfterAdvanced: PaywallEntry? = nil

        init(
            api: SdkApi,
            urApiService: UrApiServiceProtocol,
            providerStore: ProviderListStore,
            promptMoreDataFlow: @escaping () -> Void,
            meanReliabilityWeight: Double,
            referralLinkViewModel: ReferralLinkViewModel,
            isPro: Bool
        ) {
            self.api = api
            self.urApiService = urApiService
            self.providerListStore = providerStore
            self.promptMoreDataFlow = promptMoreDataFlow
            self.meanReliabilityWeight = meanReliabilityWeight
            self.referralLinkViewModel = referralLinkViewModel
            self.isPro = isPro
        }

        /// The selected location's count from the last provider list fetch, not the
        /// copy taken when it was selected.
        private var liveSelectedProviderCount: Int {
            let selected = connectViewModel.selectedProvider
            return selectedProviderCount(
                selectedId: selected?.connectLocationId?.string(),
                selectedCount: Int(selected?.providerCount ?? 0),
                fetched: providerListStore.providerCounts
            )
        }

        var body: some View {

            ScrollView {

                HStack(spacing: 0) {

                    VStack {

                        ConnectButtonView(
                            gridPoints: connectViewModel.gridPoints,
                            gridWidth: connectViewModel.gridWidth,
                            connectionStatus: connectViewModel.connectionStatus,
                            windowCurrentSize: connectViewModel.windowCurrentSize,
                            connect: connectViewModel.connect,
                            disconnect: connectViewModel.disconnect,
                            connectTunnel: {
                                deviceManager.vpnManager?.updateVpnService()
                            },
                            contractStatus: connectViewModel.contractStatus,
                            openUpgradeSheet: {
                                 connectViewModel.presentUpgradeSheet(.other)
                            },
                            currentPlan: isPro ? .supporter : .none,
                            isPollingSubscriptionBalance: subscriptionBalanceViewModel.isPolling,
                            dataLimitReached: connectViewModel.dataLimitReached,
                            showProviderLocations: {
                                presentedStatsSheet = .providerLocations
                            },
                            postQuantumUnavailable: connectViewModel.postQuantumUnavailable,
                            displayState: connectViewModel.displayState,
                            tunnelConnected: $connectViewModel.tunnelConnected,
                        )
                        .animation(.spring(duration: 0.3), value: isProviderTableVisible)
                        .frame(maxHeight: .infinity)
                        // the mode switch's toast (the pill stack's), at the
                        // foot of the connect shape, above the location row,
                        // as wide as the drawer's content at most
                        .overlay(alignment: .bottom) {
                            ConnectPillToast(stack: connectViewModel.connectPillStack)
                                .frame(maxWidth: 600)
                                .padding(.horizontal, KitSpace.xl)
                        }

                        Spacer().frame(height: KitSpace.xl)
                        
                        VStack {
                         
                            ConnectActions(
                                connect: connectViewModel.connect,
                                disconnect: connectViewModel.disconnect,
                                connectionStatus: connectViewModel.connectionStatus,
                                selectedProvider: connectViewModel.selectedProvider,
                                selectedProviderCount: liveSelectedProviderCount,
                                setIsPresented: { present in
                                    isProviderTableVisible = true
                                },
                                displayReconnectTunnel: displayReconnectTunnel,
                                reconnectTunnel: deviceManager.vpnManager?.updateVpnService,
                                outOfBalanceUpgrade: connectViewModel.outOfBalanceUpgrade,
                                tunnelConnected: connectViewModel.tunnelConnected,
                                dataLimitReached: connectViewModel.dataLimitReached,
                                windowCurrentSize: connectViewModel.windowCurrentSize,
                                isPollingSubscriptionBalance: subscriptionBalanceViewModel.isPolling,
                                availableByteCount: subscriptionBalanceViewModel.availableByteCount,
                                pendingByteCount: subscriptionBalanceViewModel.pendingByteCount,
                                usedByteCount: subscriptionBalanceViewModel.usedBalanceByteCount,
                                promptMoreDataFlow: promptMoreDataFlow,
                                openUpgradeSheet: { entry in
                                    connectViewModel.presentUpgradeSheet(entry)
                                },
                                meanReliabilityWeight: meanReliabilityWeight,
                                referralLine: referralLinkViewModel.referralBonusLine,
                                openReferrals: {
                                    isPresentedReferrals = true
                                },
                                openDataInfo: {
                                    isPresentedDataInfo = true
                                },
                                openCompute: { isPresentedComputeBalance = true },
                                outOfBalanceKind: outOfBalanceKind(subscriptionBalanceViewModel.lastWidgetBalanceSnapshot),
                                reservedByteCount: Int(subscriptionBalanceViewModel.lastWidgetBalanceSnapshot?.openTransferByteCount ?? 0),
                                balanceRecovery: connectViewModel.balanceRecoveryState,
                                cancelBalanceRecovery: connectViewModel.clearBalanceRecovery,
                                isPro: isPro,
                                shownPlan: deviceManager.shownPlan,
                                paymentPastDue: subscriptionBalanceViewModel.paymentPastDue,
                                updatePaymentMethodURL: {
                                    await subscriptionBalanceViewModel.updatePaymentMethodURL()
                                },
                                otherPlan: subscriptionBalanceViewModel.otherPlan,
                                closeOtherPlanNotice: { subscriptionBalanceViewModel.closeOtherPlanNotice() },
                                trialStatus: subscriptionBalanceViewModel.trialStatus,
                                selectedWindowType: $deviceManager.selectedWindowType,
                                fixedIpSize: $deviceManager.fixedIpSize,
                                allowDirect: $deviceManager.allowDirect,
                                turnOffPostQuantum: { deviceManager.turnOffPostQuantum() },
                                dailyBalanceByteCount: subscriptionBalanceViewModel.startBalanceByteCount,
                                balanceFiguresLoad: subscriptionBalanceViewModel.balanceFiguresLoad,
                                openStatsSheet: { sheet in
                                    presentedStatsSheet = sheet
                                },
                                clientLimitHold: connectViewModel.clientLimitHold,
                                retryClientLimit: connectViewModel.retryClientLimit,
                                openManageDevices: {
                                    isPresentedManageDevices = true
                                },
                                openAdvanced: {
                                    isPresentedAdvanced = true
                                },
                                proFeaturesPrompt: proFeaturesNoticeStore.mainPrompt,
                                dismissProFeatures: proFeaturesNoticeStore.dismissMainNotice,
                                retryPlan: {
                                    Task { await subscriptionBalanceViewModel.fetchSubscriptionBalance() }
                                },
                                postQuantumUnavailable: connectViewModel.postQuantumUnavailable,
                                dataPlanAlert: dataPlanAlerts.alert(
                                    shownPlan: deviceManager.shownPlan,
                                    startBalanceByteCount: subscriptionBalanceViewModel.startBalanceByteCount,
                                    availableByteCount: subscriptionBalanceViewModel.availableByteCount,
                                    preference: dataPlanAlertsPreference
                                ),
                                dataPlanAlertAction: { alert in
                                    DataPlanAlertActions.perform(alert, connectViewModel: connectViewModel)
                                },
                                dismissDataPlanAlert: { kind in
                                    dataPlanAlertsPreference.dismissToday(kind)
                                },
                                openOutOfDataUpsell: {
                                    connectViewModel.openOutOfDataUpsell(.outOfData)
                                }
                            )
                            
                        }
                        .frame(maxWidth: 600)
                        .clipShape(RoundedRectangle(cornerRadius: KitRadius.group, style: .continuous))

                        Spacer().frame(height: KitSpace.xxl)

                    }
                    .frame(maxWidth: .infinity)
                    // the sdk's pill stack (owner, 2026-12-21: the mode pill,
                    // the system stop and kill switch notices, post-quantum),
                    // at the top right of the connect column, under the
                    // toolbar's slow internet pill: a toolbar item has no
                    // room to stack them. In the column, so an open provider
                    // list keeps its header
                    .overlay(alignment: .topTrailing) {
                        ConnectPillStackView(
                            stack: connectViewModel.connectPillStack,
                            toggleMode: {
                                connectViewModel.toggleConnectPillMode(applyingTo: deviceManager)
                            }
                        )
                        .padding(.top, KitSpace.s)
                        .padding(.trailing, KitSpace.l)
                    }

                    Divider()

                    if isProviderTableVisible {
                        ProviderTable(
                            selectedProvider: connectViewModel.selectedProvider,
                            connect: { provider in
                                connectViewModel.connect(provider)
                            },
                            connectBestAvailable: {
                                connectViewModel.connectBestAvailable()
                            },
                            providerCountries: providerListStore.providerCountries,
                            providerDevices: providerListStore.providerDevices,
                            providerRegions: providerListStore.providerRegions,
                            providerCities: providerListStore.providerCities,
                            providerBestSearchMatches: providerListStore.providerBestSearchMatches,
                            favoriteLocations: connectViewModel.favoriteLocations,
                            searchQuery: $providerListStore.searchQuery,
                            refresh: {
                                Task {
                                    let _ = await providerListStore.filterLocations(
                                        providerListStore.searchQuery)
                                }
                            },
                            isLoading: providerListStore.showLoadingPlaceholder,
                            feedNotice: providerListStore.feedNotice
                        )
                        .task {
                            let _ = await providerListStore.filterLocations(
                                providerListStore.searchQuery)
                        }
                        .frame(maxWidth: 260)
                        .frame(maxHeight: .infinity)
                        .searchable(
                            text: $providerListStore.searchQuery,
                            prompt: "Search providers"
                        )
                        .toolbar {
                            ToolbarItem(placement: .automatic) {
                                Button(action: {
                                    Task {
                                        let _ = await providerListStore.filterLocations(
                                            providerListStore.searchQuery)
                                    }
                                }) {
                                    Image(systemName: "arrow.clockwise")
                                }
                                .disabled(isLoading)
                            }
                        }
                        .transition(
                            .asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .trailing).combined(with: .opacity)
                            )
                        )

                    }

                }
                .animation(.spring(duration: 0.3), value: isProviderTableVisible)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("acceptance.connect.scroll")
            .onChange(of: connectViewModel.connectionStatus) { _ in
                checkTunnelStatus()
            }
            .onChange(of: connectViewModel.tunnelConnected) { _ in
                checkTunnelStatus()
            }
            // the auto-disconnect uses the same insufficient balance gate
            // this view renders
            .onAppear {
                updateInsufficientBalanceGuards()
            }
            // refresh the provider counts while the home screen shows
            .modifier(HomeLocationsRefresh(providerListStore: providerListStore))
            .onChange(of: isPro) { _ in
                updateInsufficientBalanceGuards()
            }
            .onChange(of: subscriptionBalanceViewModel.isPolling) { _ in
                updateInsufficientBalanceGuards()
            }
            // every balance reading feeds the recovery of a connect the
            // balance blocked (ConnectViewModel.balanceReadingChanged)
            .onChange(of: subscriptionBalanceViewModel.lastWidgetBalanceSnapshot) { _ in
                connectViewModel.balanceReadingChanged()
            }
            .onChange(of: connectViewModel.balanceRecoveryRetryCount) { _ in
                snackbarManager.showSnackbar(message: String(localized: "Data is available again. Reconnecting…"))
            }
            .onAppear {
                connectViewModel.updateGrid()
                connectViewModel.refreshTunnelStatus()

                // in-app rating prompt (parity with iOS)
                connectViewModel.requestReview = {
                    Task {
                        if let device = deviceManager.device {
                            if device.getShouldShowRatingDialog() {
                                device.setCanShowRatingDialog(false)
                                try await Task.sleep(for: .seconds(2))
                                requestReview()
                            }
                        }
                    }
                }
            }

            // statistics and dns detail sheets (store subscription isolated in the modifier);
            // the dns sheet's "Change location" shows the location table
            .modifier(ConnectStatsSheets(
                presentedStatsSheet: $presentedStatsSheet,
                openLocations: { isProviderTableVisible = true }
            ))
            // a Home Screen widget tap: provider details or client contracts
            .onReceive(deepLinkRouter.$pending) { _ in
                presentWidgetDestination()
            }
            .onAppear {
                presentWidgetDestination()
            }
            // referrals: the Account section's screen, unchanged, in a sheet,
            // with the screens' objects (its gold panel reads the device
            // manager)
            .signedInSheet(isPresented: $isPresentedReferrals) {
                ReferralsSheet(
                    sdkApi: api,
                    referralLinkViewModel: referralLinkViewModel,
                    dismiss: { isPresentedReferrals = false }
                )
                .frame(minWidth: KitSpace.dialogWide, minHeight: 640)
            }
            // "About your data", from the usage bar and the out-of-balance notice
            .dataInfoSheet(isPresented: $isPresentedDataInfo, isPro: isPro)
            .computeBalanceSheet(isPresented: $isPresentedComputeBalance, urApiService: urApiService)
            // the device list, from the client limit notice and the Pro
            // features notice: removing a device frees a slot, and the sdk
            // ends this device's hold. Once it closes the Pro features are
            // read again, as a removal can take the last SOCKS or WireGuard
            // proxy, and its Get Pro opens the upgrade sheet then: a
            // presentation made while another one dismisses can be dropped
            .sheetOffTheFold(isPresented: $isPresentedManageDevices, onDismiss: {
                proFeaturesNoticeStore.refresh()
                if opensUpgradeAfterManageDevices {
                    opensUpgradeAfterManageDevices = false
                    // the device list's Get Pro is its Pro features notice's:
                    // SOCKS, WireGuard and OpenVPN proxies, however the list
                    // opened (it was tagged client_limit)
                    connectViewModel.presentUpgradeSheet(.featureGate(SdkPaywallFeatureProxyProtocol))
                }
            }) {
                if let device = deviceManager.device {
                    ManageDevicesSheet(
                        store: ManageDevicesStore.forDevice(device),
                        openUpgrade: {
                            opensUpgradeAfterManageDevices = true
                            isPresentedManageDevices = false
                        },
                        dismiss: { isPresentedManageDevices = false }
                    )
                    .environmentObject(ThemeManager.sheet)
                }
            }
            // the Advanced editor, from the Advanced row. Its Pro switches
            // close it and open the upgrade sheet once it has closed: a
            // presentation made while another one dismisses can be dropped
            .sheetOffTheFold(isPresented: $isPresentedAdvanced, onDismiss: {
                if let entry = upgradeAfterAdvanced {
                    upgradeAfterAdvanced = nil
                    connectViewModel.presentUpgradeSheet(entry)
                }
            }) {
                AdvancedSettingsEditor(
                    urApiService: urApiService,
                    isPro: isPro,
                    openUpgrade: { entry in
                        upgradeAfterAdvanced = entry
                        isPresentedAdvanced = false
                    },
                    dismiss: { isPresentedAdvanced = false }
                )
                .frame(minWidth: KitSpace.dialogWide, minHeight: 640)
                .environmentObject(ThemeManager.sheet)
                .environmentObject(advancedSettingsStore)
                .environmentObject(connectViewModel)
            }
            // the hold ended (a removal or Get Pro admitted the device, or the
            // connection request ended): back to the connect screen
            .onChange(of: connectViewModel.clientLimitHold) { hold in
                if hold == nil {
                    isPresentedManageDevices = false
                }
            }
            // upgrade subscription, with the screens' objects handed to the
            // sheet (signedInSheet), as the other plan sheets
            .signedInSheet(isPresented: $connectViewModel.isPresentedUpgradeSheet) {
                // a legacy guest adds a sign-in method to this network
                // first: a plan bought on a guest network is stranded
                GuestPurchaseGate(urApiService: urApiService) {
                    // the plans, the purchase and the per-attempt state come from
                    // the build's SubscriptionStore: StoreKit here is exactly the
                    // AppStoreSubscriptionManager path it always was
                    let subscriptionStore = self.subscriptionStore
                    UpgradeSubscriptionSheet(
                        monthlyProduct: subscriptionManager.monthlySubscription,
                        yearlyProduct: subscriptionManager.yearlySubscription,
                        yearlyTrialDays: subscriptionManager.yearlyTrialDays,
                        // an active welcome offer through the store's offer
                        // path (the App Store offer code), as on the
                        // onboarding surfaces; without it the sheet dropped
                        // the offer
                        redeemOffer: WelcomeOfferSurface.sheetRedeemsOffer(distribution: .current)
                            ? { offer in
                                Task {
                                    await subscriptionStore.redeemOffer(offer, onSuccess: {
                                        subscriptionBalanceViewModel.startPolling()
                                    })
                                }
                            }
                            : nil,
                        purchaseUnavailable: { subscriptionManager.reportProductsUnavailable() },
                        presentationOverride: subscriptionStore.presentation(
                            tier: subscriptionBalanceViewModel.priceTier,
                            offer: subscriptionBalanceViewModel.onboardingOffer,
                            storefrontCountryName: subscriptionBalanceViewModel.storefrontCountryName
                        ),
                        purchasePlan: { plan in

                            Task {
                                // errors render inline via purchaseError
                                await subscriptionStore.purchase(
                                    plan: plan,
                                    onSuccess: {
                                        subscriptionBalanceViewModel.startPolling()
                                    }
                                )
                            }

                        },
                        purchaseWithoutTrial: { shown in
                            Task {
                                await subscriptionStore.purchaseWithoutTrial(shown: shown, onSuccess: {
                                    subscriptionBalanceViewModel.startPolling()
                                })
                            }
                        },
                        checkout: subscriptionStore.checkoutView,
                        isPurchasing: subscriptionStore.isPurchasing,
                        purchaseSuccess: subscriptionStore.purchaseSuccess,
                        purchaseConfirmed: subscriptionStore.purchaseConfirmed(isPro: deviceManager.isPro),
                        purchasePending: subscriptionStore.purchasePending,
                        purchaseConfirmationTimedOut: subscriptionBalanceViewModel.purchaseConfirmationTimedOut,
                        purchaseError: subscriptionStore.purchaseError,
                        purchaseRetryPlan: subscriptionStore.purchaseRetryPlan,
                        purchaseRetrySkipsTrial: subscriptionStore.purchaseRetrySkipsTrial,
                        productsLoadFailed: subscriptionStore.plansLoadFailed,
                        retryFetchProducts: {
                            subscriptionStore.retryLoadPlansIfNeeded(storefrontCountry: subscriptionBalanceViewModel.storefrontCountry)
                        },
                        restorePurchases: {
                            Task {
                                if await subscriptionStore.restorePurchases() == .restored {
                                    subscriptionBalanceViewModel.startPolling()
                                }
                            }
                        },
                        isRestoringPurchases: subscriptionStore.isRestoringPurchases,
                        restoreMessage: subscriptionStore.restoreResultMessage,
                        purchaseConfirmingTitle: subscriptionStore.purchaseConfirmingTitle,
                        purchaseConfirmingMessage: subscriptionStore.purchaseConfirmingMessage,
                        showsFreeRefresh: upgradeShowsFreeRefresh(
                            openedByStartConnectBlock: connectViewModel.upgradeOpenedByStartConnectBlock,
                            isPro: isPro
                        ),
                        outOfDataUpsell: connectViewModel.upgradeIsOutOfDataUpsell,
                        paywallEntry: connectViewModel.upgradeSheetEntry,
                        networkName: deviceManager.parsedJwt?.networkName,
                        dismiss: {
                            connectViewModel.isPresentedUpgradeSheet = false
                            // the purchase flags describe ONE attempt; letting them
                            // survive is what showed "You're premium." to a user who
                            // had not actually completed a purchase
                            subscriptionStore.resetPurchaseState()
                        }
                    )
                }
                .closesForTeamPlan(subscriptionManager.proSaleGate) {
                    connectViewModel.isPresentedUpgradeSheet = false
                    subscriptionStore.resetPurchaseState()
                }
            }

            .toolbar {
                // the slow internet pill, next to the provider list toggle
                // (apple/DELAY.md §5.3); empty while the connection is normal
                ToolbarItem(placement: .automatic) {
                    SlowInternetToolbarPill()
                }
                ToolbarItem(placement: .automatic) {
                    Button(action: {
                        withAnimation(.spring(duration: 0.3)) {
                            isProviderTableVisible.toggle()
                        }
                    }) {
                        Image("ur.symbols.tab.connect")
                            .renderingMode(.template)
                            .resizable()
                            .frame(width: 20, height: 20)
                            .help(
                                isProviderTableVisible ? "Hide Provider List" : "Show Provider List"
                            )
                    }
                    .background(
                        isProviderTableVisible
                            ? ThemePalette.faintDecorationColor : Color.clear
                    )
                    .cornerRadius(KitRadius.small)
                }
            }
        }
        
        private func updateInsufficientBalanceGuards() {
            connectViewModel.updateInsufficientBalanceGuards(
                plan: isPro ? .supporter : .none,
                isPollingSubscriptionBalance: subscriptionBalanceViewModel.isPolling
            )
        }

        private func checkTunnelStatus() {
            
            if connectViewModel.connectionStatus == .connected && !connectViewModel.tunnelConnected {
                self.displayReconnectTunnel = true
            } else {
                self.displayReconnectTunnel = false
            }
            
        }
        
    }

    struct ProviderTable: View {

        @EnvironmentObject var themeManager: ThemeManager
        let selectedProvider: SdkConnectLocation?
        let connect: (SdkConnectLocation) -> Void
        let connectBestAvailable: () -> Void

        /**
         * Provider lists
         */
        let providerCountries: [SdkConnectLocation]
        let providerDevices: [SdkConnectLocation]
        let providerRegions: [SdkConnectLocation]
        let providerCities: [SdkConnectLocation]
        let providerBestSearchMatches: [SdkConnectLocation]
        // the user's favorites (ConnectViewModel.favoriteLocations)
        var favoriteLocations: [SdkConnectLocation] = []

        @Binding var searchQuery: String

        let refresh: () -> Void
        let isLoading: Bool
        // what the list says over its rows (ProviderListStore.feedNotice)
        var feedNotice: String = SdkLocationsFeedNoticeNone
        let padding: CGFloat = 0

        var body: some View {

            List {

                if isLoading {
                    KitSpinner()
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(KitSpace.xxl)
                } else {

                    /**
                     * favorites, pinned above everything else
                     */
                    FavoriteLocationsSection(
                        favoriteLocations: favoriteLocations,
                        selectedProvider: selectedProvider,
                        connect: connect
                    )

                    /**
                     * network peers, pinned at the top
                     */
                    NetworkPeersSection(
                        selectedProvider: selectedProvider,
                        connect: connect
                    )

                    /**
                     * the sdk's notice over the location rows
                     */
                    LocationsFeedNoticeView(feedNotice: feedNotice, retry: refresh)
                    
                    /**
                     * nothing is being searched, or results are empty
                     * show "best available provider"
                     */
                    if providerBestSearchMatches.isEmpty {
                        /**
                         * best available provider
                         */
                        Section(
                            header: HStack {
                                Text("Promoted Locations")
                                    .font(themeManager.currentTheme.bodyFont)
                                    .foregroundColor(themeManager.currentTheme.textColor)
                                
                                Spacer()
                            }
                                .padding(.horizontal, padding)
                                .padding(.vertical, KitSpace.s)
                        ) {
                            
                            ProviderListItemView(
                                name: "Best available provider",
                                providerCount: nil,
                                color: Color.urCoral,
                                isSelected: false,
                                connect: {
                                    connectBestAvailable()
                                },
                                isStable: true,
                                isStrongPrivacy: false
                            )
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                        }
                        
                    }

                    if !providerBestSearchMatches.isEmpty {
                        ProviderListGroup(
                            groupName: "Best Search Matches",
                            providers: providerBestSearchMatches,
                            selectedProvider: selectedProvider,
                            connect: connect
                        )
                    }

                    if !providerCountries.isEmpty {
                        ProviderListGroup(
                            groupName: "Countries",
                            providers: providerCountries,
                            selectedProvider: selectedProvider,
                            connect: connect
                        )
                    }

                    if !providerRegions.isEmpty {
                        ProviderListGroup(
                            groupName: "Regions",
                            providers: providerRegions,
                            selectedProvider: selectedProvider,
                            connect: connect
                        )
                    }

                    if !providerCities.isEmpty {
                        ProviderListGroup(
                            groupName: "Cities",
                            providers: providerCities,
                            selectedProvider: selectedProvider,
                            connect: connect
                        )
                    }

                    if !providerDevices.isEmpty {
                        ProviderListGroup(
                            groupName: "Devices",
                            providers: providerDevices,
                            selectedProvider: selectedProvider,
                            connect: connect
                        )
                    }

                }

            }
            .accessibilityIdentifier("acceptance.provider.list")

        }
    }

//#Preview {
//    ConnectView_macOS()
//}
#endif
