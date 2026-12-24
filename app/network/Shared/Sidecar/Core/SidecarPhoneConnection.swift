//
//  SidecarPhoneConnection.swift
//  URnetwork
//
//  An iPhone's or iPad's connection to the sidecar, whose core runs in the
//  app. The sdk's SidecarAppHost opens it, pauses it while the person is away
//  for a moment, and closes it (DESIGN.md 18.4): this tells it what only the
//  app knows, and reads where it stands. The key is in the Keychain
//  (SidecarKeychainStore) and the sealed state in the app's own container.
//  Never the bridge, which is the VPN component's, and never the tunnel
//  extension's memory. A Mac runs none in the app (SidecarDaemonConnection).
//

#if os(iOS)
import Network
import UIKit
// its objects may be called from any thread, which its headers don't say
@preconcurrency import URnetworkSdk

@MainActor
final class SidecarPhoneConnection {
    typealias Account = SidecarAccount<SdkDeviceRemote>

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

    private(set) var help = SidecarHelp()

    /// Nil until the gate first opens: with it closed the app is the shipped
    /// one, and has no folder and no key of a sidecar.
    private var host: SdkSidecarAppHost?
    private var listenerSub: SdkSubProtocol?

    private var account: Account?
    private var shell: SdkSidecarShellViewController?
    private var isForeground = false
    /// the phone's own interfaces: a tunnel over none of them reaches nothing
    private let pathMonitor = NWPathMonitor(prohibitedInterfaceTypes: [.loopback, .other])
    private var use: SidecarUse?

    /// The host reads the sign-in from the device, whose calls may wait on the
    /// tunnel, so it is told of one here, in order.
    private let queue = DispatchQueue(label: "network.ur.sidecar.phone", qos: .userInitiated)
    /// the sign-ins the host has not taken yet: until then what it says is of
    /// the one before
    private var handoverCount = 0

    private var pauseTask = UIBackgroundTaskIdentifier.invalid
    /// how long iOS is asked to let the sidecar finish as the person leaves
    private static let pauseSeconds: TimeInterval = 5
    /// A tuning lets the runs under way finish for up to 20 seconds. One that
    /// is cut is played again, and its calls are paid for twice.
    private static let tuningPauseSeconds: TimeInterval = 21

    /// A tuning ran in this app when a page last looked.
    var isTuning = false

    // MARK: what the app tells it

