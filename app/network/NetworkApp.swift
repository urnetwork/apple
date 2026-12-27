//
//  NetworkApp.swift
//  network
//
//  Created by brien on 11/18/24.
//

import SwiftUI
import URnetworkSdk
import GoogleSignIn

enum PresentationLifecycleTransition: Equatable {
    case resume
    case suspend
}

struct PresentationLifecycleState {
    private(set) var isActive = false

    static func shouldBeActive(sceneActive: Bool, presentationVisible: Bool) -> Bool {
        return sceneActive && presentationVisible
    }

    mutating func update(isActive nextIsActive: Bool) -> PresentationLifecycleTransition? {
        guard isActive != nextIsActive else {
            return nil
        }
        isActive = nextIsActive
        return nextIsActive ? .resume : .suspend
    }

    mutating func update(
        sceneActive: Bool,
        presentationVisible: Bool
    ) -> PresentationLifecycleTransition? {
        return update(
            isActive: Self.shouldBeActive(
                sceneActive: sceneActive,
                presentationVisible: presentationVisible
            )
        )
    }
}

struct PresentationWorkState {
    static func shouldRun(
        presentationActive: Bool,
        workReady: Bool = true
    ) -> Bool {
        return presentationActive && workReady
    }
}

/**
 * What the connect view model does on a device change or a presentation
 * transition. No device (signed out, or the device went away) is a reset,
 * whatever the window state: suspended instead, the signed out account's
 * pending status, waiting start, balance recovery and notice outlived it
 * until the next resume, and the start could still connect. With a device,
 * a hidden presentation suspends, and a shown one sets up unless it already
 * presents that device.
 */
enum ConnectViewModelUpdate: Equatable {
    case reset
    case suspend
    case setup
    case unchanged

    static func next(hasDevice: Bool, presentationActive: Bool, presentsDevice: Bool) -> ConnectViewModelUpdate {
        guard hasDevice else {
            return .reset
        }
        guard presentationActive else {
            return .suspend
        }
        return presentsDevice ? .unchanged : .setup
    }
}

/**
 * The window's setup (NetworkApp.updateConnectViewModel's `.setup`), made
 * once the connect commands queued so far have run.
 *
 * Setup opens the window's controller, adds its listeners and reads the
 * device on the main actor (setupConnectViewModel and the device stores'
 * setup). On the sdk's DeviceRemote each of these takes the device's state
 * lock, which a connect or disconnect command keeps through its rpc to the
 * extension, up to the 60 s rpc timeout: showing the window (macOS) or
 * foregrounding the app (iOS) right after a tap froze the main actor for as
 * long. Until the setup, the view model stays suspended on the device, which
 * makes no device call on the main actor and shows the status, a pending
 * tap's included.
 *
 * Each schedule replaces the one before (its token), and so does `cancel`,
 * on any later hide, reset or device change. A setup runs only while its
 * token is current and `stillWanted` holds (the window still active, the
 * device unchanged). A tap made during the wait queues a command the setup
 * would wait on again: just before setup the commands are checked again and
 * waited for, at most `retryLimit` more times, then the setup runs, as it
 * did before.
 */
@MainActor
final class DeferredWindowSetup {
    static let retryLimit = 3

    private var token = 0

    /// Retires the setup scheduled last, if it has not run.
    func cancel() {
        token += 1
    }

    /// Runs `setup` once `model`'s queued commands have run (see the type).
    /// The task ends after the setup, or when the setup was retired.
    @discardableResult
    func schedule(
        _ model: ConnectViewModel,
        stillWanted: @escaping @MainActor () -> Bool,
        setup: @escaping @MainActor () -> Void
    ) -> Task<Void, Never> {
        token += 1
        let token = self.token
        return Task { @MainActor [weak self] in
            var waits = 0
            repeat {
                await model.connectCommandsSettled()
                waits += 1
                guard let self, self.token == token, stillWanted() else {
                    return
                }
            } while model.hasPendingConnectCommands && waits <= Self.retryLimit
            setup()
        }
    }
}

#if os(macOS)
/**
 * The macOS menu bar's connection row and icon. Only the connected status
 * reads as connected: the sdk's CONNECT_FAILED can last indefinitely, and a
 * destination set, a connect in progress or a start waiting on its balance
 * is not a connection yet. The row says what the main window says
 * (ConnectStatusIndicator), and the icon shows connected only when it is.
 *
 * The one exception is a destination set from the device's location alone
 * (`fromLocation`, ConnectViewModel.connectionStatusFromLocation): with the
 * window hidden nothing reports how far the connection got, so a set
 * location reads as connected once the tunnel is up, and as connecting
 * until then (a tunnel that never starts: the vpn permission or the system
 * extension not approved, the profile removed).
 *
 * CONNECTED with the tunnel stopped (`tunnelConnected` false) says what the
 * main window says there, "VPN tunnel disconnected". The view model keeps
 * the tunnel's listener while the window is hidden, so both cases follow
 * the tunnel then too.
 *
 * The sdk's notice that the selected location has no post-quantum exits
 * right now (ConnectViewModel.menuBarPostQuantumUnavailable) replaces
 * connecting and couldn't connect, as it does in the main window, and never
 * shows over a connection. While the window's controller is open it is the
 * controller's, as the main window shows it. Without one (the window hidden,
 * or shown while its setup waits on a command) it is the device's
 * (Device.getPostQuantumUnavailable, mirrored from the extension). The
 * device holds it only while its connection is not connected, so it also
 * replaces a location the row would read as connected once the tunnel is up.
 */
enum MenuBarConnectionState: Equatable {
    case connected
    case tunnelDisconnected
    case connecting
    case failed
    case disconnected
    // the sdk's notice, with the location's name as the location list shows it
    case postQuantumUnavailable(locationName: String)

    init(
        _ connectionStatus: ConnectionStatus?,
        fromLocation: Bool = false,
        tunnelConnected: Bool = true,
        postQuantumUnavailable: PostQuantumUnavailableNotice? = nil
    ) {
        if let postQuantumUnavailable {
            switch connectionStatus {
            case .connecting, .destinationSet, .connectFailed:
                self = .postQuantumUnavailable(locationName: postQuantumUnavailable.locationName)
                return
            default:
                break
            }
        }
        switch connectionStatus {
        case .connected:
            self = tunnelConnected ? .connected : .tunnelDisconnected
        case .destinationSet where fromLocation:
            self = tunnelConnected ? .connected : .connecting
        case .connecting, .destinationSet:
            self = .connecting
        case .connectFailed:
            self = .failed
        case .disconnected, .none:
            self = .disconnected
        }
    }

    /// The SF Symbol before the label.
    var symbol: String {
        switch self {
        case .connected: return "checkmark"
        case .tunnelDisconnected: return "exclamationmark.triangle"
        case .connecting: return "ellipsis"
        case .failed: return "exclamationmark.triangle"
        case .disconnected: return "xmark"
        case .postQuantumUnavailable: return "exclamationmark.triangle"
        }
    }

