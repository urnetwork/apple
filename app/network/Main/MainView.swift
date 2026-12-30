//
//  MainView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2025/01/07.
//

import SwiftUI
import URnetworkSdk

struct MainView: View {
    
    let api: SdkApi
    let urApiService: UrApiServiceProtocol
    let device: SdkDeviceRemote
    let networkId: SdkId?
    // the signed-in account's claims and capture the flag lines, the app's
    // (EarningsSessions): every window's Account screens draw this one
    let earningsSession: EarningsSession
    let logout: () -> Void
    /// out of the app alone: this device stays in its network
    let signOutOfApp: () -> Void
    // var connectViewController: SdkConnectViewController?
    let welcomeAnimationComplete: Binding<Bool>
    let introductionComplete: Binding<Bool>
    let isPro: Bool
    
    @StateObject private var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    @StateObject private var subscriptionManager: AppStoreSubscriptionManager
    /// The direct-download build's Stripe billing (idle on the App Store build; see BillingDistribution).
    @StateObject private var stripeSubscriptionStore: StripeSubscriptionStore
    #if DIRECT_DOWNLOAD
    /// The direct-download build's crypto invoice (Card, then the coin tabs:
    /// USDC on Solana, Zcash, Monero and More coins; see CryptoInvoiceStore).
    /// The App Store builds have none.
    @StateObject private var cryptoInvoiceStore: CryptoInvoiceStore
    #endif
    @StateObject private var providerListStore: ProviderListStore
    /// The Pro celebration launcher, shared by the purchase flows and the account's Pro label.
    @StateObject private var proCelebration = ProCelebrationState()
    #if !DIRECT_DOWNLOAD
    @ObservedObject private var transactionMonitor = AppStoreTransactionMonitor.shared
    #endif
    
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject private var sidecarShell: SidecarShell
    @Environment(\.presentationActive) private var presentationActive
    
    init(
        api: SdkApi,
        device: SdkDeviceRemote,
        earningsSession: EarningsSession,
        logout: @escaping () -> Void,
        signOutOfApp: @escaping () -> Void,
        welcomeAnimationComplete: Binding<Bool>,
        networkId: SdkId?,
        introductionComplete: Binding<Bool>,
        isPro: Bool,
        // a loaded balance's Pro, to the sdk's decision (DeviceManager
        // subscriptionBalanceLoaded); answers whether to refresh the jwt
        subscriptionPlanLoaded: @escaping (Bool) -> Bool = { _ in false },
        // a balance read that failed, to the same decision (DeviceManager
        // subscriptionBalanceFailed): the plan is not known, never Free
        subscriptionPlanFailed: @escaping () -> Void = {}
    ) {
        self.api = api
        self.logout = logout
        self.signOutOfApp = signOutOfApp
        self.device = device
        self.networkId = networkId
        self.earningsSession = earningsSession
        let urApiService = UrApiService(api: api)
        self.urApiService = urApiService
        self.welcomeAnimationComplete = welcomeAnimationComplete
        self.introductionComplete = introductionComplete
        _subscriptionBalanceViewModel = StateObject(
            wrappedValue: SubscriptionBalanceViewModel(
                urApiService: urApiService,
                refreshJwt: {
                    do {
                        print("trying to refresh JWT")
                        try device.refreshToken(0)
                    } catch {
                        print("error refreshing token: \(error)")
                    }
                },
                planLoaded: subscriptionPlanLoaded,
                planReadFailed: subscriptionPlanFailed,
                // the warning is remembered in the signed-in space's local
                // state, so it shows once per threshold per balance period,
                // and is over as soon as new data arrives. The second rule is
                // asked after the first: a warning this balance returned is
                // not over
                lowDataWarning: { result in
                    let localState = device.getNetworkSpace()?.getAsyncLocalState()?.getLocalState()
                    let warning = SdkLowDataWarningForBalance(localState, result)
                    return LowDataWarningReading(
                        warning: warning,
                        ended: SdkLowDataWarningEndedForBalance(localState, result)
                    )
                },
                // the sdk's balance poll, foreground read and purchase
                // confirmation for this session (closed with it)
                balanceController: SdkSubscriptionBalance(api: api),
                // the payment failed notice, the trial and its reminder, for
                // this session (closed with it)
                subscriptionState: SubscriptionStateTracker(
                    api: api,
                    cryptoPaySupported: BillingDistribution.current.sellsCrypto
                )
            )
            
        )
        self.isPro = isPro
        _subscriptionManager = StateObject(wrappedValue: AppStoreSubscriptionManager(networkId: networkId))
        _stripeSubscriptionStore = StateObject(wrappedValue: StripeSubscriptionStore(api: api))
        #if DIRECT_DOWNLOAD
        // on the device: the invoice is saved in its network space's local
        // state, which a sign-out clears, and the controller closes with it
        _cryptoInvoiceStore = StateObject(wrappedValue: CryptoInvoiceStore(device: device))
        #endif
        // the default profile's post-quantum setting until the device's
        // arrives (body's onReceive), so the first request lists under it
        _providerListStore = StateObject(wrappedValue: ProviderListStore(
            urApiService: urApiService,
            postQuantumEncryption: SdkDefaultPostQuantumEncryption.boolValue
        ))
    }
    
