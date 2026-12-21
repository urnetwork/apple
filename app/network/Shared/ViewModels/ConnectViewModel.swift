//
//  ConnectViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/10.
//

import Foundation
import URnetworkSdk
import SwiftUI
import Combine

private class GridListener: NSObject, SdkGridListenerProtocol {
    private let lock = NSLock()
    private var scheduled = false
    private var dirty = false
    private let callback: @MainActor () -> Void

    init(callback: @escaping @MainActor () -> Void) {
        self.callback = callback
    }

    func gridChanged() {
        lock.lock()
        if scheduled {
            dirty = true
            lock.unlock()
            return
        }
        scheduled = true
        lock.unlock()

        DispatchQueue.main.async { [weak self] in
            self?.drain()
        }
    }

    @MainActor
    private func drain() {
        callback()

        lock.lock()
        if dirty {
            dirty = false
            lock.unlock()
            DispatchQueue.main.async { [weak self] in
                self?.drain()
            }
        } else {
            scheduled = false
            lock.unlock()
        }
    }
}

private class ConnectionStatusListener: NSObject, SdkConnectionStatusListenerProtocol {

    private let callback: () -> Void

    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    
    func connectionStatusChanged() {
        callback()
    }
    
}

/**
 * The sdk's display state (ConnectViewController.getSnapshot()): what the
 * connect screen's status line says of the connection. The sdk decides it,
 * the same on every app (owner, 2026-12-08: "Extras for all apps"):
 * connected by its count-based rule, finding providers while providers are
 * active and the window is short of its minimum, its degrade hold (connected
 * for a few seconds after the window drops below its minimum) and degraded
 * after it, failed. The app only draws it.
 */
enum ConnectDisplayState: String {
    case disconnected = "DISCONNECTED"
    case connecting = "CONNECTING"
    case findingProviders = "FINDING_PROVIDERS"
    case connected = "CONNECTED"
    case degraded = "DEGRADED"
    case failed = "FAILED"

    /// A status no controller has reported on, a tap's own or the device
    /// location's alone, as the sdk's own first state for it reads.
    init(shownStatus status: ConnectionStatus) {
        switch status {
        case .disconnected: self = .disconnected
        case .connecting, .destinationSet: self = .connecting
        case .connected: self = .connected
        case .connectFailed: self = .failed
        }
    }
}

/// Reports each change of the controller's snapshot: its display state
/// changes with no status change when the sdk's degrade hold runs out.
private class ConnectSnapshotListener: NSObject, SdkConnectSnapshotListenerProtocol {

    private let callback: () -> Void

    init(callback: @escaping () -> Void) {
        self.callback = callback
    }

    func connectSnapshotChanged(_ snapshot: SdkConnectSnapshot?) {
        callback()
    }

}

private class SelectedLocationListener: NSObject, SdkSelectedLocationListenerProtocol {
    
    private let callback: (_ location: SdkConnectLocation?) -> Void

    init(callback: @escaping (SdkConnectLocation?) -> Void) {
        self.callback = callback
    }
    
    func selectedLocationChanged(_ location: SdkConnectLocation?) {
        callback(location)
    }
}

private class PostQuantumUnavailableListener: NSObject, SdkPostQuantumUnavailableListenerProtocol {

    private let callback: () -> Void

    init(callback: @escaping () -> Void) {
        self.callback = callback
    }

    func postQuantumUnavailableChanged() {
        callback()
    }
}

/// The pill stack's listener: each change of its snapshot, with the snapshot,
/// on one of the controller's goroutines.
private class ConnectPillStackListener: NSObject, SdkConnectPillStackListenerProtocol {

    private let callback: (SdkConnectPillStackSnapshot?) -> Void

    init(callback: @escaping (SdkConnectPillStackSnapshot?) -> Void) {
        self.callback = callback
    }

    func connectPillStackChanged(_ snapshot: SdkConnectPillStackSnapshot?) {
        callback(snapshot)
    }
}

#if os(macOS)
/// The device's notice listener (Device.getPostQuantumUnavailable): called
/// on an sdk thread with the new notice on every change, and by a
/// DeviceRemote with the extension's each time it syncs with it.
private class PostQuantumUnavailableChangeListener: NSObject, SdkPostQuantumUnavailableChangeListenerProtocol {

    private let callback: (_ postQuantumUnavailable: SdkPostQuantumUnavailable?) -> Void

    init(callback: @escaping (_ postQuantumUnavailable: SdkPostQuantumUnavailable?) -> Void) {
        self.callback = callback
    }

    func postQuantumUnavailableChanged(_ postQuantumUnavailable: SdkPostQuantumUnavailable?) {
        callback(postQuantumUnavailable)
    }
}
#endif

/**
 * The sdk's notice that post-quantum encryption is on and the selected
 * location has no post-quantum exits right now
 * (ConnectViewController.getPostQuantumUnavailable): the connect screen says
 * so in place of the connecting state, with the two ways on, another
 * location or post-quantum off. The sdk decides when it holds. The device
 * decides the same notice for what runs without the window's controller
 * (Device.getPostQuantumUnavailable): the macOS menu bar with the window
 * hidden.
 */
struct PostQuantumUnavailableNotice: Equatable {
    // the selected location's name, as the location list shows it
    let locationName: String
}

extension PostQuantumUnavailableNotice {
    /// The sdk's notice, the controller's or the device's; nil for none.
    init?(_ postQuantumUnavailable: SdkPostQuantumUnavailable?) {
        guard let postQuantumUnavailable else {
            return nil
        }
        self.init(locationName: postQuantumUnavailable.location?.name ?? "")
    }
}

private class DeviceLinkListener: NSObject, SdkRemoteChangeListenerProtocol {
    private let callback: (_ connected: Bool) -> Void

    init(callback: @escaping (_ connected: Bool) -> Void) {
        self.callback = callback
    }

    func remoteChanged(_ remoteConnected: Bool) {
        callback(remoteConnected)
    }
}

private class ConnectLocationStateListener: NSObject, SdkConnectLocationChangeListenerProtocol {
    private let callback: (_ location: SdkConnectLocation?) -> Void

    init(callback: @escaping (_ location: SdkConnectLocation?) -> Void) {
        self.callback = callback
    }

    func connectLocationChanged(_ location: SdkConnectLocation?) {
        callback(location)
    }
}

@MainActor
class ConnectViewModel: ObservableObject {
    
    /**
     * Connection status: what the connect views show. A tap shows its state
     * at once: a connect or disconnect the sdk has not finished, and a start
     * waiting on its balance, stand in for the sdk's status (see
     * runConnectCommand and admitConnect).
     */
    @Published private(set) var connectionStatus: ConnectionStatus?

    /**
     * What the status line says of the connection: the sdk's display state
     * while the status shown is the controller's own report; a tap's state,
     * or the location's alone, reads as the sdk's first state for it.
     */
    @Published private(set) var displayState: ConnectDisplayState?

    /**
     * The status is the device's connect location alone, a destination set
     * no controller has reported on: suspended (the macOS menu bar with the
     * window hidden), for a location the window did not see, or after a
     * command. The macOS menu bar reads it as the connection the user asked
     * for, as it always has, since nothing reports how far it got.
     */
    @Published private(set) var connectionStatusFromLocation = false
    
    /**
     * Connect grid
     */
    @Published private(set) var windowCurrentSize: Int32 = 0
    @Published private(set) var gridPoints: [SdkId: SdkProviderGridPoint] = [:]
    @Published private(set) var gridWidth: Int32 = 0
    
    /**
     * Selected Provider
     */
    @Published private(set) var selectedProvider: SdkConnectLocation?

    /**
     * The user's favorite locations and exits (the location list's
     * Favorites, the connect screen's star) and excluded exit locations
     * (settings), the newest first, as the network space's local state keeps
     * them: read at setup and after every change made here (exit location
     * preferences)
     */
    @Published private(set) var favoriteLocations: [SdkConnectLocation] = []
    @Published private(set) var excludedExitLocations: [SdkConnectLocation] = []

    /**
     * The selected location has no post-quantum exits right now (the sdk's
     * notice, PostQuantumUnavailableNotice). Nil otherwise.
     */
    @Published private(set) var postQuantumUnavailable: PostQuantumUnavailableNotice? = nil

    /**
     * The connect screen's pill stack, top right (the sdk's
     * ConnectPillStackViewController, opened with the window's controller):
     * the pills that show, top to bottom, and the mode switch's toast. The
     * kill switch notice (the kill switch is on and the network is
     * disconnected) and the system stop notice (the system stopped the VPN,
     * over the app's VPNSystemStop) are two of its pills, by the sdk's rules.
     * Empty with no controller.
     */
    @Published private(set) var connectPillStack = ConnectPillStack()

    #if os(macOS)
    /**
     * The device's notice (Device.getPostQuantumUnavailable), held while
     * suspended, when no window's controller is presented: the menu bar
     * shows it then (menuBarPostQuantumUnavailable). Nil while one is.
     */
    @Published private(set) var devicePostQuantumUnavailable: PostQuantumUnavailableNotice? = nil
    #endif
    
    /**
     * Prompt ratings
     */
    var requestReview: (() -> Void)?
    
    /**
     * Tunnel connected
     */
    @Published var tunnelConnected: Bool = false

    /**
     * A paying account refused at a data limit (DataLimitGate): the connect views
     * show the limit's alert, with nothing to buy on it
     */
    @Published private(set) var dataLimitReached: Bool = false
    
    /**
     * Contract status
     */
    @Published private(set) var contractStatus: SdkContractStatus? = nil

    /**
     * The connect controls are the upgrade (the out-of-data action, Get Pro
     * or on Pro the data packs, OutOfDataUpsell.action), as the
     * sdk's snapshot decides (owner, 2026-12-08: never a Connect out of
     * balance): its main control's upgrade with nothing connected (the start
     * gate's out of balance, or its last balance read with nothing left), or
     * out of balance with a connection, which keeps its Disconnect beside it.
     */
    @Published private(set) var outOfBalanceUpgrade: Bool = false

    /**
     * The platform holds the device off for its network's client limit while
     * a connection is requested: the connect views show what to do
     * (ClientLimitNotice). Nil otherwise.
     */
    @Published private(set) var clientLimitHold: ClientLimitHold? = nil
    /**
     * The hold in force offered the upgrade at some point: set when a hold
     * offering it shows, cleared when the hold ends. A purchase refreshes the
     * client's plan, which turns the hold's prompt to remove_client, maybe
     * before the app reads the plan as Pro; the plan turning Pro still ends
     * that hold (NetworkApp).
     */
    private(set) var clientLimitHoldOfferedUpgrade = false

    /**
     * Upgrade prompts
     */
    @Published var isPresentedUpgradeSheet: Bool = false {
        didSet {
            if !isPresentedUpgradeSheet {
                upgradeOpenedByStartConnectBlock = false
                upgradeIsOutOfDataUpsell = false
            }
        }
    }

    /// The upgrade sheet is the free plan's out-of-data upsell with the
    /// regular trial (OutOfDataUpsellPresenter): it says the data ran out and
    /// sends the upsell's events. Cleared when the sheet closes.
    @Published private(set) var upgradeIsOutOfDataUpsell = false

    /// The upgrade sheet was opened by a start connect refused for the
    /// balance (admitConnect), not by Get Pro or a link: the sheet then says
    /// when the free data refreshes (upgradeShowsFreeRefresh). Cleared when the
    /// sheet closes.
    @Published private(set) var upgradeOpenedByStartConnectBlock = false

    /// Where the upgrade sheet was opened from, for its paywall.shown; nil
    /// when it opens on something other than the plans. Set with the
    /// presentation (presentUpgradeSheet).
    @Published private(set) var upgradeSheetEntry: PaywallEntry? = .other

    /// Opens the upgrade sheet from `entry` (nil: no paywall impression);
    /// `outOfDataUpsell` when it is the free plan's out-of-data upsell.
    func presentUpgradeSheet(_ entry: PaywallEntry?, outOfDataUpsell: Bool = false) {
        upgradeSheetEntry = entry
        upgradeIsOutOfDataUpsell = outOfDataUpsell
        isPresentedUpgradeSheet = true
    }

    /**
     * The out-of-data upsell (owner 2026-12-15, SPEC D2 and D3): Pro first on
     * the free plan (the welcome offer, else the regular trial), data packs on
     * Pro. The signed-in screens route it (OutOfDataUpsellPresenter, which
     * registers while it shows): the ask waits here until one takes it.
     * Without one (no signed-in screen, the tests) it opens the upgrade sheet
     * as before.
     */
    @Published private(set) var outOfDataUpsellRequest: OutOfDataUpsellRequest?
    private var outOfDataUpsellPresenters = 0

