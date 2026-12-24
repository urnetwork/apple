//
//  SidecarDaemonConnection.swift
//  URnetwork
//
//  A Mac app's connection to the sidecar. The core runs in ur daemon, and the
//  sdk's SidecarDaemon finds it, starts it, sets it up and says what is wrong,
//  so all this does is hold one of those for the sign-in while the gate is
//  open, and pass on what it says. No type of the sdk is in it, so it is
//  tested over a fake one.
//

import Foundation

/// A network signed in on this device. A sign-in is one device client, since
/// each sign-in mints a new one.
struct SidecarAccount<Device: AnyObject> {
    /// as the sdk prints an Id
    let networkId: String
    let deviceClientId: String
    /// the app's device, which the sidecar is a child of
    let device: Device

    func isSameSignIn(_ other: SidecarAccount<Device>) -> Bool {
        networkId == other.networkId && deviceClientId == other.deviceClientId
    }
}

/// The sdk's SidecarDaemon of one sign-in. Every call returns at once.
protocol SidecarDaemonSession: AnyObject {
    associatedtype Device: AnyObject
    associatedtype Sidecar: AnyObject

    func read() -> SidecarDaemonReading

    /// The Sidecar it holds, nil while it has none. It is the daemon
    /// connection's to close.
    func sidecar() -> Sidecar?

    /// Gives `sidecar` what the app has for it: the device, for the forwarding
    /// the VPN does, and the person's language.
    func hand(_ device: Device, to sidecar: Sidecar)

    /// Looks for ur now.
    func retry()
    func restart()
    func pair()
    /// "Keep running in the background", as the person pressed it.
    func setBackground(_ on: Bool)

    /// Ends it and its Sidecar. ur itself runs on.
    func close()
}

struct SidecarDaemonReading {
    var standing: SidecarDaemonStanding
    /// rises with each new Sidecar it hands out
    var generation: Int64 = 0
    /// for Support's form (SidecarHelp)
    var helpReasonId = ""
    var background = SidecarBackground()
}

@MainActor
final class SidecarDaemonConnection<Session: SidecarDaemonSession> {
    typealias Account = SidecarAccount<Session.Device>

    /// The Sidecar a screen may open its view controller on. `id` is another
    /// for each one.
    struct Ready {
        let id: Int
        let sidecar: Session.Sidecar
        let account: Account
    }

    /// Opens the daemon connection of a sign-in. The closure is called on any
    /// thread each time it may read otherwise.
    typealias Open = (Account, @escaping () -> Void) -> Session?

    private let open: Open
    /// runs the block on the main actor, after what is running there now
    private let post: (@escaping @MainActor () -> Void) -> Void

    /// Each change of what follows.
    var onChange: () -> Void = {}

    private(set) var state: SidecarHostState = .off
    private(set) var ready: Ready?
    private(set) var help = SidecarHelp()
    private(set) var background = SidecarBackground()

    private var isGateOpen = false
    private var account: Account?

    private var current: Current?
    private var openCount = 0
    private var readyCount = 0

    private struct Current {
        /// another for each one opened: a change of an earlier one is dropped
        let id: Int
        var account: Account
        let session: Session?
        /// of the Sidecar in `ready`
        var generation: Int64?
    }

    init(open: @escaping Open, post: @escaping (@escaping @MainActor () -> Void) -> Void) {
        self.open = open
        self.post = post
    }

    func setGateOpen(_ open: Bool) {
        guard isGateOpen != open else { return }
        isGateOpen = open
        reconcile()
    }

    /// The signed-in account, nil signed out or with no device.
    func setAccount(_ next: Account?) {
        if let account, let next, account.isSameSignIn(next), account.device === next.device {
            return
        }
        if account == nil, next == nil {
            return
        }
        account = next
        reconcile()
    }

    /// ur runs whether the app is in front or not. Coming to the front looks
    /// for it again, since the person may have just started it.
    func setForeground(_ foreground: Bool) {
        if foreground {
            retry()
        }
    }

    /// Whether the Mac has no network at all, which the message to Support
    /// needs and ur doesn't.
    func setOffline(_ offline: Bool) {
        guard help.isOffline != offline else { return }
        help.isOffline = offline
        onChange()
    }

    func setBackground(_ on: Bool) {
        current?.session?.setBackground(on)
    }

    func retry() {
        guard let current else { return }
        if let session = current.session {
            session.retry()
        } else {
            // the sdk gave none for this sign-in
            close()
            reconcile()
        }
    }

    /// The button the person pressed, which `state` offered.
    func perform(_ action: SidecarHostAction) {
        switch action {
        case .retry:
            retry()
        case .restart:
            current?.session?.restart()
        case .pair:
            current?.session?.pair()
        case .addSignIn, .signInAgain:
            // a phone's alone: ur has a sign-in of its own
            break
        case .setUp, .showWaiting, .showLostKeys:
            // pages, which no connection opens
            break
        }
    }

    private func reconcile() {
        guard isGateOpen, let account else {
            close()
            publish(isGateOpen ? .notSignedIn : .off, ready: nil)
            return
        }
        if let current, !current.account.isSameSignIn(account) {
            close()
        }
        if current == nil {
            openCount += 1
            let id = openCount
            let session = open(account) { [weak self, post] in
                post { self?.read(of: id) }
            }
            current = Current(id: id, account: account, session: session)
        } else if current?.account.device !== account.device {
            // the same sign-in on a new device object, whose VPN forwards now
            current?.account = account
            if let session = current?.session, let ready {
                session.hand(account.device, to: ready.sidecar)
            }
        }
        if let current {
            read(of: current.id)
        }
    }

    private func read(of id: Int) {
        guard let current, current.id == id else { return }
        guard let session = current.session else {
            publish(
                .unavailable(code: SidecarPhoneName.unavailableOpenFailed, canRetry: true), ready: nil,
                helpReasonId: SidecarPhoneName.unavailableOpenFailed
            )
            return
        }
        let reading = session.read()
        guard reading.standing.isAttached else {
            self.current?.generation = nil
            publish(
                .daemon(reading.standing), ready: nil,
                helpReasonId: reading.helpReasonId, background: reading.background
            )
            return
        }
        guard let sidecar = session.sidecar() else {
            // it went between the two reads, and the change that says so is
            // on its way
            publish(.starting, ready: nil, helpReasonId: reading.helpReasonId, background: reading.background)
            return
        }
        if reading.generation != current.generation || ready == nil {
            self.current?.generation = reading.generation
            readyCount += 1
            session.hand(current.account.device, to: sidecar)
        }
        publish(
            .daemon(reading.standing), ready: Ready(id: readyCount, sidecar: sidecar, account: current.account),
            helpReasonId: reading.helpReasonId, background: reading.background
        )
    }

    private func close() {
        guard let closing = current else { return }
        current = nil
        if ready != nil {
            // the screens let go of the Sidecar first
            ready = nil
            onChange()
        }
        closing.session?.close()
    }

    private func publish(
        _ nextState: SidecarHostState, ready nextReady: Ready?,
        helpReasonId: String = "", background nextBackground: SidecarBackground = SidecarBackground()
    ) {
        guard nextState != state || helpReasonId != help.reasonId || nextBackground != background
            || nextReady?.id != ready?.id || nextReady?.account.device !== ready?.account.device else { return }
        state = nextState
        ready = nextReady
        help.reasonId = helpReasonId
        background = nextBackground
        onChange()
    }
}