    /// Read as a checklist, like the row below it: "✓ Connected", "✗ Connected".
    var label: String {
        switch self {
        case .connected, .disconnected: return String(localized: "Connected")
        case .tunnelDisconnected: return String(localized: "VPN tunnel disconnected 😓")
        case .connecting: return String(localized: "Connecting…")
        case .failed: return String(localized: "Couldn't connect")
        case .postQuantumUnavailable(let locationName):
            return String(localized: "No post-quantum exits in \(locationName) right now")
        }
    }

    /// The menu bar icon, with or without public providing.
    func iconName(providing: Bool) -> String {
        switch (self == .connected, providing) {
        case (true, true): return "MenuBarProvideConnect"
        case (true, false): return "MenuBarNoProvideConnect"
        case (false, true): return "MenuBarProvideNoConnect"
        case (false, false): return "MenuBarNoProvideNoConnect"
        }
    }
}

/// The menu bar's action: Connect when disconnected, Disconnect for any
/// connection asked for, and none with no status (signed out, or before the
/// first status), where Disconnect had nothing to end.
enum MenuBarConnectAction: Equatable {
    case connect
    case disconnect

    init?(_ connectionStatus: ConnectionStatus?) {
        switch connectionStatus {
        case .none:
            return nil
        case .disconnected:
            self = .connect
        case .connecting, .destinationSet, .connected, .connectFailed:
            self = .disconnect
        }
    }
}
#endif

private struct PresentationActiveEnvironmentKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var presentationActive: Bool {
        get { self[PresentationActiveEnvironmentKey.self] }
        set { self[PresentationActiveEnvironmentKey.self] = newValue }
    }
}

/// Started by AppMain.
struct NetworkApp: App {
    @Environment(\.scenePhase) private var scenePhase
    
#if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
#elseif os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var mainWindow: NSWindow?
    @State private var mainWindowVisible = true
    // closed, and not only covered or in the Dock
    @State private var mainWindowClosed = false
    @StateObject private var macLock = MacLock()
    #if DIRECT_DOWNLOAD
    // the direct-download build ships the tunnel as a system extension that
    // macOS must install (and the user approve once) before it can run
    @StateObject private var systemExtensionActivator = SystemExtensionActivator()
    // and updates itself from the official releases (the App Store build
    // updates through the store): checked at launch, throttled, and from
    // Settings
    @StateObject private var directUpdater = DirectUpdater()
    #endif
    // the per-app split tunnel (macOS 15+): the system extension and its
    // transparent proxy configuration, kept in step with the excluded apps
    @StateObject private var splitTunnelProxyController = SplitTunnelProxyController()
    // the sdk's split tunnel plan, applied to the proxy controller
    @StateObject private var splitTunnelEnforcementFollower = SplitTunnelEnforcementFollower()
#endif
    
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = true

    @State private var keyEventMonitor: Any?
    @State private var presentationLifecycle = PresentationLifecycleState()
    
    let themeManager = ThemeManager.shared
    let startupMode: AppStartupMode
    
    @StateObject var deviceManager: DeviceManager

    @StateObject var connectViewModel: ConnectViewModel

    // the stores below that follow the device, set up and reset with the
    // connect view model (DeviceStores)
    private let deviceStores: DeviceStores
    // the window's setup, once the queued connect commands have run
    private let windowSetup = DeferredWindowSetup()
    @StateObject var throughputStore: ThroughputStore
    @StateObject var blockActionsStore: BlockActionsStore
    @StateObject var splitRulesStore: SplitRulesStore
    @StateObject var appSplitStore: AppSplitStore
    @StateObject var dnsSettingsStore: DnsSettingsStore
    @StateObject var transportSettingsStore: TransportSettingsStore
    @StateObject var networkPeersStore: NetworkPeersStore
    @StateObject var reliabilityStore: ReliabilityStore
    // this device's provider status from the server, for the provider statistics
    @StateObject var providerStatusStore: ProviderStatusStore
    // the transport delay, for the slow internet pill
    @StateObject var transportDelayStore: TransportDelayStore
    #if os(macOS)
    // the menu bar's slow internet row: its own store, for the device's life,
    // since the device stores reset when the window hides (apple/DELAY.md §5.3)
    @StateObject private var menuBarTransportDelayStore: TransportDelayStore
    // the menu bar's network rows: this device, the other devices and the
    // listeners (owner 2026-12-01), one sdk controller per sign-in, read only
    // while the menu is open
    @StateObject private var networkMenuStore = NetworkMenuStore()
    // the hotspot proxy's join notification, which the Mac's app posts (the
    // tunnel extension does on iPhone and iPad): following the device for its
    // life, window shown or not
    private let hotspotProxyJoinNotifier = HotspotProxyJoinNotifier()
    #endif
    // what providing does on battery, and the power state (P077)
    @StateObject var providePowerStore = ProvidePowerStore()
    // the main screen's notice of the network's Pro features in use (SOCKS
    // and WireGuard proxies without Pro): one sdk controller per sign-in,
    // following the device, window shown or not
    @StateObject var proFeaturesNoticeStore = ProFeaturesNoticeStore()
    // where a Home Screen widget tap takes the app (urnetwork://widgets/...)
    @StateObject var deepLinkRouter = DeepLinkRouter()
    // the signed-in account's claims in flight and capture the flag lines:
    // one session for every window (EarningsSessions), following the device
    // whatever window is up
    @StateObject var earningsSessions: EarningsSessions
    // the signed-in device's one-tap Top 200 claim: one for the app, kept
    // while it runs, whatever window is up (Top200ClaimStore)
    @StateObject var top200ClaimStore: Top200ClaimStore
    // the connect drawer's advanced provider settings, from the local state
    // of the network space in use (AdvancedSettingsStore)
    @StateObject var advancedSettingsStore = AdvancedSettingsStore()
    // the dialog that asks whether to send the crash report, for the app's
    // run: the sdk's controller on the store opened below
    // (CrashReportPrompt)
    @StateObject private var crashReportPrompt: CrashReportPrompt
    // the sidecar's tabs, and the one Sidecar their screens open on: closed
    // until the sdk's shell controller opens it, and the app is as it was
    // (SidecarShell)
    @StateObject private var sidecarShell: SidecarShell