    func openOutOfDataUpsell(_ reason: OutOfDataUpsellReason) {
        guard 0 < outOfDataUpsellPresenters else {
            presentUpgradeSheet(.outOfData)
            return
        }
        outOfDataUpsellRequest = OutOfDataUpsellRequest(reason: reason)
    }

    /// The waiting ask, taken once by the presenter that routes it. Routed
    /// to a sheet other than the upgrade sheet (the welcome offer, data
    /// packs), the refused start's mark is not the upgrade sheet's to show
    /// later (upgradeShowsFreeRefresh).
    func takeOutOfDataUpsellRequest() -> OutOfDataUpsellRequest? {
        let request = outOfDataUpsellRequest
        outOfDataUpsellRequest = nil
        return request
    }

    func outOfDataUpsellRoutedAwayFromUpgradeSheet() {
        if !isPresentedUpgradeSheet {
            upgradeOpenedByStartConnectBlock = false
        }
    }

    func outOfDataUpsellPresenterAppeared() {
        outOfDataUpsellPresenters += 1
    }

    func outOfDataUpsellPresenterDisappeared() {
        outOfDataUpsellPresenters = max(0, outOfDataUpsellPresenters - 1)
    }
    
    private var api: SdkApi?
    var device: SdkDeviceRemote?
    var connectViewController: SdkConnectViewController?
    // the pill stack's controller, opened with the window's controller and
    // closed before it (openConnectPillStack), and the plan it is told, kept
    // for the next one (setConnectPillStackPro)
    private var connectPillStackViewController: SdkConnectPillStackViewController?
    private var connectPillStackPro = false

    private var gridListenerSub: SdkSubProtocol?
    private var connectionStatusListenerSub: SdkSubProtocol?
    private var snapshotListenerSub: SdkSubProtocol?
    private var selectedLocationListenerSub: SdkSubProtocol?
    private var postQuantumUnavailableListenerSub: SdkSubProtocol?
    private var connectPillStackListenerSub: SdkSubProtocol?
    private var systemStopObserver: NSObjectProtocol?
    private var tunnelListenerSub: SdkSubProtocol?
    private var contractListenerSub: SdkSubProtocol?
    private var clientLimitListenerSub: SdkSubProtocol?
    private var deviceLinkListenerSub: SdkSubProtocol?
    private var connectLocationStateSub: SdkSubProtocol?
    private var windowStatusListenerSub: SdkSubProtocol?
    #if os(macOS)
    // suspended: the device's notice listener, and its reports applied (a
    // read made before one of them is older and is dropped)
    private var devicePostQuantumUnavailableSub: SdkSubProtocol?
    private var devicePostQuantumUnavailableRevision = 0
    #endif
    // the window's last diagnosis (WindowStatus.stallReason), for the sdk's
    // can't-reach and device clock rules on a signed-in connect
    // (makeWindowStatusListener)
    private var windowStallReason = ""
    // the device listeners' generation: closeListeners advances it, so a
    // report or a read for a retired listener changes nothing
    private var deviceListenerGeneration = 0
    // reports applied, per value: a read made before one of them is older
    // than it and is dropped
    private var tunnelRevision = 0
    private var windowStatusRevision = 0
    private var backgroundLocationRevision = 0
    private var contractStatusGeneration = 0
    private var contractStatusRevision = 0
    private var contractStatusRefreshGenerations = Set<Int>()
    private var queuedContractStatusRefresh: (
        generation: Int, revision: Int, read: () -> SdkContractStatus?
    )?
    var contractStatusRefreshPending: Bool {
        !contractStatusRefreshGenerations.isEmpty || queuedContractStatusRefresh != nil
    }

    // insufficient balance: the gate inputs pushed by the connect views, and
    // the reaction that posts the held-traffic notice (never a disconnect)
    // nil until a connect view reports the plan
    private var insufficientBalancePlan: Plan? = nil
    private var insufficientBalancePolling: Bool = false
    private var dataLimitGate = DataLimitGate()
    // what the start gate is told and the recovery reads, replaced in tests:
    // the App Group balance the app and the tunnel save on every read, and
    // the clock
    var loadCachedBalance: () -> WidgetBalanceSnapshot? = { WidgetSnapshotStore.loadBalance() }
    var now: () -> Date = { Date() }
    // the sdk's start gate of the device's network space, replaced in tests
    lazy var startGate: () -> StartGate? = { [weak self] in
        guard let gate = self?.device?.getNetworkSpace()?.getConnectStartGate() else {
            return nil
        }
        return SdkStartGate(gate)
    }
    // a start waiting on the sdk's balance read; a repeated tap does not
    // stack, and a disconnect or sign out cancels it
    private(set) var startConnectTask: Task<Void, Never>?
    // the vpn manager's connect hold (VPNManager.connectGateHold): told of an
    // admitted connect, a start that waits on the gate, and how the wait
    // ended, so the traffic is held while the gate reads (owner 2026-12-18).
    // NetworkApp wires it; replaced in tests
    var connectGateHold: @MainActor (ConnectGateHoldEvent) -> Void = { _ in }
    // a start's wait was told to the hold, and its end not yet
    private var connectGateHoldWaiting = false

    // a store's purchase goes with the connection dropped: on the Mac App Store
    // build only (BillingDistribution.purchaseDropsConnection, and the A6 note on
    // AppStoreSubscriptionManager.purchase); replaced in tests
    var purchaseDropsConnection = BillingDistribution.current.purchaseDropsConnection
    // asks the user before a purchase drops the connection; replaced in tests
    var confirmPurchaseDisconnect: () async -> Bool = { await PurchaseDisconnectNotice.confirm() }
    // whether the kill switch is on (route local off): NetworkApp reads the
    // setting the settings toggle writes (DeviceManager.routeLocal); replaced in
    // tests
    var killSwitchOn: @MainActor () -> Bool = { false }
    // tells the user a purchase needs the kill switch off; replaced in tests
    var tellPurchaseNeedsKillSwitchOff: () async -> Void = { await PurchaseKillSwitchNotice.show() }
    // a purchase is under way (purchaseAroundConnection)
    private var purchaseAroundConnectionRunning = false

    // connect and disconnect commands, run off the main actor in the order
    // they were made (see runConnectCommand), and the device work queued
    // behind them: the view model's own, and the device stores' closes
    // (NetworkApp hands it to DeviceStores)
    let connectCommandQueue = DispatchQueue(label: "network.ur.connect-commands", qos: .userInitiated)
    // runs one command against the sdk, on the command queue; replaced in tests
    var performConnectCommand: (ConnectCommand, SdkConnectViewController?, SdkDeviceRemote?) -> Void = ConnectViewModel.performOnSdk
    // the presented controller's status; replaced in tests
    lazy var readConnectionStatus: () -> String? = { [weak self] in
        self?.connectViewController?.getConnectionStatus()
    }
    // commands queued and not finished, and the status the newest one shows
    // (nil after a reset: the signed out account's commands show nothing)
    private var pendingConnectCommandCount = 0
    private var pendingConnectCommandStatus: ConnectionStatus? = nil
    /// A command was queued and has not finished: the window's setup waits
    /// for it (DeferredWindowSetup).
    var hasPendingConnectCommands: Bool {
        0 < pendingConnectCommandCount
    }
    // the status the sdk last reported
    private var reportedConnectionStatus: ConnectionStatus? = nil
    // the display state the controller's snapshot last said
    private var reportedDisplayState: ConnectDisplayState? = nil
    // suspended: the status follows the device's location listener, not a
    // presented controller (addBackgroundConnectionStateListener)
    private var followsDeviceLocation = false
    // the reported status is the location's alone, not a controller's
    private var reportedConnectionStatusFromLocation = false
    // suspended: the location the reported status is about (its id), nil
    // for none, once the first read or report after suspending has said
    // (backgroundConnectLocationKnown)
    private var backgroundConnectLocationKey: String? = nil
    private var backgroundConnectLocationKnown = false
    // the device a sign out started for (signOutStarted): no connect is
    // admitted while the view model is on it. The reset after the logout,
    // or a setup or suspend on any other device (the next sign-in), ends it,
    // so a sign out that never reaches a reset cannot block the next account
    private var signOutDevice: SdkDeviceRemote? = nil
    var signingOut: Bool {
        signOutDevice != nil
    }
    // the sign-in the queued commands belong to (ConnectCommandWork)
    private let commandGeneration = ConnectCommandGeneration()
    // the provider list's own write of the location it connects, on the
    // command queue; replaced in tests
    var saveConnectLocation: (SdkDeviceRemote?, SdkConnectLocation) -> Void = { device, location in
        try? device?.getNetworkSpace()?.getAsyncLocalState()?.getLocalState()?.setConnectLocation(location)
    }
    private lazy var insufficientBalanceReaction = InsufficientBalanceContractReaction(
        disconnect: { [weak self] in self?.disconnect() },
        notice: { action in InsufficientBalanceNotice.apply(action) },
        quietTime: SdkNoticeQuietTime()
    )

    // the device's last client limit status, as read or reported over its link
    // to the extension, and the sdk's decision of its notification
    // (ClientLimitNotice)
    private var clientLimitReading = DeviceLinkReading<SdkClientLimitStatus>()
    private let clientLimitNoticeTracker = SdkNewClientLimitNoticeTracker()

    // a connect insufficient balance blocked, retried by itself once the
    // balance is back (BalanceRecovery): a start the gate refused, with the
    // location the user asked for (nil: the best available provider), or the
    // held connection
    private var balanceRecovery = BalanceRecovery<SdkConnectLocation?>()
    /// What the out-of-balance notice says about the recovery.
    @Published private(set) var balanceRecoveryState = BalanceRecoveryState()
    /// Bumps each time the recovery retried a blocked connect, so the connect
    /// views tell the user ("Data is available again. Reconnecting…").
    @Published private(set) var balanceRecoveryRetryCount = 0

    // last published grid signature; skip redundant re-renders when the SDK
    // re-emits a logically unchanged grid (its point objects get fresh
    // identities each notification, which would otherwise storm @Published)
    private var lastGridSignature: String = ""

    func setup(api: SdkApi?, device: SdkDeviceRemote, connectViewController: SdkConnectViewController?) {
        closeListeners()
        closeConnectViewController()
        endSignOut(unlessOn: device)
        endWindowDiagnosis(unlessOf: device)

        self.api = api
        self.device = device
        self.connectViewController = connectViewController

        self.addGridListener()
        self.addConnectionStatusListener()
        self.addSnapshotListener()
        self.addSelectedLocationListener()
        self.addPostQuantumUnavailableListener()
        // the app's system stop, which the controller's notices follow
        self.followVpnSystemStop()
        // and the pill stack, which follows the controller
        self.openConnectPillStack()

        self.updateConnectionStatus()
        // the listener only reports changes: a notice the controller already
        // holds shows now
        self.updatePostQuantumUnavailable()

        // if a user was connected and quit the app, it will reconnect this location
        self.selectedProvider = device.getConnectLocation()

        // if a user had selected a location, but wasn't connected, it will re-select that location
        if (self.selectedProvider == nil) {
            self.selectedProvider = device.getDefaultLocation()
        }

        // the account's favorites and excluded exit locations
        self.loadExitLocationPreferences()

        self.addTunnelListener()

        self.contractListenerSub = device.add(makeContractStatusListener())
        // the listener only reports changes: a balance that was already
        // insufficient must show the gate and its notice now
        self.updateContractStatus()

        // and a hold the tunnel started while the app was not in front shows
        // its prompt now
        self.clientLimitListenerSub = device.add(makeClientLimitStatusListener())
        // it goes with the link to the extension
        self.deviceLinkListenerSub = device.add(makeDeviceLinkListener())
        self.refreshClientLimitStatus()

        // signed in, a window that turns to the platform being unreachable
        // offers the connection region picker, and one that turned away while
        // the app was not in front takes the offer away now
        self.windowStatusListenerSub = device.add(makeWindowStatusListener())
        self.refreshWindowStatus()
    }

    /**
     * Release all presentation-only SDK work while retaining the last device and
     * published snapshot. The packet tunnel/provider owns data-plane continuity;
     * reopening the scene calls `setup` and obtains a fresh controller snapshot.
     *
     * Makes no call on the device here: its listeners, controllers and getters
     * take its state lock, which a held command keeps through its rpc to the
     * extension, up to the sdk's 60 s rpc timeout, and hiding the window
     * (macOS) or backgrounding the app (iOS) froze the main actor for as long.
     * They run on the command queue instead, after the commands queued so far
     * (closeListeners, closeConnectViewController,
     * addBackgroundConnectionStateListener).
     */
    func suspend(api: SdkApi?, device: SdkDeviceRemote?) {
        closeListeners()
        closeConnectViewController()
        endSignOut(unlessOn: device)
        endWindowDiagnosis(unlessOf: device)
        self.api = api
        self.device = device
        addBackgroundConnectionStateListener()
    }

