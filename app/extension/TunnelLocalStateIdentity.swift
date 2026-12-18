import Foundation

// String-returning gomobile methods retain NSErrorPointer in their Swift
// import. Never accept the returned value until the same call's error is read.
func checkedTunnelSdkValue<Value>(_ call: (NSErrorPointer) -> Value) throws -> Value {
    var error: NSError?
    let value = call(&error)
    if let error { throw error }
    return value
}

// The SDK deliberately exports this fixed failure through NSError. Only
// superseded/unsettled observations are recaptured; filesystem and decoding
// failures, native ticket changes, constructors and resets are never retried.
func withCurrentTunnelAuthObservation<Value>(
    isCurrent: () -> Bool,
    superseded: () -> Void,
    observe: () throws -> Value
) throws -> Value {
    for attempt in 0..<3 {
        guard isCurrent() else { throw TunnelLocalAuthIdentityError.superseded }
        do { return try observe() }
        catch {
            guard (error as NSError).localizedDescription == "auth snapshot was superseded or is not settled",
                  attempt < 2, isCurrent() else { throw error }
            superseded()
        }
    }
    throw TunnelLocalAuthIdentityError.superseded
}

enum TunnelAuthStartupError: Error { case deadline }

// The provider reserves before constructing SDK work and publishes only into
// that reservation. Stop/take also retires an empty reservation, so a slow old
// constructor cannot overwrite a newer start. Values contain session references
// and cleanup closures; all SDK/cleanup calls and capture releases occur outside
// this short lock. Update closures only assign already-prepared native values.
// Preparation runs under this owner lock and may only change the provider's
// packet/settings/recovery bookkeeping (owner lock precedes their locks).
// It must retain detached callbacks until return, never invoke them or reenter
// this owner. Thus an admitted publication cannot later begin a stale session.
final class TunnelProviderSessionOwner<Value> {
    struct Ticket: Equatable { fileprivate let generation: UInt64 }
    struct LogoutTicket: Hashable { fileprivate let generation: UInt64 }
    struct Snapshot {
        let ticket: Ticket
        let value: Value
    }
    enum StartupAdmission {
        case alreadyRunning
        case unavailable
        case reserved(ticket: Ticket, previous: Value?)
    }
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var currentTicket: Ticket?
    private var value: Value?
    private var logouts: Set<LogoutTicket> = []

    func begin(prepareWithLock: () -> Void = {}) -> (Ticket, Value?)? {
        lock.lock()
        guard logouts.isEmpty else { lock.unlock(); return nil }
        let previous = value
        generation &+= 1
        let ticket = Ticket(generation: generation)
        currentTicket = ticket
        value = nil
        prepareWithLock()
        lock.unlock()
        return (ticket, previous)
    }

    // Matching starts leave recovery untouched. Only an admitted reservation
    // queues cancellation, and its ticket must still own startup at execution.
    // The SDK-backed predicate, enqueue and cancellation run outside this lock.
    // The caller supplies main-queue execution for its recovery bookkeeping.
    func beginStartup(
        isAlreadyRunning: (Value) -> Bool,
        prepareWithLock: () -> Void = {},
        enqueue: (@escaping () -> Void) -> Void,
        cancelRecovery: @escaping () -> Void
    ) -> StartupAdmission {
        if let existing = snapshot()?.value, isAlreadyRunning(existing) {
            return .alreadyRunning
        }
        guard let (ticket, previous) = begin(prepareWithLock: prepareWithLock) else {
            return .unavailable
        }
        enqueue { [weak self] in
            guard self?.isCurrent(ticket) == true else { return }
            cancelRecovery()
        }
        return .reserved(ticket: ticket, previous: previous)
    }

    func isCurrent(_ ticket: Ticket) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return currentTicket == ticket
    }

    /// A start has reserved the slot and not published its session yet, or a
    /// logout is clearing it.
    var startupInFlight: Bool {
        lock.lock()
        defer { lock.unlock() }
        return (currentTicket != nil && value == nil) || !logouts.isEmpty
    }

    func snapshot(ticket: Ticket? = nil) -> Snapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard let currentTicket, let value, ticket == nil || ticket == currentTicket else { return nil }
        return Snapshot(ticket: currentTicket, value: value)
    }

    @discardableResult
    func publish(_ value: Value, ticket: Ticket, prepareWithLock: () -> Void = {}) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard currentTicket == ticket, self.value == nil else { return false }
        prepareWithLock()
        self.value = value
        return true
    }

    // A plan is built from the retained originating value before this call.
    // Only callback-free queue bookkeeping runs here; old prepared work cannot
    // join a replacement's active queue after an earlier isCurrent check.
    @discardableResult
    func admitPrepared(_ ticket: Ticket, enqueueWithLock: () -> Void) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard currentTicket == ticket, value != nil else { return false }
        enqueueWithLock()
        return true
    }

    @discardableResult
    func update(_ ticket: Ticket, _ assign: (inout Value) -> Void) -> Bool {
        lock.lock()
        guard currentTicket == ticket, var next = value else { lock.unlock(); return false }
        let previous = value
        assign(&next)
        value = next
        lock.unlock()
        withExtendedLifetime(previous) {}
        return true
    }

    @discardableResult
    func take(_ ticket: Ticket? = nil, prepareWithLock: () -> Void = {}) -> Value? {
        lock.lock()
        guard ticket == nil || ticket == currentTicket else { lock.unlock(); return nil }
        let previous = value
        currentTicket = nil
        value = nil
        generation &+= 1
        prepareWithLock()
        lock.unlock()
        return previous
    }

    // Explicit user logout is not a stale auth callback. It retires even an
    // empty startup reservation and bars new starts until outside-lock clears
    // return. Distinct tokens make overlapping logout completion idempotent.
    // This does not preempt an already-running SDK constructor or give this
    // native owner a cross-manager/storage lease.
    func beginLogout(prepareWithLock: () -> Void = {}) -> (LogoutTicket, Value?) {
        lock.lock()
        let previous = value
        generation &+= 1
        let ticket = LogoutTicket(generation: generation)
        logouts.insert(ticket)
        currentTicket = nil
        value = nil
        prepareWithLock()
        lock.unlock()
        return (ticket, previous)
    }

    @discardableResult
    func finishLogout(_ ticket: LogoutTicket) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return logouts.remove(ticket) != nil
    }

    // The explicit command's storage/cleanup boundary is outside every owner
    // lock. Its admission ends before the caller sends the command reply.
    func withLogout(
        prepareWithLock: () -> Void = {}, clear: (Value?) throws -> Void
    ) rethrows {
        let (ticket, previous) = beginLogout(prepareWithLock: prepareWithLock)
        defer { finishLogout(ticket) }
        try clear(previous)
    }
}

// The actual packet-reader generation gate. Session admission may begin/stop
// it under the provider owner lock; packet callbacks only take this short lock
// and release it before consulting a provider or invoking SDK/NE operations.
final class TunnelPacketReadOwner {
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var stopped = true

    func begin() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        generation &+= 1
        stopped = false
        return generation
    }

    func stop(generation expectedGeneration: UInt64? = nil) {
        lock.lock()
        defer { lock.unlock() }
        guard expectedGeneration == nil || expectedGeneration == generation else { return }
        generation &+= 1
        stopped = true
    }

    func isActive(generation expectedGeneration: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return !stopped && generation == expectedGeneration
    }
}

// A packet callback retains its original device. Generation admission rejects
// already-retired work; retirement after admission still cannot redirect that
// work into a newer device. Delivery is outside the packet-owner lock.
struct TunnelPacketReadOrigin<Device> {
    let device: Device
    let generation: UInt64

    @discardableResult
    func withActiveDevice(_ owner: TunnelPacketReadOwner, deliver: (Device) -> Void) -> Bool {
        guard owner.isActive(generation: generation) else { return false }
        deliver(device)
        return true
    }
}

// Subscribe before observing. Only a successful SDK refresh event can resume
// an unsettled startup; an event during the read is remembered before parking.
// Short-lock state is safe across SDK, lifecycle and deadline callbacks. None
// of those callbacks runs a resumed observation or cleanup inline. Cancellation
// retires immediately; an already-running SDK call finishes before cleanup.
final class TunnelAuthStartupContinuation {
    struct FinishAdmission {
        let enqueue: (@escaping () -> Void) -> Void
        let isReady: () throws -> Bool
    }

