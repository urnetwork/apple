//
//  EarningsView.swift
//  URnetwork
//
//  The points-first Earnings screen. Points are URnetwork's own system and
//  always the headline: the total, the breakdown and the per-epoch history.
//  Connecting a Bittensor coldkey adds the subnet layer: the history rows gain
//  SN25α, the unclaimed tile appears and claims go straight from this device
//  to the settlement vault. The settlement v2 balances show in a tile of
//  their own beside it, with their own claim. The network payout consent names
//  the coldkey one signature by the network's owner pays every provider of the
//  network to. Alpha is not retroactive. Providers are paid in SN25α only:
//  USDC payouts ended on 2026-11-12, and the screen has no USDC wallet. The
//  payout consent card sits above the wallet card, since a network without a
//  consent is one tap away from earning (apple/BTEASY.md): the SDK's payout key
//  flow behind it makes the key, and a banner stays while its phrase isn't
//  saved.
//

import SwiftUI
import URnetworkSdk

struct EarningsView: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @EnvironmentObject var throughputStore: ThroughputStore
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject var providerStatusStore: ProviderStatusStore
    @EnvironmentObject var claimStore: Top200ClaimStore

    let navigate: (AccountNavigationPath) -> Void
    @ObservedObject var accountPointsStore: AccountPointsStore
    let networkReliabilityWindow: NetworkReliabilityReading?
    let fetchNetworkReliability: () async -> Void
    @ObservedObject var viewModel: EarningsViewModel
    /// the jwt's claim or the server's: a guest gets no key
    let isGuest: Bool
    /// a new conversion screen's controller, on this device
    let makeConvert: () -> BittensorConverting

    @StateObject private var connectFlow: ConnectBittensorWalletFlow
    @StateObject private var consentFlow: NetworkConsentFlow
    @StateObject private var keyModel: BittensorKeyModel
    @State private var presentConnectSheet = false
    @State private var presentClaimSheet = false
    @State private var presentLedgerClaimSheet = false
    @State private var presentConsentSheet = false
    /// the consent sheet opened from Change wallet, which offers a key on this
    /// device too; Use a wallet I already have opens it as it always was
    @State private var consentSheetOffersKey = false
    /// Create a key on this device was tapped in that sheet: the one tap, with
    /// its warning, once the sheet is gone
    @State private var createKeyAfterConsentSheet = false
    @State private var presentRelayClaimSheet = false
    /// the payout wallet's disconnect (WalletDisconnectSheet)
    @State private var presentWalletDisconnectSheet = false
    /// Convert to TAO, from the payout card (BittensorConvertScreen)
    @State private var presentConvertSheet = false
    // the Top 200 tile is in the stack: a Claim on Earnings scroll waits for it
    @State private var top200TileShown = false
    // the tile, among the views that show the claim
    @State private var top200TileView = UUID()

    init(
        navigate: @escaping (AccountNavigationPath) -> Void,
        accountPointsStore: AccountPointsStore,
        networkReliabilityWindow: NetworkReliabilityReading?,
        fetchNetworkReliability: @escaping () async -> Void,
        viewModel: EarningsViewModel,
        consentClient: NetworkConsentClient,
        isGuest: Bool = false,
        makeKeyFlow: @escaping () -> BittensorKeyFlowing = { BittensorKeyPreviewFlow() },
        makeConvert: @escaping () -> BittensorConverting = { BittensorConvertPreview() }
    ) {
        self.navigate = navigate
        self.accountPointsStore = accountPointsStore
        self.networkReliabilityWindow = networkReliabilityWindow
        self.fetchNetworkReliability = fetchNetworkReliability
        self.viewModel = viewModel
        self.isGuest = isGuest
        self.makeConvert = makeConvert
        _keyModel = StateObject(wrappedValue: BittensorKeyModel(flow: makeKeyFlow()))
        _connectFlow = StateObject(wrappedValue: ConnectBittensorWalletFlow(
            client: viewModel.client,
            connect: { address, signature, message in
                try await viewModel.connectWallet(coldkeySs58: address, signature: signature, message: message)
            }
        ))
        _consentFlow = StateObject(wrappedValue: NetworkConsentFlow(client: consentClient))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: KitSpace.l) {

                    // until the key's phrase is saved
                    if keyModel.card.backupReminder {
                        BittensorKeyBackupBanner(open: keyModel.openKeyScreen)
                    }

                    // the payout card leads while it needs action: no consent,
                    // or setup cut short
                    if keyModel.card.showsKeyPath {
                        payoutCard
                    }

                    AccountPointsBreakdown(
                        netPoints: accountPointsStore.netPoints,
                        providingPoints: accountPointsStore.providingPoints,
                        referralPoints: accountPointsStore.referralPoints,
                        multiplierPoints: accountPointsStore.multiplierPoints,
                        reliabilityPoints: accountPointsStore.reliabilityPoints,
                        load: accountPointsStore.load,
                        retry: {
                            Task {
                                await accountPointsStore.fetchAccountPoints()
                            }
                        },
                        payoutLine: viewModel.payoutLine(
                            nowMillis: Int64(Date().timeIntervalSince1970 * 1000),
                            formatTime: { SnPayoutLine.formatTime($0) },
                            localKeyPaid: keyModel.card.paysKeyOnThisDevice
                        ),
                        claim: {
                            viewModel.resetClaimProgress()
                            presentClaimSheet = true
                        },
                        setColdkey: {
                            connectFlow.reset()
                            presentConnectSheet = true
                        }
                    )

                    if let tile = viewModel.top200Tile {
                        Top200Tile(
                            tile: tile,
                            claim: claimStore.info,
                            tapClaim: claimStore.tap,
                            openClaim: {
                                navigate(.top200Claim)
                            },
                            sign: {
                                navigate(.top200Sign(nil))
                            },
                            seeBoard: {
                                deepLinkRouter.openProtocolLeaderboard()
                            }
                        )
                        .id(EarningsScrollAnchor.top200)
                        .onAppear {
                            top200TileShown = true
                            claimStore.setVisible(true, view: top200TileView)
                            scrollToTop200IfAsked(proxy)
                        }
                        .onDisappear {
                            top200TileShown = false
                            claimStore.setVisible(false, view: top200TileView)
                        }
                    }

                    if !keyModel.card.showsKeyPath {
                        payoutCard
                    }

                    BittensorWalletCard(
                        wallet: viewModel.wallet,
                        localKey: BittensorWalletCardLocalKey(card: keyModel.card),
                        shortAddress: viewModel.client.shortSs58,
                        connect: {
                            connectFlow.reset()
                            presentConnectSheet = true
                        },
                        loadFailed: viewModel.walletLoadFailed,
                        retry: {
                            Task {
                                await viewModel.refresh()
                            }
                        },
                        disconnect: walletDisconnect,
                        noPayoutWallet: viewModel.noPayoutWallet
                    )

                    if viewModel.hasWallet {
                        // the first claim tile carries the claim card's disclaimer
                        UnclaimedAlphaTile(
                            total: viewModel.claimsTotal,
                            claimableEpochs: viewModel.claimableClaims.count,
                            claimEnabled: viewModel.claimTileEnabled,
                            claim: {
                                viewModel.resetClaimProgress()
                                presentClaimSheet = true
                            },
                            fundsDisclaimer: keyModel.card.claimFundsDisclaimer,
                            readFailure: viewModel.claimsReadFailure
                        )
                    }

                    // settlement v2, separate from the v1 claims above: URnetwork
                    // claims it for every consented network (the claim relay), and
                    // the device's own claim stays as the fallback
                    if let ledgerTile = viewModel.ledgerTileWithRelay {
                        SnLedgerTile(
                            presentation: ledgerTile,
                            claim: {
                                viewModel.resetLedgerClaimProgress()
                                presentLedgerClaimSheet = true
                            },
                            relay: viewModel.claimStatus,
                            claimNow: {
                                viewModel.resetClaimNow()
                                presentRelayClaimSheet = true
                            },
                            selfClaim: {
                                viewModel.resetLedgerClaimProgress()
                                presentLedgerClaimSheet = true
                            },
                            fundsDisclaimer: viewModel.hasWallet ? SdkBittensorFundsDisclaimerNone : keyModel.card.claimFundsDisclaimer,
                            ctfWins: viewModel.ctfWins
                        )
                    }

                    historySection

                    providerCard
                }
                .padding(.horizontal, KitSpace.l)
                .padding(.vertical, KitSpace.l)
                .tabletReadableColumn()
            }
            // the Protocol leaderboard's Claim on Earnings lands at the tile
            .onReceive(deepLinkRouter.$pendingEarningsTop200Scroll) { pending in
                if pending {
                    scrollToTop200IfAsked(proxy)
                }
            }
            // the Top 200 screen's Set up payouts lands at the payout card
            .onReceive(deepLinkRouter.$pendingEarningsPayoutScroll) { pending in
                if pending, deepLinkRouter.consumeEarningsPayoutScroll() {
                    DispatchQueue.main.async {
                        withAnimation {
                            proxy.scrollTo(EarningsScrollAnchor.payouts, anchor: .top)
                        }
                    }
                }
            }
            // Back up first, and the reminder's notification, open the Key screen
            .onReceive(deepLinkRouter.$pendingEarningsKeyScreen) { pending in
                if pending, deepLinkRouter.consumeEarningsKeyScreen() {
                    keyModel.openKeyScreen()
                }
            }
        }
        .onDisappear {
            // a scroll the tile never showed for is not kept for a later visit
            deepLinkRouter.cancelEarningsTop200Scroll()
            // The callbacks onAppear installs hold this view, and with it the
            // models that hold them and the view model: they go with the
            // visit, as the next visit installs them again. Kept, they would
            // keep the view model, and the signed-in session it reads its
            // claims from, past leaving Account on macOS and past a sign-out.
            // The sheets they serve are this view's own, so it is on screen
            // while any of those is up; a consent read still out when it goes
            // is read again by the next visit (.task), a link that lands
            // meanwhile is handed on when it is back (BittensorKeyModel
            // .onLinked), and a consent on its way when the key model goes
            // finishes (BittensorKeyFlowEnd).
            consentFlow.onStatusRead = { _, _ in }
            keyModel.onLinked = nil
            connectFlow.onConnected = { _ in }
            consentFlow.onSigned = {}
        }
        .refreshable {
            await refresh()
        }
        .task {
            if !viewModel.loadedOnce {
                await refresh()
            } else {
                // the view model outlives this visit, the consent flow does
                // not: a new visit reads the consent again
                await consentFlow.refreshStatus()
                syncKeyModelWithEarnings()
            }
        }
        .onChange(of: isGuest) { isGuest in
            keyModel.setGuest(isGuest)
        }
        .onAppear {
            // the key's flow works from the same consent read, and a consent
            // it got accepted is read again with everything it changes
            consentFlow.onStatusRead = { status, fromEpoch in
                keyModel.consentRead(status, fromEpoch: fromEpoch)
            }
            keyModel.onLinked = {
                Task {
                    await refresh()
                }
            }
            keyModel.visit(isGuest: isGuest)
            connectFlow.onConnected = { _ in
                presentConnectSheet = false
                snackbarManager.showSnackbar(message: String(localized: "Connected"))
            }
            // the card shows the new consent
            consentFlow.onSigned = {
                presentConsentSheet = false
            }
        }
        .onOpenURL { url in
            handleDeepLink(url)
        }
        .sheetOffTheFold(isPresented: $presentConnectSheet, onDismiss: {
            connectFlow.reset()
        }) {
            ConnectBittensorWalletSheet(
                flow: connectFlow,
                dismiss: { presentConnectSheet = false }
            )
            .environmentObject(ThemeManager.sheet)
            #if os(iOS)
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
            #elseif os(macOS)
            .frame(minWidth: KitSpace.dialog, minHeight: 320)
            #endif
        }
        .sheetOffTheFold(isPresented: $presentClaimSheet) {
            ClaimAlphaSheet(
                viewModel: viewModel,
                dismiss: { presentClaimSheet = false }
            )
            .environmentObject(ThemeManager.sheet)
            #if os(iOS)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            #elseif os(macOS)
            .frame(minWidth: KitSpace.dialogWide, minHeight: 560)
            #endif
        }
        .sheetOffTheFold(isPresented: $presentLedgerClaimSheet) {
            ClaimLedgerSheet(
                viewModel: viewModel,
                dismiss: { presentLedgerClaimSheet = false }
            )
            .environmentObject(ThemeManager.sheet)
            #if os(iOS)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            #elseif os(macOS)
            .frame(minWidth: KitSpace.dialogWide, minHeight: 560)
            #endif
        }
        .sheetOffTheFold(isPresented: $presentRelayClaimSheet) {
            ClaimRelaySheet(
                viewModel: viewModel,
                fundsDisclaimer: keyModel.flow.fundsDisclaimer(at: SdkBittensorFundsDisclaimerPlaceClaimSheet),
                selfClaim: {
                    presentRelayClaimSheet = false
                    viewModel.resetLedgerClaimProgress()
                    presentLedgerClaimSheet = true
                },
                dismiss: { presentRelayClaimSheet = false }
            )
            .environmentObject(ThemeManager.sheet)
            #if os(iOS)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            #elseif os(macOS)
            .frame(minWidth: KitSpace.dialogWide, minHeight: 560)
            #endif
        }
        .sheetOffTheFold(isPresented: $presentWalletDisconnectSheet) {
            WalletDisconnectSheet(
                client: viewModel.client,
                dismiss: { presentWalletDisconnectSheet = false },
                ended: { ending in
                    presentWalletDisconnectSheet = false
                    if ending == .disconnected {
                        snackbarManager.showSnackbar(message: String(localized: "Wallet disconnected. Your earnings can't be paid out until you connect a payout wallet."))
                    }
                    // the card reads the wallet again, as its retry does
                    Task {
                        await viewModel.refresh()
                    }
                }
            )
            .environmentObject(ThemeManager.sheet)
            #if os(iOS)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            #elseif os(macOS)
            .frame(minWidth: KitSpace.dialog, minHeight: 320)
            #endif
        }
        .sheetOffTheFold(isPresented: $presentConsentSheet, onDismiss: {
            consentFlow.reset()
            if createKeyAfterConsentSheet {
                createKeyAfterConsentSheet = false
                keyModel.setUpPayouts()
            }
        }) {
            NetworkConsentSheet(
                flow: consentFlow,
                connector: consentFlow.connector,
                dismiss: { presentConsentSheet = false },
                createKey: changeWalletCreatesKey,
                createKeyDisclaimer: keyModel.flow.fundsDisclaimer(at: SdkBittensorFundsDisclaimerPlaceChangeWallet)
            )
            .environmentObject(ThemeManager.sheet)
            // a signed consent on its way to the server is not abandoned
            .sheetWaits(consentFlow.stage == .submitting)
            #if os(iOS)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            #elseif os(macOS)
            .frame(minWidth: KitSpace.dialog, minHeight: 320)
            #endif
        }
        // leaving discards a phrase that is only in memory; a signed consent on
        // its way is not abandoned
        .sheetOffTheFold(isPresented: Binding(
            get: { keyModel.screen.open },
            set: { presented in
                if !presented {
                    keyModel.closeScreen()
                }
            }
        )) {
            BittensorKeyScreen(model: keyModel, dismiss: keyModel.closeScreen)
                .environmentObject(ThemeManager.sheet)
                .sheetWaits(keyModel.screen.busy)
                #if os(macOS)
                // the phrase is only in memory: closing would discard it
                .sheetHeld(keyModel.screen.saveNow)
                #endif
                #if os(iOS)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                #elseif os(macOS)
                .frame(minWidth: KitSpace.dialogWide, minHeight: 560)
                #endif
        }
        // a conversion that was sent goes on without the screen
        .sheetOffTheFold(isPresented: $presentConvertSheet) {
            BittensorConvertScreen(
                makeConvert: makeConvert,
                dismiss: { presentConvertSheet = false }
            )
            .environmentObject(ThemeManager.sheet)
            #if os(iOS)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            #elseif os(macOS)
            .frame(minWidth: KitSpace.dialogWide, minHeight: 560)
            #endif
        }
        // a key replaces the payout wallet from the next epoch: warned first,
        // and it is never the default
        .alert(
            "Replace your payout wallet?",
            isPresented: Binding(
                get: { keyModel.pendingReplacement != nil },
                set: { presented in
                    if !presented {
                        keyModel.pendingReplacement = nil
                    }
                }
            ),
            presenting: keyModel.pendingReplacement
        ) { _ in
            Button("Replace payout wallet", role: .destructive) {
                keyModel.replacementConfirmed()
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("From the next epoch, your network's earnings go to a new key on this device. Earlier earnings stay on \(viewModel.client.shortSs58(keyModel.card.address)). The network admin gets an email about this change.")
        }
        #if os(macOS)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button(action: {
                    Task {
                        await refresh()
                    }
                }) {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(viewModel.isLoading || accountPointsStore.isLoading)
            }
        }
        #endif
    }

    /// The wallet card's Disconnect wallet: a wallet connected without a
    /// signed payout consent, offered to a session that administers the
    /// network, as Change wallet is.
    private var walletDisconnect: (() -> Void)? {
        guard viewModel.walletDisconnectable, consentFlow.hasNetworkCredential else {
            return nil
        }
        return {
            presentWalletDisconnectSheet = true
        }
    }

    /// Change wallet's offer of a key on this device, while the flow offers one.
    private var changeWalletCreatesKey: (() -> Void)? {
        guard consentSheetOffersKey, keyModel.card.offersSetUp else {
            return nil
        }
        return {
            createKeyAfterConsentSheet = true
            presentConsentSheet = false
        }
    }

    /// The network's payout consent, with or without a coldkey on this device:
    /// without one, no provider of the network is paid.
    private var payoutCard: some View {
        NetworkConsentCard(
            status: consentFlow.status,
            hasNetworkCredential: consentFlow.hasNetworkCredential,
            shortAddress: viewModel.client.shortSs58,
            sign: {
                consentFlow.reset()
                consentSheetOffersKey = true
                presentConsentSheet = true
            },
            retry: {
                Task {
                    await consentFlow.refreshStatus()
                }
            },
            key: keyModel.card,
            keyActions: BittensorKeyCardActions(
                setUp: keyModel.setUpPayouts,
                saveFirst: keyModel.saveFirst,
                useWallet: {
                    consentFlow.reset()
                    consentSheetOffersKey = false
                    presentConsentSheet = true
                },
                finishSetup: keyModel.finishSetup,
                openKeyScreen: keyModel.openKeyScreen,
                reload: {
                    keyModel.visit(isGuest: isGuest)
                },
                convert: {
                    presentConvertSheet = true
                }
            )
        )
        .id(EarningsScrollAnchor.payouts)
    }

    /// Claim on Earnings asked for the Top 200 tile: once the tile is in the
    /// stack, the screen scrolls to it, and only once.
    private func scrollToTop200IfAsked(_ proxy: ScrollViewProxy) {
        guard top200TileShown, deepLinkRouter.consumeEarningsTop200Scroll() else {
            return
        }
        DispatchQueue.main.async {
            withAnimation {
                proxy.scrollTo(EarningsScrollAnchor.top200, anchor: .top)
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("History")
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                Spacer()
                if viewModel.hasWallet {
                    Text(verbatim: SnAlpha.symbol)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
            }
            .padding(.horizontal, KitSpace.xs)
            Spacer().frame(height: KitSpace.s)
            if viewModel.epochs.isEmpty {
                HStack {
                    switch viewModel.historyLoad {
                    case .loading:
                        ProgressView()
                    case .failed:
                        SectionLoadFailedView(retry: {
                            Task {
                                await viewModel.refresh()
                            }
                        })
                    case .loaded:
                        Text("No epochs yet. Points appear after your first finalized epoch.")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                    Spacer()
                }
                .padding(KitSpace.l)
                .background(themeManager.currentTheme.tintedBackgroundBase)
                .cornerRadius(KitRadius.group)
            } else {
                let claimByEpoch = viewModel.claimByEpoch
                VStack(spacing: 0) {
                    ForEach(viewModel.epochs) { epoch in
                        EpochHistoryRow(
                            epoch: epoch,
                            claim: claimByEpoch[epoch.epoch],
                            showsAlpha: viewModel.hasWallet,
                            formatAlpha: { viewModel.client.formatAlpha(rao: $0) },
                            formatEpochShare: viewModel.client.formatEpochShare
                        )
                        if epoch.id != viewModel.epochs.last?.id {
                            Divider()
                        }
                    }
                }
                .padding(.horizontal, KitSpace.l)
                .background(themeManager.currentTheme.tintedBackgroundBase)
                .cornerRadius(KitRadius.group)
            }
        }
    }

    private var providerCard: some View {
        VStack(spacing: 0) {
            // provider statistics follow the provide mode: with providing off
            // the reliability chart hides and the section says so, the same
            // gate and message as the stats section
            if providerStatisticsVisible(
                provideControlMode: deviceManager.provideControlMode,
                hasProviderStats: throughputStore.hasProviderStats
            ) {
                NetworkReliabilityView(
                    reliabilityWindow: networkReliabilityWindow
                )
                Divider()
                Spacer().frame(height: KitSpace.m)
            }
            // the extender statistics, above the provider statistics while
            // those show and the role runs (EXTENDER.md O8)
            if extenderStatsVisible {
                ExtenderStatsSection()
                Spacer().frame(height: KitSpace.m)
                Divider()
                Spacer().frame(height: KitSpace.m)
            }
            ProviderStatsSection(navigate: navigate)
        }
        .padding(.top, KitSpace.l)
        .padding(.horizontal, KitSpace.l)
        .padding(.bottom, KitSpace.s)
        .frame(maxWidth: .infinity)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
    }

    /// The provider gate above and the role running, which follows the pushed
    /// status and never the throughput tick (EXTENDER.md O4, O8).
    private var extenderStatsVisible: Bool {
        extenderStatsSectionVisible(
            provideControlMode: deviceManager.provideControlMode,
            hasProviderStats: throughputStore.hasProviderStats,
            extenderRunning: deviceManager.extenderProvideStatus.enabled
        )
    }

    private func refresh() async {
        providerStatusStore.refresh()
        async let earnings: Void = viewModel.refresh()
        async let points: Void = accountPointsStore.fetchAccountPoints()
        async let reliability: Void = fetchNetworkReliability()
        async let consent: Void = consentFlow.refreshStatus()
        (_, _, _, _) = await (earnings, points, reliability, consent)
        syncKeyModelWithEarnings()
    }

    /// What the key's flow decides from the earnings: "Payouts start next
    /// epoch", the Top 200 warning, and the one reminder.
    private func syncKeyModelWithEarnings() {
        keyModel.setTop200Registered(viewModel.top?.me.rankedRow?.fleets.isEmpty == false)
        keyModel.earningsRead(
            schedule: viewModel.schedule,
            claimable: viewModel.totalClaimableRao > 0 || viewModel.ledgerClaimableRao > 0 || (viewModel.claimStatus?.claimableRao ?? 0) > 0
        )
    }

    /// The ur.io wallet bridge comes back as a deep link with the coldkey and
    /// its signature over the connect challenge, or over the payout consent. A
    /// link reaches only the flow it belongs to, and only while that flow's
    /// sheet is up.
    private func handleDeepLink(_ url: URL) {
        switch EarningsWalletLink.route(url, bittensorSheetUp: presentConnectSheet, consentSheetUp: presentConsentSheet) {
        case .bittensor:
            handleBittensorDeepLink(url, connector: connectFlow.connector)
        case .consent:
            handleBittensorDeepLink(url, connector: consentFlow.connector)
        case nil:
            return
        }
    }

    /// The bridge hand-back goes to the SDK session, which ignores a return
    /// for another flow (purpose) or another challenge.
    private func handleBittensorDeepLink(_ url: URL, connector: BittensorWalletConnector) {
        Task {
            await connector.handleBridgeReturn(url)
        }
    }
}

/// The places on the Earnings screen a link scrolls to.
enum EarningsScrollAnchor: Hashable {
    /// the Top 200 tile (Claim on Earnings)
    case top200
    /// the payout card (the Top 200 screen's Set up payouts)
    case payouts
}

/// Which connect sheet a wallet deep link belongs to: the ur.io Bittensor
/// bridge returns to the Bittensor sheet or the payout consent sheet,
/// whichever is up. A link whose sheet is not up belongs to none, and so does
/// a Phantom or Solflare return, which only signing in and adding a sign-in
/// method take.
enum EarningsWalletLink: Equatable {
    case bittensor
    case consent

    static func route(_ url: URL, bittensorSheetUp: Bool, consentSheetUp: Bool = false) -> EarningsWalletLink? {
        guard url.host == "bittensor-sign-message" else {
            return nil
        }
        if consentSheetUp {
            return .consent
        }
        return bittensorSheetUp ? .bittensor : nil
    }
}

#Preview {
    let themeManager = ThemeManager.shared
    let board = SnTopPreviewClient()
    let client = EarningsPreviewClient(
        wallet: nil,
        top: SnTopMeResultInfo(snapshot: board.snapshot, me: board.me, tile: board.tile),
        epochs: [
            AccountEpochInfo(epoch: 42, startMillis: 1_756_000_000_000, endMillis: 1_756_600_000_000, points: 1234.5, shareBps: 71),
            AccountEpochInfo(epoch: 41, startMillis: 1_755_400_000_000, endMillis: 1_756_000_000_000, points: 980, shareBps: 65),
        ]
    )
    EarningsView(
        navigate: { _ in },
        accountPointsStore: AccountPointsStore(api: nil),
        networkReliabilityWindow: nil,
        fetchNetworkReliability: {},
        viewModel: EarningsViewModel(client: client),
        consentClient: NetworkConsentPreviewClient()
    )
    .environmentObject(themeManager)
    .environmentObject(UrSnackbarManager())
    .environmentObject(DeepLinkRouter())
    .environmentObject(Top200ClaimStore())
    .background(themeManager.currentTheme.backgroundColor)
}
