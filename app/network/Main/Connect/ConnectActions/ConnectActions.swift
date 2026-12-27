//
//  ConnectActions.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 9/25/25.
//

import SwiftUI
import URnetworkSdk

/// Coordinate space anchored at the top of [ConnectActions], in which the fold
/// marker reports the bottom edge of the connect button. The iOS drawer sizes
/// its collapsed peek so this fold sits a standard 12pt above the tab bar
/// (Android parity). The space lives inside ConnectActions so hosts that never
/// read the preference (macOS) still resolve it.
let connectActionsFoldCoordinateSpace = "connectActionsFold"

/// The bottom edge (maxY) of whichever connect/disconnect/reconnect button is
/// showing, measured in [connectActionsFoldCoordinateSpace]. Only one button
/// variant exists at a time; reduce keeps the deepest edge if that ever
/// changes.
struct ConnectActionsFoldPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        if let next = nextValue() {
            value = max(value ?? next, next)
        }
    }
}

private extension View {
    /// Marks this view's bottom edge as the collapsed drawer's fold. A
    /// zero-size sibling marker would add a VStack spacing slot, so the
    /// measurement rides on the button's background instead.
    func connectActionsFold() -> some View {
        background(
            GeometryReader { geometry in
                Color.clear.preference(
                    key: ConnectActionsFoldPreferenceKey.self,
                    value: geometry.frame(in: .named(connectActionsFoldCoordinateSpace)).maxY
                )
            }
        )
    }
}

/// The parts of the connect drawer a host lays out (apple/DUO.md, "Design
/// direction agreed after this research").
enum ConnectActionsPart: Equatable {
    /// the whole drawer: the location row, the action buttons and their
    /// notices, devices online and the connect options, the statistics and
    /// the plan (the phone drawer, the Mac)
    case drawer
    /// the action buttons and their notices alone, under the canvas of the
    /// split connect screen
    case actionButtons
    /// the drawer without its action buttons, in one column: the statistics
    /// pane beside the canvas
    case statisticsPane
    /// the drawer without its action buttons or devices online (both under
    /// the canvas), the statistics in two columns before the connect
    /// options: the pane under the canvas
    case stackedPane
}

/// The coordinate space of the iOS connect screen, in which the location row
/// reports its frame for the location picker's popover to point at.
let connectScreenCoordinateSpace = "connectScreen"

/// The frame of the drawer's location row in [connectScreenCoordinateSpace].
struct ConnectLocationRowFramePreferenceKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

struct ConnectActions: View {
    