    func reset() {
        closeListeners()
        closeConnectViewController()
        endWindowDiagnosis(unlessOf: nil)

        self.api = nil
        self.device = nil

        // a start still waiting on its balance must not connect the next account
        self.cancelStartConnect()
        // and a command still queued is not the next account's: it settles,
        // but neither shows nor counts as a requested connection to the
        // next account's gate, and a connect is skipped (ConnectCommandWork)
        self.pendingConnectCommandStatus = nil
        self.commandGeneration.advance()
        self.signOutDevice = nil
        self.reportedConnectionStatus = nil
        self.reportedDisplayState = nil
        self.outOfBalanceUpgrade = false
        self.reportedConnectionStatusFromLocation = false
        self.backgroundConnectLocationKey = nil
        self.backgroundConnectLocationKnown = false
        self.publishConnectionStatus()
        self.windowCurrentSize = 0
        self.gridPoints = [:]
        self.gridWidth = 0
        self.lastGridSignature = ""
        self.selectedProvider = nil
        self.favoriteLocations = []
        self.excludedExitLocations = []
        self.tunnelConnected = false
        self.contractStatus = nil
        self.isPresentedUpgradeSheet = false
        // a signed out account's episode is over: withdraw its notice
        self.insufficientBalanceReaction.reset()
        // and its client limit hold, with its notice
        self.clientLimitReading.forget()
        self.clientLimitHold = nil
        self.clientLimitHoldOfferedUpgrade = false
        if let action = self.clientLimitNoticeTracker?.reset() {
            ClientLimitNotice.apply(action, offersUpgrade: true)
        }
        self.dataLimitGate = DataLimitGate()
        self.dataLimitReached = false
        // and a connect it asked for must not start later
        self.clearBalanceRecovery()
    }

    private func closeListeners() {
        // A queued callback or refresh from a retired presentation/device
        // must not publish status or disconnect its replacement.
        contractStatusGeneration += 1
        deviceListenerGeneration += 1
        queuedContractStatusRefresh = nil
        followsDeviceLocation = false
        // the controller's own listeners
        gridListenerSub?.close()
        connectionStatusListenerSub?.close()
        snapshotListenerSub?.close()
        selectedLocationListenerSub?.close()
        postQuantumUnavailableListenerSub?.close()
        // and the pill stack's, which takes only its own lock
        connectPillStackListenerSub?.close()
        if let systemStopObserver {
            NotificationCenter.default.removeObserver(systemStopObserver)
        }
        // the device's take its state lock: closed on the command queue, and
        // their reports until then change nothing (deviceListenerGeneration)
        closeOnCommandQueue([tunnelListenerSub, contractListenerSub, clientLimitListenerSub, deviceLinkListenerSub, connectLocationStateSub, windowStatusListenerSub])

        gridListenerSub = nil
        connectionStatusListenerSub = nil
        snapshotListenerSub = nil
        selectedLocationListenerSub = nil
        postQuantumUnavailableListenerSub = nil
        connectPillStackListenerSub = nil
        systemStopObserver = nil
        // the notices are the retired controller's, and so is the pill stack
        postQuantumUnavailable = nil
        connectPillStack = ConnectPillStack()
        tunnelListenerSub = nil
        contractListenerSub = nil
        clientLimitListenerSub = nil
        deviceLinkListenerSub = nil
        connectLocationStateSub = nil
        windowStatusListenerSub = nil
        #if os(macOS)
        // and the suspended device's: one of the two at a time
        // (menuBarPostQuantumUnavailable)
        closeOnCommandQueue([devicePostQuantumUnavailableSub])
        devicePostQuantumUnavailableSub = nil
        devicePostQuantumUnavailable = nil
        #endif
    }

    /// Another device's window starts from no diagnosis and no clock measure,
    /// and the prompt or device clock message this one's raised goes with it.
    /// The same device's, presented again, goes on from its last.
    private func endWindowDiagnosis(unlessOf device: SdkDeviceRemote?) {
        if self.device == nil || self.device !== device {
            applyWindowDiagnosis(WindowReport())
        }
    }

    /// Closes the device's `subs` on the command queue, after the commands
    /// queued so far. A DeviceRemote sub's close takes the device's state
    /// lock, which a held command keeps through its rpc.
    private func closeOnCommandQueue(_ subs: [SdkSubProtocol?]) {
        closeOnDeviceWorkQueue(connectCommandQueue, subs)
    }

    /// The controller closes on the command queue: its close removes its
    /// listener from the device, under the device's state lock, and the
    /// commands queued against it run first. The pill stack's controller,
    /// which follows it, closes just before it in the same work.
    private func closeConnectViewController() {
        let connectPillStackViewController = self.connectPillStackViewController
        self.connectPillStackViewController = nil
        if connectViewController != nil || connectPillStackViewController != nil {
            let work = ConnectViewControllerCloseWork(
                viewController: connectViewController,
                pillStackViewController: connectPillStackViewController,
                device: device
            )
            connectCommandQueue.async {
                work.run()
            }
        }
        connectViewController = nil
    }

    /**
     * The macOS tray stays interactive while its window is hidden. Keep only
     * the device's event-driven location state so tray connect/disconnect
     * commands update their label; all polling and presentation controllers
     * remain closed. On iOS this listener is inert while the app is suspended.
     *
     * The listeners are added and the location and the tunnel read on the
     * command queue, after the commands queued so far, so the reads answer
     * with what those commands left; the answers apply on the main actor in
     * that order too. The listener's first report or the read, whichever
     * applies first, is the location the presented controller's last status
     * is about. A read is dropped when a report applied after it was made
     * (the report is newer), and so is everything when a setup, suspend or
     * reset retired it first; its listeners then close.
     *
     * On macOS the device's post-quantum notice is followed the same way,
     * for the tray's row (addDevicePostQuantumUnavailableListener).
     */
    private func addBackgroundConnectionStateListener() {
        guard let device else {
            return
        }

        followsDeviceLocation = true
        backgroundConnectLocationKnown = false
        let generation = deviceListenerGeneration
        let tunnelRevision = self.tunnelRevision
        let locationRevision = backgroundLocationRevision
        let work = BackgroundListenWork(
            device: device,
            // the tunnel too, event-driven: hidden, the menu bar still reads
            // Connected only with the tunnel up
            tunnelListener: makeTunnelListener(generation: generation),
            locationListener: ConnectLocationStateListener { [weak self] location in
                DispatchQueue.main.async {
                    guard let self, self.deviceListenerGeneration == generation else {
                        return
                    }
                    self.backgroundLocationRevision += 1
                    self.updateBackgroundConnectionState(location)
                }
            }
        )
        let connectCommandQueue = self.connectCommandQueue
        connectCommandQueue.async { [weak self] in
            let listened = work.run()
            DispatchQueue.main.async {
                guard let self, self.deviceListenerGeneration == generation else {
                    connectCommandQueue.async {
                        listened.close()
                    }
                    return
                }
                self.tunnelListenerSub = listened.tunnelSub
                self.connectLocationStateSub = listened.locationSub
                if self.tunnelRevision == tunnelRevision {
                    self.setTunnelConnected(listened.tunnelStarted)
                }
                if self.backgroundLocationRevision == locationRevision {
                    self.updateBackgroundConnectionState(listened.location)
                }
            }
        }
        #if os(macOS)
        addDevicePostQuantumUnavailableListener()
        addBackgroundNoticeListeners()
        #endif
    }

    /// While the location stays the same, its last status stands: the
    /// controller's CONNECTED or CONNECT_FAILED from before the window hid,
    /// or the location's own. A connect still in progress when the window
    /// hid (CONNECTING, or the controller's DESTINATION_SET) has nothing
    /// left to report its end, so it is the location's from then on, which
    /// the menu bar reads as connected once the tunnel is up. A new location
    /// is a destination set from the location alone, none is disconnected.
    private func updateBackgroundConnectionState(_ location: SdkConnectLocation?) {
        // the device fires this on every location-state event; publish only
        // what changed so the tray/view is not re-rendered for a no-op
        if let location {
            selectedProvider = location
        }
        let locationKey = location.map { Self.connectLocationKey($0) }
        // the first read or report after suspending: the presented
        // controller's last status is about this location
        if !backgroundConnectLocationKnown {
            backgroundConnectLocationKey = locationKey
            backgroundConnectLocationKnown = true
        }
        let sameLocation = locationKey != nil && locationKey == backgroundConnectLocationKey
        backgroundConnectLocationKey = locationKey
        if !sameLocation || reportedConnectionStatus == nil || reportedConnectionStatus == .disconnected {
            reportedConnectionStatus = location == nil ? .disconnected : .destinationSet
            reportedConnectionStatusFromLocation = location != nil
        } else if reportedConnectionStatus == .connecting || reportedConnectionStatus == .destinationSet {
            reportedConnectionStatus = .destinationSet
            reportedConnectionStatusFromLocation = true
        }
        publishConnectionStatus()
    }

    /// What makes two connect locations the same location: the id.
    private static func connectLocationKey(_ location: SdkConnectLocation) -> String {
        location.connectLocationId?.string() ?? ""
    }
    
    /// Whether the tunnel is started, presented or suspended: the device
    /// reports it (and reports false when its link to the extension drops).
    private func addTunnelListener() {
        tunnelListenerSub = device?.add(makeTunnelListener(generation: deviceListenerGeneration))
        refreshTunnelStatus()
    }

    private func makeTunnelListener(generation: Int) -> TunnelChangeListener {
        TunnelChangeListener { [weak self] tunnelStarted in
            DispatchQueue.main.async {
                guard let self, self.deviceListenerGeneration == generation else {
                    return
                }
                self.tunnelRevision += 1
                self.setTunnelConnected(tunnelStarted)
            }
        }
    }

    /// Reads the tunnel again, on the command queue: the getter takes the
    /// device's state lock and asks the extension. The answer is dropped
    /// when a report applied after the read was made, or a setup, suspend or
    /// reset came first.
    func refreshTunnelStatus() {
        guard let device else {
            setTunnelConnected(false)
            return
        }
        let generation = deviceListenerGeneration
        let revision = tunnelRevision
        let read = TunnelReadWork(device: device)
        connectCommandQueue.async { [weak self] in
            let tunnelStarted = read.run()
            DispatchQueue.main.async {
                guard let self, self.deviceListenerGeneration == generation, self.tunnelRevision == revision else {
                    return
                }
                self.setTunnelConnected(tunnelStarted)
            }
        }
    }

    private func setTunnelConnected(_ tunnelStarted: Bool) {
        if tunnelConnected != tunnelStarted {
            tunnelConnected = tunnelStarted
            // the notice says what the traffic is doing
            evaluateInsufficientBalance()
        }
    }
    
    #if DIRECT_DOWNLOAD
    /// Runs before every connect: the direct-download build's system
    /// extension activation check (NetworkApp wires it).
    var beforeConnect: (() -> Void)?
    #endif

    private func runBeforeConnect() {
        #if DIRECT_DOWNLOAD
        beforeConnect?()
        #endif
    }