    private struct Configuration {
        let enqueue: (@escaping () -> Void) -> Void
        let subscribe: (@escaping () -> Void, @escaping () -> Void) -> (() -> Void)
        let scheduleDeadline: (@escaping () -> Void) -> (() -> Void)
        let isCurrent: () -> Bool
        let observe: () throws -> Void
        let finishAdmission: FinishAdmission?
        let waiting: () -> Void
        let completion: (Result<Void, Error>) -> Void
    }
    private struct Delivery {
        let configuration: Configuration
        let cancelSubscription: (() -> Void)?
        let cancelDeadline: (() -> Void)?
        let result: Result<Void, Error>

        func run() {
            cancelSubscription?()
            cancelDeadline?()
            configuration.completion(result)
        }
    }
    private let lock = NSLock()
    private var configuration: Configuration?
    private var started = false
    private var running = false
    private var queued = false
    private var waiting = false
    private var settlementGeneration: UInt64 = 0
    private var finishGeneration: UInt64 = 0
    private var queuedFinish: UInt64?
    private var terminal: Result<Void, Error>?
    private var cancelSubscription: (() -> Void)?
    private var cancelDeadline: (() -> Void)?

    init(
        enqueue: @escaping (@escaping () -> Void) -> Void,
        subscribe: @escaping (@escaping () -> Void, @escaping () -> Void) -> (() -> Void),
        scheduleDeadline: @escaping (@escaping () -> Void) -> (() -> Void),
        isCurrent: @escaping () -> Bool, observe: @escaping () throws -> Void,
        finishAdmission: FinishAdmission? = nil,
        waiting: @escaping () -> Void = {},
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        configuration = Configuration(
            enqueue: enqueue, subscribe: subscribe, scheduleDeadline: scheduleDeadline,
            isCurrent: isCurrent, observe: observe, finishAdmission: finishAdmission,
            waiting: waiting, completion: completion
        )
    }

    // A healthy first observation remains synchronous. All later attempts are
    // queued outside the SDK listener; there is no timer-driven polling.
    func start() {
        lock.lock()
        guard !started, terminal == nil, let configuration else { lock.unlock(); return }
        started = true
        lock.unlock()
        installCancellation(configuration.subscribe(
            { [weak self] in self?.settled() }, { [weak self] in self?.cancel() }
        ), subscription: true)
        installCancellation(configuration.scheduleDeadline { [weak self] in
            self?.terminate(.failure(TunnelAuthStartupError.deadline))
        }, subscription: false)
        runAttempt()
    }

    func cancel() { terminate(.failure(TunnelLocalAuthIdentityError.superseded)) }

    private func installCancellation(_ cancel: @escaping () -> Void, subscription: Bool) {
        lock.lock()
        let finished = terminal != nil
        if !finished {
            if subscription { cancelSubscription = cancel }
            else { cancelDeadline = cancel }
        }
        lock.unlock()
        if finished { cancel() }
    }

    private func settled() {
        lock.lock()
        guard terminal == nil, let configuration else { lock.unlock(); return }
        settlementGeneration &+= 1
        let resume = waiting && !running && !queued
        if resume { queued = true; waiting = false }
        lock.unlock()
        if resume { configuration.enqueue { [weak self] in self?.runAttempt() } }
    }

    private func runAttempt() {
        lock.lock()
        guard terminal == nil, !running, queuedFinish == nil, let configuration else { lock.unlock(); return }
        running = true
        queued = false
        waiting = false
        let observedGeneration = settlementGeneration
        lock.unlock()

        let result: Result<Void, Error>
        do {
            guard configuration.isCurrent() else { throw TunnelLocalAuthIdentityError.superseded }
            try configuration.observe()
            guard configuration.isCurrent() else { throw TunnelLocalAuthIdentityError.superseded }
            result = .success(())
        } catch {
            result = configuration.isCurrent() ? .failure(error) : .failure(TunnelLocalAuthIdentityError.superseded)
        }
        let unsettled: Bool
        if case .failure(let error) = result {
            unsettled = (error as NSError).localizedDescription == "auth snapshot was superseded or is not settled"
        } else { unsettled = false }

        lock.lock()
        running = false
        var resume = false
        var awaitingSettlement = false
        var finish: (FinishAdmission, UInt64)?
        if terminal == nil {
            if case .success = result, let admission = configuration.finishAdmission {
                finishGeneration &+= 1
                queuedFinish = finishGeneration
                finish = (admission, finishGeneration)
            } else if unsettled {
                resume = settlementGeneration != observedGeneration
                queued = resume
                waiting = !resume
                awaitingSettlement = true
            } else {
                terminal = result
            }
        }
        let delivery = takeDeliveryWithLock()
        lock.unlock()
        if let delivery {
            if case .success = delivery.result { delivery.run() }
            else { delivery.configuration.enqueue { delivery.run() } }
        } else if let (admission, token) = finish {
            // Retain only this small owner and the token while queued, not
            // configuration/SDK captures. Cancel/deadline can deliver on the
            // worker without waiting for this queue to drain.
            admission.enqueue { [self] in runFinishAdmission(token) }
        } else if awaitingSettlement {
            configuration.waiting()
            if resume { configuration.enqueue { [weak self] in self?.runAttempt() } }
        }
    }

    private func runFinishAdmission(_ token: UInt64) {
        lock.lock()
        guard terminal == nil, !running, queuedFinish == token,
              let configuration, let admission = configuration.finishAdmission else {
            lock.unlock()
            return
        }
        queuedFinish = nil
        running = true
        lock.unlock()

        let result: Result<Bool, Error>
        do {
            guard configuration.isCurrent() else { throw TunnelLocalAuthIdentityError.superseded }
            let ready = try admission.isReady()
            guard configuration.isCurrent() else { throw TunnelLocalAuthIdentityError.superseded }
            result = .success(ready)
        } catch {
            result = configuration.isCurrent() ? .failure(error) : .failure(TunnelLocalAuthIdentityError.superseded)
        }

        lock.lock()
        running = false
        var resume = false
        if terminal == nil {
            switch result {
            case .success(true): terminal = .success(())
            case .success(false):
                queued = true
                resume = true
            case .failure(let error): terminal = .failure(error)
            }
        }
        let delivery = takeDeliveryWithLock()
        lock.unlock()
        if let delivery {
            // Success stays on this admitted stack: another main-queue hop
            // would reopen the shared-intent handoff. Failure/SDK cleanup
            // remains on the existing worker, after any admitted read ends.
            if case .success = delivery.result { delivery.run() }
            else { delivery.configuration.enqueue { delivery.run() } }
        } else if resume {
            configuration.enqueue { [weak self] in self?.runAttempt() }
        }
    }

    private func terminate(_ result: Result<Void, Error>) {
        lock.lock()
        if terminal == nil { terminal = result }
        queuedFinish = nil
        let delivery = takeDeliveryWithLock()
        lock.unlock()
        if let delivery { delivery.configuration.enqueue { delivery.run() } }
    }

    // All callback captures are transferred to Delivery before fields clear;
    // their releases and cancellation/completion calls happen after unlock.
    private func takeDeliveryWithLock() -> Delivery? {
        guard !running, let terminal, let configuration else { return nil }
        let delivery = Delivery(
            configuration: configuration, cancelSubscription: cancelSubscription,
            cancelDeadline: cancelDeadline, result: terminal
        )
        self.configuration = nil
        queuedFinish = nil
        cancelSubscription = nil
        cancelDeadline = nil
        return delivery
    }
}

// These are fields from one immutable SDK operation, never its later global
// result. A committed file can be followed by failed live application. Disabled
// autosave is neither a successful commit nor an I/O failure. Error contents
// and caller-provided preference names never enter the fixed stage vocabulary.
@discardableResult
func reportTunnelPreferenceSave(
    preference: String, autoSaveEnabled: Bool, saved: Bool, hasError: Bool,
    report: (String, String) -> Void
) -> Bool {
    let prefix: String
    switch preference {
    case "connect-location": prefix = "destination"
    case "default-location": prefix = "default"
    default: return false
    }
    guard autoSaveEnabled else {
        report("auto-save", "disabled")
        return false
    }
    report(prefix + "-persist", saved ? "completed" : "failed")
    guard saved else { return false }
    report(prefix + "-apply", hasError ? "failed" : "applied")
    return !hasError
}

func requireTunnelResetCompleted(_ completed: Bool) throws {
    guard completed else { throw TunnelLocalAuthIdentityError.superseded }
}

