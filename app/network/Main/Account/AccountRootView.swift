//
//  AccountView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/13.
//

// StoreKit is not linked in the direct-download build (Stripe billing; see BillingDistribution)
#if !DIRECT_DOWNLOAD
import StoreKit
#endif
import SwiftUI
import URnetworkSdk

struct AccountRootView: View {
    
    @Environment(\.openURL) private var openURL
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    @ObservedObject private var betaChannel = BetaChannelGate.shared
    @EnvironmentObject var sidecarShell: SidecarShell
    @EnvironmentObject var subscriptionManager: AppStoreSubscriptionManager
    @EnvironmentObject var stripeSubscriptionStore: StripeSubscriptionStore
    #if DIRECT_DOWNLOAD
    /// The direct-download build's crypto invoice: its in-progress row here,
    /// and the upgrade sheet's method row and invoice.
    @EnvironmentObject var cryptoInvoiceStore: CryptoInvoiceStore
    /// How the change to yearly ended, read as its sheet closes.
    @State private var changeToYearlyExit = PlanChangeExit.closed
    #endif

    /// Who sells Pro in this build: StoreKit on the App Store, Stripe on the
    /// direct download (see BillingDistribution).
    private var subscriptionStore: any SubscriptionStore {
        makeSubscriptionStore(for: .current, appStore: subscriptionManager, stripe: stripeSubscriptionStore, connection: connectViewModel)
    }

    /// StoreKit's manage-subscriptions sheet (iOS; macOS opens the App Store page).
    @State private var isPresentedManageSubscriptions: Bool = false
    @State private var isPresentedDataInfo: Bool = false
    @EnvironmentObject var connectViewModel: ConnectViewModel
    /// A Pro network's plan label replays the Pro celebration.
    @EnvironmentObject var proCelebration: ProCelebrationState
    
    let navigate: (AccountNavigationPath) -> Void
    let logout: () -> Void
    let api: SdkApi
    let urApiService: UrApiServiceProtocol
    let networkName: String?
    let meanReliabilityWeight: Double
    let isPro: Bool
    // the screen shown beside the list in a regular-width window, whose row
    // is marked; nil on a phone, where the screen covers the list
    let selection: AccountNavigationPath?
    
    @StateObject private var viewModel: ViewModel = ViewModel()

    @ObservedObject var referralLinkViewModel: ReferralLinkViewModel
    @ObservedObject var accountPointsStore: AccountPointsStore

    init(
        navigate: @escaping (AccountNavigationPath) -> Void,
        logout: @escaping () -> Void,
        api: SdkApi,
        urApiService: UrApiServiceProtocol,
        referralLinkViewModel: ReferralLinkViewModel,
        accountPointsStore: AccountPointsStore,
        networkName: String?,
        meanReliabilityWeight: Double,
        isPro: Bool,
        selection: AccountNavigationPath? = nil
    ) {
        self.navigate = navigate
        self.logout = logout
        self.api = api
        self.urApiService = urApiService
        
        self.referralLinkViewModel = referralLinkViewModel
        self.accountPointsStore = accountPointsStore
        self.networkName = networkName
        self.meanReliabilityWeight = meanReliabilityWeight
        self.isPro = isPro
        self.selection = selection
    }
    
    
    /**
     * Opens the one Referrals screen. Guests create an account first, so the
     * usage bar row, the Referrals row and the account menu all behave alike.
     */
    private func openReferrals(isGuest: Bool) {
        if isGuest {
            viewModel.isPresentedCreateAccount = true
        } else {
            navigate(.referrals)
        }
    }

    /// A row of the sidecar's list. A guest makes an account before the
    /// pages that ask for one in the shipped list.
    private func openRow(_ row: SidecarAccountRow, isGuest: Bool) {
        if isGuest && row.needsAccount {
            viewModel.isPresentedCreateAccount = true
        } else {
            navigate(row.page)
        }
    }