    /**
     * Every connect entry point in the app (the connect button and globe, the
     * provider list, the macOS menu bar) passes through here, and asks the
     * sdk's start gate (owner, 2026-12-08: "Fix now, through the SDK"): out
     * of balance a connect starts nothing, opens the upgrade sheet and calls
     * `onUpgrade`, also after the user disconnected a held connection (the
     * gate latches past the disconnect that clears the contract status) and
     * for a provider picked while connected (a new connect; the connection
     * stays as it is). `gesture` is an SdkConnectGesture* value. `proceed`
     * runs at most once.
     *
     * The sdk reads a stale balance first, for up to 5 s, so the tap shows
     * the connecting state while it runs (owner report 2026-10-16). A refused
     * start goes back to the status the sdk reports as the upgrade sheet
     * opens; an admitted one runs its command, which keeps the same state, so
     * the view never steps back to disconnected in between. A start waiting
     * on its balance is not a requested connection to the recovery
     * (`requestedConnectionStatus`), and a tap while it waits does not stack.
     */
    private func admitConnect(
        gesture: String,
        target: SdkConnectLocation?,
        onUpgrade: (() -> Void)? = nil,
        proceed: @escaping () -> Void
    ) {
        // signing out: nothing connects, so the sign out's wait for its
        // disconnect covers every command
        if signingOut {
            return
        }
        let apply = { [weak self] (admitted: Bool) in
            if admitted {
                // this connect replaces one still waiting on the balance
                self?.clearBalanceRecovery()
                proceed()
                return
            }
            // nothing connects: back to what the sdk reports
            self?.publishConnectionStatus()
            // the refused start waits on the balance and is retried by
            // itself once it is back (BalanceRecovery)
            if let self {
                self.balanceRecovery.startRefused(target, now: self.now())
                self.publishBalanceRecoveryState()
            }
            self?.upgradeOpenedByStartConnectBlock = true
            // Pro first on the free plan, data packs on Pro
            // (OutOfDataUpsellPresenter)
            self?.openOutOfDataUpsell(.outOfData)
            onUpgrade?()
        }
        if startConnectTask != nil {
            return
        }
        guard let gate = startGate() else {
            // no device: nothing to gate
            apply(true)
            return
        }
        feedStartGate(gate)
        let answer = StartGateAnswer()
        let admission = gate.admitConnect(gesture) { answered in
            answer.resume(answered)
        }
        switch admission {
        case StartGateValues.admitted:
            // a session up only to provide captures now, not after the
            // sdk's connect round trips
            connectGateHold(.admittedAtOnce)
            apply(true)
            return
        case StartGateValues.blocked:
            apply(false)
            return
        default:
            break
        }
        // the gate reads a stale balance first, for up to 5 s: the traffic is
        // held meanwhile (owner 2026-12-18; VPNManager.connectGateHold), and
        // a refusal returns the device to its state before the tap
        connectGateHoldWaiting = true
        connectGateHold(.waiting)
        startConnectTask = Task { @MainActor [weak self] in
            let answered = await answer.value()
            // a disconnect or sign out while the balance was read cancelled
            // this start (and ended its hold), and a newer start may own the
            // task slot by now
            guard let self, !Task.isCancelled else {
                return
            }
            self.startConnectTask = nil
            switch answered {
            case StartGateValues.admitted:
                self.endConnectGateHold(admitted: true)
                apply(true)
            case StartGateValues.blocked:
                self.endConnectGateHold(admitted: false)
                apply(false)
            default:
                // ended unanswered: back to what the sdk reports
                self.endConnectGateHold(admitted: false)
            }
            self.publishConnectionStatus()
        }
        publishConnectionStatus()
    }

    /// Tells the hold how a start's wait on the gate ended, once.
    private func endConnectGateHold(admitted: Bool) {
        guard connectGateHoldWaiting else {
            return
        }
        connectGateHoldWaiting = false
        connectGateHold(.answered(admitted: admitted))
    }

    /// A start still waiting on its balance never connects.
    private func cancelStartConnect() {
        startConnectTask?.cancel()
        startConnectTask = nil
        // its hold ends: a disconnect or sign out is no admission
        endConnectGateHold(admitted: false)
        // the sdk's read goes on for the balance, and starts nothing
        startGate()?.cancelStartWait()
    }

    /// Tells the sdk's start gate what the app reads: the contract status, the
    /// last account balance read (the App Group snapshot every read writes)
    /// with its age, the plan the connect views report (or the balance's Pro
    /// before they do) and a purchase being confirmed. On each contract
    /// status, plan or poll change and balance reading, and before each ask,
    /// so its latch sees the balance a held connection ran into and the one
    /// that came back.
    private func feedStartGate(_ gate: StartGate? = nil) {
        guard let gate = gate ?? startGate() else {
            return
        }
        gate.tell(
            insufficientBalance: contractStatus?.insufficientBalance == true,
            pro: insufficientBalancePlan == .supporter,
            confirmingPurchase: insufficientBalancePolling,
            balance: loadCachedBalance(),
            now: now()
        )
    }

    /**
     * Used in the provider list
     */
    func connect(_ provider: SdkConnectLocation) {
        admitConnect(gesture: StartGateValues.gestureLocation, target: provider) { [weak self] in
            guard let self else {
                return
            }
            self.runBeforeConnect()
            let device = self.device
            let saveConnectLocation = self.saveConnectLocation
            self.runConnectCommand(.connect(provider)) {
                saveConnectLocation(device, provider)
            }
        }
    }

    /**
     * Used for the main  connect button
     */
    func connect() {
        admitConnect(gesture: StartGateValues.gestureConnectButton, target: selectedProvider) { [weak self] in
            self?.connectSelected()
        }
    }

    /**
     * The main connect from outside the connect view: `onUpgrade` runs when a
     * start is refused out of balance (the macOS menu bar opens the window
     * for the sheet).
     */
    func connect(onUpgrade: @escaping () -> Void) {
        admitConnect(gesture: StartGateValues.gestureTray, target: selectedProvider, onUpgrade: onUpgrade) { [weak self] in
            self?.connectSelected()
        }
    }

    /**
     * Reconnects a connection the app itself dropped (the Mac App Store purchase
     * flow disconnects around the store): the user never left it, so it is not a
     * start. Only on `device`, the view model's device when the connection
     * was dropped: an account that changed meanwhile (signed out, and maybe
     * in again, while the store was open) never asked for it, and connecting
     * it here would skip its gate.
     */
    func restoreConnect(onDevice device: SdkDeviceRemote?) {
        guard self.device === device, !signingOut else {
            return
        }
        // not a gesture: the start gate is not asked
        clearBalanceRecovery()
        connectSelected()
    }

    /**
     * Runs a store's purchase with the connection out of its way: the Mac App
     * Store's client honors the tunnel's default route, so the Mac App Store
     * build disconnects around the purchase and reconnects after it, for this
     * device only. Every other build buys with the connection as it is
     * (BillingDistribution.purchaseDropsConnection): iOS App Store traffic does
     * not ride the tunnel (the A6 note on AppStoreSubscriptionManager.purchase),
     * and the direct download's page loads after the purchase call returns, so
     * a disconnect around the call would be over before the page asked for
     * anything. Every surface's purchase comes through here
     * (ConnectionAwareSubscriptionStore).
     *
     * The user is told before the connection drops, and may keep it and not
     * buy. The notice and the disconnect are for a connection the user requested
     * (`connectRequested`). The tunnel can be up with none, providing or with
     * the kill switch on: a disconnect then changes nothing and a reconnect
     * starts a connection nobody asked for, past the start gate, with public
     * providing on under Auto (the sdk's Connect).
     *
     * With the kill switch on, the store can't be reached, before or after the
     * disconnect: the kill switch keeps the tunnel up with no connection
     * (VPNDesiredState.shouldRun) and the sdk drops what it captures then. So
     * the user is told to turn it off, and nothing is dropped or bought. That
     * holds while a tunnel is there or coming: with none running and no
     * connection requested, nothing stands in the store's way.
     *
     * One at a time: a second tap's restore would bring the tunnel back under
     * the store the first one opened. The notice waits on the user, so what it
     * was about is read again after it: a disconnect made meanwhile stands, and
     * an account that left buys nothing.
     */
    func purchaseAroundConnection(_ purchase: () async -> Void) async {
        guard purchaseDropsConnection else {
            await purchase()
            return
        }
        guard !purchaseAroundConnectionRunning else {
            return
        }
        purchaseAroundConnectionRunning = true
        defer {
            purchaseAroundConnectionRunning = false
        }
        if killSwitchOn() && (connectRequested || tunnelConnected) {
            await tellPurchaseNeedsKillSwitchOff()
            return
        }
        let purchaseDevice = device
        if connectRequested {
            guard await confirmPurchaseDisconnect(), device === purchaseDevice, !signingOut else {
                return
            }
        }
        let dropped = connectRequested
        if dropped {
            disconnect()
        }
        // a disconnect, this one or one the user just made, reaches the sdk
        // before the store opens
        if hasPendingConnectCommands {
            await connectCommandsSettled()
        }
        await purchase()
        if dropped {
            restoreConnect(onDevice: purchaseDevice)
        }
    }

    /// What a Buy data tap would do now (buyDataStep): the data pack sheet's
    /// line says so before the tap.
    var buyDataNextStep: BuyDataStep {
        buyDataStep(
            connectionStatus: connectionStatus,
            tunnelRunning: tunnelConnected,
            killSwitchOn: killSwitchOn()
        )
    }

    /**
     * Buy data on the direct download (SPEC D3 addenda), by buyDataNextStep:
     * a requested connection is dropped first, the way the Mac App Store
     * purchase drops it (purchaseAroundConnection), and `open` runs once the
     * disconnect has reached the sdk, so the page loads outside the tunnel.
     * The data pack sheet says so before the tap
     * (out_of_data_buy_data_disconnect_note), so nothing asks again. Nothing
     * reconnects after it: the purchase happens in the browser, with no end
     * the app sees, and the data shows at the next balance read. With the
     * kill switch in the way nothing is dropped and `open` never runs; the
     * sheet says why (out_of_data_buy_data_kill_switch_note). With no
     * connection requested `open` runs at once. Returns what it did.
     */
    @discardableResult
    func buyDataAroundConnection(open: () -> Void) async -> BuyDataStep {
        let step = buyDataNextStep
        switch step {
        case .killSwitchBlocks:
            return step
        case .disconnectThenOpen:
            disconnect()
        case .open:
            break
        }
        // a disconnect, this one or one the user just made, reaches the sdk
        // before the page opens, waited for at most buyDataDisconnectWait
        // (SPEC P3): then the page opens anyway
        if hasPendingConnectCommands {
            _ = await connectCommandsSettled(within: buyDataDisconnectWait)
        }
        open()
        return step
    }

    /// The longest buyDataAroundConnection waits for the disconnect
    /// (OutOfDataUpsell.buyDataDisconnectWait); a test shortens it.
    var buyDataDisconnectWait: TimeInterval = OutOfDataUpsell.buyDataDisconnectWait