// Short-lock transition ownership; NE lifecycle calls need not run on main.
// No SDK, settings or callback work runs under this lock. Only a successful
// current completion is cached as applied. One failed level may request one
// settings-only nudge; later owned events can still retry, without a reset loop.
final class TunnelReadinessOwner {
    struct State: Equatable {
        let readiness: TunnelReadiness
        let dnsOwned: Bool
    }
    struct Ticket: Equatable {
        let state: State
        let generation: UInt64
    }
    enum Completion: Equatable { case stale, applied, failed(retry: Bool) }

    private let lock = NSLock()
    private var generationValue: UInt64 = 0
    private var pending: Ticket?
    private var applied: State?
    private var lastRequested: State?
    private var retrySpent = false

    var generation: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return generationValue
    }

    func begin(_ state: State) -> Ticket? {
        lock.lock()
        defer { lock.unlock() }
        if let pending {
            guard pending.state != state else { return nil }
        } else if applied == state { return nil }
        if lastRequested != state { retrySpent = false }
        lastRequested = state
        generationValue &+= 1
        let ticket = Ticket(state: state, generation: generationValue)
        pending = ticket
        return ticket
    }

    func complete(_ ticket: Ticket, succeeded: Bool) -> Completion {
        lock.lock()
        defer { lock.unlock() }
        guard pending == ticket else { return .stale }
        pending = nil
        if succeeded {
            applied = ticket.state
            retrySpent = false
            return .applied
        }
        applied = nil
        let retry = !retrySpent
        retrySpent = true
        return .failed(retry: retry)
    }

    // Whether this level is the applied one with no transition in flight:
    // begin() returns nil for it, and the caller may still re-assert its
    // presentation (a failed recovery must not leave `reasserting` behind).
    func isApplied(_ state: State) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return pending == nil && applied == state
    }

    func invalidate() {
        lock.lock()
        defer { lock.unlock() }
        generationValue &+= 1
        pending = nil
        applied = nil
        lastRequested = nil
        retrySpent = false
    }
}

// NE lifecycle callbacks and main-queue listeners share only this introduced
// recovery state. A snapshot retains its callbacks; callers invoke them after
// the lock has been released. Session and destination tickets reject late
// publication without holding a native lock across SDK/storage/settings work.
final class TunnelRecoverySession<Owner, Intent> {
    struct Ticket: Equatable { fileprivate let generation: UInt64 }
    struct DestinationTicket: Equatable {
        let session: Ticket
        fileprivate let generation: UInt64
    }
    struct Diagnostics {
        let consumerPresent: Bool
        let hasLocation: Bool
        let providerCount: Int64
    }
    struct Snapshot {
        let ticket: Ticket
        let owner: Owner?
        let readiness = TunnelReadinessOwner()
        let readDiagnostics: (() -> Diagnostics)?
        var connectIntended = false
        var observedIntent: Intent?
        var liveDisconnectAt: Date?
        var savedLocationHasCurrentOwner: Bool
        var defaultPreferenceUnavailable = false
        var authStartup: TunnelAuthStartupContinuation?
        var restoreDestination: (() throws -> Void)?
        var reconcileReadiness: (() -> Void)?
        fileprivate var destinationGeneration: UInt64 = 0

        var destinationTicket: DestinationTicket {
            DestinationTicket(session: ticket, generation: destinationGeneration)
        }
    }

    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var current: Snapshot?

    func begin(
        owner: Owner?, savedLocationHasCurrentOwner: Bool,
        readDiagnostics: (() -> Diagnostics)? = nil
    ) -> Ticket {
        let (ticket, previous) = prepareBegin(
            owner: owner, savedLocationHasCurrentOwner: savedLocationHasCurrentOwner,
            readDiagnostics: readDiagnostics
        )
        completeRetirement(previous)
        return ticket
    }

    // Preparation detaches state only. A composing provider admission must
    // complete retirement after releasing its own lock as well as this one.
    func prepareBegin(
        owner: Owner?, savedLocationHasCurrentOwner: Bool,
        readDiagnostics: (() -> Diagnostics)? = nil
    ) -> (Ticket, Snapshot?) {
        lock.lock()
        let previous = current
        generation &+= 1
        let ticket = Ticket(generation: generation)
        current = Snapshot(
            ticket: ticket, owner: owner, readDiagnostics: readDiagnostics,
            savedLocationHasCurrentOwner: savedLocationHasCurrentOwner
        )
        lock.unlock()
        return (ticket, previous)
    }

    func completeRetirement(_ previous: Snapshot?) {
        previous?.authStartup?.cancel()
        previous?.readiness.invalidate()
    }

    func snapshot(ticket: Ticket? = nil) -> Snapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard let current, ticket == nil || ticket == current.ticket else { return nil }
        return current
    }

    func isCurrent(_ ticket: Ticket) -> Bool { snapshot(ticket: ticket) != nil }

    func isCurrent(_ ticket: DestinationTicket) -> Bool {
        snapshot(ticket: ticket.session)?.destinationTicket == ticket
    }

    // The checked shared-intent read is the startup finish cutoff, not an
    // ongoing watcher. Fence its originating destination before and after
    // I/O; the reader and queue run outside the recovery-session lock.
    func startupFinishAdmission(
        ticket: Ticket,
        enqueue: @escaping (@escaping () -> Void) -> Void,
        readIntent: @escaping () throws -> Intent?
    ) -> TunnelAuthStartupContinuation.FinishAdmission where Intent: Equatable {
        TunnelAuthStartupContinuation.FinishAdmission(enqueue: enqueue, isReady: { [weak self] in
            guard let self, let state = self.snapshot(ticket: ticket) else {
                throw TunnelLocalAuthIdentityError.superseded
            }
            let intent = try readIntent()
            guard self.isCurrent(state.destinationTicket) else {
                throw TunnelLocalAuthIdentityError.superseded
            }
            return intent == state.observedIntent
        })
    }

    @discardableResult
    func retire(_ ticket: Ticket? = nil) -> Snapshot? {
        let previous = prepareRetire(ticket)
        completeRetirement(previous)
        return previous
    }

    func prepareRetire(_ ticket: Ticket? = nil) -> Snapshot? {
        lock.lock()
        guard let previous = current, ticket == nil || ticket == previous.ticket else {
            lock.unlock()
            return nil
        }
        current = nil
        generation &+= 1
        lock.unlock()
        return previous
    }

    @discardableResult
    func installAuthStartup(_ startup: TunnelAuthStartupContinuation, ticket: Ticket) -> Bool {
        mutate(ticket) { $0.authStartup = startup }
    }

    @discardableResult
    func clearAuthStartup(_ ticket: Ticket) -> Bool {
        mutate(ticket) { $0.authStartup = nil }
    }

    @discardableResult
    func installCallbacks(
        ticket: Ticket, restoreDestination: @escaping () throws -> Void,
        reconcileReadiness: @escaping () -> Void
    ) -> Bool {
        mutate(ticket) {
            $0.restoreDestination = { [weak self] in
                guard self?.isCurrent(ticket) == true else {
                    throw TunnelLocalAuthIdentityError.superseded
                }
                try restoreDestination()
            }
            $0.reconcileReadiness = { [weak self] in
                guard self?.isCurrent(ticket) == true else { return }
                reconcileReadiness()
            }
        }
    }

    func noteDestinationChange(ticket: Ticket) -> DestinationTicket? {
        var result: DestinationTicket?
        _ = mutate(ticket) {
            $0.destinationGeneration &+= 1
            result = $0.destinationTicket
        }
        return result
    }

    @discardableResult
    func observeLocation(_ ticket: DestinationTicket, present: Bool, at date: Date) -> Bool {
        mutate(ticket.session, destinationGeneration: ticket.generation) {
            $0.connectIntended = present
            $0.liveDisconnectAt = present ? nil : date
        }
    }

    // Called after observeLocation(nil). The nil decision is already admitted
    // before I/O; a failed read leaves both it and the prior observation intact.
    @discardableResult
    func observeIntentAfterLiveDisconnect(
        _ ticket: DestinationTicket, readIntent: () throws -> Intent?
    ) throws -> Bool {
        guard let state = snapshot(ticket: ticket.session),
              state.destinationTicket == ticket,
              let disconnectedAt = state.liveDisconnectAt else { return false }
        var date = state.liveDisconnectAt
        var observed = state.observedIntent
        try recordTunnelLiveDisconnect(
            at: disconnectedAt, readIntent: readIntent,
            liveDisconnectAt: &date, observedIntent: &observed
        )
        return mutate(ticket.session, destinationGeneration: ticket.generation) {
            $0.observedIntent = observed
        }
    }

    @discardableResult
    func acceptDestination(
        _ ticket: DestinationTicket, present: Bool, observedIntent: Intent?,
        savedLocationIsVerified: Bool = true
    ) -> Bool {
        mutate(ticket.session, destinationGeneration: ticket.generation) {
            $0.connectIntended = present
            if present {
                $0.liveDisconnectAt = nil
                if savedLocationIsVerified { $0.savedLocationHasCurrentOwner = true }
            }
            $0.observedIntent = observedIntent
        }
    }

    @discardableResult
    func savedLocationPersisted(_ ticket: DestinationTicket) -> Bool {
        mutate(ticket.session, destinationGeneration: ticket.generation) {
            $0.savedLocationHasCurrentOwner = true
        }
    }

    // Startup records an optional Load failure before callbacks are exposed.
    // Only a later successful SDK default save makes that observation usable.
    @discardableResult
    func observeDefaultPreference(_ ticket: Ticket, unavailable: Bool) -> Bool {
        mutate(ticket) { $0.defaultPreferenceUnavailable = unavailable }
    }

    // Only the assignment-only methods above use this internal closure. Old
    // callback captures stay retained until after unlock, even on replacement.
    private func mutate(
        _ ticket: Ticket, destinationGeneration: UInt64? = nil,
        _ update: (inout Snapshot) -> Void
    ) -> Bool {
        lock.lock()
        guard var state = current, state.ticket == ticket,
              destinationGeneration == nil || destinationGeneration == state.destinationGeneration else {
            lock.unlock()
            return false
        }
        let previous = current
        update(&state)
        current = state
        lock.unlock()
        withExtendedLifetime(previous) {}
        return true
    }
}