    /// What the stores and the confirmation poll read of each other and of the
    /// account: the network a purchase is for, whether the account is Pro
    /// already, and a payment's credit.
    private func connectPurchases() {
        let deviceManager = self.deviceManager
        let appStore = subscriptionManager
        let stripe = stripeSubscriptionStore
        let balance = subscriptionBalanceViewModel
        appStore.signedInNetworkId = { [weak deviceManager] in deviceManager?.parsedJwt?.networkId }
        appStore.accountIsPro = { [weak deviceManager] in deviceManager?.isPro ?? false }
        stripe.accountIsPro = { [weak deviceManager] in deviceManager?.isPro ?? false }
        appStore.onPurchaseCredited = { [weak balance] in balance?.purchaseCredited() }
        stripe.onPurchaseCredited = { [weak balance] in balance?.purchaseCredited() }
        // the App Store sells no Pro to a Team: its own plan's page opens
        // instead, which a closed shell hasn't got
        appStore.proSaleGate.canBuyPro = { [weak balance] in balance?.canBuyPro() ?? false }
        LimitWords.sellsBiggerPlan = { [weak balance, weak deviceManager] in
            deviceManager?.isPro == false && balance?.canBuyPro() ?? false
        }
        appStore.proSaleGate.openTeamPlan = { [weak deepLinkRouter, weak sidecarShell] in
            guard let deepLinkRouter, sidecarShell?.screen.isOpen == true else { return false }
            deepLinkRouter.open(.place(.account([.sidecar(.team(.plan))])))
            return true
        }
        // a sign out of a guest that has paid asks first
        balance.onAsksBeforeSignOut = { [weak deviceManager] asks in
            GuestPaidSignOut.shared.read(networkId: deviceManager?.parsedJwt?.networkId?.idStr, asks: asks)
        }
        balance.purchaseAwaitsCredit = { [weak appStore, weak stripe] in
            (appStore.map { $0.purchaseSuccess && $0.purchaseAwaitsCredit } ?? false)
                || (stripe.map { $0.purchaseSuccess && $0.purchaseAwaitsCredit } ?? false)
        }
        balance.onPurchaseConfirmed = { [weak appStore, weak stripe] in
            appStore?.purchaseCreditSeen()
            stripe?.purchaseCreditSeen()
        }
    }