    /// connectCommandsSettled, or `seconds`, whichever is first: true when
    /// the commands settled.
    func connectCommandsSettled(within seconds: TimeInterval) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let done = DeadlineFlag()
            Task { @MainActor in
                await self.connectCommandsSettled()
                if done.take() {
                    continuation.resume(returning: true)
                }
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
                if done.take() {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    private func connectSelected() {
        runBeforeConnect()
        if let selectedProvider = self.selectedProvider {
            runConnectCommand(.connect(selectedProvider))
        } else {
            startBestAvailable()
        }
    }

    func connectBestAvailable() {
        admitConnect(gesture: StartGateValues.gestureLocation, target: nil) { [weak self] in
            self?.startBestAvailable()
        }
    }

    private func startBestAvailable() {
        runBeforeConnect()
        runConnectCommand(.connectBestAvailable)
    }

    func disconnect() {
        // the user's disconnect: nothing is reconnected by itself after it,
        // and a start still waiting on its balance does not connect
        clearBalanceRecovery()
        cancelStartConnect()
        runConnectCommand(.disconnect)
    }

    /**
     * A sign out has started for `device`: the app's Sign out, before its
     * disconnect, or any logout the device manager begins with a device
     * (DeviceManager.logoutStarted), a server-initiated one included. From
     * here no connect is admitted on that device, a waiting start or balance
     * recovery never connects, and the commands already queued belong to the
     * signed out account: their connects are skipped (ConnectCommandWork),
     * their disconnects still run. The reset that follows, once the device
     * is gone, ends it, as does the view model moving to another device.
     */
    func signOutStarted(device: SdkDeviceRemote?) {
        signOutDevice = device
        commandGeneration.advance()
        cancelStartConnect()
        clearBalanceRecovery()
    }

    private func endSignOut(unlessOn device: SdkDeviceRemote?) {
        if signOutDevice !== device {
            signOutDevice = nil
        }
    }

    /// No connect from here, then the disconnect, which the caller waits for
    /// (connectCommandsSettled) before logging out.
    func beginSignOut() {
        signOutStarted(device: device)
        disconnect()
    }

    /**
     * The app's Sign out (the account view's and the Account menu's): the
     * sign out starts, and once its disconnect has reached the sdk, `logout`
     * runs, but only while `currentDevice` (the device manager's) is still
     * the device signed out. A second Sign out, made while the first one's
     * logout ran, returns after it, maybe after the next account signed in,
     * and must not sign that account out.
     */
    func signOut(currentDevice: @escaping () -> SdkDeviceRemote?, logout: @escaping () -> Void) async {
        guard let signedOutDevice = currentDevice() else {
            return
        }
        beginSignOut()
        await connectCommandsSettled()
        guard currentDevice() === signedOutDevice else {
            return
        }
        logout()
    }

    /**
     * Shows `command`'s state at once and runs it on the command queue
     * (`performConnectCommand`, which also records the app's intent), then
     * `then`.
     *
     * With the tunnel up, the sdk's Connect and Disconnect make several
     * blocking round trips to the extension (the provide mode under Auto, the
     * location, the default), and the sdk's status reaches the main actor
     * only after them. Run on the main actor, a tap showed nothing until the
     * extension answered (owner report 2026-10-16). Commands run in the order
     * they were made. Until the last one returns, the status it starts with
     * (the sdk's own first status for the gesture) stands in for the sdk's,
     * so a report from before it cannot flip the view back, and the sdk's
     * status is read again once it has returned (see connectCommandFinished
     * for the suspended state). A reset drops the signed out account's
     * commands from the status, not from the queue.
     */
    private func runConnectCommand(_ command: ConnectCommand, then: (() -> Void)? = nil) {
        // the balance recovery's retry, or a start admitted before the sign
        // out began: refused like a tap
        if signingOut && command != .disconnect {
            return
        }
        let work = ConnectCommandWork(
            command: command,
            perform: performConnectCommand,
            viewController: connectViewController,
            device: device,
            then: then,
            generation: commandGeneration.current,
            commandGeneration: commandGeneration
        )
        pendingConnectCommandCount += 1
        pendingConnectCommandStatus = command.startStatus
        publishConnectionStatus()
        // the command runs whether or not the view model is still there;
        // only its bookkeeping needs it
        connectCommandQueue.async { [weak self] in
            work.run()
            DispatchQueue.main.async {
                self?.connectCommandFinished()
            }
        }
    }

    /// Suspended (the macOS menu bar with the window hidden), the status is
    /// the device's location, which the last command has just set: set means
    /// destination set, none means disconnected, the same as the command's
    /// own first status. The location listener reports it only after the
    /// command returns (the extension's event is asynchronous), so the
    /// command's status stands for it. Without it the view went back to the
    /// location reported before the command until the report came.
    private func connectCommandFinished() {
        pendingConnectCommandCount -= 1
        if 0 < pendingConnectCommandCount {
            return
        }
        let finishedStatus = pendingConnectCommandStatus
        pendingConnectCommandStatus = nil
        if followsDeviceLocation, let finishedStatus {
            reportedConnectionStatus = finishedStatus
            reportedConnectionStatusFromLocation = finishedStatus != .disconnected
        } else {
            // the sdk has every command now
            updateConnectionStatus()
        }
        publishConnectionStatus()
    }

    /// Returns once every command made so far has run and its status was
    /// applied. Sign out and the Mac App Store purchase flow wait on it, as they did
    /// on the disconnect itself when it ran on the main actor, and so does
    /// every macOS quit, for at most its cap (QuitSequence).
    func connectCommandsSettled() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            connectCommandQueue.async {
                DispatchQueue.main.async {
                    continuation.resume()
                }
            }
        }
    }

    /// What the user asked for so far: the newest command not yet finished,
    /// else what the sdk reports. A start waiting on its balance is not in
    /// it: nothing is asked of the sdk until the gate admits it.
    private var requestedConnectionStatus: ConnectionStatus? {
        pendingConnectCommandStatus ?? reportedConnectionStatus
    }

    /// The user asked for a connection and has not left it, however far it got.
    /// Not the rpc link to the extension (`device.getConnected()`), which is up
    /// whenever the extension runs, with no connection too.
    private var connectRequested: Bool {
        connectAttempt(connectionStatus: requestedConnectionStatus) == .alreadyConnected
    }

    /// Publishes what the connect views show: connecting while a start waits
    /// on its balance, else the requested status. Only on a change.
    private func publishConnectionStatus() {
        // the client limit prompt and its notice follow the request
        evaluateClientLimit()
        let status: ConnectionStatus? = startConnectTask != nil ? .destinationSet : requestedConnectionStatus
        // a tap's state is connecting, whatever the location
        let fromLocation = startConnectTask == nil
            && pendingConnectCommandStatus == nil
            && reportedConnectionStatusFromLocation
            && status == .destinationSet
        if connectionStatusFromLocation != fromLocation {
            connectionStatusFromLocation = fromLocation
        }
        // the status line draws the sdk's display state over the controller's
        // own report, and the shown status's first state over anything else
        let display: ConnectDisplayState?
        if startConnectTask == nil && pendingConnectCommandStatus == nil
            && !reportedConnectionStatusFromLocation, let reportedDisplayState {
            display = reportedDisplayState
        } else {
            display = status.map { ConnectDisplayState(shownStatus: $0) }
        }
        if displayState != display {
            displayState = display
        }
        if status == connectionStatus {
            return
        }
        connectionStatus = status
        noteReach()
        if status == .connected {
            requestReview?()
        }
    }

    /// Connected, URnetwork was reached: the can't-reach prompt is over. The
    /// device clock message's banner shows only while connected.
    private func noteReach() {
        CantReachUrnetworkPrompt.shared.noteConnection(
            connected: connectionStatus == .connected,
            stallReason: windowStallReason
        )
        DeviceClockMessage.shared.noteConnection(connected: connectionStatus == .connected)
    }
    
    private func addSelectedLocationListener() {
        let listener = SelectedLocationListener { [weak self] selectedLocation in
            
            guard let self = self else {
                print("SelectedLocationListener no self found")
                return
            }
        
            DispatchQueue.main.async {
                print("new selected location is: \(selectedLocation?.name ?? "none")")
                self.selectedProvider = selectedLocation
            }
        }
        selectedLocationListenerSub = connectViewController?.add(listener)
    }
    
//    func getProviderColor(_ provider: SdkConnectLocation) -> Color {
//        return Color(hex: SdkGetColorHex(
//            provider.locationType == SdkLocationTypeCountry ? provider.countryCode : provider.connectLocationId?.string()
//        ))
//    }
    
}

// MARK: Contract status
extension ConnectViewModel {
    func updateContractStatus() {
        guard let device else { return }
        refreshContractStatus { device.getContractStatus() }
    }

    // SDK getters can synchronously call the VPN extension. Coalesce each
    // generation off-main, allowing a replacement to proceed beside one old
    // read. At most two reads run; further replacements retain only the newest
    // queued request. Notifications never need to wait behind these reads.
    func refreshContractStatus(using read: @escaping () -> SdkContractStatus?) {
        guard !contractStatusRefreshGenerations.contains(contractStatusGeneration) else { return }
        let request = (generation: contractStatusGeneration, revision: contractStatusRevision, read: read)
        guard contractStatusRefreshGenerations.count < 2 else {
            queuedContractStatusRefresh = request
            return
        }
        startContractStatusRefresh(request)
    }

    private func startContractStatusRefresh(
        _ request: (generation: Int, revision: Int, read: () -> SdkContractStatus?)
    ) {
        contractStatusRefreshGenerations.insert(request.generation)
        let read = request.read
        let generation = request.generation
        let revision = request.revision
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let status = read()
            DispatchQueue.main.async {
                guard let self else { return }
                self.contractStatusRefreshGenerations.remove(generation)
                if self.contractStatusGeneration == generation,
                   self.contractStatusRevision == revision {
                    self.applyContractStatus(status)
                }
                if let queued = self.queuedContractStatusRefresh {
                    self.queuedContractStatusRefresh = nil
                    if self.contractStatusGeneration == queued.generation,
                       self.contractStatusRevision == queued.revision {
                        self.startContractStatusRefresh(queued)
                    }
                }
            }
        }
    }

    /**
     * Signed in, a window whose diagnosis turns to the platform being
     * unreachable offers the connection region picker, as a failed api call
     * does (reportUrnetworkReachability) and as Windows did alone: the sdk's
     * one rule (CantReachOnStall) decides, once per turn (support inbox 7956,
     * 7973). It never changes the region. A diagnosis that turns to the device
     * clock being wrong shows the device clock message in its place, and the
     * report's device clock measure its banner while connected
     * (DeviceClockMessage).
     */
    func makeWindowStatusListener() -> CantReachWindowStatusListener {
        let generation = deviceListenerGeneration
        return CantReachWindowStatusListener { [weak self] windowStatus in
            let report = WindowReport(windowStatus)
            DispatchQueue.main.async {
                guard let self, self.deviceListenerGeneration == generation else { return }
                self.windowStatusRevision += 1
                self.applyWindowDiagnosis(report)
            }
        }
    }

    /// Reads the device's window status on the command queue, as every device
    /// read here goes (refreshClientLimitStatus): the listener reports only
    /// changes. A report applied after the read was made, or a setup, suspend
    /// or reset, drops it.
    private func refreshWindowStatus() {
        guard let device else { return }
        let generation = deviceListenerGeneration
        let revision = windowStatusRevision
        let read = WindowReportReadWork(device: device)
        connectCommandQueue.async { [weak self] in
            let report = read.run()
            DispatchQueue.main.async {
                guard let self, self.deviceListenerGeneration == generation, self.windowStatusRevision == revision else {
                    return
                }
                self.applyWindowDiagnosis(report)
            }
        }
    }

    private func applyWindowDiagnosis(_ report: WindowReport) {
        CantReachUrnetworkPrompt.shared.reportStall(
            previousStallReason: windowStallReason,
            stallReason: report.stallReason
        )
        DeviceClockMessage.shared.report(previousStallReason: windowStallReason, report)
        windowStallReason = report.stallReason
        noteReach()
    }

    func makeContractStatusListener() -> ContractStatusChangeListener {
        let generation = contractStatusGeneration
        return ContractStatusChangeListener { [weak self] status in
            DispatchQueue.main.async {
                guard let self, self.contractStatusGeneration == generation else { return }
                // The notification already carries the SDK's current value.
                // Calling its synchronous getter here adds another RPC.
                self.applyContractStatus(status)
            }
        }
    }

    private func applyContractStatus(_ status: SdkContractStatus?) {
        contractStatusRevision += 1
        // only publish when a field the UI reads actually changed; the SDK
        // re-emits a fresh SdkContractStatus (new identity) each callback, which
        // would otherwise re-render the whole connect screen on every tick
        if !Self.contractStatusEqual(status, self.contractStatus) {
            self.contractStatus = status
        }
        // the sdk's start gate latches a refusal past the disconnect that
        // clears it
        feedStartGate()

        evaluateInsufficientBalance()
    }

    /// Plan and polling live with the subscription views; the connect views
    /// push them here so the notice uses the same gate they render.
    func updateInsufficientBalanceGuards(plan: Plan, isPollingSubscriptionBalance: Bool) {
        if insufficientBalancePlan == plan && insufficientBalancePolling == isPollingSubscriptionBalance {
            return
        }
        insufficientBalancePlan = plan
        insufficientBalancePolling = isPollingSubscriptionBalance
        feedStartGate()
        evaluateInsufficientBalance()
    }

    /// Out of balance keeps the connect request: the tunnel holds traffic
    /// until the user upgrades or disconnects (see InsufficientBalancePolicy).
    private func evaluateInsufficientBalance() {
        let insufficientBalance = contractStatus?.insufficientBalance == true
        let dataLimit = dataLimitGate.observe(
            insufficientBalance: insufficientBalance,
            plan: insufficientBalancePlan,
            isPolling: insufficientBalancePolling
        )
        if dataLimitReached != dataLimit {
            dataLimitReached = dataLimit
        }
        insufficientBalanceReaction.update(
            insufficientBalance: insufficientBalance,
            isSupporter: insufficientBalancePlan == .supporter,
            // an unknown plan defers the notice like a poll, so a supporter
            // is never told before the plan arrives
            isPolling: insufficientBalancePolling || insufficientBalancePlan == nil,
            dataLimit: dataLimit,
            traffic: refusedTraffic(
                connectRequested: connectRequested,
                tunnelStarted: tunnelConnected
            ),
            connectionStatus: requestedConnectionStatus
        )
        evaluateBalanceRecovery()
    }

    private static func contractStatusEqual(_ a: SdkContractStatus?, _ b: SdkContractStatus?) -> Bool {
        if a == nil, b == nil { return true }
        guard let a = a, let b = b else { return false }
        return a.insufficientBalance == b.insufficientBalance
            && a.noPermission == b.noPermission
            && a.premium == b.premium
    }
}