    init() {
        // the app process writes its own logs too: glog writes NOTHING until a
        // log dir is set, so without this the app half of a diagnostic bundle
        // would be empty
        DiagnosticsLogLocation.configure(processName: DiagnosticsLogLocation.appProcessName)

        let startupMode = HardwareNoVPNLaunchContract.current
        self.startupMode = startupMode
        // Hosted unit tests run inside this process (XCTest sets
        // XCTestConfigurationFilePath) and build their own spaces, so the app
        // builds none: the bundled space would dial the network before any
        // test runs. UI tests launch the app as a process of its own, without
        // the variable, and keep the normal startup.
        let hostsUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        // what a crash left of the files of someone's mail
        MailFiles.clear()
        // the app's recent crash and hang reports, kept on the device until
        // the user answers the crash report dialog (CrashReportPrompt):
        // opened before the MetricKit subscriber below hands it any, and none
        // under hosted unit tests, a rejected hardware test launch or a UI
        // test (the dialog would cover what the test drives)
        let crashReportStore = startupMode.allowsStartupInitialization && !hostsUnitTests
            && !CrashReportPrompt.launchedByUITest(ProcessInfo.processInfo.arguments)
            ? CrashReportPrompt.openStore()
            : nil
        _crashReportPrompt = StateObject(wrappedValue: CrashReportPrompt(store: crashReportStore))
        #if canImport(MetricKit)
        // why the app's earlier processes ended, in the logs "send feedback
        // with logs" uploads (AppExitDiagnostics, support 8190): after the log
        // directory is configured above, since the sdk writes into it, and not
        // under hosted unit tests, which point it elsewhere. Each crash and
        // hang goes to the crash report store too
        if startupMode.allowsStartupInitialization && !hostsUnitTests {
            AppExitDiagnostics.shared.start(crashReportStore: crashReportStore)
        }
        #endif
        // the app's own API calls leave outside the tunnel in every state,
        // before the device manager's space dials (SPEC P20, ApiEgress.swift);
        // hosted unit tests keep the routing table
        if startupMode.allowsStartupInitialization && !hostsUnitTests {
            ApiEgressBinding.shared.start()
        }
        let deviceManager = DeviceManager(startupMode: startupMode, automaticallyInitialize: !hostsUnitTests)
        _deviceManager = StateObject(wrappedValue: deviceManager)
        // not under hosted unit tests or a rejected hardware test launch,
        // where it stays closed
        let sidecarShell = SidecarShell()
        _sidecarShell = StateObject(wrappedValue: sidecarShell)
        if startupMode.allowsStartupInitialization && !hostsUnitTests {
            sidecarShell.follow(deviceManager)
            #if os(macOS)
            // with a window or without: a web browser may ask for Burner, and
            // the shortcut opens Find a login
            MacBrowsers.shared.follow(sidecarShell.host)
            QuickLogin.shared.follow(sidecarShell.host)
            #endif
        }
        #if os(macOS)
        // the app provides while the VPN is off (apple#174); only this
        // manager's, not the intents' or the previews'
        if startupMode.allowsVPNProfileSystemAccess && !hostsUnitTests {
            deviceManager.appProviderHost = AppProviderHost()
        }
        #endif
        let connectViewModel = ConnectViewModel()
        _connectViewModel = StateObject(wrappedValue: connectViewModel)
        // the device stores close their device subs and controllers on the
        // connect view model's command queue, after its commands, never on
        // the main actor (DeviceStores)
        let deviceStores = DeviceStores(deviceWorkQueue: connectViewModel.connectCommandQueue)
        self.deviceStores = deviceStores
        _throughputStore = StateObject(wrappedValue: deviceStores.throughputStore)
        _blockActionsStore = StateObject(wrappedValue: deviceStores.blockActionsStore)
        _splitRulesStore = StateObject(wrappedValue: deviceStores.splitRulesStore)
        _appSplitStore = StateObject(wrappedValue: deviceStores.appSplitStore)
        _dnsSettingsStore = StateObject(wrappedValue: deviceStores.dnsSettingsStore)
        _transportSettingsStore = StateObject(wrappedValue: deviceStores.transportSettingsStore)
        _networkPeersStore = StateObject(wrappedValue: deviceStores.networkPeersStore)
        _reliabilityStore = StateObject(wrappedValue: deviceStores.reliabilityStore)
        _providerStatusStore = StateObject(wrappedValue: deviceStores.providerStatusStore)
        _transportDelayStore = StateObject(wrappedValue: deviceStores.transportDelayStore)
        #if os(macOS)
        _menuBarTransportDelayStore = StateObject(
            wrappedValue: TransportDelayStore(deviceWorkQueue: connectViewModel.connectCommandQueue)
        )
        #endif
        // one earnings session for the signed-in account, which every window
        // shares: a sign-in's device gets a fresh one, a sign-out ends it
        let earningsSessions = EarningsSessions()
        _earningsSessions = StateObject(wrappedValue: earningsSessions)
        earningsSessions.follow(deviceManager.$device) { [weak deviceManager] (device: SdkDeviceRemote) in
            let api = deviceManager?.api
            return EarningsSession(client: EarningsSdkClient(
                api: api,
                urApiService: UrApiService(apiProvider: { api }),
                device: device
            ))
        }
        // and one Top 200 claim, on the same device
        let top200ClaimStore = Top200ClaimStore()
        _top200ClaimStore = StateObject(wrappedValue: top200ClaimStore)
        top200ClaimStore.follow(deviceManager.$device)
        appDelegate.deviceManager = deviceManager
        appDelegate.sidecarHost = sidecarShell.host
        #if os(iOS)
        // no push for the account reaches this phone from its logout on, and
        // what its wakes showed goes
        deviceManager.accountLeaves = { [host = sidecarShell.host] in host.signOutStarted() }
        #endif
        // every logout, the server's included, stops the account connecting
        deviceManager.logoutStarted = { [weak connectViewModel, weak top200ClaimStore] device in
            connectViewModel?.signOutStarted(device: device)
            // and ends its Top 200 claim here, with the claim's notification
            top200ClaimStore?.signedOut()
            #if os(iOS)
            // and ends the slow internet Live Activity at once
            TransportDelayActivityAppDriver.shared.signedOut()
            #endif
            // and clears the re-engagement state the app and the tunnel
            // share, with its reminders
            Reengagement.shared.signedOut()
            // and drops the trial reminder: both local notification families
            // go at sign-out
            TrialReminderNotice.withdraw()
            BotProgramNotice.withdraw()
            BotLeftOpenNotice.withdraw()
            ModelProviderNotice.withdraw()
            // and the Pro-ending notification the data and plan alerts keep
            DataPlanAlertsModel.shared.signedOut()
            // and a message to Support that wasn't in its field yet
            SupportOffer.shared.signedOut()
        }
        // a Mac App Store purchase, and Buy data's page, can't go through with
        // the kill switch on (ConnectViewModel.purchaseAroundConnection,
        // buyDataAroundConnection): they read the setting the settings toggle
        // writes
        connectViewModel.killSwitchOn = { [weak deviceManager] in
            deviceManager?.routeLocal == false
        }
        // a connect the start gate reads a stale balance for holds the
        // traffic meanwhile, through the vpn manager (owner 2026-12-18)
        connectViewModel.connectGateHold = { [weak deviceManager] event in
            deviceManager?.vpnManager?.connectGateHold(event)
        }
        #if os(macOS)
        // every quit waits for its queued commands (QuitSequence)
        appDelegate.connectViewModel = connectViewModel
        QuitQuestion.shared.cost = { [host = sidecarShell.host] in host.quitCost }
        #endif
        // the re-engagement rules hear of every connection and its end,
        // window shown or not, and read and turn on Connect On Demand through
        // the vpn manager (Reengagement)
        Reengagement.shared.follow(connectViewModel: connectViewModel, deviceManager: deviceManager)

        /**
         * Start the StoreKit transaction listener at PROCESS launch, per
         * Apple's guidance — not at MainView creation (post-login). A renewal,
         * an Ask to Buy approval, or a cross-device purchase delivered while
         * the app sits on the login screen is reported to the server, finished
         * only on a terminal answer, and recorded here — then picked up by the
         * per-network gate when its network logs in. The api provider hands
         * the monitor whatever session api exists at report time (an empty
         * byJwt means logged out, and reporting defers until login).
         */
        // not in the direct-download build: billing there is Stripe only
        // (plan: macos-direct-download.md), so there is no App Store
        // transaction stream to listen to
        #if !DIRECT_DOWNLOAD
        if startupMode != .rejectedHardwareTestRequest {
            AppStoreTransactionMonitor.shared.start(
                apiProvider: { [weak deviceManager] in
                    deviceManager?.api
                },
                sessionNetworkIdProvider: { [weak deviceManager] in
                    deviceManager?.parsedJwt?.networkId.flatMap { UUID(uuidString: $0.idStr) }
                }
            )
        }
        #endif

        #if os(iOS)
        // for styling NavigationTitle
        // todo - can probably be moved to top of app
        if let largeFont = UIFont(name: "ABCGravity-Extended", size: 32) {
            UINavigationBar.appearance().largeTitleTextAttributes = [.font: largeFont]
        }
        if let titleFont = UIFont(name: "PP NeueBit", size: 24) {
            UINavigationBar.appearance().titleTextAttributes = [.font: titleFont]
        }
        #endif
    }
    