    var body: some View {
        
        Group {
         
            switch welcomeAnimationComplete.wrappedValue {
                case false:
                    WelcomeAnimation(
                        welcomeAnimationComplete: self.welcomeAnimationComplete,
                        subscriptionBalanceLoading: self.subscriptionBalanceViewModel.isLoading
                    )
                case true:
                
                    #if os(iOS)
                    MainTabView(
                        api: api,
                        urApiService: urApiService,
                        device: device,
                        networkId: networkId,
                        earningsSession: earningsSession,
                        logout: self.logout,
                        providerStore: providerListStore,
                        introductionComplete: introductionComplete,
                    //                            currentPlan: subscriptionBalanceViewModel.currentPlan,
                        errorFetchingSubscriptionBalance: subscriptionBalanceViewModel.errorFetchingSubscriptionBalance,
                        isPro: isPro
                    )
                    #elseif os(macOS)
                    MainNavigationSplitView(
                        api: api,
                        urApiService: urApiService,
                        device: device,
                        networkId: networkId,
                        earningsSession: earningsSession,
                        logout: self.logout,
                        providerListStore: providerListStore,
                        introductionComplete: introductionComplete,
                        errorFetchingSubscriptionBalance: subscriptionBalanceViewModel.errorFetchingSubscriptionBalance,
                        isPro: isPro
                    )
                    #endif
                
            }
            
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(themeManager.currentTheme.backgroundColor)
        // an api call that could not reach URnetwork offers the connection
        // region picker; it never changes the region by itself
        .overlay(CantReachUrnetworkOverlay())
        // The celebration draws in its own clear overlay rather than wrapping
        // this view. The pixelation is a RASTER-LAYER filter: SwiftUI has to
        // render the filtered content into an offscreen layer, and content
        // backed by UIKit -- which the tab view below is -- cannot go into
        // one, so the whole subtree is replaced by the unsupported-view
        // placeholder. Wrapping nothing keeps the confetti, which is plain
        // SwiftUI, and costs only the mosaic over the root.
        //
        // allowsHitTesting is OUTSIDE the layer on purpose: Color.clear is
        // hit-testable, so without it the app renders perfectly and ignores
        // every touch -- a worse fault than the placeholder, and one a
        // screenshot cannot show.
        .overlay(
            Color.clear
                .proCelebrationLayer()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        )
        .hasComputePlans(api: api, urApiService: urApiService)
        .bringsSidecarBack(urApiService: urApiService, signOut: signOutOfApp)
        // a guest that has paid adds a sign-in: asked after the payment, at
        // every start and before a sign out. Inside the objects below, which
        // it reads and hands on
        .modifier(GuestPaidSignInPresenter(
            urApiService: urApiService,
            welcoming: !welcomeAnimationComplete.wrappedValue
        ))
        .environmentObject(subscriptionBalanceViewModel)
        .environmentObject(subscriptionManager)
        .environmentObject(stripeSubscriptionStore)
        #if DIRECT_DOWNLOAD
        .environmentObject(cryptoInvoiceStore)
        #endif
        .environmentObject(proCelebration)
        .onAppear {
            connectPurchases()
            subscriptionBalanceViewModel.setActive(presentationActive)
            #if DIRECT_DOWNLOAD
            // the invoice polls only while it shows and the app is active
            cryptoInvoiceStore.setAppActive(presentationActive)
            // launch: a saved invoice that isn't paid gets the account row
            cryptoInvoiceStore.resume()
            #endif

            /**
             * Catch-up for transactions that arrived BEFORE this view existed:
             * the process-scoped AppStoreTransactionMonitor reports (and, on a
             * terminal server answer, finishes) transactions from launch, and
             * the manager's init replays the monitor's state through its
             * per-network gate. If a matching transaction was already credited
             * (e.g. an Ask to Buy approval or a cross-device purchase
             * delivered while logged out), the sequence is already non-zero
             * here — and onChange below will never fire for it. Start the
             * confirmation poll now.
             */
            if 0 < subscriptionManager.transactionUpdateSequence {
                subscriptionBalanceViewModel.startPolling()
            }
        }
        .onChange(of: presentationActive) { active in
            subscriptionBalanceViewModel.setActive(active)
            #if DIRECT_DOWNLOAD
            cryptoInvoiceStore.setAppActive(active)
            #endif
        }
        .onDisappear {
            subscriptionBalanceViewModel.setActive(false)
            #if DIRECT_DOWNLOAD
            cryptoInvoiceStore.setAppActive(false)
            #endif
        }
        .onChange(of: subscriptionManager.transactionUpdateSequence) { _ in
            /**
             * StoreKit delivered a transaction outside of an in-app purchase flow: an
             * Ask to Buy approval that came through later, a purchase made on another
             * device, a renewal — anything that completed while the app was closed.
             *
             * This used to do NOTHING. The transaction listener starts at init, but the
             * callback it invoked (`onPurchaseSuccess`) is only assigned inside
             * `purchase()`. So on a fresh launch it was nil: StoreKit handed us the
             * transaction, we finished it, and the app never noticed. The user's purchase
             * had completed and they were still on the free plan, with nothing to explain
             * why.
             *
             * Poll: the server learns of the purchase by webhook, so give it a moment and
             * pick up the entitlement.
             */
            subscriptionBalanceViewModel.startPolling()
        }
        .onReceive(deviceManager.$postQuantumEncryption) { postQuantumEncryption in
            /**
             * The location list lists what the profile the app connects with
             * can reach: with post-quantum encryption on, only the locations
             * with post-quantum supply (the sdk's LocationsViewController).
             * The publisher sends the current setting first, then each change.
             */
            providerListStore.setPostQuantumEncryption(postQuantumEncryption)
        }
        .onChange(of: stripeSubscriptionStore.guestSignInRequiredSequence) { _ in
            /**
             * The server refused a Stripe purchase for a legacy guest network
             * the app did not know was one: marked a guest, the purchase's
             * GuestPurchaseGate opens the add-sign-in sheet instead of an error.
             */
            subscriptionBalanceViewModel.serverRefusedGuestPurchase()
        }
        .onChange(of: stripeSubscriptionStore.purchaseRefusal) { refusal in
            /**
             * The server refused the card payment the confirmation poll waits
             * on (a yearly trial whose card failed its CVC check): no Pro is
             * coming, so the poll ends now rather than giving up later and
             * saying the purchase may still land. An open sheet shows the
             * refusal with Try again in place of the confirming screen; the
             * user may have closed it, so the app's overlay says it too, as it
             * does for a give-up (not while another purchase is open).
             */
            guard let refusal else { return }
            subscriptionBalanceViewModel.cancelPurchaseConfirmation()
            if let message = refusal.message {
                snackbarManager.showSnackbar(message: message)
            }
        }
        #if DIRECT_DOWNLOAD
        .onChange(of: cryptoInvoiceStore.guestSignInRequiredSequence) { _ in
            // the same refusal for a crypto invoice
            subscriptionBalanceViewModel.serverRefusedGuestPurchase()
        }
        .onChange(of: cryptoInvoiceStore.paidSequence) { _ in
            /**
             * A crypto invoice was paid (credited): what a card purchase's
             * success does, the confirmation poll, which reads the balance
             * and refreshes the jwt to Pro.
             */
            subscriptionBalanceViewModel.startPolling()
        }
        #endif
        #if !DIRECT_DOWNLOAD
        .onChange(of: transactionMonitor.wrongNetworkSequence) { _ in
            /**
             * A delivered transaction reported `wrong_network`: it is real and
             * was finished (the network it was purchased under gets its credit
             * via the webhook/reconciler), but it belongs to a DIFFERENT
             * network than this session. It must not start this network's
             * poll — but it must not vanish silently either.
             */
            snackbarManager.showSnackbar(message: String(localized: "Your subscription was purchased under a different account. Log in to that account to use it."))
        }
        #endif
        .onChange(of: subscriptionBalanceViewModel.purchaseConfirmationTimedOut) { timedOut in
            /**
             * The confirmation poll gave up without the server confirming the
             * purchase (finding A2). The upgrade sheet shows this state when it
             * is still open — but the user may have dismissed it minutes ago,
             * so also surface it on the app's global overlay. The purchase is
             * still likely to land: the background poll and the next launch
             * pick it up.
             */
            if timedOut {
                snackbarManager.showSnackbar(message: String(localized: "We couldn't confirm your purchase yet. If you completed checkout, your plan will update automatically in a few minutes — there's no need to buy again."))
            }
        }
    }
}

struct ErrorLoadingSubscriptionBalanceView: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    let reload: () -> Void
    let isLoading: Bool
    
