//
//  SidecarLifecycleTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * The app's connection to the sidecar over a fake runtime: when it opens and
 * closes, what it enrolls, what it drops, and what the screens may see. The
 * main queue is a list of blocks the test runs, so a late answer is one the
 * test runs late.
 */
@MainActor
struct SidecarLifecycleTests {

    private static let networkA = "01234567-89ab-cdef-0123-456789abcdef"
    private static let networkB = "fedcba98-7654-3210-fedc-ba9876543210"

    // MARK: opening

    @Test func opensOnlyWithTheGateOpenANetworkSignedInAndTheAppInFront() {
        let world = World()
        #expect(world.host.state == .off)
        world.host.setGateOpen(true)
        #expect(world.host.state == .notSignedIn)
        world.host.setAccount(world.account(Self.networkA))
        #expect(world.host.state == .paused)
        #expect(world.runtime.opens.isEmpty)
        world.host.setForeground(true)
        #expect(world.runtime.opens.map(\.instance) == ["0123456789abcdef0123456789abcdef"])
        #expect(world.host.state == .starting)
    }

    @Test func aClosedGateOpensNothing() {
        let world = World()
        world.host.setAccount(world.account(Self.networkA))
        world.host.setForeground(true)
        world.run()
        #expect(world.runtime.opens.isEmpty)
        #expect(world.host.state == .off)
    }

    @Test func anInstanceIsTheNetworksThirtyTwoDigitsAndNothingElseNamesOne() {
        #expect(sidecarInstance(networkId: Self.networkA) == "0123456789abcdef0123456789abcdef")
        #expect(sidecarInstance(networkId: Self.networkA.uppercased()) == "0123456789abcdef0123456789abcdef")
        for bad in ["", "sam", "0123456789abcdef0123456789abcdef", "01234567-89ab-cdef-0123-456789abcde",
                    "01234567-89ab-cdef-0123-456789abcdeg", "01234567-89ab-cdef-0123-456789abcdé"] {
            #expect(sidecarInstance(networkId: bad) == nil)
        }
        let world = World()
        world.host.setGateOpen(true)
        world.host.setForeground(true)
        world.host.setAccount(world.account("sam"))
        #expect(world.runtime.opens.isEmpty)
        #expect(world.host.state.isOpenFailed)
        world.host.retry()
        #expect(world.host.state.isOpenFailed)
    }

    @Test func anOpenSessionGetsItsDeviceTheForegroundAndAClockCheckBeforeItIsRead() throws {
        let world = World()
        let session = try world.openSession(reading: .online)
        #expect(session.calls == ["forwarding", "foreground on", "clock", "read"])
        #expect(world.host.state == .online)
        #expect(world.host.ready?.session === session)
        #expect(world.host.detail.sidecarId == "sidecar-1")
    }

    @Test func aFailedOpenWaitsForTheNextForegroundOrThePerson() {
        let world = World()
        world.start(Self.networkA)
        world.runtime.fail(0, "state_dir_busy")
        world.run()
        #expect(world.host.state == .unavailable(code: SidecarUnavailableCode.openFailed, message: "state_dir_busy"))
        #expect(world.runtime.opens.count == 1)
        world.host.retry()
        #expect(world.runtime.opens.count == 2)
        world.runtime.fail(1, "again")
        world.run()
        world.host.setForeground(false)
        world.host.setForeground(true)
        #expect(world.runtime.opens.count == 3)
    }

    // MARK: background

    @Test func aPhonesSidecarStaysOpenInTheBackgroundWithItsWorkStopped() throws {
        let world = World()
        let session = try world.openSession(reading: .online)
        let ready = try #require(world.host.ready)
        session.calls = []
        world.host.setForeground(false)
        #expect(session.calls == ["foreground off"])
        #expect(world.host.state == .paused)
        // the screens keep what they drew for the way back
        #expect(world.host.ready?.id == ready.id)
        world.host.setForeground(true)
        #expect(session.calls == ["foreground off", "foreground on", "clock", "read"])
        #expect(world.host.state == .online)
        #expect(world.runtime.opens.count == 1)
    }