    func setupConnectViewModel(_ device: SdkDeviceRemote) {
        
        let connectViewController = device.openConnectViewController()
        
        self.connectViewModel.setup(
            api: deviceManager.api,
            device: device,
            connectViewController: connectViewController
        )
        
    }

    func updateConnectViewModel(_ device: SdkDeviceRemote?) {
        let update = ConnectViewModelUpdate.next(
            hasDevice: device != nil,
            presentationActive: presentationLifecycle.isActive,
            presentsDevice: device != nil
                && connectViewModel.device == device
                && connectViewModel.connectViewController != nil
        )
        switch update {
        case .reset:
            windowSetup.cancel()
            connectViewModel.reset()
            resetDeviceStores()
            // signed out: the Advanced panel goes with the account
            advancedSettingsStore.reset()
        case .suspend:
            windowSetup.cancel()
            connectViewModel.suspend(api: deviceManager.api, device: device)
            resetDeviceStores()
        case .setup:
            if let device {
                deferSetup(device)
            }
        case .unchanged:
            return
        }
    }

    /// The window's setup on `device`, once the connect commands queued so
    /// far have run (DeferredWindowSetup). Meanwhile the view model is
    /// suspended on the device: it stays so when the window shows again, and
    /// moves there from a reset or another device, which makes no device call
    /// on the main actor either.
    private func deferSetup(_ device: SdkDeviceRemote) {
        if connectViewModel.device !== device {
            connectViewModel.suspend(api: deviceManager.api, device: device)
            resetDeviceStores()
        }
        windowSetup.schedule(
            connectViewModel,
            stillWanted: {
                presentationLifecycle.isActive && deviceManager.device === device
            },
            setup: {
                setupConnectViewModel(device)
                setupDeviceStores(device)
            }
        )
    }

    private func setupDeviceStores(_ device: SdkDeviceRemote) {
        deviceStores.setup(device, localState: deviceManager.asyncLocalState?.getLocalState())
        // and the device's Advanced panel, for the drawer's Advanced row and
        // its editor
        advancedSettingsStore.setup(device)
    }

    /// Makes no call on the device on the main actor (DeviceStores), right
    /// after the suspend, which makes none either.
    private func resetDeviceStores() {
        deviceStores.reset()
        // the Advanced panel's controller closes with them, while the window
        // is hidden or the app in the background; its panel stays drawn for
        // the next setup
        advancedSettingsStore.suspend()
    }

    // Cold launch already gets a fresh JWT (the SDK's token manager refreshes
    // once immediately on start), but returning from the background does not
    // -- the token manager only refreshes on a schedule (at a point drawn
    // between 40% and 50% of each token's lifetime) or when explicitly asked.
    // Force one here so anything that could have changed out-of-band (e.g. a
    // network name changed from another device or the web dashboard) shows up
    // when the user comes back to the app, not just after a local rename or a
    // full logout/login. The request goes to the device off the main actor
    // (DeviceManager.refreshJwt).
    private func refreshJwtOnForeground() {
        deviceManager.refreshJwt()
    }

    private func setPresentationActive(_ active: Bool) {
        guard let transition = presentationLifecycle.update(isActive: active) else {
            return
        }

        applyPresentationLifecycleTransition(transition)
    }

    private func applyPresentationLifecycleTransition(
        _ transition: PresentationLifecycleTransition
    ) {
        switch transition {
        case .resume:
            deviceManager.applicationDidBecomeActive()
            providePowerStore.applicationDidBecomeActive()
            updateConnectViewModel(deviceManager.device)
            // in front again: the proxies may have changed meanwhile (ur.io,
            // another device), and the plan with them
            proFeaturesNoticeStore.refresh()
            sidecarShell.setForeground(true)
            // and the claim looks where it stands
            top200ClaimStore.setPresentationActive(true)
        case .suspend:
            top200ClaimStore.setPresentationActive(false)
            deviceManager.applicationDidBecomeInactive()
            sidecarShell.setForeground(false)
            // inactive now: suspends, or resets with no device
            updateConnectViewModel(deviceManager.device)
        }
    }
    
    #if os(macOS)
    private var menuBarConnection: MenuBarConnectionState {
        MenuBarConnectionState(
            connectViewModel.connectionStatus,
            fromLocation: connectViewModel.connectionStatusFromLocation,
            tunnelConnected: connectViewModel.tunnelConnected,
            postQuantumUnavailable: connectViewModel.menuBarPostQuantumUnavailable
        )
    }
    #endif
    
    private var provideEnabled: Bool {
        // reflect PUBLIC providing only: Network provide (same-network peers) is
        // always active, so the provider existing is not a meaningful signal. Use
        // the listener-backed cache: SwiftUI can evaluate this property repeatedly
        // while drawing the menu, and a synchronous SDK/RPC getter here stalls the
        // main actor on every evaluation.
        return deviceManager.providingPublicly
    }