// MARK: Client limit
extension ConnectViewModel {
    /// Reads the device's client limit status on the command queue, as every
    /// device read here goes: the getter takes the device's state lock, which
    /// a held command keeps through its rpc. A report or a change of the link
    /// applied after the read was made, or a setup, suspend or reset, drops it.
    func refreshClientLimitStatus() {
        guard let device else { return }
        let generation = deviceListenerGeneration
        let revision = clientLimitReading.revision
        let read = ClientLimitStatusReadWork(device: device)
        connectCommandQueue.async { [weak self] in
            let status = read.run()
            DispatchQueue.main.async {
                guard let self, self.deviceListenerGeneration == generation,
                      self.clientLimitReading.noteRead(status, at: revision) else {
                    return
                }
                self.evaluateClientLimit()
            }
        }
    }

    func makeClientLimitStatusListener() -> ClientLimitStatusChangeListener {
        let generation = deviceListenerGeneration
        return ClientLimitStatusChangeListener { [weak self] status in
            DispatchQueue.main.async {
                guard let self, self.deviceListenerGeneration == generation else { return }
                self.clientLimitReading.report(status)
                self.evaluateClientLimit()
            }
        }
    }

    /// The link to the extension came or went: a hold is the extension's, and
    /// goes with it. What the extension holds now is read as it comes back.
    private func makeDeviceLinkListener() -> DeviceLinkListener {
        let generation = deviceListenerGeneration
        return DeviceLinkListener { [weak self] connected in
            DispatchQueue.main.async {
                guard let self, self.deviceListenerGeneration == generation else { return }
                if self.clientLimitReading.noteLink(connected: connected) {
                    self.refreshClientLimitStatus()
                } else {
                    self.evaluateClientLimit()
                }
            }
        }
    }

    /// The prompt shows, and the sdk decides the notification, while the
    /// device is held and a connection is requested (ClientLimitNoticeTracker).
    /// The user's traffic is held in the tunnel until they act: nothing here
    /// disconnects, and Disconnect stays offered.
    private func evaluateClientLimit() {
        let clientLimitStatus = clientLimitReading.value
        let held = clientLimitStatus?.status == SdkClientLimitStatusExceeded
        let hold: ClientLimitHold? = held && connectRequested
            ? ClientLimitHold(prompt: clientLimitStatus?.prompt ?? "")
            : nil
        if clientLimitHold != hold {
            clientLimitHold = hold
        }
        if let hold {
            if hold.offersUpgrade {
                clientLimitHoldOfferedUpgrade = true
            }
        } else {
            clientLimitHoldOfferedUpgrade = false
        }
        if let action = clientLimitNoticeTracker?.update(clientLimitStatus, connectRequested: connectRequested) {
            ClientLimitNotice.apply(action, offersUpgrade: hold?.offersUpgrade ?? true)
        }
    }

    /// Dials again at once instead of waiting out the hold, once the user has
    /// acted on the prompt: Retry, or a purchase that made the plan Pro. The
    /// sdk ends at most one hold per interval and none with no hold in force,
    /// so a repeated tap cannot storm the limit; a refusal starts a new hold
    /// and the prompt shows again.
    func retryClientLimit() {
        guard let device else { return }
        let work = ClientLimitRetryWork(device: device)
        connectCommandQueue.async {
            work.run()
        }
    }

    /// Dials again at once after a change that raised the limit: the plan
    /// turned Pro after a purchase from the prompt. Unlike Retry, the sdk
    /// starts its retry floor over (Device.retryClientLimitAfterChange), so
    /// earlier refused retries never keep a paid plan waiting out the hold.
    func retryClientLimitAfterChange() {
        guard let device else { return }
        let work = ClientLimitRetryAfterChangeWork(device: device)
        connectCommandQueue.async {
            work.run()
        }
    }
}

/// The device's window report read (its diagnosis and device clock measure),
/// handed to the command queue as the client limit's is.
private struct WindowReportReadWork: @unchecked Sendable {
    let device: SdkDeviceRemote

    func run() -> WindowReport {
        WindowReport(device.getWindowStatus())
    }
}

/// The device's client limit read, handed from the main actor to the command
/// queue. Unchecked: the device is a gomobile proxy that may be called from
/// any thread, and nothing here changes after the hand off.
private struct ClientLimitStatusReadWork: @unchecked Sendable {
    let device: SdkDeviceRemote

    func run() -> SdkClientLimitStatus? {
        // with the link to the extension down (swift strips the "Remote" of
        // GetRemoteConnected), the device would answer with its last readout
        device.getConnected() ? device.getClientLimitStatus() : nil
    }
}

/// The device's client limit retry, handed to the command queue like the read.
private struct ClientLimitRetryWork: @unchecked Sendable {
    let device: SdkDeviceRemote

    func run() {
        _ = device.retryClientLimit()
    }
}

/// The device's retry after a change that raised the limit, handed to the
/// command queue as ClientLimitRetryWork is.
private struct ClientLimitRetryAfterChangeWork: @unchecked Sendable {
    let device: SdkDeviceRemote

    func run() {
        _ = device.retryClientLimitAfterChange()
    }
}

// MARK: balance recovery
extension ConnectViewModel {
    /// A new account balance reading: the subscription views fetch it and
    /// save it to the App Group, where `loadCachedBalance` reads it.
    func balanceReadingChanged() {
        // the start gate's latch sees each reading, before the recovery
        feedStartGate()
        evaluateBalanceRecovery()
    }

    /// The user cancelled the wait (Cancel), connected, disconnected or signed
    /// out: nothing they asked for is waiting on the balance any more.
    func clearBalanceRecovery() {
        balanceRecovery.clear()
        publishBalanceRecoveryState()
    }

    /// Feeds the recovery the gate this view model renders, whether a
    /// connection is requested and the last account balance, and makes the
    /// retry it decides on. The gate is not asked again for the retry: the
    /// recovery decided on a fresh balance, and a held connection still
    /// reports insufficient balance until the rebuild replaces it.
    private func evaluateBalanceRecovery() {
        let step = balanceRecovery.observe(
            gate: insufficientBalanceGateActive(
                insufficientBalance: contractStatus?.insufficientBalance == true,
                plan: insufficientBalancePlan ?? Plan.none,
                isPollingSubscriptionBalance: insufficientBalancePolling
            ),
            connectRequested: connectRequested,
            balance: loadCachedBalance(),
            now: now()
        )
        publishBalanceRecoveryState()
        let command: ConnectCommand
        switch step {
        case .noRetry:
            return
        case .start(let location):
            command = location.map { .connect($0) } ?? .connectBestAvailable
        case .rebuild:
            // the device's location is read with the command, off the main actor
            command = .rebuild(fallback: selectedProvider)
        }
        print("[connect]balance is back: retrying the blocked connect")
        runBeforeConnect()
        runConnectCommand(command)
        balanceRecoveryRetryCount += 1
    }

    /// Publishes the recovery's state, only when it changed.
    private func publishBalanceRecoveryState() {
        let state = balanceRecovery.state
        if balanceRecoveryState != state {
            balanceRecoveryState = state
        }
    }
}

// MARK: grid
extension ConnectViewModel {
    
    private func addGridListener() {
        let listener = GridListener { [weak self] in
            self?.updateGrid()
        }
        gridListenerSub = connectViewController?.add(listener)
        updateGrid()
    }
    
    private func gridSignature() -> String {
        guard let grid = self.connectViewController?.getGrid() else { return "" }
        var points: [ConnectGridPointSignature] = []
        if let list = grid.getProviderGridPointList() {
            for i in 0..<list.len() {
                if let p = list.get(i), let cid = p.clientId {
                    points.append(ConnectGridPointSignature(id: cid.idStr, point: p))
                }
            }
        }
        return connectGridSignature(
            width: grid.getWidth(),
            windowCurrentSize: grid.getWindowCurrentSize(),
            points: points
        )
    }

    func updateGrid() {

        // skip the @Published publish (and the downstream re-render + grid
        // animation) when the grid is logically unchanged. the SDK re-emits
        // grid notifications with fresh point objects, so assigning gridPoints
        // unconditionally would storm observers on every notification even when
        // nothing actually moved — a real cost during connect/reconnect churn.
        let signature = gridSignature()
        if signature == lastGridSignature {
            return
        }
        lastGridSignature = signature

       if let grid = self.connectViewController?.getGrid() {
           self.gridWidth = grid.getWidth()
           self.windowCurrentSize = grid.getWindowCurrentSize()
           
           let gridPointList = grid.getProviderGridPointList()
           
           guard let gridPointList = gridPointList else {
               return
           }
           
           var gridPoints: [SdkId: SdkProviderGridPoint] = [:]
           
           for i in 0..<gridPointList.len() {
               
               let gridPoint = gridPointList.get(i)
               
               if let gridPoint = gridPoint, let clientId = gridPoint.clientId {
                   gridPoints[clientId] = gridPoint
               }
               
           }
           
           self.gridPoints = gridPoints
           
       } else {
           self.windowCurrentSize = 0
           self.gridPoints = [:]
           self.gridWidth = 0
       }
        
    }
    
}

// MARK: - the grid signature
//
// Free functions and a plain value rather than view-model state, so what the
// signature covers is exercised directly by the unit tests.

/**
 * One provider's contribution to the grid signature: everything the grid
 * draws from that point.
 *
 * A field the ui renders but the signature omits is a change the canvas and
 * the drawer would never see, because `updateGrid` skips the publish when the
 * signature is unchanged. The ip family is the histogram's row (IPV6.md D2)
 * and the extender ips are the dots' rings (EXTENDER.md K2); both change on
 * their own, without a state, position or membership change.
 */
struct ConnectGridPointSignature: Equatable {
    let id: String
    let state: String
    let x: Int32
    let y: Int32
    let ipFamily: String
    let extenderIps: String

    init(id: String, state: String, x: Int32, y: Int32, ipFamily: String, extenderIps: String) {
        self.id = id
        self.state = state
        self.x = x
        self.y = y
        self.ipFamily = ipFamily
        self.extenderIps = extenderIps
    }

    init(id: String, point: SdkProviderGridPoint) {
        self.init(
            id: id,
            state: point.state,
            x: point.x,
            y: point.y,
            ipFamily: point.ipFamily,
            extenderIps: point.extenderIps
        )
    }

    var text: String {
        "\(id):\(state):\(x):\(y):\(ipFamily):\(extenderIps)"
    }
}

/// The whole grid as one comparable string. Points are sorted, so the sdk's
/// list order is not itself a change.
func connectGridSignature(
    width: Int32,
    windowCurrentSize: Int32,
    points: [ConnectGridPointSignature]
) -> String {
    "\(width)x\(windowCurrentSize);" + points.map { $0.text }.sorted().joined(separator: "|")
}

// MARK: post-quantum notice
extension ConnectViewModel {

    private func addPostQuantumUnavailableListener() {
        let listener = PostQuantumUnavailableListener { [weak self] in
            DispatchQueue.main.async {
                self?.updatePostQuantumUnavailable()
            }
        }
        postQuantumUnavailableListenerSub = connectViewController?.add(listener)
    }

    /// Reads the sdk's notice. The controller's getter takes only its own
    /// state lock, never the device's, so it is read on the main actor.
    func updatePostQuantumUnavailable() {
        let notice = PostQuantumUnavailableNotice(connectViewController?.getPostQuantumUnavailable())
        if notice != postQuantumUnavailable {
            postQuantumUnavailable = notice
        }
    }
}

// MARK: the pill stack
extension ConnectViewModel {

    /// The connect screen's pill stack (ConnectPillStackViewController),
    /// opened on the device with the window's controller, which it follows
    /// (its connection status, kill switch and system stop notices), with the
    /// device's profile (the mode, post-quantum encryption). It is told the
    /// platform and the plan, then listened to, and its snapshot read: the
    /// listener reports only changes. Its open makes the device calls the
    /// connect controller's open makes, here as there on the main actor once
    /// the queued commands have run (DeferredWindowSetup).
    private func openConnectPillStack() {
        guard let device, let connectViewController,
              let controller = device.openConnectPillStackViewController(connectViewController) else {
            return
        }
        connectPillStackViewController = controller
        #if os(macOS)
        controller.setPlatform(SdkSplitPlatformMacos)
        #else
        controller.setPlatform(SdkSplitPlatformIos)
        #endif
        controller.setAccountPro(connectPillStackPro)
        connectPillStackListenerSub = controller.add(ConnectPillStackListener { [weak self] snapshot in
            // read on the controller's goroutine, shown on the main actor
            let stack = snapshot.map { ConnectPillStack($0) }
            DispatchQueue.main.async {
                self?.showConnectPillStack(stack, from: controller)
            }
        })
        showConnectPillStack(controller.getSnapshot().map { ConnectPillStack($0) }, from: controller)
    }

