//
//  Reengagement.swift
//  URnetwork
//
//  In-app re-engagement (the sdk's ReengageInApp): a local reminder after 14
//  and 30 days without a connection, the welcome-back sheet on the first
//  start after 30 quiet days, the one-time offer of Connect On Demand after a
//  successful connection, and the one-time product-updates prompt after the
//  first good week for a network with no email to send product updates to.
//  Every rule is the sdk's. The app tells it the moments it asks for (a
//  connection, its end, a start or return to the front, the Settings switch,
//  every plan response) and carries out what it answers: the pending
//  reminders (LocalNotificationScheduler) and the prompts
//  (ReengagementPrompts), in the app's words.
//
//  One sdk object per signed-in network space, bound beside the session's
//  ClientEventQueue (ClientEvents), which takes its events. Its state is a
//  file in the app group's re-engagement directory
//  (DiagnosticsLogContract.reengageDirectoryURL), which the packet tunnel
//  opens too (TunnelReengageRecorder): Connect On Demand keeps the tunnel up
//  with the app closed, and the connections only the tunnel sees count as
//  well. Without the group the state is the space's own. A sign-out clears
//  the state and withdraws the reminders (signedOut). Nothing here turns
//  anything on without the user's tap, and nothing disconnects. Main actor
//  only.
//

import Combine
import Foundation
import UserNotifications
import URnetworkSdk

/// The welcome-back sheet to show (the sdk's ReengageWelcomeBack).
struct WelcomeBack: Identifiable, Equatable {
    let id = UUID()
    // the changes since the last connection (SdkReengageHighlight*), in the
    // order to show
    let highlights: [String]

    init(_ welcomeBack: SdkReengageWelcomeBack) {
        var highlights: [String] = []
        if let list = welcomeBack.highlights {
            for i in 0..<list.len() {
                highlights.append(list.get(i))
            }
        }
        self.highlights = highlights
    }
}

@MainActor
final class Reengagement: ObservableObject {

    static let shared = Reengagement()

    /// The Settings switch as the sdk keeps it: on until the user turns it off.
    @Published private(set) var remindersEnabled = true
    /// The welcome-back sheet, until the main screen takes it (takeWelcomeBack).
    @Published private(set) var pendingWelcomeBack: WelcomeBack?
    /// The auto-connect offer, until the main screen takes it (takeAutoConnectOffer).
    @Published private(set) var pendingAutoConnectOffer = false
    /// The product-updates prompt, until the main screen takes it
    /// (takeProductUpdatesPrompt).
    @Published private(set) var pendingProductUpdatesPrompt = false

    private var reengage: SdkReengageInApp?
    private weak var boundNetworkSpace: SdkNetworkSpace?
    private weak var boundEventQueue: SdkClientEventQueue?

    private weak var connectViewModel: ConnectViewModel?
    private weak var deviceManager: DeviceManager?
    private var cancellables = Set<AnyCancellable>()

    // the connection as last told to the sdk; nil until the first known
    // state after binding
    private var handledConnected: Bool?
    // a start or return to the front waits for the connection to be known:
    // a connection is recorded before the reminders and the sheet are asked
    private var startPending = false
    // the main screen is in front (ReengagementPrompts): a start asks for
    // the welcome-back sheet then
    private var mainScreenPresented = false
    // the sdk calls, in the order they were made (enqueue)
    private var queueTail: Task<Void, Never>?
    // reminder taps that came before a session was bound: a cold launch from
    // the notification
    private var pendingReminderOpens: [(day: Int, highlight: String)] = []
    // the welcome-back sheet is up: the product-updates prompt is not asked
    // over it
    private var welcomeBackShowing = false
    // the preferences read the product-updates prompt waits for is on its way
    private var productUpdatesPromptReading = false

    /**
     * Once, at launch: the connection the sdk hears about, and the device
     * manager whose vpn manager the auto-connect offer reads and turns on.
     * The connection is read on the main queue after each change, so the
     * status and the tunnel a single update sets are read together.
     */
    func follow(connectViewModel: ConnectViewModel, deviceManager: DeviceManager) {
        self.connectViewModel = connectViewModel
        self.deviceManager = deviceManager
        cancellables = []
        Publishers.Merge3(
            connectViewModel.$connectionStatus.map { _ in () },
            connectViewModel.$connectionStatusFromLocation.map { _ in () },
            connectViewModel.$tunnelConnected.map { _ in () }
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in
            self?.connectionChanged()
        }
        .store(in: &cancellables)
    }

