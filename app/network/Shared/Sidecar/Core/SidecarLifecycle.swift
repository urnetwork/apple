//
//  SidecarLifecycle.swift
//  URnetwork
//
//  The app's connection to the sidecar as a plain state machine: given the
//  gate, the signed-in account and whether the app is in front, it opens and
//  closes the network's Sidecar and says where it stands. No clock and no
//  thread of its own, so the tests drive it over a fake runtime.
//
//  - The Sidecar runs only while the gate is open and a network is signed in.
//    It first opens with the app in front. A phone's stays open in the
//    background with its work stopped (the sdk's SetForeground); a Mac's runs
//    on, since its core is in ur daemon.
//  - Each network has its own instance, so another network's sign-in closes
//    this one and opens its own, and an instance opens only once nothing else
//    of it is in flight: two cores never run on one state directory.
//  - An answer or a signal of a session since closed is dropped.
//  - The screens see the sidecar as set up only once its enrollment is this
//    sign-in's: a new sign-in may be another person of the same network, and a
//    Mac's daemon may be on another network.
//  - It enrolls the sidecar where that is due, once each time the app comes to
//    the front, never in a loop.
//

import Foundation

/// What the host is held to.
struct SidecarHostSettings {
    /// the Sidecar's memory budget, 0 for the sdk's own for this kind of host
    var memoryBudgetByteCount: Int64
    /// the core runs outside the app (macOS), so the background stops nothing
    var runsInBackground: Bool

    static func `default`() -> SidecarHostSettings {
        #if os(macOS)
        SidecarHostSettings(memoryBudgetByteCount: 0, runsInBackground: true)
        #else
        SidecarHostSettings(memoryBudgetByteCount: 0, runsInBackground: false)
        #endif
    }
}

@MainActor
final class SidecarLifecycle<Runtime: SidecarRuntime> {
    typealias Session = Runtime.Session
    typealias Account = SidecarAccount<Session.Device>

    /// The Sidecar a screen may open its view controller on. `id` is another
    /// for each open Sidecar.
    struct Ready {
        let id: Int
        let session: Session
        let account: Account
    }

    private let runtime: Runtime
    private let settings: SidecarHostSettings
    /// runs the block on the main actor, after what is running there now
    private let post: (@escaping @MainActor () -> Void) -> Void

    /// Each change of `state`, `detail` or `ready`.
    var onChange: () -> Void = {}

    private(set) var state: SidecarHostState = .off
    private(set) var detail = SidecarHostDetail()

    /// Nil while no Sidecar is set up for this sign-in. It stays through a
    /// phone's background, so a screen draws what it had on the way back.
    private(set) var ready: Ready?

    // the inputs
    private var isGateOpen = false
    private var account: Account?
    private var isForeground = false
    private var isEnded = false

    /// the wanted Sidecar: waiting for its instance, opening, open or failed
    private var wanted: Wanted?
    /// how many opens not yet answered and closes not yet settled hold each instance
    private var instanceHoldCounts: [String: Int] = [:]
    private var wantedCount = 0

    private struct Wanted {
        /// another for each Wanted: an answer for an earlier one is dropped
        let id: Int
        var account: Account
        let instance: String?
        var session: Session?
        var isOpening = false
        var openFailure: SidecarRefusal?

        var reading: SidecarCoreReading?
        var isReading = false
        var readsAgain = false

        // since the app last came to the front
        var enroll = Attempt()
        var unlock = Attempt()
    }

    /// One try at a thing that is not repeated on its own.
    private struct Attempt {
        var isStarted = false
        var isInFlight = false
        var refusal: SidecarRefusal?

        var isAnswered: Bool { isStarted && !isInFlight }
    }

    init(
        runtime: Runtime,
        settings: SidecarHostSettings = .default(),
        post: @escaping (@escaping @MainActor () -> Void) -> Void
    ) {
        self.runtime = runtime
        self.settings = settings
        self.post = post
    }

    // MARK: inputs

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

    /// Whether the app is in front. Coming to the front tries again whatever
    /// failed before.
    func setForeground(_ foreground: Bool) {
        guard isForeground != foreground else { return }
        isForeground = foreground
        wanted?.session?.setForeground(foreground)
        if foreground {
            wanted?.session?.checkClock()
            tryAgain()
        }
        reconcile()
    }

    /// The person asked to try again: the open, the enrollment or the unlock
    /// that failed. It repeats nothing that succeeded.
    func retry() {
        tryAgain()
        reconcile()
    }

    /// Ends the host: the Sidecar closes, keeping its state, and nothing opens
    /// again.
    func end() {
        isEnded = true
        reconcile()
    }

    // MARK: opening and closing