    /// The open controller's snapshot, the newest only: the reports of its
    /// goroutines can land out of order, and the read at the open can land
    /// after a report, so a lower Version than the one shown is dropped.
    private func showConnectPillStack(_ stack: ConnectPillStack?, from controller: SdkConnectPillStackViewController) {
        guard let stack, controller === connectPillStackViewController, connectPillStack.version < stack.version else {
            return
        }
        connectPillStack = stack
    }

    /// The plan, as the device manager decides it (isPro, the sdk's
    /// SubscriptionProTracker), at each change: the stack shows the mode pill
    /// for UR Pro only. NetworkApp hands it over; it is kept for the next
    /// controller.
    func setConnectPillStackPro(_ pro: Bool) {
        connectPillStackPro = pro
        connectPillStackViewController?.setAccountPro(pro)
    }

    /**
     * A tap on the mode pill: the sdk switches the mode between Auto and
     * Speed and shows its toast (ToggleMode), and answers the window type.
     * It is applied through the connect drawer's own setter
     * (DeviceManager.selectedWindowType), as a pick in the drawer would be:
     * the drawer stays the profile's one writer, and its own state matches.
     * The pill follows the device's profile once it changes. Nothing while
     * the pill does not show.
     */
    func toggleConnectPillMode(applyingTo deviceManager: DeviceManager) {
        guard let controller = connectPillStackViewController,
              let windowType = ConnectPillStack.windowType(controller.toggleMode()) else {
            return
        }
        deviceManager.selectedWindowType = windowType
    }
}

// MARK: the system stop
extension ConnectViewModel {

    /// The app's system stop (VPNSystemStop), handed to the controller now and
    /// at each change: the controller decides the system stop notice from it,
    /// and hides the kill switch notice while it holds. The pill stack follows
    /// both notices.
    private func followVpnSystemStop() {
        connectViewController?.setVpnSystemStopped(VPNSystemStop.shared.stopped)
        systemStopObserver = NotificationCenter.default.addObserver(
            forName: VPNSystemStop.changedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.connectViewController?.setVpnSystemStopped(VPNSystemStop.shared.stopped)
            }
        }
    }
}

#if os(macOS)
// MARK: the menu bar's post-quantum notice
extension ConnectViewModel {

    /**
     * The notice the menu bar shows: the window's controller's while one is
     * presented, as the main window shows it, else the device's, which
     * decides the same notice. The view model holds one of them at a time:
     * closeListeners clears both, a setup reads the controller's and a
     * suspend follows the device's.
     */
    var menuBarPostQuantumUnavailable: PostQuantumUnavailableNotice? {
        postQuantumUnavailable ?? devicePostQuantumUnavailable
    }

    /**
     * Suspended, the device's notice (Device.getPostQuantumUnavailable),
     * which the app's DeviceRemote mirrors from the extension. The listener
     * is added and the notice read on the command queue, after the commands
     * queued so far, as the hidden tunnel and location are: the getter can
     * ask the extension. The read is dropped when a report applied after it
     * was made, and both when a setup, suspend or reset retired them first;
     * the listener then closes.
     */
    private func addDevicePostQuantumUnavailableListener() {
        guard let device else {
            return
        }
        let generation = deviceListenerGeneration
        let revision = devicePostQuantumUnavailableRevision
        let work = DevicePostQuantumUnavailableListenWork(
            device: device,
            listener: PostQuantumUnavailableChangeListener { [weak self] postQuantumUnavailable in
                let notice = PostQuantumUnavailableNotice(postQuantumUnavailable)
                DispatchQueue.main.async {
                    guard let self, self.deviceListenerGeneration == generation else {
                        return
                    }
                    self.devicePostQuantumUnavailableRevision += 1
                    self.setDevicePostQuantumUnavailable(notice)
                }
            }
        )
        let connectCommandQueue = self.connectCommandQueue
        connectCommandQueue.async { [weak self] in
            let listened = work.run()
            DispatchQueue.main.async {
                guard let self, self.deviceListenerGeneration == generation else {
                    connectCommandQueue.async {
                        listened.close()
                    }
                    return
                }
                self.devicePostQuantumUnavailableSub = listened.sub
                if self.devicePostQuantumUnavailableRevision == revision {
                    self.setDevicePostQuantumUnavailable(listened.notice)
                }
            }
        }
    }

    /**
     * Suspended, the out-of-data and too-many-devices notices keep following
     * the device, so they are posted and taken away with the window closed, as
     * the Windows and Linux trays do (owner, 2026-12-04): the contract status,
     * the client limit status and the link to the extension that holds both.
     * As the hidden tunnel and location are, the listeners are added and both
     * statuses read on the command queue, after the commands queued so far, so
     * hiding the window makes no device call on the main actor. A read is
     * dropped when a report applied after it was made, and all of it when a
     * setup, suspend or reset retired them first; the listeners then close.
     */
    private func addBackgroundNoticeListeners() {
        guard let device else {
            return
        }
        let generation = deviceListenerGeneration
        let contractGeneration = contractStatusGeneration
        let contractRevision = contractStatusRevision
        let clientLimitRevision = clientLimitReading.revision
        let work = BackgroundNoticeListenWork(
            device: device,
            contractListener: makeContractStatusListener(),
            clientLimitListener: makeClientLimitStatusListener(),
            linkListener: makeDeviceLinkListener()
        )
        let connectCommandQueue = self.connectCommandQueue
        connectCommandQueue.async { [weak self] in
            let listened = work.run()
            DispatchQueue.main.async {
                guard let self, self.deviceListenerGeneration == generation else {
                    connectCommandQueue.async {
                        listened.close()
                    }
                    return
                }
                self.contractListenerSub = listened.contractSub
                self.clientLimitListenerSub = listened.clientLimitSub
                self.deviceLinkListenerSub = listened.linkSub
                if self.contractStatusGeneration == contractGeneration,
                   self.contractStatusRevision == contractRevision {
                    self.applyContractStatus(listened.contractStatus)
                }
                if self.clientLimitReading.noteRead(listened.clientLimitStatus, at: clientLimitRevision) {
                    self.evaluateClientLimit()
                }
            }
        }
    }

    /// Publishes the device's notice, only on a change.
    private func setDevicePostQuantumUnavailable(_ notice: PostQuantumUnavailableNotice?) {
        if devicePostQuantumUnavailable != notice {
            devicePostQuantumUnavailable = notice
        }
    }
}
#endif

// MARK: connection status
extension ConnectViewModel {
    
    private func addConnectionStatusListener() {
        let listener = ConnectionStatusListener { [weak self] in
            guard let self = self else {
                return
            }
                
            DispatchQueue.main.async {
                self.updateConnectionStatus()
            }
            
        }
        connectionStatusListenerSub = connectViewController?.add(listener)
    }

    private func addSnapshotListener() {
        let listener = ConnectSnapshotListener { [weak self] in
            DispatchQueue.main.async {
                self?.updateConnectionStatus()
            }
        }
        snapshotListenerSub = connectViewController?.add(listener)
    }

    /// Takes the snapshot's upgrade (outOfBalanceUpgrade), published only
    /// when it changed.
    private func readOutOfBalanceUpgrade() {
        let upgrade = connectViewController?.getSnapshot().map { snapshot in
            snapshot.outOfBalance || snapshot.mainControl?.action == SdkConnectMainActionUpgrade
        } ?? false
        if upgrade != outOfBalanceUpgrade {
            outOfBalanceUpgrade = upgrade
        }
    }

    /// Takes the controller's display state (its snapshot), and says whether
    /// it changed.
    private func readReportedDisplayState() -> Bool {
        guard let rawDisplayState = connectViewController?.getSnapshot()?.displayState,
              let display = ConnectDisplayState(rawValue: rawDisplayState),
              display != reportedDisplayState else {
            return false
        }
        reportedDisplayState = display
        return true
    }

    /// Reads the sdk's status (the listener's hop to the main actor). The
    /// view shows it unless a tap is still pending (publishConnectionStatus).
    func updateConnectionStatus() {
        // the display state changes alone too (the end of the sdk's hold)
        if readReportedDisplayState() {
            publishConnectionStatus()
        }
        // and the snapshot's upgrade, which changes with the start gate alone
        readOutOfBalanceUpgrade()
        guard let statusString = readConnectionStatus() else {
            print("no status present")
            return
        }
        // the controller's report replaces one from the location alone, even
        // when it is the same status
        guard let status = ConnectionStatus(rawValue: statusString),
              status != reportedConnectionStatus || reportedConnectionStatusFromLocation else {
            return
        }
        reportedConnectionStatus = status
        reportedConnectionStatusFromLocation = false
        publishConnectionStatus()
        // the notice follows the request, and it feeds the recovery
        evaluateInsufficientBalance()
    }
    
}

// MARK: exit location preferences

/**
 * The user's favorites and excluded exit locations, which the sdk keeps in
 * the network space's local state (exit_location_preferences.go). The lists
 * are small files under the local state's own lock, read and written here on
 * the main actor as the app's other preferences are (DeviceManager); the
 * device itself is not called. A write the sdk refuses (past its most
 * entries, or a location it cannot keep) changes nothing, and the list is
 * read again either way.
 */
extension ConnectViewModel {

    /// The local state of the device's network space; nil without a device.
    private var exitLocationLocalState: SdkLocalState? {
        device?.getNetworkSpace()?.getAsyncLocalState()?.getLocalState()
    }

    /// Reads both lists again: at setup, and as the excluded exit locations
    /// screen opens.
    func loadExitLocationPreferences() {
        let localState = exitLocationLocalState
        favoriteLocations = connectLocations(localState?.getFavoriteLocations())
        excludedExitLocations = connectLocations(localState?.getExcludedExitLocations())
    }

    func isFavoriteLocation(_ location: SdkConnectLocation) -> Bool {
        listContainsLocation(favoriteLocations, location)
    }

    /// Adds the location to the favorites, at the front, or removes it when
    /// it is one.
    func toggleFavoriteLocation(_ location: SdkConnectLocation) {
        guard let localState = exitLocationLocalState else {
            return
        }
        do {
            if isFavoriteLocation(location) {
                try localState.removeFavoriteLocation(location)
            } else {
                try localState.addFavoriteLocation(location)
            }
        } catch {
            print("[favorites] \(error)")
        }
        favoriteLocations = connectLocations(localState.getFavoriteLocations())
    }

    func isExcludedExitLocation(_ location: SdkConnectLocation) -> Bool {
        listContainsLocation(excludedExitLocations, location)
    }

    /// Excludes a country, region or city from the connection's picks.
    func addExcludedExitLocation(_ location: SdkConnectLocation) {
        changeExcludedExitLocations { localState in
            try localState.addExcludedExitLocation(location)
        }
    }

    func removeExcludedExitLocation(_ location: SdkConnectLocation) {
        changeExcludedExitLocations { localState in
            try localState.removeExcludedExitLocation(location)
        }
    }

    /**
     * Writes the change, reads the list again and, once the write went
     * through, has the presented controller apply it: a connection the change
     * affects connects to its location again with the new list, and any other
     * is left as it is (ConnectViewController.ExcludedExitLocationsChanged).
     * That may connect, so it runs on the command queue after the commands
     * made before it, and never for an account signing out. Without a
     * presented controller the next connect carries the list.
     */
    private func changeExcludedExitLocations(_ write: (SdkLocalState) throws -> Void) {
        guard let localState = exitLocationLocalState else {
            return
        }
        let written: Bool
        do {
            try write(localState)
            written = true
        } catch {
            print("[excluded exit locations] \(error)")
            written = false
        }
        excludedExitLocations = connectLocations(localState.getExcludedExitLocations())
        guard written, !signingOut, let connectViewController else {
            return
        }
        let work = ExcludedExitLocationsChangedWork(
            viewController: connectViewController,
            generation: commandGeneration.current,
            commandGeneration: commandGeneration
        )
        connectCommandQueue.async {
            work.run()
        }
    }
}

/// The sdk list's locations, in its order; none for nil.
private func connectLocations(_ connectLocationList: SdkConnectLocationList?) -> [SdkConnectLocation] {
    guard let connectLocationList else {
        return []
    }
    return (0..<connectLocationList.len()).compactMap { connectLocationList.get($0) }
}

/// Whether the list holds the location, by its id, as the sdk's lists compare.
private func listContainsLocation(_ locations: [SdkConnectLocation], _ location: SdkConnectLocation) -> Bool {
    guard let connectLocationId = location.connectLocationId else {
        return false
    }
    return locations.contains { $0.connectLocationId?.cmp(connectLocationId) == 0 }
}

// MARK: connect commands