    /// Binds the session's network space and its event queue; a space or
    /// queue that changed is bound anew, the same pair is a no-op. Asks for
    /// the reminders once the connection is known.
    func start(networkSpace: SdkNetworkSpace, eventQueue: SdkClientEventQueue?) {
        if reengage != nil, boundNetworkSpace === networkSpace, boundEventQueue === eventQueue {
            return
        }
        // the state the tunnel shares, else the space's own
        let opened: SdkReengageInApp?
        if let directory = DiagnosticsLogContract.reengageDirectoryURL {
            opened = SdkNewReengageInAppInDir(directory.path, ClientEvents.platform, eventQueue)
        } else {
            opened = SdkNewReengageInApp(networkSpace, ClientEvents.platform, eventQueue)
        }
        guard let reengage = opened else {
            stop()
            return
        }
        self.reengage = reengage
        boundNetworkSpace = networkSpace
        boundEventQueue = eventQueue
        pendingWelcomeBack = nil
        pendingAutoConnectOffer = false
        pendingProductUpdatesPrompt = false
        handledConnected = nil

        reengage.setDeviceRegion(Locale.current.region?.identifier ?? "")
        remindersEnabled = reengage.getRemindersEnabled()
        for opened in pendingReminderOpens {
            reengage.recordReminderOpened(opened.day, highlight: opened.highlight)
        }
        pendingReminderOpens = []

        startPending = true
        if let connected = currentConnected {
            runStart(connected: connected)
        }
    }

    /// The session's device or event queue went away: nothing more reaches
    /// its sdk object. The state and the reminders stay; a sign-out clears
    /// them (signedOut).
    func stop() {
        guard reengage != nil else {
            return
        }
        reengage = nil
        boundNetworkSpace = nil
        boundEventQueue = nil
        handledConnected = nil
        startPending = false
        pendingWelcomeBack = nil
        pendingAutoConnectOffer = false
        pendingProductUpdatesPrompt = false
        remindersEnabled = true
    }

    /**
     * A sign-out began (DeviceManager.logoutStarted, which every sign-out
     * with a device runs): the state is cleared, since the sign-out clears
     * only the space's own directory, and the reminders are withdrawn. The
     * app's Sign out has stopped the session by now, so an unbound state is
     * opened for the clear. The tunnel clears it again when the logout
     * reaches it, after anything it recorded meanwhile.
     */
    func signedOut() {
        if let reengage {
            reengage.reset()
        } else if let directory = DiagnosticsLogContract.reengageDirectoryURL {
            SdkNewReengageInAppInDir(directory.path, ClientEvents.platform, nil)?.reset()
        }
        stop()
        pendingReminderOpens = []
        LocalNotificationScheduler.withdraw(keys: SdkReengageReminderKeys())
    }

    /// The main screen came to the front (a start, or a return to the
    /// foreground) or left it.
    func setMainScreenPresented(_ presented: Bool) {
        mainScreenPresented = presented
        guard presented, reengage != nil else {
            return
        }
        startPending = true
        if let connected = currentConnected {
            runStart(connected: connected)
        }
    }

    /// Every plan response the app reads: the reminder test's arm and the
    /// dated "what changed" items.
    func setPlan(_ result: SdkSubscriptionBalanceResult) {
        reengage?.setPlan(result)
    }

    /// The Settings switch; the reminders are planned again at once.
    func setRemindersEnabled(_ enabled: Bool) {
        guard let reengage else {
            return
        }
        reengage.setRemindersEnabled(enabled)
        remindersEnabled = reengage.getRemindersEnabled()
        enqueue { reengage, notificationsPermitted, utcOffsetSeconds in
            LocalNotificationScheduler.apply(
                reengage.getReminderPlan(notificationsPermitted, utcOffsetSeconds: utcOffsetSeconds),
                content: ReengageReminderNotice.content
            )
        }
    }

    /// A reminder was tapped (AppNotificationDelegate). Held until a session
    /// is bound when none is yet.
    func reminderOpened(day: Int, highlight: String) {
        if let reengage {
            reengage.recordReminderOpened(day, highlight: highlight)
        } else {
            pendingReminderOpens.append((day: day, highlight: highlight))
        }
    }

    // MARK: the welcome-back sheet

    /// The waiting sheet, taken once by the main screen as it shows it.
    func takeWelcomeBack() -> WelcomeBack? {
        let welcomeBack = pendingWelcomeBack
        pendingWelcomeBack = nil
        return welcomeBack
    }

    func welcomeBackShown() {
        welcomeBackShowing = true
        reengage?.welcomeBackShown()
    }

    /// The sheet closed, with its Connect tap or without a connection. The
    /// caller connects after a Connect tap.
    func welcomeBackClosed(connect: Bool) {
        welcomeBackShowing = false
        if connect {
            reengage?.welcomeBackConnect()
        } else {
            reengage?.welcomeBackDismissed()
        }
    }