    @Test func aSidecarThatOpensAsTheAppLeavesStartsNoWorkUntilItIsBack() throws {
        let world = World()
        world.start(Self.networkA)
        world.host.setForeground(false)
        let session = world.runtime.succeed(0, reading: SidecarCoreReading(state: "unenrolled", enrollment: .notEnrolled))
        world.run()
        #expect(session.calls == ["forwarding", "foreground off", "clock", "read"])
        #expect(world.host.state == .paused)
        #expect(world.host.ready == nil)
        world.host.setForeground(true)
        world.run()
        #expect(session.calls.contains("enroll"))
    }

    @Test func nothingOpensInAPhonesBackground() {
        let world = World()
        world.host.setGateOpen(true)
        world.host.setAccount(world.account(Self.networkA))
        world.run()
        #expect(world.runtime.opens.isEmpty)
    }

    @Test func aMacsSidecarRunsInTheBackgroundAndOpensThere() throws {
        let world = World(runsInBackground: true)
        world.host.setGateOpen(true)
        world.host.setAccount(world.account(Self.networkA))
        world.runtime.succeed(0, reading: .online)
        world.run()
        #expect(world.host.state == .online)
        world.host.setForeground(true)
        world.host.setForeground(false)
        world.run()
        #expect(world.host.state == .online)
        #expect(world.host.ready != nil)
    }

    // MARK: closing

    @Test func aSignOutClosesItAndTheScreensLetGoFirst() throws {
        let world = World()
        let session = try world.openSession(reading: .online)
        var readyAtClose: Bool?
        session.onClose = { readyAtClose = world.host.ready != nil }
        world.host.setAccount(nil)
        #expect(readyAtClose == false)
        #expect(session.calls.last == "close")
        #expect(world.host.state == .notSignedIn)
    }

    @Test func aClosedGateAndTheHostsEndCloseIt() throws {
        for close in [{ (host: Host) in host.setGateOpen(false) }, { (host: Host) in host.end() }] {
            let world = World()
            let session = try world.openSession(reading: .online)
            close(world.host)
            #expect(session.calls.last == "close")
            #expect(world.host.state == .off)
            world.host.setForeground(false)
            world.host.setForeground(true)
            #expect(world.runtime.opens.count == 1)
        }
    }

    @Test func aSecondSidecarOfANetworkWaitsForTheFirstsCloseToSettle() throws {
        let world = World()
        let session = try world.openSession(reading: .online)
        world.host.setAccount(world.account(Self.networkA, client: "client-2"))
        #expect(world.runtime.opens.count == 1)
        #expect(world.host.state == .starting)
        #expect(world.host.ready == nil)
        session.settleClose()
        world.run()
        #expect(world.runtime.opens.count == 2)
    }

