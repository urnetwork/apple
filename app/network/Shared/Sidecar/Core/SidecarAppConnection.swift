//
//  SidecarAppConnection.swift
//  URnetwork
//
//  The app's connection to the sidecar, whose core runs in the app on every
//  Apple device. The sdk's SidecarAppHost opens and closes it (DESIGN.md
//  18.4): this tells it what only the app knows, and reads where it stands.
//  The key is in the Keychain (SidecarKeychainStore), the key that approves in
//  the Secure Enclave (SidecarPresenceKeys), and the sealed state in the app's
//  own container. Never the bridge, which is the VPN component's, and never
//  the tunnel extension's memory.
//
//  A phone's pauses while the person is away for a moment, then closes, and a
//  push or the refresh task opens it for a moment (SidecarWakes). A
//  Mac's works for as long as the app runs, with a window or without. Each of
//  the two Mac builds has a container and Keychain items of its own, and so
//  does a ur the person installed: none of them sees another's.
//

import Network
#if os(iOS)
import UIKit
#else
import AppKit
#endif
// its objects may be called from any thread, which its headers don't say
@preconcurrency import URnetworkSdk

/// A network signed in on this device. A sign-in is one device client, since
/// each sign-in mints a new one.
struct SidecarAccount {
    /// as the sdk prints an Id
    let networkId: String
    let deviceClientId: String
    /// the app's device, which the sidecar is a child of
    let device: SdkDeviceRemote
}

@MainActor
final class SidecarAppConnection {
    typealias Account = SidecarAccount

    #if os(macOS)
    /// What the sdk's desktop class lets a Mac's sidecar use, which comes on
    /// top of what the app needs for the rest (SdkSetMemoryLimit).
    nonisolated static let memoryByteCount: Int64 = 128 * 1024 * 1024
    #endif

    /// The Sidecar a screen may open its view controller on. `id` is another
    /// for each one.
    struct Ready {
        let id: Int64
        let sidecar: SdkSidecar
        let account: Account
    }

    /// Each change of `state`, `ready` or `opened`.
    var onChange: () -> Void = {}

    private(set) var state = SidecarHostState.off

    /// Nil while no Sidecar is set up for this sign-in. It stays through a
    /// pause, so a screen draws what it had on the way back.
    private(set) var ready: Ready?

    /// The open Sidecar of this sign-in, whether or not it is in its network
    /// yet. The pages that bring it in open on it, and no other.
    private(set) var opened: Ready?
    /// whose tunnel forwards for the network, nil for nobody's
    private var forwarding: Ready?

    private(set) var help = SidecarHelp()
    /// the Storage page of a removed device can be opened on `opened`
    private(set) var signedOutStorage = false

    /// Nil until the gate first opens: with it closed the app is the shipped
    /// one, and has no folder and no key of a sidecar.
    private var host: SdkSidecarAppHost?
    private var listenerSub: SdkSubProtocol?

    private var account: Account?
    private var isGateOpen = false
    private var shell: SdkSidecarShellViewController?
    private var isForeground = false
    /// the device's own interfaces: a tunnel over none of them reaches nothing
    private let pathMonitor = NWPathMonitor(prohibitedInterfaceTypes: [.loopback, .other])
    private var use: SidecarUse?
    /// what the search of the open sidecar has to know of this device
    private lazy var search = SidecarSearchHost { [weak self] in self?.askForSearch(millis: $0) }
    /// how long iOS's window asks for a sidecar, 0 without one
    private var searchMillis: Int64 = 0

    /// The host reads the sign-in from the device, whose calls may wait on the
    /// tunnel, so it is told of one here, in order.
    private let queue = DispatchQueue(label: "network.ur.sidecar.app", qos: .userInitiated)
    /// the sign-ins the host has not taken yet: until then what it says is of
    /// the one before
    private var handoverCount = 0