    var body: some View {
        
        NavigationStack {
            
            VStack(alignment: .leading) {
                
                HStack(alignment: .center) {
                 
                    Image("ur.symbols.unstable")
                        .renderingMode(.template)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 64)
                        .clipped()
                    
                }
                .frame(maxWidth: .infinity)
                
                Spacer().frame(height: KitSpace.xxl)
                
                Text(
                    "Error loading your account plan."
                )
                .font(themeManager.currentTheme.secondaryTitleFont)
                
                
                Text("Please try again.")
                    .font(themeManager.currentTheme.bodyFont)
                
                Spacer().frame(height: KitSpace.l)
                
                UrButton(
                    text: "Retry",
                    action: reload,
                    enabled: !isLoading,
                    isProcessing: isLoading
                )
                
                Spacer().frame(height: KitSpace.s)
                
                Text("If the problem persists, contact us at [support@ur.io](mailto:support@ur.io) or [join our Discord](https://discord.com/invite/RUNZXMwPRK) for direct support.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                
            }
            .padding(KitSpace.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themeManager.currentTheme.backgroundColor)
            
        }

    }
    
}

struct WelcomeAnimation: View {
    
    @Binding var welcomeAnimationComplete: Bool
    let subscriptionBalanceLoading: Bool
    
    
    @State private var opacity: Double = 1
    @EnvironmentObject var themeManager: ThemeManager
    