// Remember the live disconnect even if observing the shared record fails.
// The prior record remains an observation, not an invented absent baseline.
func recordTunnelLiveDisconnect<Intent>(
    at date: Date,
    readIntent: () throws -> Intent?,
    liveDisconnectAt: inout Date?,
    observedIntent: inout Intent?
) throws {
    liveDisconnectAt = date
    let intent = try readIntent()
    observedIntent = intent
}

func tunnelConnectIntentIsNewer(changedAt: Date, liveDisconnectAt: Date?) -> Bool {
    liveDisconnectAt.map { $0 < changedAt } ?? true
}

struct TunnelNetworkQuality: Equatable {
    let expensive: Bool
    let constrained: Bool
    let supportsDns: Bool
    let supportsIpv4: Bool
    let supportsIpv6: Bool
    let cellularTypes: [String]
    let wifiSignalLevel: Int?
}

func tunnelWifiSignalLevel(_ signalStrength: Double?) -> Int? {
    guard let signalStrength else { return nil }
    return min(4, max(0, Int((signalStrength * 5.0).rounded(.down))))
}

func tunnelActiveCellularTypes(
    usesCellular: Bool,
    dataServiceIdentifier: String?,
    serviceTypes: [String: String]
) -> [String] {
    guard usesCellular else { return [] }
    if let dataServiceIdentifier,
       let activeType = serviceTypes[dataServiceIdentifier] {
        return [activeType]
    }
    return serviceTypes.values.sorted()
}

// A physical-path transition already performs a hard network recovery. Only a
// quality change on the same stable path needs the lighter estimator signal.
struct TunnelNetworkQualityTracker {
    private var pathSignature: String?
    private var quality: TunnelNetworkQuality?
    private var wifiSignalLevel: Int?
    private var wifiSignalWasObserved = false

    mutating func observe(
        pathSignature nextPathSignature: String,
        quality nextQuality: TunnelNetworkQuality
    ) -> Bool {
        guard pathSignature == nextPathSignature else {
            pathSignature = nextPathSignature
            quality = nextQuality
            wifiSignalLevel = nextQuality.wifiSignalLevel
            wifiSignalWasObserved = nextQuality.wifiSignalLevel != nil
            return false
        }
        let previous = quality
        quality = nextQuality
        let pathQualityChanged = previous.map {
            $0.expensive != nextQuality.expensive ||
                $0.constrained != nextQuality.constrained ||
                $0.supportsDns != nextQuality.supportsDns ||
                $0.supportsIpv4 != nextQuality.supportsIpv4 ||
                $0.supportsIpv6 != nextQuality.supportsIpv6 ||
                $0.cellularTypes != nextQuality.cellularTypes
        } ?? false
        var wifiSignalChanged = false
        if let nextWifiSignalLevel = nextQuality.wifiSignalLevel {
            wifiSignalChanged = wifiSignalWasObserved && wifiSignalLevel != nextWifiSignalLevel
            wifiSignalLevel = nextWifiSignalLevel
            wifiSignalWasObserved = true
        }
        return pathQualityChanged || wifiSignalChanged
    }
}

// What identifies the physical path a socket rides: the interfaces the path
// uses ("name:type"), their gateways, and their own local addresses
// (tunnelAddressIdentity). Each list is sorted, so equal paths compare equal.
struct TunnelPhysicalPathSignature: Equatable {
    var interfaces: [String] = []
    var gateways: [String] = []
    var addresses: [String] = []

    // A key for the quality tracker. Carries addresses, so it is never logged.
    var identity: String {
        "interfaces=\(interfaces.joined(separator: ","))|gateways=\(gateways.joined(separator: ","))|addresses=\(addresses.joined(separator: ","))"
    }
}

// One local address as path identity: IPv4 exactly, IPv6 by its /64, so a
// privacy address rotating inside its prefix is the same network. nil for
// loopback and IPv6 link-local, which identify no network.
func tunnelAddressIdentity(family: Int32, bytes: [UInt8]) -> String? {
    switch family {
    case AF_INET:
        guard bytes.count == 4, bytes[0] != 127 else { return nil }
        return bytes.map { String($0) }.joined(separator: ".")
    case AF_INET6:
        guard bytes.count == 16 else { return nil }
        // fe80::/10
        if bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80 { return nil }
        // :: and ::1
        if bytes[0..<15].allSatisfy({ $0 == 0 }) && bytes[15] <= 1 { return nil }
        let groups = stride(from: 0, to: 8, by: 2).map {
            String((UInt16(bytes[$0]) << 8) | UInt16(bytes[$0 + 1]), radix: 16)
        }
        return groups.joined(separator: ":") + "::/64"
    default:
        return nil
    }
}

// The local address identities of the named interfaces, sorted.
func tunnelInterfaceAddressIdentities(interfaceNames: Set<String>) -> [String] {
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0, let first = head else { return [] }
    defer { freeifaddrs(head) }
    var identities = Set<String>()
    for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
        guard let address = entry.pointee.ifa_addr,
              interfaceNames.contains(String(cString: entry.pointee.ifa_name)) else { continue }
        let family = Int32(address.pointee.sa_family)
        let bytes: [UInt8]
        switch family {
        case AF_INET:
            bytes = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                withUnsafeBytes(of: $0.pointee.sin_addr) { Array($0) }
            }
        case AF_INET6:
            bytes = address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                withUnsafeBytes(of: $0.pointee.sin6_addr) { Array($0) }
            }
        default:
            continue
        }
        if let identity = tunnelAddressIdentity(family: family, bytes: bytes) {
            identities.insert(identity)
        }
    }
    return identities.sorted()
}

// The hard half of the physical path monitor: which path is settled, whether
// the path went unusable since, and which settle timer still owns the latest
// update. Pure so its transitions are unit tested; the extension keeps it on
// the path monitor's queue. Quality-only signals (radio type, Wi-Fi bars)
// never touch it, so they cannot postpone a hard change.
struct TunnelPhysicalPathTransition {
    enum Outcome: Equatable {
        // the first usable path: nothing on it to recover
        case baseline
        case unchanged
        // the same network, reported in more detail: its gateways late
        // (inside lateGatewayGrace of the path appearing or changing), or an
        // address added in a family already in use. Nothing to recover.
        case refined
        // restored: the path was unusable in between
        case changed(restored: Bool)
    }

    // Why the last settle changed or refined the path, for its log line.
    enum Cause: String {
        case unavailable
        case interfaces
        // an address in use is gone: the sockets bound to it are dead
        case address
        // an address family that was not there before can be dialed now
        case family
        case gateway
        case lateGateway = "late-gateway"
        case addressAdded = "address-added"
    }