    private func reconcile() {
        guard let account, isWanted(account) else {
            close()
            publish()
            return
        }
        if let running = wanted, !running.account.isSameSignIn(account) {
            close()
        }
        if wanted == nil {
            wantedCount += 1
            let instance = sidecarInstance(networkId: account.networkId)
            wanted = Wanted(
                id: wantedCount,
                account: account,
                instance: instance,
                openFailure: instance == nil
                    ? SidecarRefusal(message: "the network id names no sidecar instance")
                    : nil
            )
        } else if wanted?.account.device !== account.device {
            // the same sign-in on a new device object, which now holds the VPN
            // component that forwarding is set up on
            wanted?.account = account
            wanted?.session?.setForwardingDevice(account.device)
        }
        openWhenFree()
        act()
        publish()
    }

    private var worksNow: Bool {
        isForeground || settings.runsInBackground
    }

    private func isWanted(_ account: Account) -> Bool {
        guard !isEnded, isGateOpen else { return false }
        // a phone's Sidecar never opens in the background, and one that is
        // open stays for the way back
        return worksNow || wanted?.account.isSameSignIn(account) == true
    }

    private func openWhenFree() {
        guard let wanted, let instance = wanted.instance, worksNow,
              wanted.session == nil, !wanted.isOpening, wanted.openFailure == nil,
              instanceHoldCounts[instance] == nil else {
            return
        }
        self.wanted?.isOpening = true
        hold(instance)
        let id = wanted.id
        let listener = SidecarSessionListener(
            onStateChanged: { [weak self, post] in
                post { self?.readCore(of: id) }
            },
            onClockChanged: { [weak self, post] in
                post { self?.checkClock(of: id) }
            }
        )
        runtime.open(account: wanted.account, instance: instance, listener: listener) { [weak self, post] result in
            post {
                if let self {
                    self.opened(result, instance: instance, id: id)
                } else if case .success(let session) = result {
                    // the host is gone: nobody else would close it
                    session.close {}
                }
            }
        }
    }

    private func opened(_ result: Result<Session, SidecarRefusal>, instance: String, id: Int) {
        release(instance)
        guard let wanted, wanted.id == id else {
            // closed or replaced while it opened
            if case .success(let session) = result {
                close(session, instance: instance)
            }
            reconcile()
            return
        }
        self.wanted?.isOpening = false
        switch result {
        case .success(let session):
            self.wanted?.session = session
            session.setForwardingDevice(wanted.account.device)
            session.setForeground(isForeground)
            session.checkClock()
            readCore(of: id)
        case .failure(let refusal):
            self.wanted?.openFailure = refusal
        }
        publish()
    }

    /// Closes the wanted Sidecar, if any, and drops every answer of it still
    /// to come.
    private func close() {
        guard let closing = wanted else { return }
        wanted = nil
        ready = nil
        if let session = closing.session, let instance = closing.instance {
            // the screens let go of it first
            onChange()
            close(session, instance: instance)
        }
    }

    private func close(_ session: Session, instance: String) {
        hold(instance)
        session.close { [weak self, post] in
            post {
                self?.release(instance)
                self?.reconcile()
            }
        }
    }

    private func hold(_ instance: String) {
        instanceHoldCounts[instance, default: 0] += 1
    }

    private func release(_ instance: String) {
        guard let count = instanceHoldCounts[instance] else { return }
        instanceHoldCounts[instance] = count <= 1 ? nil : count - 1
    }

    // MARK: the open session

    private func checkClock(of id: Int) {
        guard wanted?.id == id else { return }
        wanted?.session?.checkClock()
    }

    /// Reads the core. A change during a read reads once more after it.
    private func readCore(of id: Int) {
        guard let wanted, wanted.id == id, let session = wanted.session else { return }
        if wanted.isReading {
            self.wanted?.readsAgain = true
            return
        }
        self.wanted?.isReading = true
        session.readCore { [weak self, post] reading in
            post { self?.coreRead(reading, id: id) }
        }
    }

    private func coreRead(_ reading: SidecarCoreReading, id: Int) {
        guard let last = wanted, last.id == id else { return }
        wanted?.isReading = false
        wanted?.reading = reading
        // an enrollment refused without a connection is due again with one
        if last.enroll.isAnswered, last.reading?.state != SidecarCoreName.online,
           reading.state == SidecarCoreName.online {
            wanted?.enroll = Attempt()
        }
        if last.readsAgain {
            wanted?.readsAgain = false
            readCore(of: id)
        }
        act()
        publish()
    }

    private func tryAgain() {
        guard let wanted else { return }
        if wanted.instance != nil {
            self.wanted?.openFailure = nil
        }
        if wanted.enroll.isAnswered {
            self.wanted?.enroll = Attempt()
        }
        if wanted.unlock.isAnswered {
            self.wanted?.unlock = Attempt()
        }
        readCore(of: wanted.id)
    }

