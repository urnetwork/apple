//
//  OutOfDataUpsellViews.swift
//  URnetwork
//
//  When the data runs out, Pro first, then data packs; and the data and plan
//  alerts before it does (owner 2026-12-15, SPEC D1 to D4). The decisions are
//  OutOfDataUpsell's; here are the views: the free plan's out-of-data header
//  on the welcome offer and the upgrade sheet, the connect screen's alert
//  banner, the data pack sheet for Pro, and the presenter the signed-in
//  screens put on, which routes each ask (ConnectViewModel.openOutOfDataUpsell)
//  and keeps the Pro end read (DataPlanAlertsModel).
//

import SwiftUI
import URnetworkSdk

// MARK: - the free plan's out-of-data header

/// "You've used today's free data", and what Pro adds in the out-of-data
/// upsell's own approved line (localizations key out_of_data_free_body): no
/// price, so the billed amount below stays the paywall's most prominent price.
/// Where it heads a Get Pro sheet or offer page, it stands in for the sheet's
/// ProBenefitsText, so what Pro adds is said once.
struct OutOfDataFreeHeader: View {

    @EnvironmentObject var themeManager: ThemeManager

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("You've used today's free data")
                .font(themeManager.currentTheme.bodyFont)
                .fontWeight(.semibold)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("acceptance.outOfData.freeTitle")
            Text("UR Pro adds 10 TiB a month, the quality tier of providers, and WireGuard, OpenVPN and SOCKS profiles.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What UR Pro adds over the free plan, in the benefits sentence every Get Pro
/// sheet uses (localizations key pro_benefits_tooltip, the one Android's Get
/// Pro screens show; owner 2026-12-21, "Longer, with hosted proxies"): under
/// the title of every Get Pro sheet and offer page. No price, so the billed
/// amount stays the paywall's most prominent price. Once the server reports
/// hosted proxies as part of Pro, the sentence says that and names the browser
/// extension (pro_benefits_with_extension): the free plan then has neither.
struct ProBenefitsText: View {

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.hostedProxiesPartOfPro) private var hostedProxiesPartOfPro

    var body: some View {
        benefits
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("acceptance.getPro.benefits")
    }

    private var benefits: Text {
        if hostedProxiesPartOfPro {
            return Text("UR Pro adds 10 TiB a month, the quality tier of providers, the browser extension, and hosted proxies: HTTPS, SOCKS, WireGuard and OpenVPN.")
        }
        return Text("UR Pro adds 10 TiB a month, the quality tier of providers, WireGuard, OpenVPN and SOCKS profiles, and more hosted proxies.")
    }
}

private struct HostedProxiesPartOfProEnvironmentKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Whether the server reports hosted proxies as part of Pro
    /// (ProFeaturesNoticeStore.hostedProxiesPartOfPro), set at each window's
    /// root; false where no one set it.
    var hostedProxiesPartOfPro: Bool {
        get { self[HostedProxiesPartOfProEnvironmentKey.self] }
        set { self[HostedProxiesPartOfProEnvironmentKey.self] = newValue }
    }
}

// MARK: - the connect screen's alert banner

/// The data and plan alert the connect screen shows (DataPlanAlert): little
/// of today's free data left, with Get Pro, or a year of Pro that does not
/// renew ending soon, with Renew; each with a close that keeps it away for
/// the rest of the UTC day. Its event goes out once a UTC day.
struct DataPlanAlertBanner: View {

    @EnvironmentObject var themeManager: ThemeManager

    let alert: DataPlanAlert
    let action: () -> Void
    let dismiss: () -> Void

    private var kind: DataPlanAlertKind {
        switch alert {
        case .lowData:
            return .lowData
        case .proEnding:
            return .proEnding
        }
    }

    private var title: String {
        switch alert {
        case .lowData:
            return DataPlanAlertNotice.lowDataTitle
        case .proEnding(let ending):
            return DataPlanAlertNotice.proEndingTitle(ending.end)
        }
    }