    let connect: () -> Void
    let disconnect: () -> Void
    let connectionStatus: ConnectionStatus?
    let selectedProvider: SdkConnectLocation?
    let selectedProviderCount: Int
    let setIsPresented: (Bool) -> Void
    let displayReconnectTunnel: Bool
    let reconnectTunnel: (() -> Void)?
    // the sdk snapshot's upgrade (ConnectViewModel.outOfBalanceUpgrade): out
    // of balance, the buttons are the out-of-data action (Get Pro, or the
    // data packs on Pro) and, with a connection, its Disconnect
    let outOfBalanceUpgrade: Bool
    // whether a tunnel is running, for what the alert says about the traffic
    let tunnelConnected: Bool
    // a paying account refused at a data limit (DataLimitGate)
    let dataLimitReached: Bool
    let windowCurrentSize: Int32
    let isPollingSubscriptionBalance: Bool
    let availableByteCount: Int
    let pendingByteCount: Int
    let usedByteCount: Int
    // insufficient balance: the participate flow (introduction) for more data
    let promptMoreDataFlow: () -> Void
    // Get Pro: the same upgrade sheet Account presents from its plan row,
    // from where it was opened (its paywall.shown entry point)
    let openUpgradeSheet: (PaywallEntry) -> Void
    let meanReliabilityWeight: Double
    // the usage bar's referral row
    let referralLine: ReferralBonusLine
    // the usage bar referral row opens the one Referrals screen
    let openReferrals: () -> Void
    // the usage bar's info button and the out-of-balance Why? open the
    // "About your data" sheet
    let openDataInfo: () -> Void
    // the compute balance bar, under the usage bar, opens its page
    let openCompute: () -> Void
    // why the balance is out (reserved or used up) and the reserved amount
    // it names, from the last balance reading
    let outOfBalanceKind: OutOfBalanceKind
    let reservedByteCount: Int
    // a connect insufficient balance blocked, waiting to be retried by
    // itself; cancelBalanceRecovery is the refused start's Cancel
    let balanceRecovery: BalanceRecoveryState
    let cancelBalanceRecovery: () -> Void
    let isPro: Bool
    // the plan card's plan as DeviceManager publishes it: Pro, Free, or not
    // known yet, never shown as Free or with Get Pro (support inbox 4074)
    let shownPlan: ShownPlan
    // the payment the store is retrying, for the plan card's notice (see
    // PaymentPastDue), and the notice's "Update payment method" link
    let paymentPastDue: PaymentPastDue?
    let updatePaymentMethodURL: () async -> URL
    // another plan beside a crypto payment, for the plan card's notice (see
    // OtherPlan), and its close
    let otherPlan: OtherPlan?
    let closeOtherPlanNotice: () -> Void
    // the free trial's status line on the plan card, as on the Account screen
    let trialStatus: TrialStatus?
    @Binding var selectedWindowType: WindowType
    @Binding var fixedIpSize: Bool
    @Binding var allowDirect: Bool
    @Binding var postQuantumEncryption: Bool
    let dailyBalanceByteCount: Int
    // the usage bar's figures' state
    // (SubscriptionBalanceViewModel.balanceFiguresLoad): a spinner, or the
    // failure with retryPlan, before a balance loaded, never "0 B"
    var balanceFiguresLoad: SectionLoad = .loaded
    let openStatsSheet: (ConnectStatsSheet) -> Void
    // which part of the drawer this host shows
    var part: ConnectActionsPart = .drawer
    // the platform holds the device off for its network's client limit while
    // a connection is requested (ClientLimitNotice), and Retry, which dials
    // again at once
    var clientLimitHold: ClientLimitHold? = nil
    var retryClientLimit: () -> Void = {}
    // the device list, where removing a device frees a slot for this one,
    // and which lists the network's hosted proxies
    var openManageDevices: () -> Void = {}
    // the Advanced editor, which the connect view presents
    var openAdvanced: () -> Void = {}
    // the network's hosted proxies hold SOCKS or WireGuard, which are part of
    // Pro, and it has no Pro (ProFeaturesNoticeStore): the notice, with the
    // client limit notice's Get Pro and Manage devices, and its close
    var proFeaturesPrompt: ProFeaturesPrompt? = nil
    var dismissProFeatures: () -> Void = {}
    // the plan card's retry once a balance read failed: reads the balance
    // again
    var retryPlan: () -> Void = {}
    // the selected location has no post-quantum exits right now (the sdk's
    // notice): what to do, pick another location (the picker, as the
    // location row opens it) or turn post-quantum off (the switch below)
    var postQuantumUnavailable: PostQuantumUnavailableNotice? = nil
    // the data and plan alert to show (DataPlanAlertsModel.alert): little of
    // today's free data left, or a year of Pro that does not renew ending
    // soon; its action (Get Pro, Renew) and its close (away for the day)
    var dataPlanAlert: DataPlanAlert? = nil
    var dataPlanAlertAction: (DataPlanAlert) -> Void = { _ in }
    var dismissDataPlanAlert: (DataPlanAlertKind) -> Void = { _ in }
    // the out-of-data upsell (ConnectViewModel.openOutOfDataUpsell): Pro
    // first on the free plan, data packs on Pro. Nil keeps the free plan's
    // button on promptMoreDataFlow
    var openOutOfDataUpsell: (() -> Void)? = nil

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var deviceManager: DeviceManager

    // second line under the peers count: whether this device is itself
    // discoverable/connectable as a peer (providing to same-network peers).
    private var discoverableText: String {
        if deviceManager.providerDiscoverable {
            return deviceManager.deviceName.isEmpty
                ? "This device is discoverable"
                : "This device is discoverable as \(deviceManager.deviceName)"
        }
        return "Enable provide mode to make this device discoverable"
    }