    /// Starts the unlock or the enrollment the core's state asks for. Neither
    /// starts in a phone's background.
    private func act() {
        guard let wanted, let session = wanted.session, let reading = wanted.reading, worksNow else { return }
        let id = wanted.id
        if reading.state == SidecarCoreName.locked {
            guard !wanted.unlock.isStarted else { return }
            self.wanted?.unlock = Attempt(isStarted: true, isInFlight: true)
            session.unlock { [weak self, post] refusal in
                post { self?.answered(\.unlock, refusal, id: id) }
            }
            return
        }
        guard Self.isEnrollmentDue(reading), !wanted.enroll.isStarted else { return }
        self.wanted?.enroll = Attempt(isStarted: true, isInFlight: true)
        session.enroll(wanted.account.device) { [weak self, post] refusal in
            post { self?.answered(\.enroll, refusal, id: id) }
        }
    }

    private func answered(_ attempt: WritableKeyPath<Wanted, Attempt>, _ refusal: SidecarRefusal?, id: Int) {
        guard wanted?.id == id else { return }
        wanted?[keyPath: attempt].isInFlight = false
        wanted?[keyPath: attempt].refusal = refusal
        readCore(of: id)
        publish()
    }

    static func isEnrollmentDue(_ reading: SidecarCoreReading) -> Bool {
        switch reading.state {
        case SidecarCoreName.unenrolled:
            switch reading.reason {
            case "", SidecarCoreName.reasonExpired, SidecarCoreName.reasonRefused, SidecarCoreName.reasonParentLost:
                return true
            case SidecarCoreName.reasonSessionEnded:
                // the person ended this sign-in's session: only a new sign-in
                // enrolls again
                return reading.enrollment == .other
            default:
                // a lost key store waits for the person, and a reason the app
                // doesn't know is not taken for one an enrollment remedies
                return false
            }
        case SidecarCoreName.offline, SidecarCoreName.online:
            return reading.enrollment == .other || reading.enrollment == .notEnrolled
        default:
            return false
        }
    }

    // MARK: what the app sees

    private func publish() {
        let nextState = hostState()
        let nextDetail = SidecarHostDetail(
            coreState: wanted?.reading?.state ?? "",
            coreReason: wanted?.reading?.reason ?? "",
            sidecarId: wanted?.reading?.sidecarId ?? "",
            message: (wanted?.enroll.refusal ?? wanted?.unlock.refusal ?? wanted?.openFailure)?.message ?? ""
        )
        var nextReady: Ready?
        if let wanted, let session = wanted.session {
            if nextState.isReady {
                nextReady = Ready(id: wanted.id, session: session, account: wanted.account)
            } else if nextState == .paused {
                nextReady = ready
            }
        }
        let isSame = nextState == state && nextDetail == detail
            && nextReady?.id == ready?.id && nextReady?.account.device === ready?.account.device
        guard !isSame else { return }
        state = nextState
        detail = nextDetail
        ready = nextReady
        onChange()
    }

    private func hostState() -> SidecarHostState {
        if isEnded || !isGateOpen {
            return .off
        }
        guard account != nil else {
            return .notSignedIn
        }
        guard worksNow else {
            return .paused
        }
        guard let wanted else {
            return .starting
        }
        if let openFailure = wanted.openFailure {
            return .unavailable(code: SidecarUnavailableCode.openFailed, message: openFailure.message)
        }
        guard let reading = wanted.reading else {
            return .starting
        }
        switch reading.state {
        case SidecarCoreName.locked:
            // the core tried its key store with the device unlocked, so
            // unlocking the device again won't help
            return wanted.unlock.isAnswered
                ? .unavailable(code: SidecarUnavailableCode.keystoreFailed, message: wanted.unlock.refusal?.message ?? "")
                : .locked
        case SidecarCoreName.unenrolled:
            return Self.refusedState(wanted.enroll) ?? .unenrolled(reason: reading.reason)
        case SidecarCoreName.offline, SidecarCoreName.online:
            switch reading.enrollment {
            case .thisSignIn:
                return .ofCore(state: reading.state, reason: reading.reason)
            case .other, .notEnrolled:
                return Self.refusedState(wanted.enroll) ?? .unenrolled(reason: "")
            case .unknown:
                return .unavailable(code: SidecarUnavailableCode.daemonUnreachable, message: "")
            }
        default:
            return .ofCore(state: reading.state, reason: reading.reason)
        }
    }

    private static func refusedState(_ enroll: Attempt) -> SidecarHostState? {
        guard let refusal = enroll.refusal else { return nil }
        let code = refusal.code == SidecarUnavailableCode.notPreview
            ? SidecarUnavailableCode.notPreview
            : SidecarUnavailableCode.enrollRefused
        return .unavailable(code: code, message: refusal.message)
    }
}