    /// A "why did you stop" answer (SdkReengageReason*); false when the sdk
    /// did not take it.
    func submitStopReason(_ reason: String) -> Bool {
        reengage?.submitStopReason(reason) ?? false
    }

    // MARK: the auto-connect offer

    /// The waiting offer, taken once by the main screen as it shows it: the
    /// sdk records it shown and does not offer it again.
    func takeAutoConnectOffer() -> Bool {
        guard pendingAutoConnectOffer, let reengage else {
            return false
        }
        pendingAutoConnectOffer = false
        reengage.autoConnectOfferShown(SdkReengageAutoConnectOnDemand)
        return true
    }

    /// The offer's Turn on: Connect On Demand on the running tunnel's profile
    /// (VPNManager.turnOnConnectOnDemand).
    func autoConnectOfferAccepted() {
        reengage?.autoConnectOfferAccepted(SdkReengageAutoConnectOnDemand)
        deviceManager?.vpnManager?.turnOnConnectOnDemand()
    }

    func autoConnectOfferDismissed() {
        reengage?.autoConnectOfferDismissed(SdkReengageAutoConnectOnDemand)
    }

    // MARK: the product-updates prompt

    /// The waiting prompt, taken once by the main screen as it shows it: the
    /// sdk records it shown, and it never shows again.
    func takeProductUpdatesPrompt() -> Bool {
        guard pendingProductUpdatesPrompt, let reengage else {
            return false
        }
        pendingProductUpdatesPrompt = false
        reengage.productUpdatesPromptShown()
        return true
    }

    /// The prompt closed, with its Open Settings tap or without it. The
    /// caller opens Settings at the product-updates row after the tap.
    func productUpdatesPromptClosed(openSettings: Bool) {
        if openSettings {
            reengage?.productUpdatesPromptOpened()
        } else {
            reengage?.productUpdatesPromptDismissed()
        }
    }

    /**
     * A start or return to the front that shows no welcome-back sheet asks
     * for the product-updates prompt. The sdk says from this device alone
     * whether it may be due, and only then are the preferences read, through
     * Settings' read: the prompt is for a network with no email login and no
     * address on file (ProductUpdatesView.PromptEligible), and the sdk
     * settles it for good when the network is not. A failed read does
     * nothing, and a later start asks again.
     */
    private func askProductUpdatesPrompt(_ reengage: SdkReengageInApp) {
        guard !welcomeBackShowing, !pendingProductUpdatesPrompt, !productUpdatesPromptReading,
              reengage.productUpdatesPromptDue(),
              let api = boundNetworkSpace?.getApi() else {
            return
        }
        productUpdatesPromptReading = true
        Task { @MainActor [weak self] in
            let preferences = try? await AccountPreferencesViewModel.fetchPreferences(api: api)
            guard let self else {
                return
            }
            self.productUpdatesPromptReading = false
            // the session ended, the main screen left or the welcome-back
            // sheet came meanwhile: a later start asks again
            guard let preferences, let view = SdkNewProductUpdatesView(preferences),
                  self.reengage === reengage, self.mainScreenPresented,
                  self.pendingWelcomeBack == nil, !self.welcomeBackShowing else {
                return
            }
            if reengage.shouldShowProductUpdatesPrompt(view.promptEligible) {
                self.pendingProductUpdatesPrompt = true
            }
        }
    }

    // MARK: the connection

    /**
     * Connected as the connect screen and the macOS menu bar read it: the
     * sdk's CONNECTED, or a location set from the device alone (the window
     * hidden, ConnectViewModel.connectionStatusFromLocation) with the tunnel
     * up. Nil while it is not known: no device or no status yet, and a
     * connection still on its way (connecting, or a location set with the
     * tunnel not up or not read yet), which a start waits out and which is
     * no stop of the connection before it.
     */
    static func connected(_ status: ConnectionStatus?, fromLocation: Bool, tunnelConnected: Bool) -> Bool? {
        switch status {
        case .none, .connecting:
            return nil
        case .connected:
            return true
        case .destinationSet:
            return fromLocation && tunnelConnected ? true : nil
        case .disconnected, .connectFailed:
            return false
        }
    }

    private var currentConnected: Bool? {
        guard let connectViewModel else {
            return nil
        }
        return Self.connected(
            connectViewModel.connectionStatus,
            fromLocation: connectViewModel.connectionStatusFromLocation,
            tunnelConnected: connectViewModel.tunnelConnected
        )
    }

    private func connectionChanged() {
        guard reengage != nil, let connected = currentConnected else {
            return
        }
        if startPending {
            runStart(connected: connected)
        } else if let handledConnected, handledConnected != connected {
            transition(connected: connected)
        }
    }