    private(set) var stableSignature: TunnelPhysicalPathSignature?
    private(set) var pendingSignature: TunnelPhysicalPathSignature?
    private(set) var generation: UInt64 = 0
    private(set) var lastCause: Cause?
    private var unavailable = false
    // when the path last appeared or changed (systemUptime)
    private var lastChangeAt: TimeInterval?
    let lateGatewayGrace: TimeInterval

    init(lateGatewayGrace: TimeInterval = TunnelRecoveryTiming().lateGatewayGrace) {
        self.lateGatewayGrace = lateGatewayGrace
    }

    // An unusable path strands every socket on the old one -- including the
    // failing dials of a tunnel that started with no network at all -- so the
    // next usable path recovers even when its signature is the same.
    mutating func observeUnavailable() -> UInt64 {
        unavailable = true
        pendingSignature = nil
        generation &+= 1
        return generation
    }

    // A usable path. Returns the generation its settle timer must own, or nil
    // when this exact path is already settling: a repeated update (a
    // defaultPath re-check, a property-only change) keeps the running timer.
    mutating func observeUsable(signature: TunnelPhysicalPathSignature) -> UInt64? {
        guard pendingSignature != signature else { return nil }
        pendingSignature = signature
        generation &+= 1
        return generation
    }

    func isCurrent(_ generation: UInt64) -> Bool {
        generation == self.generation
    }

    // The settle timer for `generation` fired at `at` (systemUptime); nil when
    // a later update owns it.
    mutating func settle(
        _ generation: UInt64,
        signature: TunnelPhysicalPathSignature,
        at: TimeInterval
    ) -> Outcome? {
        guard isCurrent(generation), pendingSignature == signature else { return nil }
        let outcome: Outcome
        let cause: Cause?
        if unavailable {
            (outcome, cause) = (.changed(restored: true), .unavailable)
        } else if let stableSignature {
            (outcome, cause) = classify(from: stableSignature, to: signature, at: at)
        } else {
            (outcome, cause) = (.baseline, nil)
        }
        switch outcome {
        case .baseline, .changed:
            lastChangeAt = at
        case .unchanged, .refined:
            break
        }
        lastCause = cause
        pendingSignature = nil
        stableSignature = signature
        unavailable = false
        return outcome
    }

    private func classify(
        from old: TunnelPhysicalPathSignature,
        to new: TunnelPhysicalPathSignature,
        at: TimeInterval
    ) -> (Outcome, Cause?) {
        guard old != new else { return (.unchanged, nil) }
        if old.interfaces != new.interfaces {
            return (.changed(restored: false), .interfaces)
        }
        let oldAddresses = Set(old.addresses)
        let newAddresses = Set(new.addresses)
        // Wi-Fi A to B on the same interface, often behind the same gateway
        // address: only the address moves
        if !oldAddresses.isSubset(of: newAddresses) {
            return (.changed(restored: false), .address)
        }
        // a transport pinned to a family that had no address failed its dial
        // and is backing off; the kick lets it dial now
        let family = { (identity: String) in identity.contains(":") ? 6 : 4 }
        if !Set(newAddresses.map(family)).isSubset(of: Set(oldAddresses.map(family))) {
            return (.changed(restored: false), .family)
        }
        if old.gateways != new.gateways {
            if let lastChangeAt, at - lastChangeAt < lateGatewayGrace {
                return (.refined, .lateGateway)
            }
            return (.changed(restored: false), .gateway)
        }
        return (.refined, .addressAdded)
    }
}

// Shared debounce work distinguishes a settings-only nudge from an actual
// path recovery. Cancellation/supersession is admitted before every effect.
@discardableResult
func performTunnelRecovery(
    changeTransport: Bool,
    isCurrent: () -> Bool,
    restoreDestination: () throws -> Void,
    networkChanged: () -> Void,
    reconcileReadiness: () -> Void
) throws -> Bool {
    guard isCurrent() else { return false }
    if changeTransport {
        try restoreDestination()
        guard isCurrent() else { return false }
        networkChanged()
    }
    guard isCurrent() else { return false }
    reconcileReadiness()
    return true
}

// Matches the existing immutable shared-history ordering. Startup can include
// its profile candidate in memory without writing a speculative Keychain item.
struct TunnelStartupJwtCandidate {
    let account: String
    let byJwt: String
    let issuedAt: Int64?
    let expiresAt: Int64?