    #if os(macOS)
    private var menuBarImage: String {
        menuBarConnection.iconName(providing: provideEnabled)
    }
    #endif
    
    
    var body: some Scene {
        WindowGroup {
            
            
            #if os(iOS)
            Group {
                #if DEBUG && URNETWORK_HARDWARE_UI_TESTING
                if startupMode == .rejectedHardwareTestRequest {
                    HardwareNoVPNRejectedView()
                } else if let result = ColdRelaunchIntegrationHarness.result {
                    ColdRelaunchIntegrationView(result: result)
                } else {
                    ContentView()
                }
                #elseif DEBUG
                if let result = ColdRelaunchIntegrationHarness.result {
                    ColdRelaunchIntegrationView(result: result)
                } else {
                    ContentView()
                }
                #else
                ContentView()
                #endif
            }
                .environmentObject(themeManager)
                .environmentObject(deviceManager)
                .environmentObject(connectViewModel)
                .environmentObject(throughputStore)
                .environmentObject(blockActionsStore)
                .environmentObject(splitRulesStore)
                .environmentObject(appSplitStore)
                .environmentObject(dnsSettingsStore)
                .environmentObject(transportSettingsStore)
                .environmentObject(networkPeersStore)
                .environmentObject(reliabilityStore)
                .environmentObject(providerStatusStore)
                .environmentObject(transportDelayStore)
                .environmentObject(providePowerStore)
                .environmentObject(deepLinkRouter)
                .environmentObject(proFeaturesNoticeStore)
                .environment(\.hostedProxiesPartOfPro, proFeaturesNoticeStore.hostedProxiesPartOfPro)
                .environmentObject(earningsSessions)
                .environmentObject(top200ClaimStore)
                .environmentObject(advancedSettingsStore)
                .environmentObject(sidecarShell)
                .environmentObject(sidecarShell.host)
                .environment(\.presentationActive, presentationLifecycle.isActive)
                // the payout key's reminder, tapped: the Key screen
                .onReceive(BittensorKeyReminderTaps.shared.$pending) { pending in
                    if pending, BittensorKeyReminderTaps.shared.consume() {
                        deepLinkRouter.openEarningsKeyScreen()
                    }
                }
                // where sheets go while a fold divides the window (iPhone
                // Duo partly folded like a book; apple/DUO.md item 11)
                .publishesSheetPlacement()
                .onOpenURL { url in
                    if CloudConsoleLink.take(url, handIn: {
                        sidecarShell.host.source?.sidecar.cloudConsoleLink($0) ?? false
                    }) {
                        // the return from AWS's console, which a sign-in here
                        // waited for
                    } else if TeamSignIn.shared.take(url) {
                        // the return of a sign-in through a Team's own
                        // provider, which nothing else is given
                    } else if let destination = WidgetDestination(url: url) {
                        // a Home Screen widget tap: the tab view and the
                        // connect view route it
                        deepLinkRouter.open(destination)
                    } else if let destination = OnboardingDestination(url: url) {
                        // an onboarding email's link, after the ur.io landing page
                        deepLinkRouter.open(destination)
                    } else if let sectionId = SidecarSectionLink.section(of: url) {
                        // a link to Burner, the Bot, Support or Account: the
                        // tab view lands it, after the sign-in when signed out
                        deepLinkRouter.openSection(sectionId)
                    } else if let link = Top200SignDestination(url: url) {
                        // the ur.io Top 200 page's "Open in the app": only
                        // fills the sign screen's field. Dropped while signed out
                        if deviceManager.device != nil {
                            deepLinkRouter.open(link)
                        }
                    } else {
                        GIDSignIn.sharedInstance.handle(url)
                    }
                }
                // Dark, Light or Auto, as the Appearance setting says: the
                // local state of the network space in use keeps it
                .followsAppearance(themeManager)
                .onReceive(deviceManager.$networkSpace) { networkSpace in
                    let localState = networkSpace?.getAsyncLocalState()?.getLocalState()
                    themeManager.follow(localState: localState)
                }
                // asks whether to send the crash report while the sdk says,
                // its controller open once this screen shows
                .modifier(CrashReportPromptDialog(prompt: crashReportPrompt, deviceManager: deviceManager))
                .background(themeManager.currentTheme.backgroundColor)
                .onReceive(deviceManager.$device) { device in
                    updateConnectViewModel(device)
                    // a sign-in opens the Pro features notice's controller,
                    // a sign out closes it
                    proFeaturesNoticeStore.follow(api: deviceManager.api, device: device)
                    #if DEBUG
                    PhysicalPeerTestDriver.runIfRequested(
                        deviceManager: deviceManager,
                        connectViewModel: connectViewModel,
                        networkPeersStore: networkPeersStore
                    )
                    #endif
                }
                // the connect screen's pill stack is told the plan now and at
                // each change: its mode pill is for UR Pro only
                .onReceive(deviceManager.$isPro) { isPro in
                    connectViewModel.setConnectPillStackPro(isPro)
                }
                .onChange(of: deviceManager.isPro) { isPro in
                    // the plan is Pro now, as after a purchase from the
                    // client limit prompt: a device the limit holds off dials
                    // again at once instead of waiting out the hold, past the
                    // backoff of any retries refused before the purchase (the
                    // change retry). Only a hold that offered the upgrade:
                    // isPro also turns true when a Pro account's app starts,
                    // and no plan lifts a hold at the Pro limit, so that retry
                    // would only be refused again
                    if isPro, connectViewModel.clientLimitHoldOfferedUpgrade {
                        connectViewModel.retryClientLimitAfterChange()
                    }
                    // and the Pro features notice reads the plan again: the
                    // server's, live, decides whether it stays
                    proFeaturesNoticeStore.refresh()
                }
                .onChange(of: scenePhase) { phase in
                    setPresentationActive(phase == .active)
                    // the slow internet Live Activity starts from the app
                    // only in the foreground (TransportDelayActivityAppDriver)
                    TransportDelayActivityAppDriver.shared.setForeground(phase == .active)
                    if phase == .background {
                        // pending product events go out before the system suspends the app
                        ClientEvents.shared.flush()
                    }
                    if phase == .active {
                        // a reload requested while the app is in the
                        // foreground is not charged against the widget budget,
                        // and nothing else on any app lifecycle path reloads
                        // them -- so opening the app is the reliable way to
                        // un-stick a widget the system has been deferring
                        WidgetRefresh.reloadAll()
                        WidgetPlacementReporter.report()
                        refreshJwtOnForeground()
                    }
                }
                .onAppear {
                    setPresentationActive(scenePhase == .active)
                    TransportDelayActivityAppDriver.shared.setForeground(scenePhase == .active)
                }
                #if DEBUG
                .task {
                    PhysicalPeerTestDriver.runIfRequested(
                        deviceManager: deviceManager,
                        connectViewModel: connectViewModel,
                        networkPeersStore: networkPeersStore
                    )
                }
                #endif
            #elseif os(macOS)
            ContentView()
                // the open window takes every urnetwork:// callback (wallet
                // connect, widgets, onboarding) instead of SwiftUI opening a
                // new window for it
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                .environmentObject(themeManager)
                .environmentObject(deviceManager)
                .environmentObject(connectViewModel)
                .environmentObject(throughputStore)
                .environmentObject(blockActionsStore)
                .environmentObject(splitRulesStore)
                .environmentObject(appSplitStore)
                .environmentObject(dnsSettingsStore)
                .environmentObject(transportSettingsStore)
                .environmentObject(networkPeersStore)
                .environmentObject(reliabilityStore)
                .environmentObject(providerStatusStore)
                .environmentObject(transportDelayStore)
                .environmentObject(providePowerStore)
                .environmentObject(deepLinkRouter)
                .environmentObject(splitTunnelProxyController)
                .environmentObject(proFeaturesNoticeStore)
                .environment(\.hostedProxiesPartOfPro, proFeaturesNoticeStore.hostedProxiesPartOfPro)
                .environmentObject(earningsSessions)
                .environmentObject(top200ClaimStore)
                .environmentObject(advancedSettingsStore)
                .environmentObject(sidecarShell)
                .environmentObject(sidecarShell.host)
                .environment(\.presentationActive, presentationLifecycle.isActive)
                .environment(\.sidecarOnceGiven, .ofWindow(isOpen: !mainWindowClosed, isLocked: macLock.isLocked))
                // the payout key's reminder, tapped: the Key screen
                .onReceive(BittensorKeyReminderTaps.shared.$pending) { pending in
                    if pending, BittensorKeyReminderTaps.shared.consume() {
                        deepLinkRouter.openEarningsKeyScreen()
                    }
                }
                .onAppear {
                    // follow the device and its rules for the life of the
                    // process, window shown or not
                    splitTunnelProxyController.setup(deviceManager: deviceManager)
                    splitTunnelEnforcementFollower.setup(
                        deviceManager: deviceManager,
                        proxyController: splitTunnelProxyController
                    )
                }
                .onOpenURL { url in
                    if CloudConsoleLink.take(url, handIn: {
                        sidecarShell.host.source?.sidecar.cloudConsoleLink($0) ?? false
                    }) {
                        // the return from AWS's console, which a sign-in here
                        // waited for
                    } else if TeamSignIn.shared.take(url) {
                        // the return of a sign-in through a Team's own
                        // provider, which nothing else is given
                    } else if let destination = WidgetDestination(url: url) {
                        // a Home Screen widget tap: the tab view and the
                        // connect view route it
                        deepLinkRouter.open(destination)
                    } else if let destination = OnboardingDestination(url: url) {
                        // an onboarding email's link, after the ur.io landing page
                        deepLinkRouter.open(destination)
                    } else if let sectionId = SidecarSectionLink.section(of: url) {
                        // a link to Burner, the Bot, Support or Account: the
                        // tab view lands it, after the sign-in when signed out
                        deepLinkRouter.openSection(sectionId)
                    } else if let link = Top200SignDestination(url: url) {
                        // the ur.io Top 200 page's "Open in the app": only
                        // fills the sign screen's field. Dropped while signed out
                        if deviceManager.device != nil {
                            deepLinkRouter.open(link)
                        }
                    } else if let link = BillingDeepLink(url: url) {
                        // a Stripe checkout handing control back from the
                        // browser (direct-download build): the split view
                        // routes it to the store
                        deepLinkRouter.open(link)
                    } else if let ssoReturn = browserSsoReturn(url) {
                        // the api's oauth callback handing a Google or Apple
                        // browser sign-in back (direct-download build): the
                        // login screen or the add sign-in method sheet checks
                        // it against the attempt it started
                        deepLinkRouter.open(ssoReturn)
                    } else if isNameReturn(url) {
                        // X handing a claim on a network name back, asked
                        // before its sign-in: the page Name reads it
                        deepLinkRouter.openNameReturn(url)
                    } else if let signInReturn = apiBrowserSignInReturn(url) {
                        // the api's callback handing a Microsoft or X browser
                        // sign-in back (direct-download build): the login
                        // screen or the add sign-in method sheet finishes the
                        // attempt it started with it
                        deepLinkRouter.openApiBrowserSignIn(signInReturn)
                    } else {
                        GIDSignIn.sharedInstance.handle(url)
                    }
                }
                // Dark, Light or Auto, as the Appearance setting says: the
                // local state of the network space in use keeps it
                .followsAppearance(themeManager)
                .onReceive(deviceManager.$networkSpace) { networkSpace in
                    let localState = networkSpace?.getAsyncLocalState()?.getLocalState()
                    themeManager.follow(localState: localState)
                }
                // asks whether to send the crash report while the sdk says,
                // its controller open once this window shows; every Mac
                // build, the direct download's included
                .modifier(CrashReportPromptDialog(prompt: crashReportPrompt, deviceManager: deviceManager))
                .background(themeManager.currentTheme.backgroundColor)
                .onAppear {
                    if keyEventMonitor == nil {
                        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                            if event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "q" {
                                hideWindow()
                                return nil
                            }
                            return event
                        }
                    }
                }
                .onReceive(deviceManager.$device) { device in
                    updateConnectViewModel(device)
                    updateMenuBarTransportDelay(device)
                    // a sign-in opens the menu bar's network controller on
                    // the account api, a sign out closes it
                    networkMenuStore.follow(
                        api: deviceManager.api, device: device, ready: sidecarShell.host.ready)
                    // a sign-in opens the Pro features notice's controller,
                    // a sign out closes it
                    proFeaturesNoticeStore.follow(api: deviceManager.api, device: device)
                    // each join of a hotspot proxy device is posted from the
                    // signed-in device's events, none after a sign out
                    hotspotProxyJoinNotifier.follow(device)
                }
                .onReceive(sidecarShell.host.$ready) { ready in
                    // the menu lists the network's listeners once the
                    // sidecar is open for this sign-in
                    networkMenuStore.follow(
                        api: deviceManager.api, device: deviceManager.device, ready: ready)
                }
                // the connect screen's pill stack is told the plan now and at
                // each change: its mode pill is for UR Pro only
                .onReceive(deviceManager.$isPro) { isPro in
                    connectViewModel.setConnectPillStackPro(isPro)
                }
                .onChange(of: deviceManager.isPro) { _ in
                    // the Pro features notice reads the plan again: the
                    // server's, live, decides whether it stays
                    proFeaturesNoticeStore.refresh()
                }
                .onChange(of: scenePhase) { phase in
                    setMacPresentationActive(sceneActive: phase == .active)
                    if phase == .background {
                        ClientEvents.shared.flush()
                    }
                    if phase == .active {
                        // a reload requested while the app is in the
                        // foreground is not charged against the widget budget,
                        // and nothing else on any app lifecycle path reloads
                        // them -- so opening the app is the reliable way to
                        // un-stick a widget the system has been deferring
                        WidgetRefresh.reloadAll()
                        WidgetPlacementReporter.report()
                        refreshJwtOnForeground()
                    }
                }
                #if DIRECT_DOWNLOAD
                .environmentObject(systemExtensionActivator)
                .sheetOffTheFold(isPresented: $systemExtensionActivator.isPromptPresented) {
                    SystemExtensionApprovalView()
                        .environmentObject(systemExtensionActivator)
                        .environmentObject(ThemeManager.sheet)
                }
                .onAppear {
                    // at launch, and again before every connect (activation
                    // is idempotent; the second call re-prompts a skipped
                    // approval)
                    systemExtensionActivator.activateIfNeeded()
                    connectViewModel.beforeConnect = { [weak systemExtensionActivator] in
                        systemExtensionActivator?.activateIfNeeded()
                    }
                }
                .environmentObject(directUpdater)
                .onAppear {
                    // the launch update check: at most once per six hours,
                    // after the startup rush, only while enabled in Settings
                    directUpdater.checkAtLaunchIfDue()
                }
                #endif
                .onAppear {
                    MacBrowsers.shared.showWindow = { showWindow() }
                    if mainWindow == nil {
                        mainWindow = NSApplication.shared.windows.first { window in
                            window.styleMask.contains(.titled) &&
                            window.styleMask.contains(.closable) &&
                            !window.styleMask.contains(.nonactivatingPanel)
                        }
                        mainWindow?.isReleasedWhenClosed = false
                    }
                    setMainWindowVisible(
                        mainWindow?.isVisible == true &&
                        mainWindow?.isMiniaturized == false &&
                        mainWindow?.occlusionState.contains(.visible) == true
                    )
                    hideAtSignIn()
                }
                .onReceive(StartAtSignIn.shared.$startsHidden) { startsHidden in
                    if startsHidden {
                        // once the property holds it
                        DispatchQueue.main.async { hideAtSignIn() }
                    }
                }
                // opened again from the Finder or the Dock
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeMainNotification)) { notification in
                    if let mainWindow, notification.object as? NSWindow === mainWindow,
                       !StartAtSignIn.shared.startsHidden, NSApp.activationPolicy() == .accessory {
                        NSApp.setActivationPolicy(.regular)
                    }
                }
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: NSWindow.didChangeOcclusionStateNotification
                    )
                ) { notification in
                    updateMainWindowVisibility(notification)
                }
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: NSWindow.willCloseNotification
                    )
                ) { notification in
                    updateMainWindowVisibility(notification, visible: false, closed: true)
                }
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: NSWindow.didMiniaturizeNotification
                    )
                ) { notification in
                    updateMainWindowVisibility(notification, visible: false)
                }
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: NSWindow.didDeminiaturizeNotification
                    )
                ) { notification in
                    updateMainWindowVisibility(notification)
                }
            #endif
            
        }
        #if os(macOS)
        .defaultSize(CGSize(width: 1024, height: 768))
        #endif
        .commands {
            
            /**
             * macOS menu items
             */
            
            #if os(macOS)
            CommandGroup(replacing: .appTermination) {
                Button("Quit URnetwork") {
                    quitDisconnecting()
                }
            }
            #endif
            
            if deviceManager.device != nil {
             
                CommandMenu("Account") {
                    Button("Sign out") {
                        
                        let networkId = deviceManager.parsedJwt?.networkId?.idStr
                        // asked first while it would lose what a guest paid for
                        GuestPaidSignOut.shared.request(networkId: networkId) {
                            // warned first while the payout key isn't saved
                            BittensorKeySignOut.shared.request(networkId: networkId) {
                                // then what it takes, where this device is in the network
                                sidecarShell.host.signOut.begin {
                                    Task {
                                        // no connect from here; the disconnect reaches
                                        // the sdk before the sign out, of this account only
                                        await connectViewModel.signOut(
                                            currentDevice: { deviceManager.device },
                                            logout: { deviceManager.logout() }
                                        )
                                    }
                                }
                            }
                        }
                        
                    }
                }
                
            }
            
        }
        #if os(macOS)
        MenuBarExtra(
            "URnetwork System Menu",
            image: menuBarImage,
            isInserted: $showMenuBarExtra
        ) {
            
            Text("URnetwork Status")
                .font(.headline)
            

            Button(action: {}) {
                HStack {
                    Image(systemName: menuBarConnection.symbol)
                    Text(menuBarConnection.label)
                }
            }
            .buttonStyle(.plain)
            .disabled(true)

            Button(action: {}) {
                HStack {
                    Image(systemName: self.provideEnabled ? "checkmark" : "xmark")
                    Text("Providing")
                }
            }
            .buttonStyle(.plain)
            .disabled(true)

            // only while slow, from the menu bar's own store: cached values,
            // no sdk call while the menu draws
            SlowInternetMenuBarRow(state: menuBarTransportDelayStore.state)

            // this device, the network's devices, listeners and programs, and
            // what is left open: a click copies, or opens the window at the
            // row's page (sidecar DESIGN-UI D1)
            NetworkMenuSection(
                state: networkMenuStore.state,
                copy: { networkMenuStore.copy($0) },
                open: {
                    // the link waits for the window
                    deepLinkRouter.open(.place($0))
                    showWindow()
                }
            )
            
            QuickLoginMenuRow()

            Divider()
            
            switch MenuBarConnectAction(connectViewModel.connectionStatus) {
            case .connect:
                Button("Connect", action: {
                    // out of balance the start is refused for the upgrade
                    // sheet, which lives in the main window
                    connectViewModel.connect(onUpgrade: { showWindow() })
                })
            case .disconnect:
                Button("Disconnect", action: {
                    connectViewModel.disconnect()
                })
            case nil:
                EmptyView()
            }
            
            Button("Show", action: {
                showWindow()
            })
            
            Button("Quit URnetwork", action: {
                quitDisconnecting()
            })
            
            
        }
        #endif
    }
    
    #if os(macOS)

    /// The menu bar's slow internet store follows the device for its life,
    /// window shown or not; the window's own store is the device stores'.
    private func updateMenuBarTransportDelay(_ device: SdkDeviceRemote?) {
        guard let device else {
            menuBarTransportDelayStore.reset()
            return
        }
        if menuBarTransportDelayStore.device !== device {
            menuBarTransportDelayStore.setup(device)
        }
    }

    private func setMacPresentationActive(sceneActive: Bool) {
        guard let transition = presentationLifecycle.update(
            sceneActive: sceneActive,
            presentationVisible: mainWindowVisible
        ) else {
            return
        }

        applyPresentationLifecycleTransition(transition)
    }

    private func setMainWindowVisible(_ visible: Bool) {
        mainWindowVisible = visible
        if visible {
            mainWindowClosed = false
        }
        setMacPresentationActive(sceneActive: scenePhase == .active)
    }

    private func updateMainWindowVisibility(
        _ notification: Notification
    ) {
        guard
            let window = notification.object as? NSWindow,
            let mainWindow,
            window === mainWindow
        else {
            return
        }
        setMainWindowVisible(
            window.isVisible &&
            !window.isMiniaturized &&
            window.occlusionState.contains(.visible)
        )
    }

    private func updateMainWindowVisibility(
        _ notification: Notification,
        visible: Bool,
        closed: Bool = false
    ) {
        guard
            let window = notification.object as? NSWindow,
            let mainWindow,
            window === mainWindow
        else {
            return
        }
        if closed {
            mainWindowClosed = true
            if keepsInMenuBar {
                NSApp.setActivationPolicy(.accessory)  // Remove from Dock
            }
        }
        setMainWindowVisible(visible)
    }
    
    /// The Google or Apple browser sign-in return (urnetwork://oauth/<provider>)
    /// the direct-download build routes; the App Store build has the native
    /// SDKs and leaves every other url to GIDSignIn.
    private func browserSsoReturn(_ url: URL) -> BrowserSso.Return? {
        #if DIRECT_DOWNLOAD
        return BrowserSso.parseReturn(url)
        #else
        return nil
        #endif
    }

    /// The return from X for a claim on a network name
    /// (urnetwork://oauth/x-name). The other builds take it in an
    /// authentication session (NameBrowser).
    private func isNameReturn(_ url: URL) -> Bool {
        #if DIRECT_DOWNLOAD
        return SdkIsSidecarNameReturnUrl(url.absoluteString)
        #else
        return false
        #endif
    }

    /// The Microsoft or X browser sign-in return (urnetwork://oauth/microsoft,
    /// urnetwork://oauth/x) the direct-download build routes; the App Store
    /// build signs in with them in an authentication session, which takes its
    /// return itself (ApiBrowserSignIn).
    private func apiBrowserSignInReturn(_ url: URL) -> URL? {
        #if DIRECT_DOWNLOAD
        return ApiBrowserSignIn.isReturnUrl(url) ? url : nil
        #else
        return nil
        #endif
    }

    /// The app menu's and the menu bar's Quit: disconnects, then quits. The
    /// quit waits for the disconnect to reach the sdk, as every quit waits
    /// for its queued commands (QuitSequence), without blocking the main
    /// actor.
    private func quitDisconnecting() {
        guard QuitQuestion.shared.isAllowed() else { return }
        connectViewModel.disconnect()
        QuitQuestion.shared.quit()
    }

    /// An app that starts with the Mac is in the menu bar alone while it has no
    /// window, where it has an icon there (StartAtSignIn).
    private var keepsInMenuBar: Bool {
        StartAtSignIn.shared.isOn && showMenuBarExtra
    }

    /// macOS opened the app at the sign-in: nobody asked for its window.
    private func hideAtSignIn() {
        if StartAtSignIn.shared.startsHidden, keepsInMenuBar, mainWindow != nil {
            hideWindow()
        }
    }

    private func hideWindow() {
        setMainWindowVisible(false)
        mainWindow?.orderOut(nil)  // Hide the window without destroying it
        NSApp.setActivationPolicy(.accessory)  // Remove from Dock
    }

    private func showWindow() {
        StartAtSignIn.shared.windowAskedFor()
        NSApp.setActivationPolicy(.regular)  // Show in Dock

        if let window = mainWindow {
            window.makeKeyAndOrderFront(nil)
        }
        
        NSApplication.shared.activate(ignoringOtherApps: true)
        setMainWindowVisible(true)
    }
    
    #endif
    
}