    private var message: String {
        switch alert {
        case .lowData(let availableByteCount):
            return DataPlanAlertNotice.lowDataBody(availableByteCount: availableByteCount)
        case .proEnding:
            return DataPlanAlertNotice.proEndingBody
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("acceptance.dataPlanAlert.title")

                Spacer(minLength: 8)

                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .padding(4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(String(localized: "Close"))
                .accessibilityLabel("Close")
                .accessibilityIdentifier("acceptance.dataPlanAlert.close")
            }

            Text(message)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("acceptance.dataPlanAlert.body")

            switch alert {
            case .lowData:
                UrButton(
                    text: "Get Pro",
                    action: action,
                    style: .outlineSecondary,
                    accessibilityIdentifier: "acceptance.dataPlanAlert.getPro"
                )
            case .proEnding:
                UrButton(
                    text: "Renew",
                    action: action,
                    style: .outlineSecondary,
                    accessibilityIdentifier: "acceptance.dataPlanAlert.renew"
                )
            }
        }
        .onAppear {
            DataPlanAlertsPreference.shared.bannerShown(kind)
        }
        .onChange(of: kind) { kind in
            DataPlanAlertsPreference.shared.bannerShown(kind)
        }
    }
}

// MARK: - data packs, for Pro

/**
 * Pro used its plan's data (D3): data packs. The direct-download Mac build
 * sells them on ur.io (Buy data); the App Store builds redeem a code and say,
 * in plain text with no link, where codes come from (D1). Redeem Balance Code
 * opens the code entry in place, and a redeemed code is confirmed here.
 */