    @State private var globeSize: CGFloat = 256
    @State private var welcomeOffset: CGFloat = 400
    @State private var backgroundOpacity: Double = 0
    
    var body: some View {
        
        GeometryReader { geometry in
            
            let size = geometry.size
         
            ZStack {
                
                Image("OnboardingBackground")
                    .resizable()
                    .scaledToFill()
                    .frame(minWidth: 0, minHeight: 0)
                    .ignoresSafeArea()
                    .opacity(backgroundOpacity)
                
                VStack(spacing: -2) {
                    
                    // top overlay
                    Rectangle()
                        .fill(.urBlack)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .ignoresSafeArea(edges: .top)
                    
                    
                    VStack(spacing: -2) {
                        
                        HStack(spacing: -2) {
                            // left overlay
                            Rectangle()
                                .fill(.urBlack)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            
                            // mask
                            Image("GlobeMask")
                                .renderingMode(.template)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: globeSize + 2, height: globeSize + 2)
                                .offset(x: -1, y: -1)
                                .foregroundColor(.urBlack)
                            
                            // right overlay
                            Rectangle()
                                .fill(.urBlack)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        
                    }
                    .frame(maxWidth: .infinity, maxHeight: globeSize)
                    
                    // bottom overlay
                    Rectangle()
                        .fill(.urBlack)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .ignoresSafeArea(edges: .bottom)
                    
                    
                }
                .position(x: size.width / 2, y: size.height / 2)

                // Welcome message overlay
                VStack {
                    
                    Spacer()
                 
                    VStack {
                        
                        HStack {
                            Image("ur.symbols.globe")
                            Spacer()
                        }
                        
                        HStack {
                            Text("Nicely done.")
                                .font(themeManager.currentTheme.titleCondensedFont)
                                .foregroundColor(themeManager.currentTheme.inverseTextColor)
                            
                            Spacer()
                        }
                        
                        HStack {
                            Text("Step into the internet as it should be.")
                                .font(themeManager.currentTheme.secondaryTitleFont)
                                .foregroundColor(themeManager.currentTheme.inverseTextColor)
                            
                            Spacer()
                        }
                        
                        UrButton(
                            text: "Enter",
                            action: {
                                handleExit()
                            },
                            style: .secondary,
                            enabled: !subscriptionBalanceLoading,
                            isProcessing: subscriptionBalanceLoading,
                        )
                        .accessibilityIdentifier("acceptance.welcome.enter")
                        
                    }
                    .frame(maxWidth: .infinity)
                    .padding(KitSpace.l)
                    .background(ThemePalette.paleYellowCardColor)
                    .cornerRadius(KitRadius.group)
                    .padding(KitSpace.l)
                    
                }
                .frame(maxWidth: 400)
                .offset(y: welcomeOffset) // Apply the offset to move the VStack offscreen
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
                        withAnimation(.easeInOut) {
                            welcomeOffset = 0 // Slide the VStack up onscreen
                        }
                    }
                }
                
            }
            .background(themeManager.currentTheme.tintedBackgroundBase)
            .opacity(opacity)
            .onAppear {
                
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    withAnimation(.easeIn) {
                        backgroundOpacity = 1
                    }
                }
                
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                    expandMask(size: size)
                }
                
            }
            
        }
        
    }
    
    private func expandMask(size: CGSize) {
        let targetSize = max(size.width, size.height) * 1.5 // ensure the mask is larger than the screen
        withAnimation(.easeInOut(duration: 2.0)) {
            globeSize = targetSize
        }
    }
    
    private func handleExit() {
        

        withAnimation(.easeInOut) {
            welcomeOffset = 400
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            withAnimation(.easeOut(duration: 1.0)) {
                opacity = 0.0
            }
            
        }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            welcomeAnimationComplete = true
        }
        
    }
    
}

#Preview {
    
    let themeManager = ThemeManager.shared
    
    VStack {
        WelcomeAnimation(
            welcomeAnimationComplete: .constant(false),
            subscriptionBalanceLoading: false
        )
    }
    .environmentObject(themeManager)
    .background(themeManager.currentTheme.backgroundColor)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
}