    #if os(iOS)
    private var pauseTask = UIBackgroundTaskIdentifier.invalid
    /// How long iOS is asked to let the sidecar finish as the person leaves.
    /// The core ends a call on the device's own AI model 3 seconds after that,
    /// gives it 2 to stop, then frees the model's memory.
    private static let pauseSeconds: TimeInterval = 8
    /// A tuning lets the runs under way finish for up to 20 seconds. One that
    /// is cut is played again, and its calls are paid for twice.
    private static let tuningPauseSeconds: TimeInterval = 21

    /// A tuning ran in this app when a page last looked.
    var isTuning = false

    /// what sessions go on in after the person left, nil until the host opens
    private var workTime: SidecarWorkTime?

    private var sendTask = UIBackgroundTaskIdentifier.invalid

    /// nil until the host opens
    private var wakes: SidecarWakes?
    private let notices = SidecarNotices()
    private let firstUnlock = SidecarFirstUnlock()
    private let push = SidecarPushRegistration(
        register: { UIApplication.shared.registerForRemoteNotifications() },
        unregister: { UIApplication.shared.unregisterForRemoteNotifications() }
    )
    /// the sign-in that is being signed out, whose sidecar may be open a moment
    /// longer
    private var leavingClientId = ""
    #else
    /// holds off App Nap and automatic termination while a sidecar is open;
    /// the Mac still sleeps when idle
    private var activity: NSObjectProtocol?
    /// says that the Mac is short of memory
    private var memoryPressure: DispatchSourceMemoryPressure?
    #endif

    // MARK: what the app tells it