    static func freshest(
        _ candidates: [TunnelStartupJwtCandidate],
        now: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> TunnelStartupJwtCandidate? {
        candidates.max { lhs, rhs in
            isPreferred(rhs, over: lhs, now: now)
        }
    }

    static func isPreferred(
        _ lhs: TunnelStartupJwtCandidate,
        over rhs: TunnelStartupJwtCandidate,
        now: Int64
    ) -> Bool {
        let lhsExpired = lhs.expiresAt.map { $0 <= now } ?? false
        let rhsExpired = rhs.expiresAt.map { $0 <= now } ?? false
        if lhsExpired != rhsExpired { return !lhsExpired }
        let lhsIssuedAt = lhs.issuedAt ?? Int64.min
        let rhsIssuedAt = rhs.issuedAt ?? Int64.min
        if lhsIssuedAt != rhsIssuedAt { return lhsIssuedAt > rhsIssuedAt }
        let lhsExpiresAt = lhs.expiresAt ?? Int64.min
        let rhsExpiresAt = rhs.expiresAt ?? Int64.min
        if lhsExpiresAt != rhsExpiresAt { return lhsExpiresAt > rhsExpiresAt }
        return lhs.account > rhs.account
    }
}

func selectTunnelStartupClient(
    configured: TunnelStartupJwtCandidate?,
    persisted: [TunnelStartupJwtCandidate],
    now: Int64 = Int64(Date().timeIntervalSince1970)
) -> String? {
    var candidates = persisted
    if let configured { candidates.append(configured) }
    return TunnelStartupJwtCandidate.freshest(candidates, now: now)?.byJwt
}

// One result-bearing auth generation. An absent store can be seeded; a
// nonempty store without a stable instance cannot authorize a destructive reset.
struct TunnelLocalAuthIdentitySnapshot {
    let isEmpty: Bool
    let instanceId: String?
    var knownClientOwnerConflict: Bool = false
    // The stored client and the configured one name the same network. Only
    // then may a reset keep the stored device identity; see
    // prepareTunnelLocalAuthState.
    var sameNetwork: Bool = false
}

enum TunnelLocalAuthIdentityError: Error {
    case unavailable
    case incomplete
    case superseded
}

// A renewable credential does not select the owner of persisted routing state.
// Only a coherent, different stable instance or known client-owner conflict
// authorizes clearing that state.
func tunnelLocalStateRequiresReset(
    snapshot: TunnelLocalAuthIdentitySnapshot,
    configuredInstanceId: String
) throws -> Bool {
    guard !configuredInstanceId.isEmpty else {
        throw TunnelLocalAuthIdentityError.incomplete
    }
    if snapshot.isEmpty {
        return false
    }
    guard let storedInstanceId = snapshot.instanceId, !storedInstanceId.isEmpty else {
        throw TunnelLocalAuthIdentityError.incomplete
    }
    return storedInstanceId != configuredInstanceId || snapshot.knownClientOwnerConflict
}

// Read-only auth selection and an authorized reset precede construction. The
// SDK commits auth at successful publication; later consumers must read the
// constructed device's client, which may supersede this preliminary selection.
//
// A reset keeps the stored device identity only for the same network. The
// app's instance changes when it signs in again after its auth was wiped, and
// a sign-out it could not tell this process about (the tunnel was not running)
// looks the same, so the stored identity may be the signed-out network's:
// unless both clients name the same network, it is cleared too
// (clearStaleIdentity) and the configured network starts on a new one (owner
// decision 2026-10-05: logout must not cross contaminate other networks).
func prepareTunnelLocalAuthState<Session>(
    configuredInstanceId: String,
    readAuthIdentity: () throws -> TunnelLocalAuthIdentitySnapshot,
    clearStaleState: () throws -> Void,
    // the tunnel passes its LocalState logout; a caller without a store to
    // clear (a pure test of the other steps) passes nothing
    clearStaleIdentity: () throws -> Void = {},
    selectClientJwt: () throws -> String,
    startSession: (String) throws -> Session
) throws -> Session {
    let snapshot = try readAuthIdentity()
    if try tunnelLocalStateRequiresReset(
        snapshot: snapshot,
        configuredInstanceId: configuredInstanceId
    ) {
        try clearStaleState()
        if !snapshot.sameNetwork {
            try clearStaleIdentity()
        }
    }
    let selectedClientJwt = try selectClientJwt()
    return try startSession(selectedClientJwt)
}

// The caller already owns device+manager cleanup. RPC must succeed before any
// restart handoff is published, and the device supplies the accepted client.
func finishTunnelLocalAuthSession(
    configureRpc: () throws -> Void,
    publishedClientJwt: () -> String,
    publishClient: (String) throws -> Void
) throws {
    try configureRpc()
    let clientJwt = publishedClientJwt()
    guard !clientJwt.isEmpty else {
        throw TunnelLocalAuthIdentityError.unavailable
    }
    try publishClient(clientJwt)
}

// Native intent is admitted before SDK replay. Auth that was initially empty
// cannot adopt orphan preferences just because construction seeded new auth.
// Autosave is explicit and must precede every subsequent intent/RPC mutation.
func loadTunnelPreferences<Result>(
    intent: TunnelDestinationIntent,
    loadOwnedPreferences: Bool,
    isCurrent: () throws -> Bool,
    persistDisconnect: () throws -> Void,
    load: () throws -> Result,
    enableAutoSave: () throws -> Void,
    report: (String, String) -> Void = { _, _ in }
) throws -> Result? {
    guard try isCurrent() else { throw TunnelLocalAuthIdentityError.superseded }
    if intent == .disconnect {
        do {
            try persistDisconnect()
            report("destination-persist", "completed")
        } catch {
            report("destination-persist", "failed")
            throw error
        }
    }
    guard try isCurrent() else { throw TunnelLocalAuthIdentityError.superseded }
    let result: Result?
    if loadOwnedPreferences {
        report("preferences-load", "started")
        do {
            result = try load()
            report("preferences-load", "completed")
        } catch {
            report("preferences-load", "failed")
            throw error
        }
    } else {
        result = nil
        report("preferences-load", "skipped-unowned")
    }
    guard try isCurrent() else { throw TunnelLocalAuthIdentityError.superseded }
    do {
        try enableAutoSave()
        report("auto-save", "enabled")
    } catch {
        report("auto-save", "failed")
        throw error
    }
    guard try isCurrent() else { throw TunnelLocalAuthIdentityError.superseded }
    return result
}

// These inputs are already scoped to the accepted owner by the caller. In
// particular, an old/unscoped connect request is .none, never .connect.
enum TunnelDestinationIntent: Equatable {
    case none
    case connect
    case disconnect
}

enum TunnelDestinationStage: String {
    case saved
    case sharedDefault = "shared-default"
    case sharedBestAvailable = "shared-best-available"
    case explicitDisconnect = "explicit-disconnect"
    case localOnly = "local-only"
}

struct TunnelDestinationPlan<Location> {
    let location: Location?
    let stage: TunnelDestinationStage
}

// Select from the SDK's explicitly loaded, accepted state. The operation-bearing
// apply closure uses the SDK's checked save-before-live mutation; native code
// never recreates a separate preference writer or persistence listener here.
@discardableResult
func restoreTunnelDestination<Location>(
    intent: TunnelDestinationIntent,
    savedLocationHasCurrentOwner: Bool,
    loadSaved: () throws -> Location?,
    loadDefault: () throws -> Location?,
    bestAvailable: () -> Location,
    isCurrent: () -> Bool,
    apply: (TunnelDestinationPlan<Location>) throws -> Void,
    report: (String, String) -> Void = { _, _ in }
) throws -> TunnelDestinationPlan<Location> {
    let plan: TunnelDestinationPlan<Location>
    if intent == .disconnect {
        plan = TunnelDestinationPlan(location: nil, stage: .explicitDisconnect)
    } else {
        let saved: Location?
        if savedLocationHasCurrentOwner {
            do {
                saved = try loadSaved()
                report("saved-load", saved == nil ? "missing" : "present")
            } catch {
                report("saved-load", "failed")
                throw error
            }
        } else {
            saved = nil
        }
        if let saved {
            plan = TunnelDestinationPlan(location: saved, stage: .saved)
        } else if intent == .connect {
            let defaultLocation: Location?
            if savedLocationHasCurrentOwner {
                do {
                    defaultLocation = try loadDefault()
                    report("default-load", defaultLocation == nil ? "missing" : "present")
                } catch {
                    report("default-load", "failed")
                    throw error
                }
            } else {
                defaultLocation = nil
            }
            if let defaultLocation {
                plan = TunnelDestinationPlan(location: defaultLocation, stage: .sharedDefault)
            } else {
                plan = TunnelDestinationPlan(location: bestAvailable(), stage: .sharedBestAvailable)
            }
        } else {
            plan = TunnelDestinationPlan(location: nil, stage: .localOnly)
        }
    }
    guard isCurrent() else { throw TunnelLocalAuthIdentityError.superseded }
    try apply(plan)
    report("consumer", plan.location == nil ? "local" : "accepted")
    return plan
}

// The packet tunnel's path and recovery timing, in seconds. Each default lives
// here; the provider owns one instance, so a test or caller can run with its
// own values.
struct TunnelRecoveryTiming: Equatable {
    // A physical path must hold this long before it is evaluated, so a
    // Wi-Fi/cellular transition burst settles into one decision. 0 evaluates
    // every update.
    var pathSettleDelay: TimeInterval = 0.350
    // The shortest time between two transport kicks. A kick inside it is
    // postponed to its end, never dropped; 0 kicks every settled change.
    var minimumKickInterval: TimeInterval = 2
    // The shortest time between two path-driven destination recoveries (the
    // auth and destination re-check after a kick); 0 admits every one.
    var minimumPathRecoveryInterval: TimeInterval = 2
    // NEProvider.defaultPath can lead the path monitor; its change re-checks
    // the monitor's path again after this.
    var defaultPathRecheckDelay: TimeInterval = 0.5
    // After a wake the window gets this long before an empty one is recovered.
    var wakeHealthGrace: TimeInterval = 5
    // A gateway-only change on the same interfaces and addresses this soon
    // after the path appeared or changed is the late half of that change (an
    // attach can report its gateway seconds after its interface), so it does
    // not kick again. 0 kicks on every gateway change.
    var lateGatewayGrace: TimeInterval = 5
    // A failed settings apply retries once after this.
    var settingsRetryDelay: TimeInterval = 0.350
    // How long startup and destination recovery wait on auth before
    // reporting the wait; the work itself is never abandoned.
    var authObservationDeadline: TimeInterval = 15
    // The Wi-Fi signal sampler's cadence and leeway (iOS). A low cadence:
    // only a bar crossing matters. 0 samples once, at start.
    var wifiQualitySampleInterval: TimeInterval = 5
    var wifiQualitySampleLeeway: TimeInterval = 1
}

enum TunnelReadiness: String {
    case local
    case establishing
    case connected
}

// The first observation always produces an action, including false -> false.
// Provider presence is not claimed as DNS ownership or end-to-end health.
func tunnelReadiness(
    connectIntended: Bool,
    consumerPresent: Bool,
    providerCount: Int
) -> TunnelReadiness {
    guard connectIntended || consumerPresent else { return .local }
    return consumerPresent && providerCount > 0 ? .connected : .establishing
}

enum TunnelWakeAction: Equatable {
    case local
    case restoreDestination
    case probeExisting
    case recoverTransport
    case coveredByPathRecovery
}

// An empty consumer window cannot be healthy merely because a probe had no
// exits to schedule. Path recovery covers transport work, not a missing client.
func tunnelWakeAction(
    connectIntended: Bool,
    destinationPresent: Bool,
    consumerPresent: Bool,
    providerCount: Int,
    afterGrace: Bool,
    pathRecoveryAlreadyRequested: Bool
) -> TunnelWakeAction {
    if connectIntended && (!destinationPresent || !consumerPresent) { return .restoreDestination }
    if !connectIntended && !consumerPresent { return .local }
    if pathRecoveryAlreadyRequested { return .coveredByPathRecovery }
    if afterGrace && providerCount <= 0 { return .recoverTransport }
    return .probeExisting
}

/// What the extension does when the app asks it to reconnect in place
/// (TunnelReconnectRequest): the app's health check found the tunnel unhealthy
/// past its grace, and while the tunnel holds the device's traffic the app no
/// longer stops it to recover (connect CODESTYLE.md, "Connected apps hold
/// traffic until a provider is available"). Everything here happens inside the
/// running process. The tunnel's network settings, and so its routes, stay as
/// they are, and the device's traffic waits in the tunnel meanwhile.
struct TunnelAppReconnectPlan: Equatable {
    /// Open the device rpc listener again: the app could not reach it.
    var reopenRpc = false
    /// Rebuild the intended destination's missing consumer, as a wake does.
    var restoreDestination = false
    /// Kick the transports: every platform transport dials again.
    var kickTransports = false
    /// Build the destination's connection again: it has no provider.
    var rebuildConnection = false
}

/// The plan for an app reconnect from the extension's own state, since the
/// app sees the tunnel only through the rpc. A destination with providers is
/// left alone: rebuilding it would drop flows that work. With no connect
/// intended and no destination (the kill switch with no connection), there is
/// no connection to rebuild: the tunnel blocks by design. A session whose
/// start is still running (a connecting tunnel, `sessionStarted` false) has
/// no rpc or destination to touch yet, and only its transports are kicked,
/// which a stalled sign-in dials over; the start itself is never abandoned.
func tunnelAppReconnectPlan(
    sessionStarted: Bool = true,
    rpcUnreachable: Bool,
    connectIntended: Bool,
    destinationPresent: Bool,
    consumerPresent: Bool,
    providerCount: Int
) -> TunnelAppReconnectPlan {
    var plan = TunnelAppReconnectPlan()
    guard sessionStarted else {
        plan.kickTransports = true
        return plan
    }
    plan.reopenRpc = rpcUnreachable
    if connectIntended && (!destinationPresent || !consumerPresent) {
        plan.restoreDestination = true
    } else if destinationPresent && providerCount <= 0 {
        plan.kickTransports = true
        plan.rebuildConnection = true
    }
    return plan
}

/// Whether the extension serves a device rpc session the app hands it in
/// place (TunnelRpcSessionRequest). Only for the tunnel's own instance, and
/// never one that weakens the rpc: the server key and the pinned client
/// certificate are both required (an empty one would listen unencrypted or
/// without mutual TLS), and the listener stays on IPv4 loopback, as the app's
/// own session check requires (RpcSession.validationError).
func tunnelRpcSessionRequestIsServed(
    configuredInstanceId: String?,
    requestInstanceId: String,
    serverPem: String,
    clientCertPem: String,
    hostPort: String
) -> Bool {
    guard let configuredInstanceId, !configuredInstanceId.isEmpty,
          configuredInstanceId == requestInstanceId,
          !serverPem.isEmpty, !clientCertPem.isEmpty else {
        return false
    }
    let loopback = "127.0.0.1:"
    guard hostPort.hasPrefix(loopback),
          let port = Int(hostPort.dropFirst(loopback.count)),
          (1...65_535).contains(port) else {
        return false
    }
    return true
}

/// Whether the extension starts, in place, the session of a provider
/// configuration the app hands it (TunnelSessionRestartRequest): every key a
/// start reads is there, and its rpc session passes the same check as an
/// in-place rpc session (tunnelRpcSessionRequestIsServed), for its own
/// instance. The start checks the credentials themselves, as it does for the
/// profile's.
func tunnelSessionRestartConfigurationIsServed(_ configuration: [String: String]) -> Bool {
    guard let instanceId = configuration["instance_id"], !instanceId.isEmpty,
          let byJwt = configuration["by_jwt"], !byJwt.isEmpty,
          let networkSpace = configuration["network_space"], !networkSpace.isEmpty else {
        return false
    }
    return tunnelRpcSessionRequestIsServed(
        configuredInstanceId: instanceId,
        requestInstanceId: instanceId,
        serverPem: configuration["rpc_server_pem"] ?? "",
        clientCertPem: configuration["rpc_client_pem"] ?? "",
        hostPort: configuration["rpc_listen_hostport"] ?? ""
    )
}

/// The addresses and DNS servers of the last network settings plan that
/// captured, which a later start applies before its device exists
/// (tunnelEarlyCaptureApplies, Capture at Connect, owner 2026-12-16). The IPv4
/// address is the device's: chosen at device creation to avoid the local
/// networks, so not known before it.
struct TunnelEarlyCaptureInputs: Codable, Equatable {
    var ipv4Address: String
    var ipv6Address: String
    var ipv6PrefixLength: Int
    var dnsServers: [String]
}

/// Where this process keeps the last capture plan's inputs: its own defaults
/// (the system extension runs as root, with its own).
enum TunnelEarlyCaptureStore {
    static let key = "network.ur.tunnel-early-capture"