    @Test func anotherNetworkDoesNotWaitForTheFirst() throws {
        let world = World()
        _ = try world.openSession(reading: .online)
        world.host.setAccount(world.account(Self.networkB))
        #expect(world.runtime.opens.map(\.instance) == [
            "0123456789abcdef0123456789abcdef", "fedcba9876543210fedcba9876543210",
        ])
    }

    @Test func aSidecarThatOpensTooLateClosesAndHoldsTheNextUntilItSettles() {
        let world = World()
        world.start(Self.networkA)
        world.host.setAccount(world.account(Self.networkA, client: "client-2"))
        #expect(world.runtime.opens.count == 1)
        let late = world.runtime.succeed(0, reading: .online)
        world.run()
        #expect(late.calls == ["close"])
        #expect(world.host.ready == nil)
        #expect(world.runtime.opens.count == 1)
        late.settleClose()
        world.run()
        #expect(world.runtime.opens.count == 2)
    }

    @Test func aSidecarThatOpensAfterTheHostIsGoneCloses() {
        let runtime = FakeRuntime()
        let queue = Queue()
        var host: Host? = Host(runtime: runtime, settings: World.settings(false), post: queue.post)
        host?.setGateOpen(true)
        host?.setForeground(true)
        host?.setAccount(SidecarAccount(networkId: Self.networkA, deviceClientId: "client-1", device: FakeDevice()))
        host = nil
        let session = runtime.succeed(0, reading: .online)
        queue.run()
        #expect(session.calls == ["close"])
    }

    // MARK: what is dropped

    @Test func anAnswerOfAnEarlierNetworkChangesNothing() throws {
        let world = World()
        let first = try world.openSession(reading: .online)
        first.answersReads = false
        first.listener?.onStateChanged()
        world.run()
        world.host.setAccount(world.account(Self.networkB))
        world.runtime.succeed(1, reading: SidecarCoreReading(state: "offline", sidecarId: "b", enrollment: .thisSignIn))
        world.run()
        first.answerRead(SidecarCoreReading(state: "revoked", sidecarId: "a", enrollment: .thisSignIn))
        first.listener?.onStateChanged()
        first.listener?.onClockChanged()
        first.calls = []
        world.run()
        #expect(world.host.state == .offline(reason: ""))
        #expect(world.host.detail.sidecarId == "b")
        #expect(first.calls.isEmpty)
    }

    @Test func aLateAnswerOfAnEnrollmentIsDropped() throws {
        let world = World()
        let session = try world.openSession(reading: SidecarCoreReading(state: "unenrolled", enrollment: .notEnrolled))
        world.host.setAccount(nil)
        session.answerEnroll(SidecarRefusal(code: "not_preview", message: "no"))
        world.run()
        #expect(world.host.state == .notSignedIn)
        #expect(world.host.detail.message.isEmpty)
    }

    @Test func changesDuringAReadReadOnceMoreAndNoOftener() throws {
        let world = World()
        let session = try world.openSession(reading: .online)
        session.answersReads = false
        session.calls = []
        for _ in 0..<20 {
            session.listener?.onStateChanged()
        }
        world.run()
        #expect(session.calls == ["read"])
        session.answerRead(.online)
        world.run()
        #expect(session.calls == ["read", "read"])
        session.answerRead(SidecarCoreReading(state: "offline", enrollment: .thisSignIn))
        world.run()
        #expect(session.calls == ["read", "read"])
        #expect(world.host.state == .offline(reason: ""))
    }

    @Test func aChangeOfTheClockChecksTheOpenOne() throws {
        let world = World()
        let session = try world.openSession(reading: .online)
        session.calls = []
        session.listener?.onClockChanged()
        world.run()
        #expect(session.calls == ["clock"])
    }

    @Test func theSameSignInOnANewDeviceObjectHandsOverTheVpnAndKeepsTheSidecar() throws {
        let world = World()
        let session = try world.openSession(reading: .online)
        let ready = try #require(world.host.ready)
        session.calls = []
        let next = world.account(Self.networkA)
        world.host.setAccount(next)
        #expect(session.calls == ["forwarding"])
        #expect(world.runtime.opens.count == 1)
        #expect(world.host.ready?.id == ready.id)
        #expect(world.host.ready?.account.device === next.device)
    }

    // MARK: enrollment

    @Test func itEnrollsOnceWhereAnEnrollmentIsDue() throws {
        for reason in ["", "expired", "refused", "parent_lost"] {
            let world = World()
            let session = try world.openSession(
                reading: SidecarCoreReading(state: "unenrolled", reason: reason, enrollment: .notEnrolled))
            #expect(session.count("enroll") == 1)
            #expect(world.host.state == .unenrolled(reason: reason))
            session.listener?.onStateChanged()
            world.run()
            #expect(session.count("enroll") == 1)
            session.reading = .online
            session.answerEnroll(nil)
            world.run()
            #expect(world.host.state == .online)
            #expect(session.count("enroll") == 1)
        }
    }

    @Test func aLostKeyStoreARevocationAndAnUnknownReasonNeverEnroll() throws {
        for reading in [
            SidecarCoreReading(state: "unenrolled", reason: "keystore_lost", enrollment: .notEnrolled),
            SidecarCoreReading(state: "unenrolled", reason: "something_new", enrollment: .other),
            SidecarCoreReading(state: "revoked", reason: "signed", enrollment: .other),
            SidecarCoreReading(state: "something_new", enrollment: .other),
        ] {
            let world = World()
            let session = try world.openSession(reading: reading)
            #expect(session.count("enroll") == 0)
            #expect(world.host.ready == nil)
        }
    }

    @Test func aSessionThePersonEndedEnrollsOnlyForANewSignIn() throws {
        for (enrollment, count) in [(SidecarEnrollmentRelation.thisSignIn, 0), (.unknown, 0), (.notEnrolled, 0), (.other, 1)] {
            let world = World()
            let session = try world.openSession(
                reading: SidecarCoreReading(state: "unenrolled", reason: "session_ended", enrollment: enrollment))
            #expect(session.count("enroll") == count)
        }
    }

    @Test func anotherSignInsEnrollmentIsReplacedAndItsContentNeverShown() throws {
        for state in ["online", "offline"] {
            let world = World()
            let session = try world.openSession(reading: SidecarCoreReading(state: state, enrollment: .other))
            #expect(world.host.state == .unenrolled(reason: ""))
            #expect(world.host.ready == nil)
            #expect(session.count("enroll") == 1)
            session.reading = SidecarCoreReading(state: state, enrollment: .thisSignIn)
            session.answerEnroll(nil)
            world.run()
            #expect(world.host.ready?.session === session)
        }
    }

    @Test func aRefusedEnrollmentSaysWhyAndTriesAgainWithTheApp() throws {
        let world = World()
        let session = try world.openSession(reading: SidecarCoreReading(state: "unenrolled", enrollment: .notEnrolled))
        session.answerEnroll(SidecarRefusal(code: "not_preview", message: "Not yet"))
        world.run()
        #expect(world.host.state == .unavailable(code: SidecarUnavailableCode.notPreview, message: "Not yet"))
        #expect(session.count("enroll") == 1)
        world.host.setForeground(false)
        world.host.setForeground(true)
        world.run()
        #expect(session.count("enroll") == 2)
        session.answerEnroll(SidecarRefusal(code: "busy", message: "Later"))
        world.run()
        #expect(world.host.state == .unavailable(code: SidecarUnavailableCode.enrollRefused, message: "Later"))
    }

    @Test func anEnrollmentRefusedOfflineTriesAgainOnceOnline() throws {
        let world = World()
        let session = try world.openSession(reading: SidecarCoreReading(state: "offline", enrollment: .other))
        session.answerEnroll(SidecarRefusal(message: "no connection"))
        world.run()
        #expect(session.count("enroll") == 1)
        session.reading = SidecarCoreReading(state: "online", enrollment: .other)
        session.listener?.onStateChanged()
        world.run()
        #expect(session.count("enroll") == 2)
        session.answerEnroll(SidecarRefusal(message: "no"))
        world.run()
        #expect(session.count("enroll") == 2)
    }

    @Test func aDaemonThatDoesNotAnswerIsNeverTakenForThisSignIns() throws {
        let world = World(runsInBackground: true)
        let session = try world.openSession(reading: SidecarCoreReading(state: "offline", enrollment: .unknown))
        #expect(world.host.state == .unavailable(code: SidecarUnavailableCode.daemonUnreachable, message: ""))
        #expect(world.host.ready == nil)
        #expect(session.count("enroll") == 0)
        session.reading = .online
        session.listener?.onStateChanged()
        world.run()
        #expect(world.host.state == .online)
    }

    // MARK: the keychain

    @Test func aLockedKeychainIsOpenedOnceAndThenItsStoreHasFailed() throws {
        let world = World()
        let session = try world.openSession(reading: SidecarCoreReading(state: "locked", enrollment: .unknown))
        #expect(world.host.state == .locked)
        #expect(session.count("unlock") == 1)
        session.answerUnlock(SidecarRefusal(message: "failed"))
        world.run()
        #expect(world.host.state == .unavailable(code: SidecarUnavailableCode.keystoreFailed, message: "failed"))
        #expect(session.count("unlock") == 1)
        world.host.retry()
        world.run()
        #expect(session.count("unlock") == 2)
        session.reading = .online
        session.answerUnlock(nil)
        world.run()
        #expect(world.host.state == .online)
    }

    @Test func aStateTheAppDoesNotKnowIsNeverOnline() {
        #expect(SidecarHostState.ofCore(state: "better_than_online", reason: "")
            == .unavailable(code: SidecarUnavailableCode.unknownState, message: ""))
        #expect(!SidecarHostState.ofCore(state: "", reason: "").isReady)
    }
}