    /// The sign-in, nil signed out, and the sdk's shell, which says whether
    /// its sidecar may run.
    func setAccount(_ next: Account?, isGateOpen: Bool, shell nextShell: SdkSidecarShellViewController?) {
        // with something of an earlier run here also while the gate is closed:
        // a sign-out or the end of the account takes that too
        guard let host = host ?? (isGateOpen || next != nil && Self.hasState ? open() : nil) else {
            if isGateOpen {
                // no folder of the app's own to keep its state in
                publish(
                    .unavailable(code: SidecarAppName.unavailableOpenFailed), ready: nil,
                    help: SidecarHelp(reasonId: next == nil ? "" : SidecarAppName.unavailableOpenFailed)
                )
            }
            return
        }
        let isOther = next?.device !== account?.device
        account = next
        self.isGateOpen = isGateOpen
        if isOther {
            search.follow(nil)
            #if os(iOS)
            if next == nil {
                SidecarSearchSchedule()?.cancel()
            }
            #endif
            // nothing of the sign-in before is shown from here on
            handoverCount += 1
            publish(!isGateOpen ? .off : next == nil ? .notSignedIn : .starting, ready: nil, help: SidecarHelp())
        }
        let isOtherShell = nextShell != nil && nextShell !== shell
        if isOtherShell {
            shell = nextShell
        }
        let device = next?.device
        #if os(macOS)
        let networkId = next?.networkId
        #endif
        queue.async { [weak self] in
            if isOtherShell {
                host.setShell(nextShell)
            }
            if isOther {
                #if os(macOS)
                // the sidecar reads them as soon as it opens
                PickedFolders.shared.open(networkId: networkId)
                #endif
                host.setDevice(device)
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated {
                        self?.handedOver()
                    }
                }
            }
        }
    }

    /// The credential changed: the host reads it again. It hears the shell's
    /// changes itself.
    func signInChanged() {
        guard let host else { return }
        queue.async { host.signInChanged() }
    }

    /// Whether the app is in front. On a phone what is over it for a moment
    /// counts as leaving; a Mac's sidecar works on behind other windows.
    func setForeground(_ foreground: Bool) {
        guard isForeground != foreground else { return }
        isForeground = foreground
        guard let host else { return }
        #if os(iOS)
        if foreground {
            tellForeground(host)
            endSending()
            workTime?.returned()
            followPush()
        } else {
            if ready != nil {
                SidecarSearchSchedule()?.submit()
            }
            let isSending = host.leaveForeground()
            finishPausing()
            workTime?.left()
            if isSending {
                finishSending(host)
            }
        }
        #else
        // a Mac's works on, and what was refused is tried again each time the
        // person comes back
        host.setForeground(foreground)
        #endif
    }

    /// Asks once more for what was refused, or for the keychain.
    func retry() {
        Self.retryUnlocked(host)
    }

    /// Asks once more: the person's press says that the device is unlocked.
    static func retryUnlocked(_ host: SidecarRetrying?) {
        host?.setUserUnlocked(true)
        host?.retry()
    }

    /// Asks what a sign-out of this device takes. Nil where it has no sidecar
    /// and nothing of one.
    func openSignOut() -> SignOutController? {
        host?.openSignOutViewController().map(SignOutController.init)
    }

    // MARK: filling in other apps

    /// What an earlier run of the app left for the AutoFill extension goes, also
    /// where it ended between a sign-out and that.
    func nobodySignedIn() {
        guard account == nil, let host = host ?? (SidecarFillHost.hasLeft ? open() : nil) else { return }
        queue.async { host.nobodySignedIn() }
    }

    func openFillSettings() -> (() -> FillSettingsController?)? {
        guard let host else { return nil }
        return { host.openFillSettingsViewController().map(FillSettingsController.init) }
    }

    // MARK: a network that was deleted

    /// The server deleted `networkId`, as the person confirmed on this device,
    /// so what the device keeps of it goes too. `noted` runs once that is on
    /// file: from there it goes on by itself, at the app's next start too.
    /// Before the app signs out, since the sdk reads there whose it is.
    func eraseDeletedNetwork(_ networkId: String, noted: @escaping @MainActor () -> Void) {
        guard let host else {
            noted()
            return
        }
        queue.async {
            host.eraseDeletedNetwork(networkId, callback: nil)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    noted()
                }
            }
        }
    }

    /// Opens what asks for a network that was deleted elsewhere, or whose erase
    /// left something. Nil where this device has nothing of a sidecar.
    func openDeletedNetwork() -> (() -> DeletedNetworkController?)? {
        guard let host = host ?? (Self.hasState ? open() : nil) else { return nil }
        return { host.openDeletedNetworkViewController().map(DeletedNetworkController.init) }
    }

    // MARK: what earlier sign-ins left

    /// Opens what asks for it. Nil where this device has nothing of a sidecar.
    func openLeftData(of networkSpace: SdkNetworkSpace) -> (() -> LeftDataController?)? {
        guard let host = host ?? (Self.hasState ? open() : nil) else { return nil }
        return { host.openLeftDataViewController(networkSpace).map(LeftDataController.init) }
    }

    // MARK: joining a Team

    /// Opens what joins a Team as the person who is signed in to an api, with a
    /// Sidecar that runs or without: the host keeps the invitation in the
    /// Keychain until the Team's Sidecar here asked to be let in by it. An app
    /// without a host joins at the server alone.
    func openTeamJoin() -> (SdkApi) -> SdkSidecarTeamJoinViewController? {
        guard let host else { return { $0.openSidecarTeamJoinViewController() } }
        return { host.openTeamJoinViewController($0) }
    }

    // MARK: the host

    private func open() -> SdkSidecarAppHost? {
        guard let settings = SdkDefaultSidecarAppHostSettings(), let root = Self.stateRoot() else { return nil }
        settings.stateRoot = root.path
        #if os(iOS)
        settings.hostClass = SdkSidecarHostClassIos
        #else
        settings.hostClass = SdkSidecarHostClassDesktop
        // it works for as long as the app runs, with a window or without
        settings.keepRunning = true
        #endif
        guard let host = SdkNewSidecarAppHost(
            settings, SidecarKeychainStore(), SidecarPresenceKeys.signers()
        ) else { return nil }
        self.host = host
        host.setLocale(SidecarHost.languageTag)
        host.setConnect(SidecarConnectBrowser())
        host.setCloudKey(SidecarCloudKeys())
        if let shared = FillShared() {
            host.setFill(SidecarFillHost(shared: shared))
            // for the app's life. Where the system holds the app still, it
            // hears once it runs on
            FillShared.onSaved { [queue] in
                queue.async { host.fillChanged() }
            }
        }
        #if UR_PHONE_GO_APPS_OFF
        // an iPhone and iPad app without Go apps (the build setting
        // UR_PHONE_GO_APPS): the sdk shows nothing of them, and without an
        // engine none is built or run
        host.setGoAppsHidden(true)
        #else
        host.setGoAppEngine(SidecarGoAppEngineHost())
        #endif
        #if os(macOS)
        host.setPersonUnlock(SidecarPersonUnlock(
            chip: SidecarKeychainStore.bundleAccessGroup().map(SecureEnclavePresenceChip.init)
        ))
        #endif
        if let localEngine = SidecarLocalEngine.open() {
            host.setLocalInference(localEngine)
        }
        if let safetyCheck = SidecarSafetyCheck.open() {
            host.setSafetyClassifier(safetyCheck)
        }
        listenerSub = host.add(SidecarAppChanges { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.read()
                }
            }
        })
        // all for the app's life, as the host is. The core's waits stop while
        // the device sleeps, and a set clock moves what they wait for
        // (UI-HANDOFF 4.3)
        NotificationCenter.default.addObserver(
            forName: .NSSystemClockDidChange, object: nil, queue: nil
        ) { [queue] _ in
            queue.async { host.checkClock() }
        }
        #if os(iOS)
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
        ) { _ in
            host.lowMemory()
        }
        #else
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: nil
        ) { [queue] _ in
            queue.async { host.checkClock() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didMountNotification, object: nil, queue: nil
        ) { [queue] _ in
            queue.async { PickedFolders.shared.reopen() }
        }
        // an AI model that no agent uses holds gigabytes
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: queue)
        pressure.setEventHandler {
            host.lowMemory()
        }
        pressure.activate()
        memoryPressure = pressure
        #endif
        // the first path comes at once, then each change of it
        pathMonitor.pathUpdateHandler = { [weak self] path in
            host.setOffline(path.status == .unsatisfied)
            // mobile data, a hotspot or Low Data Mode: a storage that moves
            // waits for another one, unless the person says to use it
            let isMetered = path.isExpensive || path.isConstrained
            host.setMetered(isMetered)
            // without a connection there is nothing to fetch either way
            let isUnmetered = !isMetered && path.status == .satisfied
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.search.setMetered(!isUnmetered)
                }
            }
        }
        pathMonitor.start(queue: queue)
        use = SidecarUse { host.used() }
        #if os(iOS)
        host.setGivenFolder(GivenFolderFiles())
        workTime = SidecarWorkTime(host: host) { [weak self] in self?.finishPausing() }
        wakes = SidecarWakes(core: SidecarAppHostWakes(host), shade: notices)
        tellForeground(host)
        if 0 < searchMillis {
            // iOS started the app for it
            askForSearch(millis: searchMillis)
        }
        #else
        // an app that runs means that the person signed in to the Mac
        host.setUserUnlocked(true)
        // URnetwork's extension in a web browser finds the app by a file in the
        // browser's folder, and reaches this process through the app group's
        queue.async {
            guard let folder = MacNativeHost.folder else { return }
            _ = host.serveBrowsers(folder.path)
            MacBrowserManifests.shared.write()
        }
        host.setForeground(isForeground)
        #endif
        return host
    }

    #if os(iOS)
    private func tellForeground(_ host: SdkSidecarAppHost) {
        if isForeground {
            // an app in front means the phone was unlocked since it started
            host.setUserUnlocked(true)
            firstUnlock.note()
        }
        host.setForeground(isForeground)
        if isForeground {
            // the open app shows what waits, and no wake shows more of it
            notices.withdraw()
            queue.async { host.checkClock() }
            // the system's question for them counts as leaving, so its answer
            // is read too
            noticesAllowedChanged()
        }
    }

    /// Without notifications nothing wakes the closed app.
    func noticesAllowedChanged() {
        guard let host else { return }
        Task { [notices] in
            SidecarAppHostWakes.tell(host, mayNotify: await notices.mayNotify())
        }
    }

    /// Opens what the closed app tells of. Nil where no sidecar was ever here.
    func openNoticeSettings() -> (() -> NoticeSettingsController?)? {
        guard let host else { return nil }
        return { host.openNoticeSettingsViewController().map(NoticeSettingsController.init) }
    }

    // MARK: a push, and the phone's own look

    /// A push or the refresh task woke the app, which may be closed otherwise.
    /// `ended` runs once, and then iOS may hold the app still again.
    func wake(classId: String, version: String, ended: @escaping @MainActor (SidecarWakeOutcome) -> Void) {
        // where nothing of a sidecar is kept, a push opens none
        guard let host = host ?? (Self.hasState ? open() : nil), let wakes else {
            ended(.unread)
            return
        }
        if firstUnlock.isPast {
            host.setUserUnlocked(true)
        }
        let time = SidecarWakeTime()
        time.begin()
        time.stop = wakes.wake(
            classId: classId, version: version,
            budgetMillis: Self.budgetMillis(
                SdkSidecarAppWindowWake, remaining: UIApplication.shared.backgroundTimeRemaining
            )
        ) { outcome in
            time.end()
            ended(outcome)
        }
    }

    /// How long the host works in a window of `kindId`, an
    /// SdkSidecarAppWindow*. `remaining` is without end while iOS still counts
    /// the app as in front, which the sdk hears as a system that doesn't say.
    nonisolated static func budgetMillis(_ kindId: String, remaining: TimeInterval) -> Int64 {
        let day: TimeInterval = 24 * 60 * 60
        return SdkSidecarAppWindowBudgetMillis(kindId, remaining < day ? Int64(remaining * 1000) : -1)
    }

    /// iOS's answer to `registerForRemoteNotifications`.
    func setPushToken(_ token: Data) { push.take(token) }

    /// The server is told the token by a sidecar that is open in front: a
    /// closed app has none to change, and a wake sends nothing.
    private func followPush() {
        guard isForeground, leavingClientId.isEmpty || ready?.account.deviceClientId != leavingClientId else { return }
        let sidecar = ready?.sidecar
        push.follow(ready?.id) { token, answer in
            sidecar?.setPushToken(SidecarPushRegistration.platform, token: token, callback: SidecarPushTokenPosted(answer))
        }
    }

    /// The person signs out, or their account was deleted: before the
    /// account's data goes, so that no push for them reaches this phone, also
    /// where there is no network to tell the server.
    func signOutStarted() {
        leavingClientId = account?.deviceClientId ?? ""
        push.leave()
        wakes?.leave()
        // an earlier run of the app may have shown them
        notices.withdraw()
        SidecarLookTime().forget()
    }

    /// iOS holds the app still some seconds after it leaves the screen. This
    /// asks for the time to stop what the sidecar was doing.
    private func finishPausing() {
        endPauseTask()
        pauseTask = UIApplication.shared.beginBackgroundTask(withName: "sidecar pause") { [weak self] in
            self?.endPauseTask()
        }
        let task = pauseTask
        DispatchQueue.main.asyncAfter(deadline: .now() + (isTuning ? Self.tuningPauseSeconds : Self.pauseSeconds)) { [weak self] in
            MainActor.assumeIsolated {
                // another pause has a task of its own
                if self?.pauseTask == task {
                    self?.endPauseTask()
                }
            }
        }
    }

    private func endPauseTask() {
        guard pauseTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(pauseTask)
        pauseTask = .invalid
    }

    /// A mail to an address outside URnetwork is proven and sent by this
    /// phone, and one that is cut starts over the next time the app is open.
    /// So iOS is asked for the time to finish it, and the sidecar works on for
    /// that long. The host, which knows that the app left the screen, ends that
    /// itself.
    private func finishSending(_ host: SdkSidecarAppHost) {
        endSending()
        let budgetMillis = Self.budgetMillis(
            SdkSidecarAppWindowSend, remaining: UIApplication.shared.backgroundTimeRemaining
        )
        guard 0 < budgetMillis else { return }
        sendTask = UIApplication.shared.beginBackgroundTask(withName: "sidecar mail") { [weak self] in
            self?.endSending()
        }
        // iOS gives none
        guard sendTask != .invalid else { return }
        host.setWindow(SdkSidecarAppWindowSend, budgetMillis: budgetMillis)
    }

    private func endSending() {
        guard sendTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(sendTask)
        sendTask = .invalid
    }
    #else
    var quitCost: QuitCost {
        QuitCost(losesEnclave: host?.quitLosesEnclave() ?? false, stopsMail: host?.quitStopsMail() ?? false)
    }

    /// The app quits: the sidecar closes and keeps its state. What it was
    /// doing goes on at the next start.
    func close(_ closed: @escaping () -> Void) {
        listenerSub?.close()
        listenerSub = nil
        pathMonitor.cancel()
        search.follow(nil)
        memoryPressure?.cancel()
        holdAwake(false)
        guard let host else {
            closed()
            return
        }
        host.close(with: SidecarAppClosed(closed))
    }

    private func holdAwake(_ isHeld: Bool) {
        if isHeld, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Mail and agents on this Mac"
            )
        } else if !isHeld, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }
    #endif

    // MARK: the search's time in the background

    /// `millis` is 0 once the window has ended.
    private func askForSearch(millis: Int64) {
        searchMillis = millis
        guard let host else { return }
        if 0 < millis {
            // it was asked for only once the device's files could be read
            host.setUserUnlocked(true)
        }
        host.setWindow(SdkSidecarAppWindowSearch, budgetMillis: millis)
    }

    #if os(iOS)
    /// iOS gives the app some minutes. `ended` runs once it may sleep again.
    func runSearchWindow(_ ended: @escaping @MainActor () -> Void) {
        // nil too while the device waits for its first unlock
        guard let schedule = SidecarSearchSchedule(), schedule.next != nil else {
            ended()
            return
        }
        search.runWindow { [weak self] _ in
            if let self, account != nil, isGateOpen {
                schedule.setNext(Date().addingTimeInterval(SidecarSearchWindow.Settings.default().intervalSeconds))
                schedule.submit()
            } else {
                schedule.cancel()
            }
            if let self, !isForeground {
                // its sidecar closes now, which takes a moment
                finishPausing()
            }
            ended()
        }
    }

    func stopSearchWindow() {
        search.stopWindow()
    }
    #endif

    /// Where every network's sealed state is: the app's own container, where
    /// neither the extension nor a backup reaches it. It opens only with the
    /// key in this device's Keychain.
    private static func stateRoot() -> URL? {
        do {
            var root = try stateFolder(create: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try root.setResourceValues(values)
            return root
        } catch {
            return nil
        }
    }

    /// An earlier run of the app left something of a sidecar here.
    private static var hasState: Bool {
        guard let root = try? stateFolder(create: false) else { return false }
        return (try? FileManager.default.contentsOfDirectory(atPath: root.path))?.isEmpty == false
    }

    /// `create` makes the folder it stands in.
    private static func stateFolder(create: Bool) throws -> URL {
        try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: create)
            .appendingPathComponent("Sidecar", isDirectory: true)
    }

    // MARK: where it stands

    private func handedOver() {
        handoverCount -= 1
        read()
    }

    private func read() {
        guard let snapshot = host?.getSnapshot() else { return }
        #if os(iOS)
        if !snapshot.sendingMail, sendTask != .invalid {
            // the sidecar pauses now, which takes a moment too
            finishPausing()
            endSending()
        }
        workTime?.follow()
        #endif
        guard handoverCount == 0 else {
            // the one that is open is the sign-in's before
            search.follow(nil)
            return
        }
        let reading = SidecarAppReading(
            state: snapshot.stateId,
            reason: snapshot.reasonId,
            message: snapshot.message,
            canRetry: snapshot.canRetry,
            signInActId: snapshot.signInActId,
            runs: snapshot.runs,
            shows: snapshot.shows,
            forgets: snapshot.forgets,
            sessionId: snapshot.sessionId,
            signedOutStorage: snapshot.signedOutStorage
        )
        var next: Ready?
        if let account, reading.isOpen, let sidecar = host?.getSidecar(reading.sessionId) {
            next = Ready(id: reading.sessionId, sidecar: sidecar, account: account)
        }
        publish(
            reading.hostState, ready: reading.isShown(heldId: ready?.id) ? next : nil, opened: next,
            help: SidecarHelp(reasonId: snapshot.helpReasonId, isOffline: snapshot.offline),
            signedOutStorage: reading.signedOutStorage
        )
        if let next {
            search.follow(SidecarSearchSource(id: next.id, sidecar: next.sidecar))
        } else if account != nil, let sidecar = host?.getSidecar(snapshot.searchSessionId) {
            search.follow(SidecarSearchSource(id: snapshot.searchSessionId, sidecar: sidecar))
        } else {
            search.follow(nil)
        }
    }

    private func publish(
        _ nextState: SidecarHostState, ready nextReady: Ready?, opened nextOpened: Ready? = nil, help nextHelp: SidecarHelp,
        signedOutStorage nextSignedOutStorage: Bool = false
    ) {
        guard nextState != state || nextHelp != help || !Self.isSame(nextReady, ready) || !Self.isSame(nextOpened, opened)
            || nextSignedOutStorage != signedOutStorage
        else { return }
        followForwarding(nextOpened ?? nextReady)
        state = nextState
        ready = nextReady
        opened = nextOpened
        help = nextHelp
        signedOutStorage = nextSignedOutStorage
        #if os(macOS)
        holdAwake(state != .off && state != .notSignedIn)
        #else
        wakes?.follow(nextState, networkId: account?.networkId ?? "", clientId: account?.deviceClientId ?? "")
        followPush()
        #endif
        onChange()
    }

    /// The sidecar sets the tunnel's forwarding up through the app's device,
    /// and renews it by itself: it has the device as soon as both are there,
    /// and none once either has gone.
    private func followForwarding(_ next: Ready?) {
        guard !Self.isSame(next, forwarding) else { return }
        let last = forwarding
        forwarding = next
        queue.async {
            if let last, last.id != next?.id {
                last.sidecar.setForwardingDevice(nil)
            }
            if let next {
                next.sidecar.setForwardingDevice(next.account.device)
            }
        }
    }

    private static func isSame(_ one: Ready?, _ other: Ready?) -> Bool {
        one?.id == other?.id && one?.account.device === other?.account.device
    }
}

#if os(macOS)
/// The host's answer that everything has closed, on an sdk thread.
private final class SidecarAppClosed: NSObject, SdkSidecarResultCallbackProtocol {
    private let closed: () -> Void

    init(_ closed: @escaping () -> Void) {
        self.closed = closed
    }

    func result(_ result: SdkSidecarResult?, err: (any Error)?) {
        closed()
    }
}
#endif

/// The host's listener, on an sdk thread.
private final class SidecarAppChanges: NSObject, SdkSidecarAppHostListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func hostChanged() {
        changed()
    }
}

/// The app's host of the sidecar, as the person's "Retry" reaches it.
protocol SidecarRetrying: AnyObject {
    func setUserUnlocked(_ unlocked: Bool)
    func retry()
}
extension SdkSidecarAppHost: SidecarRetrying {}