/// One queued command and what it runs against, handed from the main actor
/// to the command queue, where `run` is called once. Unchecked: the sdk's
/// controller and device are gomobile proxies that may be called from any
/// thread, nothing here changes after the hand off, and `perform` and `then`
/// run only on the command queue.
///
/// A command belongs to the sign-in it was made in (`generation`). Once a
/// sign out has started, a connect of the signed out account never reaches
/// the sdk, and one already inside it skips `then`, its own write of the
/// location: the network space's local state outlives the sign out, and the
/// next sign-in would reconnect to what it finds there. A disconnect always
/// runs.
private struct ConnectCommandWork: @unchecked Sendable {
    let command: ConnectCommand
    let perform: (ConnectCommand, SdkConnectViewController?, SdkDeviceRemote?) -> Void
    let viewController: SdkConnectViewController?
    let device: SdkDeviceRemote?
    let then: (() -> Void)?
    let generation: Int
    let commandGeneration: ConnectCommandGeneration

    func run() {
        if !runs {
            return
        }
        perform(command, viewController, device)
        if !runs {
            return
        }
        then?()
    }

    private var runs: Bool {
        command == .disconnect || commandGeneration.current == generation
    }
}

// MARK: device work on the command queue
//
// Handed from the main actor to the command queue, where `run` is called
// once. Unchecked, as ConnectCommandWork: the sdk's device, controller and
// subs are gomobile proxies that may be called from any thread, and nothing
// here changes after the hand off. The device's subs close through
// closeOnDeviceWorkQueue (DeviceStores).

/// A presented controller to close, with the device that opened it, and the
/// pill stack's controller opened with it, which follows it and so closes
/// first.
private struct ConnectViewControllerCloseWork: @unchecked Sendable {
    let viewController: SdkConnectViewController?
    let pillStackViewController: SdkConnectPillStackViewController?
    let device: SdkDeviceRemote?

    func run() {
        if let pillStackViewController {
            if let device {
                device.close(pillStackViewController)
            } else {
                pillStackViewController.close()
            }
        }
        if let viewController {
            if let device {
                device.close(viewController)
            } else {
                viewController.close()
            }
        }
    }
}

/// A change of the excluded exit locations for the presented controller to
/// apply (changeExcludedExitLocations). It may connect, so like a connect
/// command it is skipped once a sign out has started (ConnectCommandWork).
private struct ExcludedExitLocationsChangedWork: @unchecked Sendable {
    let viewController: SdkConnectViewController
    let generation: Int
    let commandGeneration: ConnectCommandGeneration

    func run() {
        if commandGeneration.current != generation {
            return
        }
        viewController.excludedExitLocationsChanged()
    }
}

/// The suspended view model's listeners, then its reads. Adding a listener
/// reports nothing, and the device reports only changes from then on, so a
/// change before the reads is in them and one after is reported.
private struct BackgroundListenWork: @unchecked Sendable {
    let device: SdkDeviceRemote
    let tunnelListener: TunnelChangeListener
    let locationListener: SdkConnectLocationChangeListenerProtocol

    func run() -> BackgroundListened {
        let tunnelSub = device.add(tunnelListener)
        let locationSub = device.add(locationListener)
        return BackgroundListened(
            tunnelSub: tunnelSub,
            locationSub: locationSub,
            tunnelStarted: device.getTunnelStarted(),
            location: device.getConnectLocation()
        )
    }
}

#if os(macOS)
/// The hidden window's notice listeners added, then the two statuses read, on
/// the command queue (addBackgroundNoticeListeners). Unchecked, as
/// BackgroundListenWork.
private struct BackgroundNoticeListenWork: @unchecked Sendable {
    let device: SdkDeviceRemote
    let contractListener: ContractStatusChangeListener
    let clientLimitListener: ClientLimitStatusChangeListener
    let linkListener: DeviceLinkListener

    func run() -> BackgroundNoticeListened {
        // registration first: none of them replays the current value
        let contractSub = device.add(contractListener)
        let clientLimitSub = device.add(clientLimitListener)
        let linkSub = device.add(linkListener)
        return BackgroundNoticeListened(
            contractSub: contractSub,
            clientLimitSub: clientLimitSub,
            linkSub: linkSub,
            contractStatus: device.getContractStatus(),
            // with the link to the extension down the device would answer
            // with its last readout (ClientLimitStatusReadWork)
            clientLimitStatus: device.getConnected() ? device.getClientLimitStatus() : nil
        )
    }
}

private struct BackgroundNoticeListened: @unchecked Sendable {
    let contractSub: SdkSubProtocol?
    let clientLimitSub: SdkSubProtocol?
    let linkSub: SdkSubProtocol?
    let contractStatus: SdkContractStatus?
    let clientLimitStatus: SdkClientLimitStatus?

    /// Closes the listeners when they were retired before they were set up.
    func close() {
        contractSub?.close()
        clientLimitSub?.close()
        linkSub?.close()
    }
}
#endif

/// What BackgroundListenWork added and read, handed back to the main actor.
private struct BackgroundListened: @unchecked Sendable {
    let tunnelSub: SdkSubProtocol?
    let locationSub: SdkSubProtocol?
    let tunnelStarted: Bool
    let location: SdkConnectLocation?

    /// Closes the listeners when they were retired before they were set up.
    func close() {
        tunnelSub?.close()
        locationSub?.close()
    }
}

#if os(macOS)
/// The suspended view model's listener for the device's post-quantum notice,
/// then its read, in the order BackgroundListenWork adds and reads the tunnel
/// and the location.
private struct DevicePostQuantumUnavailableListenWork: @unchecked Sendable {
    let device: SdkDeviceRemote
    let listener: SdkPostQuantumUnavailableChangeListenerProtocol

    func run() -> DevicePostQuantumUnavailableListened {
        let sub = device.add(listener)
        return DevicePostQuantumUnavailableListened(
            sub: sub,
            notice: PostQuantumUnavailableNotice(device.getPostQuantumUnavailable())
        )
    }
}

/// What DevicePostQuantumUnavailableListenWork added and read, handed back to
/// the main actor.
private struct DevicePostQuantumUnavailableListened: @unchecked Sendable {
    let sub: SdkSubProtocol?
    let notice: PostQuantumUnavailableNotice?

    /// Closes the listener when it was retired before it was set up.
    func close() {
        sub?.close()
    }
}
#endif

/// The device's tunnel, to read.
private struct TunnelReadWork: @unchecked Sendable {
    let device: SdkDeviceRemote

    func run() -> Bool {
        device.getTunnelStarted()
    }
}

/// The sign-in the connect commands belong to, read on the command queue.
/// Safe for concurrent use.
final class ConnectCommandGeneration: @unchecked Sendable {
    private let stateLock = NSLock()
    private var value = 0

    var current: Int {
        stateLock.withLock { value }
    }

    func advance() {
        stateLock.withLock { value += 1 }
    }
}

/// One connect or disconnect the view model asks the sdk for.
enum ConnectCommand: Equatable {
    case connect(SdkConnectLocation)
    case connectBestAvailable
    /// The held connection again: to the device's location, else `fallback`,
    /// else the best available provider (the balance recovery's rebuild).
    case rebuild(fallback: SdkConnectLocation?)
    case disconnect

    /// The sdk controller's own first status for the command, which the
    /// connect views show from the tap until it has run.
    var startStatus: ConnectionStatus {
        self == .disconnect ? .disconnected : .destinationSet
    }
}

extension ConnectViewModel {
    /// Runs `command` on the presented controller or, without one (the macOS
    /// menu bar while the window is hidden), on a controller opened for it,
    /// then records the in-app decision: the quick connect surfaces and the
    /// tunnel extension see it through the shared intent. Blocks while the
    /// sdk talks to the tunnel extension: it runs on the command queue, never
    /// on the main actor.
    nonisolated static func performOnSdk(
        _ command: ConnectCommand,
        viewController: SdkConnectViewController?,
        device: SdkDeviceRemote?
    ) {
        defer {
            TunnelIntentAdoption.recordAppIntent(connect: command != .disconnect, device: device)
        }
        let run = { (viewController: SdkConnectViewController) in
            switch command {
            case .connect(let location):
                viewController.connect(location)
            case .connectBestAvailable:
                viewController.connectBestAvailable()
            case .rebuild(let fallback):
                if let location = device?.getConnectLocation() ?? fallback {
                    viewController.connect(location)
                } else {
                    viewController.connectBestAvailable()
                }
            case .disconnect:
                viewController.disconnect()
            }
        }
        if let viewController {
            run(viewController)
            return
        }
        guard let device, let viewController = device.openConnectViewController() else {
            return
        }
        defer {
            device.close(viewController)
        }
        run(viewController)
    }
}

// MARK: the start gate

/// The sdk's SdkConnectGesture* and SdkConnectAdmission* values
/// (connect_start_gate.go), as plain strings so a test's fake gate needs no
/// sdk.
enum StartGateValues {
    static let gestureConnectButton = "CONNECT_BUTTON"
    static let gestureTray = "TRAY"
    static let gestureLocation = "LOCATION"
    static let admitted = "ADMITTED"
    static let blocked = "BLOCKED"
    static let waiting = "WAITING"
    static let ended = "ENDED"
}

/// The sdk's start gate as the connect view model asks it: the network
/// space's SdkConnectStartGate (SdkStartGate), or a test's fake.
protocol StartGate: AnyObject {
    /// SdkConnectStartGate.admitConnect: ADMITTED or BLOCKED at once, or
    /// WAITING while the sdk reads a stale balance, and then `onAnswer` once,
    /// with ADMITTED, BLOCKED or ENDED, on the sdk's thread.
    func admitConnect(_ gesture: String, onAnswer: @escaping (String) -> Void) -> String
    /// SdkConnectStartGate.cancelStartWait: the waiting gesture hears ENDED.
    func cancelStartWait()
    /// What the app reads: the contract status, the plan, a purchase being
    /// confirmed, and the last account balance read with its age.
    func tell(insufficientBalance: Bool, pro: Bool, confirmingPurchase: Bool, balance: WidgetBalanceSnapshot?, now: Date)
}

/// The network space's start gate.
final class SdkStartGate: StartGate {
    private let gate: SdkConnectStartGate

    init(_ gate: SdkConnectStartGate) {
        self.gate = gate
    }

    func admitConnect(_ gesture: String, onAnswer: @escaping (String) -> Void) -> String {
        gate.admitConnect(gesture, callback: StartGateAnswerCallback(onAnswer))
    }

    func cancelStartWait() {
        gate.cancelStartWait()
    }

    func tell(insufficientBalance: Bool, pro: Bool, confirmingPurchase: Bool, balance: WidgetBalanceSnapshot?, now: Date) {
        gate.setContractInsufficientBalance(insufficientBalance)
        gate.setAccountPro(pro)
        gate.setConfirmingPurchase(confirmingPurchase)
        if let balance {
            let readAgeMillis = Int64(max(0, now.timeIntervalSince(balance.updatedAt)) * 1000)
            gate.setAccountBalance(
                balance.balanceByteCount,
                openTransferByteCount: balance.openTransferByteCount,
                pro: balance.isPro,
                readAgeMillis: readAgeMillis
            )
        }
    }
}

private final class StartGateAnswerCallback: NSObject, SdkConnectAdmissionCallbackProtocol {
    private let onAnswer: (String) -> Void

    init(_ onAnswer: @escaping (String) -> Void) {
        self.onAnswer = onAnswer
    }

    func connectAdmissionAnswered(_ admission: String?) {
        onAnswer(admission ?? StartGateValues.ended)
    }
}

/// The sdk's answer to a gesture that waited, awaited once. The sdk answers a
/// waiting gesture exactly once; a second answer (a test's fake) is ignored.
/// Safe for concurrent use.
final class StartGateAnswer: @unchecked Sendable {
    private let stateLock = NSLock()
    private var answer: String?
    private var continuation: CheckedContinuation<String, Never>?

    func resume(_ answer: String) {
        let continuation: CheckedContinuation<String, Never>? = {
            stateLock.lock()
            defer { stateLock.unlock() }
            if self.answer != nil {
                return nil
            }
            self.answer = answer
            let continuation = self.continuation
            self.continuation = nil
            return continuation
        }()
        continuation?.resume(returning: answer)
    }

    func value() async -> String {
        await withCheckedContinuation { (continuation: CheckedContinuation<String, Never>) in
            let answered: String? = {
                stateLock.lock()
                defer { stateLock.unlock() }
                if let answer = self.answer {
                    return answer
                }
                self.continuation = continuation
                return nil
            }()
            if let answered {
                continuation.resume(returning: answered)
            }
        }
    }
}