    private var actionButtons: ConnectActionButtons {
        connectActionButtons(
            gateActive: outOfBalanceUpgrade,
            connectionStatus: connectionStatus,
            displayReconnectTunnel: displayReconnectTunnel
        )
    }

    private var notice: OutOfBalanceNotice {
        outOfBalanceNotice(
            buttons: actionButtons,
            kind: outOfBalanceKind,
            recovery: balanceRecovery,
            tunnelStarted: tunnelConnected,
            checkoutRidesTunnel: BillingDistribution.current.checkoutRidesTunnel
        )
    }

    /// The data limit's line: what the traffic is doing, as for out of balance.
    private var dataLimitLine: String? {
        guard dataLimitReached else {
            return nil
        }
        return InsufficientBalanceNotice.body(
            dataLimit: true,
            traffic: refusedTraffic(
                connectRequested: connectAttempt(connectionStatus: connectionStatus) == .alreadyConnected,
                tunnelStarted: tunnelConnected
            )
        )
    }

    /// "You'll be reconnected when data is available again.", with Cancel for
    /// a refused start, which has no Disconnect to stop it.
    private var willReconnectLine: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("You'll be reconnected when data is available again.")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("acceptance.insufficientBalance.willReconnect")

            if notice.cancel {
                Button(action: cancelBalanceRecovery) {
                    Text("Cancel")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .underline()
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("acceptance.insufficientBalance.cancelReconnect")
            }
        }
    }

    var body: some View {
        if part == .actionButtons {
            VStack(alignment: .leading) {
                actionButtonsSection
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            drawerContent
        }
    }

    private var drawerContent: some View {
        
        VStack {
            
            Spacer().frame(height: 16)
            
            VStack {
                
                /**
                 * Connect button
                 */
                VStack(alignment: .leading) {
                 
                    SelectedProvider(
                        selectedProvider: selectedProvider,
                        providerCount: selectedProviderCount,
                        openSelectProvider: {setIsPresented(true)}
                    )
                    // the location picker's popover points at this row
                    .background(
                        GeometryReader { rowGeometry in
                            Color.clear.preference(
                                key: ConnectLocationRowFramePreferenceKey.self,
                                value: rowGeometry.frame(in: .named(connectScreenCoordinateSpace))
                            )
                        }
                    )

                    if part == .drawer {
                        actionButtonsSection
                    }

                    if !actionButtons.upgrade && part != .stackedPane {
                        /**
                         * The extra top spacing pushes devices online just
                         * below the collapsed drawer's peek fold, so it
                         * appears only when the drawer opens.
                         */
                        Spacer().frame(height: 24)
                        connectDetails(showsPeers: true)
                    }
                    
                }
                .padding()
                .background(
                    ThemePalette.raisedCardColor,
                )
                .cornerRadius(12)

                Spacer().frame(height: 16)

                /**
                 * Statistics and dns sections
                 */
                ConnectStatsSections(
                    openSheet: openStatsSheet,
                    columns: part == .stackedPane ? 2 : 1
                )

                /**
                 * The stacked pane shows its statistics first, then the
                 * connect options, which the drawer puts by the buttons
                 */
                if part == .stackedPane && !actionButtons.upgrade {
                    Spacer().frame(height: 16)

                    VStack(alignment: .leading) {
                        connectDetails(showsPeers: false)
                    }
                    .padding()
                    .background(
                        ThemePalette.raisedCardColor,
                    )
                    .cornerRadius(12)
                }

                Spacer().frame(height: 16)

                /**
                 * Upgrade and participate flows
                 */
                planCard
                
            }
        }
        
        .padding(.horizontal)
        .padding(.bottom)
        // the space sits inside the flexible frames below and has no top
        // padding above it, so fold offsets measured in it are offsets
        // from the top of the ConnectActions content, immune to any
        // centering slack a host's frame could introduce
        .coordinateSpace(name: connectActionsFoldCoordinateSpace)
        // the stacked pane's two columns of statistics take its width
        .frame(maxWidth: part == .stackedPane ? .infinity : TabletLayout.contentWidth)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            Rectangle()
                .fill(ThemePalette.drawerColor)
        )
    }

    /**
     * The action buttons and the notices that go with them. The drawer shows
     * them under the location row, above the collapsed peek's fold; the split
     * connect screen, under the canvas.
     */
    @ViewBuilder
    private var actionButtonsSection: some View {
        /**
         * Connected on a device whose clock the sdk measures wrong: the
         * device clock message, quieter than the prominent one a stall shows
         * (DeviceClockMessage). Above the buttons and the fold, so the
         * collapsed drawer shows it.
         */
        DeviceClockConnectedBanner()

        if actionButtons.upgrade {
            /**
             * out of balance
             * not a supporter
             * disconnect stays offered while a connect is
             * requested, so the tunnel can always be released.
             * The notice and both buttons sit above the fold
             * marker, so the collapsed drawer shows them. The
             * notice leads with when the free data refreshes,
             * so upgrading does not read as the only way back.
             */

            if notice.refresh {
                HStack(alignment: .firstTextBaseline) {
                    FreeRefreshCountdownText()

                    Button(action: openDataInfo) {
                        Text("Why?")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .underline()
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("acceptance.insufficientBalance.why")
                }
            }

            // reserved data comes back as connections close
            // (no time promised); used up waits for the
            // refresh or an upgrade
            OutOfBalanceKindText(kind: notice.kind, reservedByteCount: reservedByteCount)
                .accessibilityIdentifier("acceptance.insufficientBalance.kind")

            if let trafficLine = InsufficientBalanceNotice.body(dataLimit: false, traffic: notice.traffic) {
                Text(trafficLine)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("acceptance.insufficientBalance.notice")
            }

            // this build's checkout goes through the tunnel, so paying has to
            // wait for the Disconnect below, which nothing presses for the user.
            // A kill switch that is on keeps the tunnel up after it (route local
            // off, VPNDesiredState.shouldRun), so the line names that too
            if notice.disconnectFirst {
                Text("To upgrade, press Disconnect first, and turn off the kill switch if it's on. Payment can't get through until you do.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("acceptance.insufficientBalance.disconnectFirst")
            }

            if notice.willReconnect {
                willReconnectLine
            }
            
            HStack {
                // the out-of-data action's words: Get Pro, or on Pro the
                // build's data packs (SPEC P17)
                UrButton(
                    text: OutOfDataUpsell.action(isPro: isPro, distribution: BillingDistribution.current).title,
                    action: {
                        // Pro first (OutOfDataUpsell)
                        if let openOutOfDataUpsell {
                            openOutOfDataUpsell()
                        } else {
                            promptMoreDataFlow()
                        }
                    },
                    style: .outlineSecondary,
                    accessibilityIdentifier: "acceptance.insufficientBalance.upgrade"
                )

                if actionButtons.disconnect {
                    UrButton(
                        text: "Disconnect",
                        action: disconnect,
                        style: .outlineSecondary,
                        accessibilityIdentifier: "acceptance.disconnect"
                    )
                }
            }
            .connectActionsFold()

            /**
             * The network's hosted proxies hold SOCKS or WireGuard without
             * Pro: under the balance's notice and its buttons, which stay
             * together, so in the collapsed phone drawer it is below the
             * fold until the balance is back
             */
            if let proFeaturesPrompt {
                proFeaturesNotice(proFeaturesPrompt)
            }

        } else {
            /**
             * sufficient balance
             */

            /**
             * Little of today's free data left, or a year of Pro that does
             * not renew ending soon (SPEC D4): above the fold, so the
             * collapsed drawer shows it, with its Get Pro or Renew and a
             * close that keeps it away for the day.
             */
            if let dataPlanAlert {
                DataPlanAlertBanner(
                    alert: dataPlanAlert,
                    action: { dataPlanAlertAction(dataPlanAlert) },
                    dismiss: {
                        switch dataPlanAlert {
                        case .lowData:
                            dismissDataPlanAlert(.lowData)
                        case .proEnding:
                            dismissDataPlanAlert(.proEnding)
                        }
                    }
                )
            }

            /**
             * Post-quantum encryption is on and the selected location has no
             * post-quantum exits right now: say so, with the two ways on,
             * another location or post-quantum off, saved as the switch below
             * saves it. Nothing changes until the user picks one. Above the
             * fold, so the collapsed drawer shows it; Disconnect below stays
             * the way out.
             */
            if let postQuantumUnavailable, showsPostQuantumUnavailable {
                postQuantumUnavailableNotice(postQuantumUnavailable)
            }

            /**
             * The platform holds the device off for its network's client
             * limit: what to do, with Get Pro on a free plan and Retry, which
             * dials again at once. Above the fold, so the collapsed drawer
             * shows it; Disconnect below stays the way out.
             */
            if let clientLimitHold {
                clientLimitNotice(clientLimitHold)
            }

            /**
             * The network's hosted proxies hold SOCKS or WireGuard without
             * Pro: under the client limit's notice, which is about this
             * connection, and above the fold too. It holds nothing back:
             * the buttons below stay as they are.
             */
            if let proFeaturesPrompt {
                proFeaturesNotice(proFeaturesPrompt)
            }

            /**
             * A paying account refused at a data limit: nothing to buy, and
             * Disconnect below stays the way out
             */
            if let dataLimitLine {
                Text(dataLimitLine)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("acceptance.dataLimit.notice")
            }

            /**
             * Pro used its plan's data: data packs (SPEC D3), Buy data where
             * the build may sell them, else Redeem Balance Code
             */
            if dataLimitReached, let openOutOfDataUpsell {
                UrButton(
                    text: BillingDistribution.current.buyDataLink != nil ? "Buy data" : "Redeem Balance Code",
                    action: openOutOfDataUpsell,
                    style: .outlineSecondary,
                    accessibilityIdentifier: "acceptance.dataLimit.dataPacks"
                )
            }

            /**
             * A start the gate refused waits on the balance
             * (the gate itself only shows while connected),
             * above the fold so the collapsed drawer shows it
             */
            if notice.willReconnect {
                willReconnectLine
            }

            /**
             * Action buttons
             */
            if actionButtons.connect {
                HStack {
                    UrButton(
                        text: "Connect",
                        action: connect,
                        accessibilityIdentifier: "acceptance.connect"
                    )
                }
                .connectActionsFold()
            }

            if actionButtons.retry {
                /**
                 * the connect failed: retry connects to the
                 * selected location again (the sdk rebuilds
                 * it), and disconnect stays the way out
                 */
                HStack {
                    UrButton(
                        text: "Retry",
                        action: connect,
                        accessibilityIdentifier: "acceptance.connect.retry"
                    )

                    UrButton(
                        text: "Disconnect",
                        action: disconnect,
                        style: .outlineSecondary,
                        accessibilityIdentifier: "acceptance.disconnect"
                    )
                }
                .connectActionsFold()
            } else if actionButtons.disconnect {
                UrButton(
                    text: "Disconnect",
                    action: disconnect,
                    style: .outlineSecondary,
                    accessibilityIdentifier: "acceptance.disconnect"
                )
                .connectActionsFold()
            }

            if actionButtons.reconnect {
                UrButton(
                    text: "Reconnect",
                    action: reconnectTunnel ?? {},
                )
                .connectActionsFold()
            }
        }
    }

    /// The notice shows while a connection is requested and not connected.
    private var showsPostQuantumUnavailable: Bool {
        connectionStatus == .connecting || connectionStatus == .destinationSet || connectionStatus == .connectFailed
    }

    /**
     * The no post-quantum exits notice: the line, Pick another location,
     * which opens the location picker, and Turn off post-quantum, which turns
     * the connect option off and saves it as the switch does. The buttons
     * wrap when the row doesn't fit.
     */
    @ViewBuilder
    private func postQuantumUnavailableNotice(_ notice: PostQuantumUnavailableNotice) -> some View {
        Text("No post-quantum exits in \(notice.locationName) right now")
            .font(themeManager.currentTheme.bodyFont)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("acceptance.postQuantumUnavailable.notice")

        ViewThatFits(in: .horizontal) {
            HStack {
                postQuantumPickLocationButton
                postQuantumTurnOffButton
            }
            VStack {
                postQuantumPickLocationButton
                postQuantumTurnOffButton
            }
        }
    }

    private var postQuantumPickLocationButton: some View {
        UrButton(
            text: "Pick another location",
            action: { setIsPresented(true) },
            accessibilityIdentifier: "acceptance.postQuantumUnavailable.pickLocation"
        )
    }

    private var postQuantumTurnOffButton: some View {
        UrButton(
            text: "Turn off post-quantum",
            action: { postQuantumEncryption = false },
            style: .outlineSecondary,
            accessibilityIdentifier: "acceptance.postQuantumUnavailable.turnOff"
        )
    }

    /**
     * The client limit hold's notice: the title, what to do for the plan
     * (ClientLimitNotice.body), Get Pro when UR Pro lifts the limit (the same
     * upgrade sheet as everywhere), Manage devices, where removing a device
     * frees a slot for this one (beside Get Pro on a free plan, alone on
     * Pro), and Retry. The buttons wrap when a row doesn't fit.
     */
    @ViewBuilder
    private func clientLimitNotice(_ hold: ClientLimitHold) -> some View {
        Text(ClientLimitNotice.title)
            .font(themeManager.currentTheme.bodyFont)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("acceptance.clientLimit.title")

        Text(ClientLimitNotice.body(offersUpgrade: hold.offersUpgrade))
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("acceptance.clientLimit.notice")

        // one row when it fits; else Get Pro and Manage devices, with Retry
        // under them; else one under another
        ViewThatFits(in: .horizontal) {
            HStack {
                clientLimitUpgradeButton(hold)
                clientLimitManageDevicesButton
                clientLimitRetryButton
            }
            VStack {
                HStack {
                    clientLimitUpgradeButton(hold)
                    clientLimitManageDevicesButton
                }
                clientLimitRetryButton
            }
            VStack {
                clientLimitUpgradeButton(hold)
                clientLimitManageDevicesButton
                clientLimitRetryButton
            }
        }
    }

    @ViewBuilder
    private func clientLimitUpgradeButton(_ hold: ClientLimitHold) -> some View {
        if hold.offersUpgrade {
            UrButton(
                text: "Get Pro",
                action: { openUpgradeSheet(.featureGate(SdkPaywallFeatureClientLimit)) },
                style: .outlineSecondary,
                accessibilityIdentifier: "acceptance.clientLimit.upgrade"
            )
        }
    }

    private var clientLimitManageDevicesButton: some View {
        UrButton(
            text: "Manage devices",
            action: openManageDevices,
            style: .outlineSecondary,
            accessibilityIdentifier: "acceptance.clientLimit.manageDevices"
        )
    }

    private var clientLimitRetryButton: some View {
        UrButton(
            text: "Retry",
            action: retryClientLimit,
            style: .outlineSecondary,
            accessibilityIdentifier: "acceptance.clientLimit.retry"
        )
    }

    /**
     * The Pro features notice (ProFeaturesPrompt): the network's hosted
     * proxies hold SOCKS or WireGuard, which are part of Pro, and it has no
     * Pro. Before enforcement an upgrade keeps them working; after, they
     * stopped, and an upgrade turns them back on. Or hosted proxies as a whole
     * are part of Pro, now or from a date. Get Pro opens the client
     * limit notice's upgrade sheet, which leaves the provide mode as it is,
     * and Manage devices the same device list, where a proxy can be removed.
     * The close withdraws the notice until its prompt changes (the sdk
     * decides); the device list still says it. Nothing here disconnects or
     * holds back a connection. The buttons wrap when the row doesn't fit.
     */
    @ViewBuilder
    private func proFeaturesNotice(_ prompt: ProFeaturesPrompt) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(prompt.title)
                .font(themeManager.currentTheme.bodyFont)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("acceptance.proFeatures.title")

            Spacer(minLength: 8)

            Button(action: dismissProFeatures) {
                Image(systemName: "xmark")
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .padding(4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Close"))
            .accessibilityLabel("Close")
            .accessibilityIdentifier("acceptance.proFeatures.close")
        }

        Text(prompt.body)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("acceptance.proFeatures.notice")

        ProFeaturesEmbedPlanLink(prompt: prompt)

        // one row when it fits; else one under the other
        ViewThatFits(in: .horizontal) {
            HStack {
                proFeaturesUpgradeButton
                proFeaturesManageDevicesButton
            }
            VStack {
                proFeaturesUpgradeButton
                proFeaturesManageDevicesButton
            }
        }
    }

    private var proFeaturesUpgradeButton: some View {
        UrButton(
            text: "Get Pro",
            action: { openUpgradeSheet(.featureGate(SdkPaywallFeatureProxyProtocol)) },
            style: .outlineSecondary,
            accessibilityIdentifier: "acceptance.proFeatures.upgrade"
        )
    }

    private var proFeaturesManageDevicesButton: some View {
        UrButton(
            text: "Manage devices",
            action: openManageDevices,
            style: .outlineSecondary,
            accessibilityIdentifier: "acceptance.proFeatures.manageDevices"
        )
    }

    /**
     * Devices online, whether this device is discoverable, and the connect
     * options. The stacked split connect screen shows devices online under
     * the canvas instead.
     */
    @ViewBuilder
    private func connectDetails(showsPeers: Bool) -> some View {
        if showsPeers {
            ConnectPeersLine(openLocations: { setIsPresented(true) })

            Spacer().frame(height: 6)
        }
        Text(discoverableText)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, showsPeers ? 16 : 0)

        Spacer().frame(height: 24)

        Text("Connect options")
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
        
        /**
         * connect window options
         */
        Picker(
            "Connection Mode",
            selection: $selectedWindowType
        ) {
            ForEach(WindowType.allCases) { type in
                Text(type.displayName).tag(type)
            }
        }
        .pickerStyle(.segmented)

        Spacer().frame(height: 12)
        
        /**
         * fixed IP
         * a Fixed IP window keeps its one exit for the session
         * (connect stickyExit): no hourly rotation, no spare. The sdk says in
         * which modes it applies (CanUseFixedIp: Auto, Web and Streaming;
         * owner, 2026-12-08: "Allow it in Auto")
         */
        Toggle(isOn: $fixedIpSize) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Fixed IP")
                    .font(themeManager.currentTheme.bodyFont)
                Text("Keeps one exit for the session; changes only if that provider goes offline.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
        }
        .disabled(!SdkCanUseFixedIp(selectedWindowType.rawValue))
        
        Spacer().frame(height: 12)
        
        /**
         * Allow direct
         * When "Strong Anonymization" is true, "allowDirect" is false and vice versa
         */
        Toggle(isOn: Binding(
            get: { !allowDirect },
            set: { allowDirect = !$0 }
        )) {
            Text("Strong Anonymization")
                .font(themeManager.currentTheme.bodyFont)
        }

        Spacer().frame(height: 12)

        /**
         * Post quantum encryption
         * Opportunistic e2e: providers without support fall
         * back to plaintext at this layer
         */
        Toggle(isOn: $postQuantumEncryption) {
            Text("Post Quantum Encryption")
                .font(themeManager.currentTheme.bodyFont)
        }

        Spacer().frame(height: 12)

        Divider()

        Spacer().frame(height: 4)

        /**
         * Advanced: the advanced provider settings that differ from their
         * defaults, as chips, and their editor
         */
        AdvancedSettingsRow(open: openAdvanced)
    }

    private var planCard: some View {
            
        VStack(alignment: .leading, spacing: 0) {
            
            Text("Plan")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
            
            switch shownPlan.load {
            case .failed:
                // a read failed before the server answered: neither Free nor
                // Get Pro, but a retry (support inbox 4074)
                Spacer().frame(height: 4)
                SectionLoadFailedView(retry: retryPlan)
            case .loading, .loaded:
                HStack(alignment: .firstTextBaseline) {

                    if shownPlan.load == .loading {
                        // the first balance read is on its way
                        ProgressView()
                    } else {
                        Text(shownPlan == .pro ? "Pro" : "Free")
                            .font(themeManager.currentTheme.titleCondensedFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                    }

                    Spacer()

                    // only once the server said Free
                    if shownPlan.offersUpgrade {
                        Button(action: {
                            openUpgradeSheet(.getPro)
                        }) {
                            Text("Get Pro")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                        }
                    }

                }
            }

            // the account the plan is on, as on the Account screen
            let planAccountName = SdkPlanAccountName(
                deviceManager.parsedJwt?.networkName,
                deviceManager.parsedJwt?.guestMode ?? false
            )
            if !planAccountName.isEmpty {
                Text("Account: \(planAccountName)")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }

            // the free trial's end, and what it turns into then
            if let trialStatus {
                TrialStatusLine(trial: trialStatus)
            }

            // a payment that did not go through, a free trial's first charge
            // or a renewal, while the store retries it, as on the account
            // plan card; Pay with crypto opens the upgrade sheet as Get Pro does
            if let paymentPastDue {
                PaymentPastDueNotice(
                    pastDue: paymentPastDue,
                    updatePaymentMethodURL: updatePaymentMethodURL,
                    openUpgradeSheet: { openUpgradeSheet(.paymentFailed) }
                )
            }

            // another plan beside a crypto payment, as on the account plan card
            if let otherPlan {
                OtherPlanNotice(
                    otherPlan: otherPlan,
                    updatePaymentMethodURL: updatePaymentMethodURL,
                    close: closeOtherPlanNotice
                )
            }

            UsageBar(
                availableByteCount: availableByteCount,
                pendingByteCount: pendingByteCount,
                usedByteCount: usedByteCount,
                meanReliabilityWeight: meanReliabilityWeight,
                referralLine: referralLine,
                dailyBalanceByteCount: dailyBalanceByteCount,
                openReferrals: openReferrals,
                openDataInfo: openDataInfo,
                figuresLoad: balanceFiguresLoad,
                openCompute: openCompute
            )

            // the figures' failed read, when the plan above does not show
            // its retry already (monitor alert 213)
            if UsageBar.figuresOfferRetry(
                figuresLoad: balanceFiguresLoad,
                planLoad: shownPlan.load,
                planShowsGuest: false
            ) {
                SectionLoadFailedView(retry: retryPlan)
            }
            
        }
        .padding()
        .background(
            ThemePalette.raisedCardColor,
        )
        .cornerRadius(12)
    }
    
}

/**
 * Network peers status line: a dot (green when peers are online, amber at
 * zero) + "{n} peers", always shown. Tapping opens the location chooser,
 * which lists these peers at top. Peer state lives in the network
 * extension's device, which only runs while the tunnel is up: until then the
 * count would be a stale zero presented as fact, so the line goes gray and
 * says discovery is disabled instead. The drawer shows it under the action
 * buttons; the stacked split connect screen, centered under the canvas.
 */
struct ConnectPeersLine: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var networkPeersStore: NetworkPeersStore

    let openLocations: () -> Void
    // the drawer's line spans its card; under the canvas it is centered
    var fillsWidth: Bool = true

    // ALL connected devices (a device is online whether or not it provides);
    // the chooser's peers section stays provide-filtered (connectable only)
    private var peerCount: Int { networkPeersStore.connectedCount }
    private var peersAvailable: Bool { networkPeersStore.peersAvailable }

    var body: some View {
        if peersAvailable && networkPeersStore.isListOff {
            NetworkPeersListOff(fillsWidth: fillsWidth)
        } else {
            line
        }
    }

    private var line: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(peersAvailable
                    ? (peerCount > 0 ? Color.urGreen : Color.urAmber)
                    : themeManager.currentTheme.textMutedColor)
                .frame(width: 8, height: 8)
            if peersAvailable {
                // the catalog selects the plural form for the count
                Text("You have \(peerCount) other devices online")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            } else {
                Text("Peer discovery disabled until connected")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            if fillsWidth {
                Spacer()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { openLocations() }
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("acceptance.peers.open")
    }
}

//#Preview {
//    ConnectActions()
//}