// MARK: the fakes

private typealias Host = SidecarLifecycle<FakeRuntime>

private extension SidecarHostState {
    var isOpenFailed: Bool {
        if case .unavailable(SidecarUnavailableCode.openFailed, _) = self {
            return true
        }
        return false
    }
}

private extension SidecarCoreReading {
    static let online = SidecarCoreReading(state: "online", sidecarId: "sidecar-1", enrollment: .thisSignIn)
}

private final class FakeDevice {}

/// The main queue, run by hand.
@MainActor
private final class Queue {
    private var blocks: [@MainActor () -> Void] = []

    nonisolated func post(_ block: @escaping @MainActor () -> Void) {
        MainActor.assumeIsolated {
            blocks.append(block)
        }
    }

    func run() {
        while !blocks.isEmpty {
            blocks.removeFirst()()
        }
    }
}

private final class FakeSession: SidecarSession {
    var calls: [String] = []
    var reading: SidecarCoreReading
    var answersReads = true
    var listener: SidecarSessionListener?
    var onClose: () -> Void = {}
    private var reads: [(SidecarCoreReading) -> Void] = []
    private var enrollAnswer: ((SidecarRefusal?) -> Void)?
    private var unlockAnswer: ((SidecarRefusal?) -> Void)?
    private var closed: (() -> Void)?