    /// The sign-in, nil signed out, and the sdk's shell, which says whether
    /// its sidecar may run.
    func setAccount(_ next: Account?, isGateOpen: Bool, shell nextShell: SdkSidecarShellViewController?) {
        guard let host = host ?? (isGateOpen ? open() : nil) else {
            if isGateOpen {
                // no folder of the app's own to keep its state in
                publish(
                    .unavailable(code: SidecarPhoneName.unavailableOpenFailed), ready: nil,
                    help: SidecarHelp(reasonId: next == nil ? "" : SidecarPhoneName.unavailableOpenFailed)
                )
            }
            return
        }
        let isOther = next?.device !== account?.device
        account = next
        if isOther {
            // nothing of the sign-in before is shown from here on
            handoverCount += 1
            publish(!isGateOpen ? .off : next == nil ? .notSignedIn : .starting, ready: nil, help: SidecarHelp())
        }
        let isOtherShell = nextShell != nil && nextShell !== shell
        if isOtherShell {
            shell = nextShell
        }
        let device = next?.device
        queue.async { [weak self] in
            if isOtherShell {
                host.setShell(nextShell)
            }
            if isOther {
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

    /// Whether the app is in front. What is over it for a moment counts as
    /// leaving.
    func setForeground(_ foreground: Bool) {
        guard isForeground != foreground else { return }
        isForeground = foreground
        guard let host else { return }
        tellForeground(host)
        if !foreground {
            finishPausing()
        }
    }

    /// Asks once more for what was refused, or for the keychain.
    func retry() {
        // the person's press says that the phone is unlocked
        host?.setUserUnlocked(true)
        host?.retry()
    }

    /// Asks what a sign-out of this phone takes. Nil where the app never had a
    /// sidecar since it started.
    func openSignOut() -> SignOutController? {
        host?.openSignOutViewController().map(SignOutController.init)
    }

    // MARK: the host

    private func open() -> SdkSidecarAppHost? {
        guard let settings = SdkDefaultSidecarAppHostSettings(), let root = Self.stateRoot() else { return nil }
        settings.stateRoot = root.path
        settings.hostClass = SdkSidecarHostClassIos
        // no presence signer: another device approves (DESIGN.md 16.6)
        guard let host = SdkNewSidecarAppHost(settings, SidecarKeychainStore(), nil) else { return nil }
        self.host = host
        host.setLocale(SidecarHost.languageTag)
        host.setConnect(SidecarConnectBrowser())
        host.setCloudKey(SidecarCloudKeys())
        listenerSub = host.add(SidecarPhoneChanges { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.read()
                }
            }
        })
        // both for the app's life, as the host is. The core's waits stop while
        // the phone sleeps, and a set clock moves what they wait for
        // (UI-HANDOFF 4.3)
        NotificationCenter.default.addObserver(
            forName: .NSSystemClockDidChange, object: nil, queue: nil
        ) { [queue] _ in
            queue.async { host.checkClock() }
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
        ) { _ in
            host.lowMemory()
        }
        // the first path comes at once, then each change of it
        pathMonitor.pathUpdateHandler = { path in
            host.setOffline(path.status == .unsatisfied)
        }
        pathMonitor.start(queue: queue)
        use = SidecarUse { host.used() }
        tellForeground(host)
        return host
    }

    private func tellForeground(_ host: SdkSidecarAppHost) {
        if isForeground {
            // an app in front means the phone was unlocked since it started
            host.setUserUnlocked(true)
        }
        host.setForeground(isForeground)
        if isForeground {
            queue.async { host.checkClock() }
        }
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

    /// Where every network's sealed state is: the app's own container, where
    /// neither the extension nor a backup reaches it. It opens only with the
    /// key in this device's Keychain.
    private static func stateRoot() -> URL? {
        do {
            var root = try FileManager.default
                .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("Sidecar", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try root.setResourceValues(values)
            return root
        } catch {
            return nil
        }
    }

    // MARK: where it stands

    private func handedOver() {
        handoverCount -= 1
        read()
    }

    private func read() {
        guard handoverCount == 0, let snapshot = host?.getSnapshot() else { return }
        let reading = SidecarPhoneReading(
            state: snapshot.stateId,
            reason: snapshot.reasonId,
            message: snapshot.message,
            canRetry: snapshot.canRetry,
            signInActId: snapshot.signInActId,
            runs: snapshot.runs,
            shows: snapshot.shows,
            forgets: snapshot.forgets,
            sessionId: snapshot.sessionId
        )
        var next: Ready?
        if let account, reading.isOpen, let sidecar = host?.getSidecar(reading.sessionId) {
            next = Ready(id: reading.sessionId, sidecar: sidecar, account: account)
        }
        publish(
            reading.hostState, ready: reading.isShown(heldId: ready?.id) ? next : nil, opened: next,
            help: SidecarHelp(reasonId: snapshot.helpReasonId, isOffline: snapshot.offline)
        )
    }

    private func publish(
        _ nextState: SidecarHostState, ready nextReady: Ready?, opened nextOpened: Ready? = nil, help nextHelp: SidecarHelp
    ) {
        guard nextState != state || nextHelp != help || !Self.isSame(nextReady, ready) || !Self.isSame(nextOpened, opened)
        else { return }
        state = nextState
        ready = nextReady
        opened = nextOpened
        help = nextHelp
        onChange()
    }

    private static func isSame(_ one: Ready?, _ other: Ready?) -> Bool {
        one?.id == other?.id && one?.account.device === other?.account.device
    }
}

/// The host's listener, on an sdk thread.
private final class SidecarPhoneChanges: NSObject, SdkSidecarAppHostListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func hostChanged() {
        changed()
    }
}
#endif