#if DEBUG && URNETWORK_HARDWARE_UI_TESTING && os(iOS)
private struct HardwareNoVPNRejectedView: View {
    var body: some View {
        Text("rejected")
            .accessibilityIdentifier("hardware.startup.request-rejected")
    }
}
#endif

#if DEBUG && os(iOS)
private enum ColdRelaunchIntegrationHarness {
    static let result: String? = runIfRequested()

    private static func runIfRequested() -> String? {
        let environment = ProcessInfo.processInfo.environment
        guard let mode = environment["UR_COLD_RELAUNCH_MODE"],
              let runId = environment["UR_COLD_RELAUNCH_RUN_ID"],
              !runId.isEmpty else {
            return nil
        }
        let instanceId = "cold-relaunch-\(runId)"
        let rpcAccount = "cold-relaunch-rpc-\(runId)"
        let freshJwt = jwt(issuedAt: 2_000_000_000, expiresAt: 4_000_000_000)
        let olderJwt = jwt(issuedAt: 1_900_000_000, expiresAt: 3_900_000_000)
        let rpcSession = RpcSession(
            clientPem: "test-client-private-\(runId)",
            clientCertPem: "test-client-public-\(runId)",
            serverPem: "test-server-private-\(runId)",
            serverCertPem: "test-server-public-\(runId)",
            host: "127.0.0.1",
            port: 12_025
        )

        switch mode {
        case "seed":
            SharedTunnelJwtStore.remove(expectedInstanceId: instanceId)
            RpcSessionStore.testingClear(account: rpcAccount)
            guard SharedTunnelJwtStore.save(
                byJwt: freshJwt,
                instanceId: instanceId
            ), RpcSessionStore.testingSave(
                rpcSession,
                state: .confirmed,
                account: rpcAccount
            ) else {
                return "seed-failed"
            }
            return "seeded"

        case "verify":
            // Simulate a delayed response from an older refresh after the
            // process relaunch. Immutable token records must retain freshJwt.
            let delayedSave = SharedTunnelJwtStore.save(
                byJwt: olderJwt,
                instanceId: instanceId
            )
            let jwtRestored = SharedTunnelJwtStore.load(
                expectedInstanceId: instanceId
            ) == freshJwt
            let wrongInstanceRejected = SharedTunnelJwtStore.load(
                expectedInstanceId: instanceId + "-other"
            ) == nil
            let rpcRestored: Bool
            switch RpcSessionStore.testingLoadResult(account: rpcAccount) {
            case .confirmed(let restored):
                rpcRestored = restored == rpcSession
            case .missing, .pending, .corrupt, .unavailable:
                rpcRestored = false
            }
            SharedTunnelJwtStore.remove(expectedInstanceId: instanceId)
            RpcSessionStore.testingClear(account: rpcAccount)
            return delayedSave && jwtRestored && wrongInstanceRejected && rpcRestored
                ? "verified"
                : "verify-failed"

        default:
            return "unknown-mode"
        }
    }

    private static func jwt(issuedAt: Int64, expiresAt: Int64) -> String {
        let payload = try! JSONSerialization.data(withJSONObject: [
            "iat": issuedAt,
            "exp": expiresAt,
        ])
        func base64URL(_ data: Data) -> String {
            data.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        return "e30.\(base64URL(payload)).integration-signature"
    }
}

private struct ColdRelaunchIntegrationView: View {
    let result: String

    var body: some View {
        Text(result)
            .accessibilityIdentifier("integration.cold-relaunch.result")
    }
}
#endif