struct DataPackSheet: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    @Environment(\.openURL) private var openURL

    let urApiService: UrApiServiceProtocol
    /// What the traffic is doing while the data is out (the connect screen's
    /// data limit line), nil with no connection requested.
    var trafficLine: String? = nil
    /// What a Buy data tap would do now (ConnectViewModel.buyDataNextStep):
    /// the sheet says so under the button when it drops the connection, or
    /// when the kill switch keeps the page from loading.
    var buyDataStep: BuyDataStep = .open
    /// Opens `url` for Buy data: the presenter drops a requested connection
    /// first, or opens nothing with the kill switch in the way
    /// (ConnectViewModel.buyDataAroundConnection), and says which; nil opens
    /// it as is.
    var openBuyData: (@MainActor (URL) async -> BuyDataStep)? = nil
    let dismiss: () -> Void

    @State private var redeeming = false
    @State private var redeemed: RedeemedBalanceCode? = nil
    @State private var shownReported = false
    // a tap the kill switch stopped, also when it came on after the sheet read
    @State private var killSwitchStoppedTap = false

    var body: some View {
        Group {
            if let redeemed {
                BalanceCodeRedeemedView(redeemed: redeemed, dismiss: dismiss)
            } else if redeeming {
                RedeemBalanceCodeSheet(
                    closeSheet: { redeeming = false },
                    onSuccess: { redeemed in
                        // the balance read once: the code's data reaches the
                        // connect screen from here
                        Task { await subscriptionBalanceViewModel.fetchSubscriptionBalance() }
                        self.redeemed = redeemed
                    },
                    api: urApiService
                )
            } else {
                packs
            }
        }
        .background(themeManager.currentTheme.backgroundColor)
        .onAppear {
            guard !shownReported else { return }
            shownReported = true
            ClientEvents.shared.outOfDataUpsellShown(.data)
        }
    }

    private var packs: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button(action: dismiss) {
                    Image(systemName: "xmark")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("acceptance.outOfData.close")
            }

            Text("Data limit reached")
                .font(themeManager.currentTheme.titleFont)
                .foregroundColor(themeManager.currentTheme.textColor)

            Spacer().frame(height: 8)

            Text("You've used your plan's data. A data pack keeps you connected and stays valid for a year.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("acceptance.outOfData.proBody")

            if let trafficLine {
                Spacer().frame(height: 8)

                Text(trafficLine)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer().frame(height: 24)

            if let buyDataLink = BillingDistribution.current.buyDataLink {
                // sold outside a store: ur.io's data packs
                UrButton(
                    text: "Buy data",
                    action: {
                        ClientEvents.shared.outOfDataUpsellTapped(.data)
                        guard let openBuyData else {
                            openURL(buyDataLink)
                            return
                        }
                        Task { @MainActor in
                            if await openBuyData(buyDataLink) == .killSwitchBlocks {
                                killSwitchStoppedTap = true
                            }
                        }
                    },
                    accessibilityIdentifier: "acceptance.outOfData.buyData"
                )

                if buyDataStep == .killSwitchBlocks || killSwitchStoppedTap {
                    // a disconnect leaves the kill switch dropping the page's
                    // traffic (SPEC D3 addendum 2): nothing opens, and this
                    // says why
                    Spacer().frame(height: 8)

                    Text("The kill switch is on, so this page can't load here. Turn it off in Settings, or open ur.io/buy-data on another device.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("acceptance.outOfData.buyDataKillSwitchNote")
                } else if buyDataStep == .disconnectThenOpen {
                    // the held tunnel would keep the page from loading (SPEC
                    // D3 addendum): the tap disconnects first, said before it
                    Spacer().frame(height: 8)

                    Text("You'll be disconnected so the page can load.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("acceptance.outOfData.buyDataDisconnectNote")
                }

                Spacer().frame(height: 12)

                UrButton(
                    text: "Redeem Balance Code",
                    action: redeem,
                    style: .outlineSecondary,
                    accessibilityIdentifier: "acceptance.outOfData.redeem"
                )
            } else {
                UrButton(
                    text: "Redeem Balance Code",
                    action: redeem,
                    accessibilityIdentifier: "acceptance.outOfData.redeem"
                )

                Spacer().frame(height: 12)

                // Deliberately PLAIN TEXT: no link, no button. A store build
                // never steers a user to a purchase outside the store, but
                // nothing stops it saying where codes come from
                Text("Don't have a code? Data codes can be purchased at ur.io and emailed to you.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("acceptance.outOfData.whereToBuy")
            }

            Spacer(minLength: 24)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func redeem() {
        ClientEvents.shared.outOfDataUpsellTapped(.data)
        redeeming = true
    }
}

// MARK: - the presenter

/**
 * Routes each out-of-data ask (ConnectViewModel.openOutOfDataUpsell) while the
 * signed-in screens show, and keeps the Pro end the alerts read. Put on once,
 * by the tab view that also presents the welcome offer on its own
 * (MainTabView, MainNavigationSplitView).
 *
 * - Pro: data packs (DataPackSheet).
 * - Free: the welcome offer, issued now (surface out_of_data) when none ever
 *   was and the in-app offer test shows offers here, waiting at most
 *   OutOfDataUpsell.offerIssueWait; on its own when it can be
 *   (WelcomeOfferSurface.sheetEnabled), else the upgrade sheet with its trial.
 *   Little data left (the low-data banner's and alert's Get Pro) opens the
 *   same without issuing an offer and without the out-of-data header.
 */
struct OutOfDataUpsellPresenter: ViewModifier {

    @EnvironmentObject var connectViewModel: ConnectViewModel
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var subscriptionBalanceViewModel: SubscriptionBalanceViewModel
    @EnvironmentObject var stripeSubscriptionStore: StripeSubscriptionStore
    @ObservedObject private var dataPlanAlerts = DataPlanAlertsModel.shared
    @Environment(\.openURL) private var openURL

    let api: SdkApi
    let urApiService: UrApiServiceProtocol
    /// Selects the connect screen, where the upgrade sheet presents, and
    /// presents it from `entry`.
    let openUpgradeSheet: (PaywallEntry, Bool) -> Void
    /// Selects Account: the Pro-ending banner's or notification's Renew for a
    /// store subscription with renewal off (ProEndingRenewTaps).
    let openAccount: () -> Void

    @State private var isPresentedWelcomeOffer = false
    @State private var welcomeOfferOutOfData = false
    @State private var isPresentedDataPacks = false
    @State private var routing = false

    func body(content: Content) -> some View {
        content
            .onReceive(connectViewModel.$outOfDataUpsellRequest) { request in
                guard request != nil else { return }
                // taken after this update, never during it
                Task { @MainActor in
                    guard let request = connectViewModel.takeOutOfDataUpsellRequest() else { return }
                    route(request)
                }
            }
            .onAppear {
                connectViewModel.outOfDataUpsellPresenterAppeared()
                dataPlanAlerts.cryptoTermRead(subscriptionBalanceViewModel.cryptoTerm)
                dataPlanAlerts.planRead(deviceManager.shownPlan, api: api)
            }
            .onDisappear {
                connectViewModel.outOfDataUpsellPresenterDisappeared()
            }
            .onReceive(ProEndingRenewTaps.shared.$pending) { pending in
                guard pending, ProEndingRenewTaps.shared.consume() else { return }
                openAccount()
            }
            .onChange(of: deviceManager.shownPlan) { plan in
                dataPlanAlerts.planRead(plan, api: api)
            }
            .onChange(of: subscriptionBalanceViewModel.cryptoTerm) { term in
                dataPlanAlerts.cryptoTermRead(term)
            }
            .onChange(of: subscriptionBalanceViewModel.lastWidgetBalanceSnapshot) { _ in
                dataPlanAlerts.planRead(deviceManager.shownPlan, api: api)
            }
            .onChange(of: connectViewModel.isPresentedUpgradeSheet) { presented in
                // a renew may have happened there
                if !presented {
                    dataPlanAlerts.invalidate()
                    dataPlanAlerts.planRead(deviceManager.shownPlan, api: api)
                }
            }
            .signedInSheet(isPresented: $isPresentedWelcomeOffer) {
                // a legacy guest adds a sign-in method to this network first
                GuestPurchaseGate(urApiService: urApiService) {
                    OnboardingOfferSheet(
                        surface: OutOfDataUpsell.offerSurface,
                        outOfDataUpsell: welcomeOfferOutOfData,
                        dismiss: { isPresentedWelcomeOffer = false }
                    )
                }
                #if os(macOS)
                .frame(minWidth: 560, minHeight: 700)
                #endif
            }
            .signedInSheet(isPresented: $isPresentedDataPacks) {
                DataPackSheet(
                    urApiService: urApiService,
                    trafficLine: connectViewModel.dataLimitReached
                        ? InsufficientBalanceNotice.body(
                            dataLimit: true,
                            traffic: refusedTraffic(
                                connectRequested: connectAttempt(connectionStatus: connectViewModel.connectionStatus) == .alreadyConnected,
                                tunnelStarted: connectViewModel.tunnelConnected
                            )
                        )
                        : nil,
                    buyDataStep: connectViewModel.buyDataNextStep,
                    openBuyData: { url in
                        await connectViewModel.buyDataAroundConnection {
                            openURL(url)
                        }
                    },
                    dismiss: { isPresentedDataPacks = false }
                )
                #if os(macOS)
                .frame(minWidth: 480, minHeight: 480)
                #endif
            }
    }

    @MainActor
    private func route(_ request: OutOfDataUpsellRequest) {
        let isPro = deviceManager.isPro
        let outOfData = request.reason == .outOfData
        if isPro {
            // Pro: data packs, for data that ran out; Pro's own low data
            // has nothing to sell
            guard outOfData else { return }
            connectViewModel.outOfDataUpsellRoutedAwayFromUpgradeSheet()
            isPresentedDataPacks = true
            return
        }
        guard !routing else { return }
        routing = true
        let balance = subscriptionBalanceViewModel
        Task { @MainActor in
            // the moment the data runs out and the low-data banner's Get Pro
            // both issue the offer (surface out_of_data), with the same wait
            // (SPEC P1, P2); only the out-of-data moment sends the upsell
            // events (welcomeOfferOutOfData, openUpgradeSheet's flag)
            if OutOfDataUpsell.issuesOffer(
                isPro: false,
                offerEverIssued: balance.onboardingOfferEverIssued,
                offerScreenEnabled: balance.offerScreenEnabled
            ) {
                await Self.withDeadline(OutOfDataUpsell.offerIssueWait) {
                    await balance.issueOnboardingOffer(surface: OutOfDataUpsell.offerSurface)
                }
            }
            routing = false
            let welcomeShows = WelcomeOfferSurface.sheetEnabled(
                distribution: .current,
                offerIssued: balance.onboardingOffer != nil,
                stripeOfferEligible: stripeSubscriptionStore.offerEligible
            )
            switch OutOfDataUpsell.offer(isPro: deviceManager.isPro, welcomeOfferShows: welcomeShows) {
            case .welcome:
                connectViewModel.outOfDataUpsellRoutedAwayFromUpgradeSheet()
                welcomeOfferOutOfData = outOfData
                isPresentedWelcomeOffer = true
            case .trial:
                openUpgradeSheet(.outOfData, outOfData)
            case .data:
                // became Pro meanwhile
                if outOfData {
                    connectViewModel.outOfDataUpsellRoutedAwayFromUpgradeSheet()
                    isPresentedDataPacks = true
                }
            }
        }
    }

    /// Runs `work`, returning when it finishes or after `seconds`, whichever
    /// is first. The work goes on past the deadline: an offer issued late
    /// shows on the next surface that reads it.
    private static func withDeadline(_ seconds: TimeInterval, _ work: @escaping @MainActor () async -> Void) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let done = DeadlineFlag()
            Task { @MainActor in
                await work()
                if done.take() {
                    continuation.resume()
                }
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if done.take() {
                    continuation.resume()
                }
            }
        }
    }
}

/// The first of the work and the deadline resumes the wait.
final class DeadlineFlag {
    private let lock = NSLock()
    private var taken = false

    func take() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !taken else { return false }
        taken = true
        return true
    }
}