    static func load(from defaults: UserDefaults = .standard) -> TunnelEarlyCaptureInputs? {
        guard let data = defaults.data(forKey: key) else {
            return nil
        }
        return try? JSONDecoder().decode(TunnelEarlyCaptureInputs.self, from: data)
    }

    /// Writes only a change: plans are made on every readiness change.
    static func save(_ inputs: TunnelEarlyCaptureInputs, to defaults: UserDefaults = .standard) {
        guard load(from: defaults) != inputs,
              let data = try? JSONEncoder().encode(inputs) else {
            return
        }
        defaults.set(data, forKey: key)
    }
}

/// The interface names a tunnel takes, which are never the local networks the
/// tunnel's IPv4 subnet must avoid: connect's own list
/// (control_family.go controlFamilyTunnelInterfacePrefixes), and loopback.
let tunnelNonLocalInterfacePrefixes = ["utun", "tun", "tap", "urnet", "URnetwork", "ipsec", "ppp", "wg", "lo"]

/// Whether the tunnel's IPv4 subnet (its /24, as the settings builder
/// assigns it) overlaps none of the device's local IPv4 networks
/// (`localNetworks`, "a.b.c.d/len"). The device picks its address to avoid
/// them when it is created; an early plan from the last start's address must
/// not take a local subnet the device has moved onto since, or that subnet's
/// hosts would be cut off until the device's own plan replaced it.
func tunnelEarlyCaptureSubnetIsFree(ipv4Address: String, localNetworks: [String]) -> Bool {
    func parse(_ text: Substring) -> UInt32? {
        let parts = text.split(separator: ".")
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard let byte = UInt8(part) else { return nil }
            value = value << 8 | UInt32(byte)
        }
        return value
    }
    guard let address = parse(Substring(ipv4Address)) else {
        return false
    }
    let tunnelMask: UInt32 = 0xFFFF_FF00
    let tunnelNetwork = address & tunnelMask
    for network in localNetworks {
        let pieces = network.split(separator: "/")
        guard pieces.count == 2, let base = parse(pieces[0]),
              let length = Int(pieces[1]), (0...32).contains(length) else {
            continue
        }
        let mask: UInt32 = length == 0 ? 0 : UInt32.max << UInt32(32 - length)
        // two prefixes overlap when the shorter one contains the other's base
        let shared = mask & tunnelMask
        if base & shared == tunnelNetwork & shared {
            return false
        }
    }
    return true
}

/// Whether a start applies the early capture plan: routes before the device
/// is built and before the start's network work (on macOS before the client
/// lease too), so a connect's traffic waits in the tunnel for the seconds the
/// start takes instead of taking the ordinary route (Capture at Connect, owner
/// 2026-12-16). Only a start for a connect this device intends (the shared
/// intent, for its own instance): a tunnel started only to provide takes no
/// traffic, and the kill switch is the device's to decide, from its state.
/// Never over settings this process has applied already (an in-place session
/// restart keeps them). The addresses are tunnelEarlyCaptureInputs': the last
/// capture plan's, or the sdk's defaults when there is none or its subnet is
/// local now. The device's own plan replaces it once the device is up.
func tunnelEarlyCaptureApplies(
    connectIntended: Bool,
    settingsAlreadyApplied: Bool
) -> Bool {
    connectIntended && !settingsAlreadyApplied
}

/// The host of every tunnel IPv4 address (connect tun.go
/// tunnelLocalIpv4Host).
let tunnelDefaultIpv4Host = 150

/// The IPv6 address every device gives its tunnel (connect tun.go
/// TunnelLocalAddressIpv6, sdk tunnel_address_ipv6.go). The sdk exports it
/// only through a device, which an early capture does not have yet
/// (test-hold-traffic_test.go reads it from connect).
let tunnelDefaultIpv6Address = "fd00:7572:6e65::2"