    init(reading: SidecarCoreReading) {
        self.reading = reading
    }

    func readCore(_ answer: @escaping (SidecarCoreReading) -> Void) {
        calls.append("read")
        if answersReads {
            answer(reading)
        } else {
            reads.append(answer)
        }
    }

    func enroll(_ device: FakeDevice, answer: @escaping (SidecarRefusal?) -> Void) {
        calls.append("enroll")
        enrollAnswer = answer
    }

    func setForwardingDevice(_ device: FakeDevice) {
        calls.append("forwarding")
    }

    func unlock(answer: @escaping (SidecarRefusal?) -> Void) {
        calls.append("unlock")
        unlockAnswer = answer
    }

    func setForeground(_ on: Bool) {
        calls.append(on ? "foreground on" : "foreground off")
    }

    func checkClock() {
        calls.append("clock")
    }

    func close(_ closed: @escaping () -> Void) {
        calls.append("close")
        onClose()
        self.closed = closed
    }

    func count(_ call: String) -> Int {
        calls.filter { $0 == call }.count
    }

    func answerRead(_ reading: SidecarCoreReading) {
        reads.removeFirst()(reading)
    }

    func answerEnroll(_ refusal: SidecarRefusal?) {
        enrollAnswer?(refusal)
    }

    func answerUnlock(_ refusal: SidecarRefusal?) {
        unlockAnswer?(refusal)
    }

    func settleClose() {
        closed?()
    }
}

private final class FakeRuntime: SidecarRuntime {
    struct Open {
        let instance: String
        let listener: SidecarSessionListener
        let answer: (Result<FakeSession, SidecarRefusal>) -> Void
    }

    private(set) var opens: [Open] = []

    func open(
        account: SidecarAccount<FakeDevice>,
        instance: String,
        listener: SidecarSessionListener,
        answer: @escaping (Result<FakeSession, SidecarRefusal>) -> Void
    ) {
        opens.append(Open(instance: instance, listener: listener, answer: answer))
    }

    @discardableResult
    func succeed(_ index: Int, reading: SidecarCoreReading) -> FakeSession {
        let session = FakeSession(reading: reading)
        session.listener = opens[index].listener
        opens[index].answer(.success(session))
        return session
    }

    func fail(_ index: Int, _ message: String) {
        opens[index].answer(.failure(SidecarRefusal(message: message)))
    }
}

@MainActor
private final class World {
    let runtime = FakeRuntime()
    let queue = Queue()
    let host: Host

    static func settings(_ runsInBackground: Bool) -> SidecarHostSettings {
        SidecarHostSettings(memoryBudgetByteCount: 0, runsInBackground: runsInBackground)
    }

    init(runsInBackground: Bool = false) {
        host = Host(runtime: runtime, settings: Self.settings(runsInBackground), post: queue.post)
    }

    func account(_ networkId: String, client: String = "client-1") -> SidecarAccount<FakeDevice> {
        SidecarAccount(networkId: networkId, deviceClientId: client, device: FakeDevice())
    }

    func start(_ networkId: String) {
        host.setGateOpen(true)
        host.setForeground(true)
        host.setAccount(account(networkId))
    }

    func run() {
        queue.run()
    }

    func openSession(reading: SidecarCoreReading) throws -> FakeSession {
        start("01234567-89ab-cdef-0123-456789abcdef")
        let session = runtime.succeed(0, reading: reading)
        run()
        return session
    }
}