    var body: some View {
        
        let isGuest = GuestAccount.isGuest(
            guestModeClaim: deviceManager.parsedJwt?.guestMode,
            serverGuest: subscriptionBalanceViewModel.isGuest
        )
        // Pro, Free, or not known yet: a spinner, or a retry once a read
        // failed, never Free (support inbox 4074)
        let shownPlan = deviceManager.shownPlan
        // the button that sells Pro beside the plan: the sdk's (BuyProOffer),
        // also over a plan that is not known yet. A guest the server takes no
        // payment from yet has Create an account alone
        let buyPro = !isGuest || subscriptionBalanceViewModel.guestCanPay
            ? subscriptionBalanceViewModel.buyProOffer(shownPlan)
            : nil

        ScrollView {
            
            HStack {
                
                Spacer(minLength: 0)
             
                VStack {
                 
                    VStack(alignment: .leading, spacing: 0) {
                        
                        Text("Plan")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                        
                        HStack(alignment: .firstTextBaseline) {
                            
                            if (isGuest) {
                                Text("Guest")
                                    .font(themeManager.currentTheme.titleCondensedFont)
                                    .foregroundColor(themeManager.currentTheme.textColor)
                            } else {

                                switch shownPlan.load {
                                case .loading:
                                    // the first balance read is on its way
                                    ProgressView()
                                case .failed:
                                    // the retry is under this row
                                    EmptyView()
                                case .loaded:
                                    if shownPlan == .pro {
                                        // Pro: the label itself is a button that replays the celebration
                                        Button(action: {
                                            proCelebration.launch()
                                        }) {
                                            Text("Pro")
                                                .font(themeManager.currentTheme.titleCondensedFont)
                                                .foregroundColor(themeManager.currentTheme.textColor)
                                        }
                                        .buttonStyle(.plain)
                                    } else {
                                        Text("Free")
                                            .font(themeManager.currentTheme.titleCondensedFont)
                                            .foregroundColor(themeManager.currentTheme.textColor)
                                    }
                                }

                            }

                            Spacer()

                            if let buyPro, let label = SubscriptionStateText.buyProLabel(buyPro.labelKey) {

                                Button(action: {
                                    openBuyPro(buyPro)
                                }) {
                                    Text(verbatim: label)
                                        .font(themeManager.currentTheme.secondaryBodyFont)
                                }
                                .accessibilityIdentifier("acceptance.account.buyPro")

                            }

                        }

                        // the line of the button above
                        if let note = buyPro.flatMap({ SubscriptionStateText.buyProNote($0.noteKey) }) {
                            HStack {
                                Spacer()
                                Text(verbatim: note)
                                    .font(themeManager.currentTheme.secondaryBodyFont)
                                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                                    .multilineTextAlignment(.trailing)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        // a balance read failed before the server answered:
                        // the plan is not known, and is read again on retry
                        if !isGuest && shownPlan.load == .failed {
                            SectionLoadFailedView(retry: {
                                Task { await subscriptionBalanceViewModel.fetchSubscriptionBalance() }
                            })
                        }

                        // the account the plan is on: customers with several
                        // accounts read the plan of one and had paid on another
                        let planAccountName = SdkPlanAccountName(networkName, isGuest)
                        if !planAccountName.isEmpty {
                            // the Team it is in, once the sidecar's tabs show
                            if sidecarShell.screen.isOpen {
                                AccountTeamIdentity(planAccountName: planAccountName)
                            } else {
                                AccountPlanName(name: planAccountName)
                            }
                        }

                        /**
                         * An App Store subscription can only be changed or cancelled
                         * through Apple; this hands off to it. A Pro plan billed
                         * elsewhere opens ur.io's Manage Subscription (see
                         * ManageSubscription). A redeemed gift year has nothing
                         * to manage: its place says the gift doesn't renew.
                         */
                        if let manageAction = manageSubscriptionAction(
                            platform: .current,
                            hasAppStoreSubscription: subscriptionManager.hasAppStoreSubscription,
                            isPro: isPro,
                            storeClass: subscriptionBalanceViewModel.currentSubscriptionStoreClass
                        ) {
                            HStack {
                                Spacer()
                                Button(action: {
                                    switch manageAction {
                                    case .storeKitSheet:
                                        isPresentedManageSubscriptions = true
                                    case .openURL(let url):
                                        openURL(url)
                                    case .stripePortal:
                                        // the direct-download build: Stripe's
                                        // customer portal, in the browser
                                        Task {
                                            do {
                                                openURL(try await stripeSubscriptionStore.customerPortalURL())
                                            } catch {
                                                // busy, or sign in again for a portal
                                                // refused before it was sent (its
                                                // network credential dropped), by the
                                                // sdk's kind; else the row's own line
                                                snackbarManager.showSnackbar(message: StripeBillingError.failureText(error, failed: String(localized: "Couldn't open the subscription portal. Please try again.")))
                                            }
                                        }
                                    case .manageOnWeb:
                                        // a Pro plan this Apple ID does not bill
                                        // (Stripe, Google Play): ur.io's Manage
                                        // Subscription, signed in with a one-time
                                        // code (one use, five minutes)
                                        Task {
                                            do {
                                                let result = try await urApiService.createAuthCode()
                                                guard let url = manageSubscriptionOnWebURL(authCode: result.authCode) else {
                                                    throw URLError(.badURL)
                                                }
                                                openURL(url)
                                            } catch {
                                                // the code's create needs the network
                                                // credential too: busy or sign in again
                                                // by the sdk's kind of its error, else
                                                // the row's own line
                                                snackbarManager.showSnackbar(message: apiFailureText(error, failed: String(localized: "Couldn't open the subscription portal. Please try again.")))
                                            }
                                        }
                                    }
                                }) {
                                    Text("Manage subscription")
                                        .font(themeManager.currentTheme.secondaryBodyFont)
                                }
                            }
                        } else if let giftLine = giftPlanLine(
                            isPro: isPro,
                            storeClass: subscriptionBalanceViewModel.currentSubscriptionStoreClass
                        ) {
                            // a redeemed gift year: someone else paid, it never
                            // renews, and there is nothing to manage or cancel
                            HStack {
                                Spacer()
                                Text(giftLine)
                                    .font(themeManager.currentTheme.secondaryBodyFont)
                                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                                    .multilineTextAlignment(.trailing)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        // the free trial's end, and what it turns into then
                        if let trial = subscriptionBalanceViewModel.trialStatus {
                            TrialStatusLine(trial: trial)
                        }

                        /**
                         * A payment that did not go through, a free trial's
                         * first charge or a renewal, while the store retries
                         * it: every build, whatever store bills the plan (see
                         * PaymentPastDue)
                         */
                        if let pastDue = subscriptionBalanceViewModel.paymentPastDue {
                            PaymentPastDueNotice(
                                pastDue: pastDue,
                                updatePaymentMethodURL: {
                                    await subscriptionBalanceViewModel.updatePaymentMethodURL()
                                },
                                openUpgradeSheet: {
                                    viewModel.presentUpgradeSheet(.paymentFailed)
                                }
                            )
                        }

                        // another plan beside a crypto payment (see OtherPlan)
                        if let otherPlan = subscriptionBalanceViewModel.otherPlan {
                            OtherPlanNotice(
                                otherPlan: otherPlan,
                                updatePaymentMethodURL: {
                                    await subscriptionBalanceViewModel.updatePaymentMethodURL()
                                },
                                close: { subscriptionBalanceViewModel.closeOtherPlanNotice() }
                            )
                        }

                        #if DIRECT_DOWNLOAD
                        cryptoPlanLines
                        #endif

                        Spacer().frame(height: 8)
                     
                        UsageBar(
                            availableByteCount: subscriptionBalanceViewModel.availableByteCount,
                            pendingByteCount: subscriptionBalanceViewModel.pendingByteCount,
                            usedByteCount: subscriptionBalanceViewModel.usedBalanceByteCount,
                            meanReliabilityWeight: meanReliabilityWeight,
                            referralLine: referralLinkViewModel.referralBonusLine,
                            dailyBalanceByteCount: subscriptionBalanceViewModel.startBalanceByteCount,
                            openReferrals: { openReferrals(isGuest: isGuest) },
                            openDataInfo: { isPresentedDataInfo = true },
                            figuresLoad: subscriptionBalanceViewModel.balanceFiguresLoad,
                            openCompute: { navigate(.sidecar(.computeBalance(.home))) }
                        )

                        // the figures' failed read, when the plan row above
                        // does not show its retry already (monitor alert 213)
                        if UsageBar.figuresOfferRetry(
                            figuresLoad: subscriptionBalanceViewModel.balanceFiguresLoad,
                            planLoad: shownPlan.load,
                            planShowsGuest: isGuest
                        ) {
                            SectionLoadFailedView(retry: {
                                Task { await subscriptionBalanceViewModel.fetchSubscriptionBalance() }
                            })
                        }
                        
                        /**
                         * "Redeem Balance Code" gets its OWN row, as a full-width tap
                         * target.
                         *
                         * It used to be a small right-aligned link crammed under the
                         * usage bar beside the referral affordance — a fiddly thing to
                         * hit on a phone, and easy to miss altogether. The whole row is
                         * now tappable, with a chevron so it reads as somewhere to go.
                         */
                        Button(action: {
                            viewModel.isPresentedRedeemBalanceCodeSheet = true
                        }) {
                            HStack {
                                Text("Redeem Balance Code")
                                    .font(themeManager.currentTheme.bodyFont)
                                    .foregroundColor(themeManager.currentTheme.textColor)

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                            }
                            .contentShape(Rectangle())
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                        
                        Divider()
                            .background(themeManager.currentTheme.borderBaseColor)
                            .padding(.vertical, 16)
                        
                        HStack {
                            Text("Points earned")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textMutedColor)
                            Spacer()
                        }
                        
                        switch accountPointsStore.load {
                        case .loaded:
                            HStack(alignment: .firstTextBaseline) {
                                
                                Text(verbatim: SnAlpha.formatPoints(accountPointsStore.netPoints))
                                    .font(themeManager.currentTheme.titleCondensedFont)
                                    .foregroundColor(themeManager.currentTheme.textColor)
                                
                                Spacer()
                                
                            }
                        case .loading:
                            HStack {
                                ProgressView()
                                Spacer()
                            }
                            .padding(.vertical, 8)
                        case .failed:
                            Spacer().frame(height: 4)
                            SectionLoadFailedView(retry: {
                                Task {
                                    await accountPointsStore.fetchAccountPoints()
                                }
                            })
                        }
                        
                    }
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .cornerRadius(12)
                    .padding()

                    /**
                     * Navigation items
                     */
                    VStack(spacing: 0) {
                        // the sidecar's list, while its tabs show, in place
                        // of the rows below, which are in it, in its Account
                        // or in Settings. Early access's preview has its one
                        // row above them
                        if sidecarShell.screen.isOpen || sidecarShell.screen.isPreview {
                            SidecarAccountRows(
                                list: sidecarShell.accountList,
                                selection: selection,
                                open: { openRow($0, isGuest: isGuest) }
                            )
                        }

                        if !sidecarShell.screen.isOpen {
                            if betaChannel.showsBeta && subscriptionBalanceViewModel.earlyAccess != nil {
                                AccountNavLink(
                                    name: "Beta",
                                    iconPath: "ur.symbols.user.circle",
                                    action: { navigate(.beta) },
                                    isSelected: selection == .beta
                                )
                            }

                            AccountNavLink(
                                name: "Profile",
                                iconPath: "ur.symbols.user.circle",
                                action: {
                                    
                                    if isGuest {
                                        viewModel.isPresentedCreateAccount = true
                                    } else {
                                        navigate(.profile)
                                    }
                                    
                                },
                                isSelected: selection == .profile
                            )

                            /**
                             * Sessions: the account's signed-in apps and devices,
                             * each of which can be signed out. Always shown; the
                             * screen itself says when the server does not support
                             * sessions yet. A guest creates an account first, as
                             * for Profile: signing a guest's only session out
                             * would lose the network for good.
                             */
                            AccountNavLink(
                                name: "Sessions",
                                iconPath: "ur.symbols.session.face",
                                action: {
                                    if isGuest {
                                        viewModel.isPresentedCreateAccount = true
                                    } else {
                                        navigate(.sessions)
                                    }
                                },
                                isSelected: selection == .sessions
                            )
                            .accessibilityIdentifier("acceptance.account.sessions")

                            /**
                             * API keys: the network's keys for its own apps and
                             * scripts, each created from a name and shown once,
                             * and each deleted after a confirmation. Beside
                             * Sessions, the account's other credentials. A guest
                             * creates an account first, as for Profile and
                             * Sessions.
                             */
                            AccountNavLink(
                                name: "API keys",
                                iconPath: "ur.symbols.api.key",
                                action: {
                                    if isGuest {
                                        viewModel.isPresentedCreateAccount = true
                                    } else {
                                        navigate(.apiKeys)
                                    }
                                },
                                isSelected: selection == .apiKeys
                            )
                            .accessibilityIdentifier("acceptance.account.apikeys")
                            AccountNavLink(
                                name: "Settings",
                                iconPath: "ur.symbols.sliders",
                                action: {
                                    if isGuest {
                                        viewModel.isPresentedCreateAccount = true
                                    } else {
                                        navigate(.settings)
                                    }
                                },
                                isSelected: selection == .settings
                            )
                            .accessibilityIdentifier("acceptance.account.settings")
                            AccountNavLink(
                                name: "Earnings",
                                iconPath: "ur.symbols.wallet",
                                action: {
                                    if isGuest {
                                        viewModel.isPresentedCreateAccount = true
                                    } else {
                                        navigate(.earnings)
                                    }
                                },
                                isSelected: selection == .earnings
                            )
                            
                            /**
                             * Referrals: the network's code and share button, friends
                             * joined, points from referrals and the referral network,
                             * in its own section (it used to be a sheet here and split
                             * across Settings)
                             */
                            AccountNavLink(
                                name: "Referrals",
                                iconPath: "ur.symbols.heart",
                                action: { openReferrals(isGuest: isGuest) },
                                isSelected: selection == .referrals
                            )

                            /**
                             * Widgets: the quick connect control and the Home Screen
                             * widgets with the steps to add them, the same content as
                             * the last onboarding page
                             */
                            AccountNavLink(
                                name: "Widgets",
                                iconPath: "ur.symbols.widgets",
                                action: {
                                    navigate(.widgets)
                                },
                                isSelected: selection == .widgets
                            )
                            .accessibilityIdentifier("acceptance.account.widgets")

                            /**
                             * Extenders: the network space's extender dns name,
                             * gossip url and manual hosts, the private extender,
                             * and the share / import codes (EXTENDER.md K6, K7)
                             */
                            AccountNavLink(
                                name: "Extenders",
                                iconPath: "ur.symbols.extenders",
                                action: {
                                    navigate(.extenders)
                                },
                                isSelected: selection == .extenders,
                                helpTopic: .extender
                            )
                            .accessibilityIdentifier("acceptance.account.extenders")

                            /**
                             * Review
                             */
                            Button(action: {
                                if let url = AccountOutsidePage.review.url {
                                    openURL(url)
                                }
                            }) {
                                
                                VStack(spacing: 0) {
                                    HStack {
                                        
                                        Image(systemName: "pencil")
                                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                                            .frame(width: 24)
                                        
                                        Spacer().frame(width: 16)
                                        
                                        Text("Review URnetwork")
                                            .font(themeManager.currentTheme.bodyFont)
                                            .foregroundColor(themeManager.currentTheme.textColor)
                                        
                                        Spacer()
                                        
                                    }
                                    .padding(.vertical, 8)
                                    .padding(.horizontal)
                                    
                                    Divider()
                                        .background(themeManager.currentTheme.borderBaseColor)
                                    
                                }
                                .contentShape(Rectangle())
                                
                            }
                            .buttonStyle(.plain)
                            
                            /**
                             * Check IP
                             */
                            Button(action: {
                                if let url = AccountOutsidePage.checkIp.url {
                                    
                                    #if canImport(UIKit)
                                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                                    #endif
                                    
                                    #if canImport(AppKit)
                                    NSWorkspace.shared.open(url)
                                    #endif
                                    
                                }
                            }) {
                                
                                VStack(spacing: 0) {
                                    HStack {
                                        
                                        Image(systemName: "dot.scope")
                                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                                            .frame(width: 24)
                                        
                                        Spacer().frame(width: 16)
                                        
                                        Text("Check my IP")
                                            .font(themeManager.currentTheme.bodyFont)
                                            .foregroundColor(themeManager.currentTheme.textColor)
                                        
                                        Spacer()
                                        
                                    }
                                    .padding(.vertical, 8)
                                    .padding(.horizontal)
                                    
                                    Divider()
                                        .background(themeManager.currentTheme.borderBaseColor)
                                    
                                }
                                .contentShape(Rectangle())
                                
                            }
                            .buttonStyle(.plain)
                        }

                        Spacer().frame(height: 16)
                    }

                    /**
                     * Post Quantum Identity
                     */
                    PostQuantumIdentityPanel(
                        navigate: navigate
                    )
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .cornerRadius(12)
                    .padding([.horizontal, .bottom])
                    
                    Spacer()
                    
                    if isGuest {
                        UrButton(
                            text: "Create an account",
                            action: {
                                viewModel.isPresentedCreateAccount = true
                            }
                        )
                    }
                    
                }
                .frame(maxWidth: TabletLayout.contentWidth)
                
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            
        }
        .refreshable {
            await subscriptionBalanceViewModel.fetchSubscriptionBalance()
        }
//        .padding()
//        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            betaChannel.resolve()
            // the plan shows: the trial's details are read again too
            subscriptionBalanceViewModel.refreshSubscriptionState()
            Task {
                await subscriptionBalanceViewModel.fetchSubscriptionBalance()
            }
            #if DIRECT_DOWNLOAD
            // a saved crypto invoice that isn't paid gets its row
            cryptoInvoiceStore.resume()
            #endif
        }
        #if DIRECT_DOWNLOAD
        .onChange(of: cryptoInvoiceStore.paidSequence) { _ in
            // paid while only the row showed it: the upgrade sheet shows the
            // success a card purchase shows
            if cryptoInvoiceStore.paidWhere == .accountRow && !viewModel.isPresentedUpgradeSheet {
                // the success, not the plans: no paywall impression
                viewModel.presentUpgradeSheet(nil)
            }
        }
        #endif
        // "About your data", from the usage bar's info button
        .dataInfoSheet(isPresented: $isPresentedDataInfo, isPro: isPro)
        .sheetOffTheFold(isPresented: $viewModel.isPresentedRedeemBalanceCodeSheet) {
            
            VStack {
             
                RedeemBalanceCodeSheet(
                    closeSheet: {
                        viewModel.isPresentedRedeemBalanceCodeSheet = false
                    },
                    onSuccess: { redeemed in
                        
                        viewModel.isPresentedRedeemBalanceCodeSheet = false
                        
                        // the balance and the plan, read once: a gift code's
                        // year of Pro reaches the plan and the jwt from here.
                        // Never the purchase confirmation poll: the redeem
                        // itself granted.
                        Task { await subscriptionBalanceViewModel.fetchSubscriptionBalance() }
                        
                        Task {
                            // Wait approx. 300ms for the sheet to animate out and keyboard to dismiss
                            try? await Task.sleep(for: .milliseconds(300))
                            viewModel.redeemedBalanceCode = redeemed
                            viewModel.balanceCodeRedeemed = true
                        }
                    },
                    api: urApiService
                )
                .environmentObject(ThemeManager.sheet)
                
            }
            .background(themeManager.currentTheme.backgroundColor)
            
        }
        .sheetOffTheFold(isPresented: $viewModel.balanceCodeRedeemed) {
            BalanceCodeRedeemedView(redeemed: viewModel.redeemedBalanceCode, dismiss: {
                viewModel.balanceCodeRedeemed = false
            })
            .environmentObject(ThemeManager.sheet)
            .transition(.opacity)
            .frame(maxWidth: .infinity)
            .ignoresSafeArea()
        }
        #if os(iOS)
        .manageSubscriptionsSheet(isPresented: $isPresentedManageSubscriptions)
        .onChange(of: isPresentedManageSubscriptions) { isPresented in
            // a cancel or change made in the sheet updates the entry
            if !isPresented {
                Task { await subscriptionManager.refreshHasAppStoreSubscription() }
            }
        }
        #endif
        // the screens' objects handed to the sheet (signedInSheet): the iOS
        // app on a Mac presented the upgrade sheet without them, and it
        // stopped on SubscriptionBalanceViewModel (TestFlight crash feedback,
        // build 2026.10.1)
        .signedInSheet(isPresented: $viewModel.isPresentedUpgradeSheet) {
            // where the server refuses a guest's payment, a legacy guest adds a
            // sign-in method to this network first. The gate covers
            // every way in (Get Pro; on the direct download the crypto renew,
            // the invoice in progress and a paid invoice) and a checkout the
            // server refuses for a guest
            GuestPurchaseGate(urApiService: urApiService) {
                // the plans, the purchase and the per-attempt state come from the
                // build's SubscriptionStore: StoreKit here is exactly the
                // AppStoreSubscriptionManager path it always was; the
                // direct-download macOS build sells through Stripe
                let subscriptionStore = self.subscriptionStore
                UpgradeSubscriptionSheet(
                    monthlyProduct: subscriptionManager.monthlySubscription,
                    yearlyProduct: subscriptionManager.yearlySubscription,
                    yearlyTrialDays: subscriptionManager.yearlyTrialDays,
                    // an active welcome offer through the store's offer path
                    // (the App Store offer code), as on the onboarding
                    // surfaces; without it the sheet dropped the offer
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
                                    // subscriptionBalanceViewModel.setCurrentPlan(.supporter)
                                }
                            )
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
                    paywallEntry: viewModel.upgradeSheetEntry,
                    networkName: networkName,
                    dismiss: {
                        viewModel.isPresentedUpgradeSheet = false
                        // the purchase flags describe one attempt; letting them
                        // survive is what showed "You're premium." to a user who
                        // had not actually completed a purchase
                        subscriptionStore.resetPurchaseState()
                    }
                )
            }
            .closesForTeamPlan(subscriptionManager.proSaleGate) {
                viewModel.isPresentedUpgradeSheet = false
            }
        }
        #if DIRECT_DOWNLOAD
        // a monthly card plan to yearly, for the difference now
        .signedInSheet(
            isPresented: $viewModel.isPresentedChangeToYearly,
            onDismiss: changeToYearlyClosed
        ) {
            ChangeToYearlySheet(device: deviceManager.device) { exit in
                changeToYearlyExit = exit
                viewModel.isPresentedChangeToYearly = false
            }
        }
        #endif
        #if os(iOS)
        // a legacy guest converts in place (see GuestAccount): a sign-in
        // method is added to THIS network, so its plan and balance stay
        .signedInSheet(isPresented: $viewModel.isPresentedCreateAccount) {
            createAccountSheet
        }
        .toolbar {
            ToolbarItem {
                AccountMenu(
                    isGuest: isGuest,
                    isPro: isPro,
                    logout: logout,
                    networkName: networkName,
                    isPresentedCreateAccount: $viewModel.isPresentedCreateAccount,
                    openReferrals: { openReferrals(isGuest: isGuest) }
                )
            }
        }
        #endif
        #if os(macOS)
        // a legacy guest converts in place (see GuestAccount): a sign-in
        // method is added to THIS network, so its plan and balance stay
        .signedInSheet(isPresented: $viewModel.isPresentedCreateAccount) {
            createAccountSheet
                .frame(minWidth: 520, minHeight: 620)
        }
        .toolbar {
            ToolbarItem(placement: .automatic) {
                AccountMenu(
                    isGuest: isGuest,
                    isPro: isPro,
                    logout: logout,
                    networkName: networkName,
                    isPresentedCreateAccount: $viewModel.isPresentedCreateAccount,
                    openReferrals: { openReferrals(isGuest: isGuest) }
                )
            }
            ToolbarItem(placement: .automatic) {
                Button(action: {
                    Task {
                        await accountPointsStore.fetchAccountPoints()
                    }
                }) {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(accountPointsStore.isLoading)
            }
        }
        #endif
        
    }
    
    /// The button beside the plan was tapped (BuyProOffer).
    private func openBuyPro(_ buyPro: BuyProOffer) {
        switch buyPro.destination() {
        case .plans:
            break
        case .plansWithCoin:
            #if DIRECT_DOWNLOAD
            cryptoInvoiceStore.chooseCoin(tabs: subscriptionBalanceViewModel.cryptoPaymentTabs(offerActive: false))
            #endif
        case .changeToYearly:
            #if DIRECT_DOWNLOAD
            viewModel.isPresentedChangeToYearly = true
            return
            #endif
        }
        viewModel.presentUpgradeSheet(.getPro)
    }

    #if DIRECT_DOWNLOAD
    /// The change to yearly closed, by its end or by the user: the plan, its
    /// details and the button beside it are read again.
    private func changeToYearlyClosed() {
        let exit = changeToYearlyExit
        changeToYearlyExit = .closed
        subscriptionBalanceViewModel.refreshSubscriptionState()
        Task {
            await subscriptionBalanceViewModel.fetchSubscriptionBalance()
        }
        switch exit {
        case .closed:
            break
        case .changed:
            proCelebration.launch()
        case .plans:
            viewModel.presentUpgradeSheet(.getPro)
        }
    }

    /**
     * The plan card's crypto lines (crypto-pay CONTRACT §6.2): a one-time
     * crypto year does not renew; once its paid term ended, the notice to
     * renew within the grace; and a saved invoice that isn't paid, as a row
     * that opens it in the upgrade sheet.
     */
    @ViewBuilder
    private var cryptoPlanLines: some View {
        if isPro && subscriptionStoreIsCrypto(subscriptionBalanceViewModel.currentSubscriptionStoreClass) {
            Text("Does not renew. Pay again when it ends.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }

        if let term = subscriptionBalanceViewModel.cryptoTerm {
            CryptoTermNotice(term: term, renew: {
                viewModel.presentUpgradeSheet(.getPro)
            })
        }

        if cryptoInvoiceStore.hasInvoiceInProgress {
            CryptoPaymentInProgressRow(store: cryptoInvoiceStore, open: {
                cryptoInvoiceStore.presentInvoice()
                // the invoice in progress, not the plans: no paywall impression
                viewModel.presentUpgradeSheet(nil)
            })
        }
    }
    #endif

    /**
     * "Create an account" for a legacy guest: add a sign-in method to the
     * current network, then re-sign the jwt so guest mode clears. This used to
     * run the login flow and sign in to a NEW network, stranding a guest's
     * paid plan and balance on the old one. Presented with signedInSheet,
     * which hands it every object it reads, the direct download's deep link
     * router (the add sign-in sheet's browser sign-in) included.
     */
    private var createAccountSheet: some View {
        GuestConversionSheet(urApiService: urApiService)
    }

}

/// A row of the list: an icon, a name, what the row says after it, and a
/// chevron.
struct AccountNavLink<End: View>: View {
    
    let name: Text
    let icon: Image
    // nil for an icon that has its own room
    let iconWidth: CGFloat?
    let action: () -> Void
    // the row of the screen shown beside the list
    let isSelected: Bool
    // a '?' after the name that explains the term; a plain button inside the
    // row's button, it takes its own taps and the rest of the row still opens
    // the screen
    let helpTopic: HelpTopic?
    let end: End
    // the least height, nil for the content's own
    let minHeight: CGFloat?
    
    @EnvironmentObject var themeManager: ThemeManager
    
    /// A row of the sidecar's list (SidecarAccountRows), whose name is
    /// already in the person's language.
    init(
        title: String,
        icon: Image,
        action: @escaping () -> Void,
        isSelected: Bool,
        minHeight: CGFloat? = nil,
        @ViewBuilder end: () -> End
    ) {
        self.name = Text(verbatim: title)
        self.icon = icon
        self.iconWidth = 24
        self.action = action
        self.isSelected = isSelected
        self.helpTopic = nil
        self.end = end()
        self.minHeight = minHeight
    }
    
    var body: some View {
        Button(action: action) {
            
            VStack(spacing: 0) {
                HStack {
                    
                    icon
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .frame(width: iconWidth)
                    
                    Spacer().frame(width: 16)
                    
                    name
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    
                    if let helpTopic {
                        HelpButton(topic: helpTopic)
                    }
                    
                    Spacer()
                    
                    end
                    
                    Image("ur.symbols.caret.right")
                        .renderingMode(.template)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                    
                }
                .padding(.vertical, 8)
                .padding(.horizontal)
                .frame(minHeight: minHeight)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(isSelected ? themeManager.currentTheme.tintedBackgroundBase : Color.clear)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(isSelected ? Color.urPink.opacity(0.35) : Color.clear)
                        )
                )
                
                Divider()
                    .background(themeManager.currentTheme.borderBaseColor)
                
            }
            .contentShape(Rectangle())
            
        }
        .buttonStyle(.plain)
        // .contentShape(Rectangle())
        
    }
}

extension AccountNavLink where End == EmptyView {
    init(
        name: LocalizedStringKey,
        iconPath: String,
        action: @escaping () -> Void,
        isSelected: Bool = false,
        helpTopic: HelpTopic? = nil
    ) {
        self.name = Text(name)
        self.icon = Image(iconPath)
        self.iconWidth = nil
        self.action = action
        self.isSelected = isSelected
        self.helpTopic = helpTopic
        self.end = EmptyView()
        self.minHeight = nil
    }
}

//#Preview {
//    
//    let themeManager = ThemeManager.shared
//    
//    VStack {
//        AccountRootView(
//            navigate: {_ in},
//            logout: {},
//            api: SdkBringYourApi()
//        )
//    }
//    .environmentObject(themeManager)
//    .background(themeManager.currentTheme.backgroundColor)
//    .frame(maxHeight: .infinity)
//    
//}