/**
 * The IPv4 address a device gives its tunnel, by connect's own rule (tun.go
 * TunnelLocalIpv4): host 150 of the smallest 10.a.b.0/24 that overlaps none of
 * `localNetworks` ("a.b.c.d/len"), else 10.0.0.150. The sdk exports the rule
 * only through a device, which an early capture does not have yet. The
 * device reads the interfaces again when it is built, its own tunnel's
 * included, so its address can differ from this one; its plan then replaces
 * the early one.
 */
func tunnelDefaultIpv4Address(localNetworks: [String]) -> String {
    for a in 0..<256 {
        for b in 0..<256 {
            let address = "10.\(a).\(b).\(tunnelDefaultIpv4Host)"
            if tunnelEarlyCaptureSubnetIsFree(ipv4Address: address, localNetworks: localNetworks) {
                return address
            }
        }
    }
    return "10.0.0.\(tunnelDefaultIpv4Host)"
}

/**
 * The addresses and DNS servers of a start's early capture, and of a start that
 * holds a connect the start gate is deciding (owner 2026-12-18, "Fix all
 * closable"). The last capture plan's (`saved`), so the device's own plan
 * usually changes nothing; with none saved (the process never captured), the
 * sdk's defaults: connect's tunnel address rule, the fixed IPv6 address, and
 * the DNS stand-ins (`defaultDnsServers`, sdk GetDefaultTunnelDnsAddressIpv4
 * and Ipv6), which the tunnel's default routes take. A saved address whose
 * subnet is local now moves by the same rule, so the local network's hosts
 * stay reachable; a saved plan with no DNS takes the stand-ins, so no query
 * leaves on the local network's resolver while the start holds. Before
 * 2026-12-18 such a start captured nothing until its device was up.
 */
func tunnelEarlyCaptureInputs(
    saved: TunnelEarlyCaptureInputs?,
    localIpv4Networks: [String],
    ipv6PrefixLength: Int,
    defaultDnsServers: [String]
) -> TunnelEarlyCaptureInputs {
    guard var inputs = saved else {
        return TunnelEarlyCaptureInputs(
            ipv4Address: tunnelDefaultIpv4Address(localNetworks: localIpv4Networks),
            ipv6Address: tunnelDefaultIpv6Address,
            ipv6PrefixLength: ipv6PrefixLength,
            dnsServers: defaultDnsServers
        )
    }
    if !tunnelEarlyCaptureSubnetIsFree(ipv4Address: inputs.ipv4Address, localNetworks: localIpv4Networks) {
        inputs.ipv4Address = tunnelDefaultIpv4Address(localNetworks: localIpv4Networks)
    }
    if inputs.dnsServers.isEmpty {
        inputs.dnsServers = defaultDnsServers
    }
    return inputs
}

/**
 * A running session's connect hold (owner 2026-12-18, "Fix all closable";
 * connect CODESTYLE.md, "Capture starts at Connect"). The app asks for it when
 * the user connects while the tunnel runs only to provide (iOS): while the sdk's
 * start gate reads a stale balance, and at once for a connect the gate admits,
 * so the capture never waits on the sdk's connect round trips. While it holds,
 * the session's plan captures (its default routes, and the DNS stand-ins when
 * the device claims none), and the packets the tunnel reads are dropped: with
 * no destination the device would send them out through its local nat, the
 * ordinary route. It ends when the device has a destination (the connect),
 * when the app releases it (the gate refused, or the wait ended), at its
 * expiry (an app that never came back), and with the session. Safe for
 * concurrent use: the packet reads check it per batch.
 */
final class TunnelConnectHold: @unchecked Sendable {
    private let stateLock = NSLock()
    private var generation: UInt64 = 0
    private var holding = false

    var isHolding: Bool {
        stateLock.withLock { holding }
    }

    /// Holds, or renews the hold; returns the generation its expiry ends.
    func begin() -> UInt64 {
        stateLock.withLock {
            generation &+= 1
            holding = true
            return generation
        }
    }

    /// Ends the hold; returns whether it held.
    @discardableResult
    func end() -> Bool {
        stateLock.withLock {
            let held = holding
            holding = false
            generation &+= 1
            return held
        }
    }

    /// Ends the hold `generation` began, unless it ended or a newer one began;
    /// returns whether it ended it.
    func expire(_ generation: UInt64) -> Bool {
        stateLock.withLock {
            guard holding, self.generation == generation else {
                return false
            }
            holding = false
            return true
        }
    }
}

/// What a running session does with the app's connect hold request
/// (TunnelConnectHoldRequest).
enum TunnelConnectHoldStep: Equatable {
    /// Hold: capture, the DNS stand-ins, packets dropped.
    case begin
    /// Release: the device's own plan again.
    case end
    /// The device has its destination already: it holds by itself.
    case destinationPresent
    /// No session runs to hold in.
    case noSession
}

func tunnelConnectHoldStep(hold: Bool, sessionStarted: Bool, destinationPresent: Bool) -> TunnelConnectHoldStep {
    guard sessionStarted else {
        return .noSession
    }
    guard hold else {
        return .end
    }
    return destinationPresent ? .destinationPresent : .begin
}

/// The DNS servers of a session's plan: the device's (tunnelOwnedDnsServers),
/// none when the plan does not capture, and the stand-ins while a connect hold
/// captures with none claimed.
func tunnelPlanDnsServers(
    capture: Bool,
    connectHeld: Bool,
    deviceServers: [String],
    standIns: [String]
) -> [String] {
    guard capture else {
        return []
    }
    if connectHeld && deviceServers.isEmpty {
        return standIns
    }
    return deviceServers
}

/// How long a connect hold lasts with no answer from the app: the start gate
/// reads for at most 5 s, so only an app that died while it waited leaves a
/// hold this long. Then it follows the kill switch, as a hold no app comes back
/// for does (connect CODESTYLE.md, 2 minutes).
let tunnelConnectHoldLimit: TimeInterval = 120

// The tunnel claims DNS only when the sdk says a query to its stand-ins is
// answered or held (SdkDeviceLocal.getTunnelDnsClaimed): while the
// interceptor runs, and while the kill switch holds traffic with no exit, when
// a query waits in the tunnel like every other packet. Local mode leaves DNS
// to the existing OS configuration instead of claiming a mask that the
// extension cannot answer. Before, only the interceptor claimed it, so with
// the kill switch on and no exit the tunnel captured everything but left the
// system on the local network's resolver, outside the tunnel, and every
// lookup went to the local network in the clear (sdk
// TestTunnelDnsClaimedWhileTheKillSwitchHoldsTraffic).
func tunnelOwnedDnsServers(dnsClaimed: Bool, advertised: [String]) -> [String] {
    dnsClaimed ? advertised : []
}

// The SDK close join cancels immediately in the common case. The short bound
// keeps NetworkExtension's completion edge unconditional if a native worker is
// stuck, while still making a clean stop's final log flush a true lifecycle
// boundary.
let tunnelStopCloseJoinTimeoutMilliseconds: Int64 = 250

enum TunnelStopReasonKind {
    case userDisabled
    case superseded
    case appUpdate
    case failure
    case other
}

func tunnelStopReasonClass(_ kind: TunnelStopReasonKind) -> String {
    switch kind {
    case .userDisabled: return "user-disabled"
    case .superseded: return "superseded"
    case .appUpdate: return "app-update"
    case .failure: return "failure"
    case .other: return "other"
    }
}

// Persist the successful startup edge before NetworkExtension can replace a
// process that has already reported the tunnel ready.
func finishTunnelStartup(
    recordOutcome: () -> Void,
    flushLogs: () -> Void,
    completion: () -> Void
) {
    recordOutcome()
    flushLogs()
    completion()
}

// NetworkExtension may reap the process as soon as its stop completion returns.
// Keep the sequence synchronous and join only through the bounded mobile SDK
// API. A timeout is recorded, then completion still runs unconditionally.
func finishTunnelStop(
    cleanup: () -> Void,
    joinCleanup: () -> Bool,
    reportCleanupJoin: (Bool) -> Void,
    sampleFinalState: () -> Void,
    flushLogs: () -> Void,
    completion: () -> Void
) {
    cleanup()
    reportCleanupJoin(joinCleanup())
    sampleFinalState()
    flushLogs()
    completion()
}