    /// A start or return to the front with the connection known: the
    /// reminders from now (a connection recorded first, and so is the end of
    /// one last seen up), then, with the main screen in front, the
    /// welcome-back sheet, or else the product-updates prompt.
    private func runStart(connected: Bool) {
        let record = connected || handledConnected == true
        startPending = false
        handledConnected = connected
        if connected {
            pendingWelcomeBack = nil
        } else {
            pendingAutoConnectOffer = false
        }
        enqueue { [weak self] reengage, notificationsPermitted, utcOffsetSeconds in
            let plan = record
                ? reengage.recordConnected(notificationsPermitted, utcOffsetSeconds: utcOffsetSeconds)
                : reengage.getReminderPlan(notificationsPermitted, utcOffsetSeconds: utcOffsetSeconds)
            LocalNotificationScheduler.apply(plan, content: ReengageReminderNotice.content)
            guard let self, self.mainScreenPresented, self.pendingWelcomeBack == nil else {
                return
            }
            if let welcomeBack = reengage.getWelcomeBack() {
                self.pendingWelcomeBack = WelcomeBack(welcomeBack)
            } else {
                // the welcome-back sheet goes first: a start that shows it
                // does not ask for the prompt
                self.askProductUpdatesPrompt(reengage)
            }
        }
    }

    /// The tunnel connected or stopped: the quiet stretch starts again from
    /// now, and right after a connection the sdk may offer auto-connect.
    private func transition(connected: Bool) {
        handledConnected = connected
        if connected {
            // a connection answers the sheet that has not shown yet
            pendingWelcomeBack = nil
        } else {
            // the offer is for right after a connection
            pendingAutoConnectOffer = false
        }
        enqueue { [weak self] reengage, notificationsPermitted, utcOffsetSeconds in
            LocalNotificationScheduler.apply(
                reengage.recordConnected(notificationsPermitted, utcOffsetSeconds: utcOffsetSeconds),
                content: ReengageReminderNotice.content
            )
            guard connected, let self, self.handledConnected == true else {
                return
            }
            // Connect On Demand wherever the app keeps a vpn profile. Every
            // start applies it while the tunnel should run, so it is usually
            // on already, which settles the offer without showing it
            let vpnManager = self.deviceManager?.vpnManager
            if reengage.shouldOfferAutoConnect(
                vpnManager != nil,
                alreadyOn: vpnManager?.connectOnDemandIsOn ?? false
            ) {
                self.pendingAutoConnectOffer = true
            }
        }
    }

    /**
     * Runs `call` on the bound sdk object with the notification permission
     * (read, never asked) and the device's offset from UTC, after the calls
     * made before it, so plans apply in the order the moments happened. A
     * call made for a session that has since ended is dropped.
     */
    private func enqueue(_ call: @escaping @MainActor (SdkReengageInApp, Bool, Int) -> Void) {
        guard let reengage else {
            return
        }
        let previous = queueTail
        queueTail = Task { @MainActor [weak self] in
            _ = await previous?.value
            let notificationsPermitted = await LocalNotificationScheduler.notificationsPermitted()
            guard let self, self.reengage === reengage else {
                return
            }
            call(reengage, notificationsPermitted, TimeZone.current.secondsFromGMT())
        }
    }
}

/// The reminder's words: the change the sdk names, or the neutral line.
/// Fixed when the reminder is scheduled; no app code runs when it is
/// delivered.
enum ReengageReminderNotice {

    static var platformName: String {
        #if os(macOS)
        return "macOS"
        #else
        return "iOS"
        #endif
    }

    static func body(highlight: String) -> String {
        switch highlight {
        case SdkReengageHighlightConnectionFixes:
            return String(localized: "Connections on \(platformName) got more reliable since you last connected.")
        case SdkReengageHighlightConnectionRegion:
            return String(localized: "Trouble connecting before? Try the new Connection region setting in Custom DNS.")
        case SdkReengageHighlightPostQuantum:
            return String(localized: "Post Quantum Encryption is on by default. Find it under Advanced in the connection options on the Connect screen.")
        default:
            return String(localized: "URnetwork is ready when you need it. One tap connects you.")
        }
    }

    /// A reminder's notification; nil for another family's.
    static func content(_ notification: SdkLocalNotification) -> UNMutableNotificationContent? {
        guard notification.kind == SdkLocalNotificationKindReengageReminder else {
            return nil
        }
        let content = UNMutableNotificationContent()
        content.body = body(highlight: notification.highlight)
        // it waits in Notification Center: no sound, and the screen stays dark
        content.interruptionLevel = .passive
        return content
    }
}
