//
//  SidecarDaemonConnectionTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * A Mac app's hold on ur daemon over a fake of the sdk's: whose it opens, when
 * it closes, which Sidecar the screens get, and what a person reads and may
 * press for each of the sdk's ids.
 */
@MainActor
struct SidecarDaemonConnectionTests {

    private static let networkA = "01234567-89ab-cdef-0123-456789abcdef"
    private static let networkB = "fedcba98-7654-3210-fedc-ba9876543210"

    // MARK: opening and closing

    @Test func opensOneForTheSignInWhileTheGateIsOpen() {
        let world = World()
        world.connection.setAccount(world.account(Self.networkA))
        #expect(world.sessions.isEmpty)
        #expect(world.connection.state == .off)
        world.connection.setGateOpen(true)
        #expect(world.sessions.count == 1)
        #expect(world.connection.state == .daemon(SidecarDaemonStanding(state: "starting")))
        world.connection.setAccount(world.account(Self.networkA))
        #expect(world.sessions.count == 1)
    }

    @Test func aSignOutAndAClosedGateCloseItAndTheScreensLetGoFirst() {
        let world = World()
        world.start(Self.networkA)
        let first = world.sessions[0]
        first.attach(generation: 1)
        world.run()
        var wasClosedWhenTold = false
        world.connection.onChange = { wasClosedWhenTold = wasClosedWhenTold || first.isClosed && world.connection.ready != nil }
        world.connection.setAccount(nil)
        #expect(first.isClosed)
        #expect(!wasClosedWhenTold)
        #expect(world.connection.ready == nil)
        #expect(world.connection.state == .notSignedIn)

        world.connection.setAccount(world.account(Self.networkA))
        #expect(world.sessions.count == 2)
        world.connection.setGateOpen(false)
        #expect(world.sessions[1].isClosed)
        #expect(world.connection.state == .off)
    }

    @Test func anotherSignInGetsItsOwnAndAnEarlierOnesChangeIsDropped() {
        let world = World()
        world.start(Self.networkA)
        let first = world.sessions[0]
        first.attach(generation: 1)
        world.connection.setAccount(world.account(Self.networkB))
        // the first one's change is still in the queue
        world.run()
        #expect(first.isClosed)
        #expect(world.connection.ready == nil)
        #expect(world.connection.state == .daemon(SidecarDaemonStanding(state: "starting")))
    }

    @Test func aSignInTheSdkOpensNoneForIsUnavailableAndRetryAsksAgain() {
        let world = World()
        world.opensNone = true
        world.start(Self.networkA)
        #expect(world.connection.state == .unavailable(code: SidecarPhoneName.unavailableOpenFailed, canRetry: true))
        #expect(world.connection.state.action == .retry)
        world.opensNone = false
        world.connection.perform(.retry)
        #expect(world.sessions.count == 1)
    }

    // MARK: the Sidecar

    @Test func theScreensGetTheSidecarOfEachGenerationWithItsDevice() throws {
        let world = World()
        world.start(Self.networkA)
        let session = world.sessions[0]
        #expect(world.connection.ready == nil)
        session.attach(generation: 1)
        world.run()
        let first = try #require(world.connection.ready)
        #expect(first.sidecar === session.held)
        #expect(session.calls == ["handed"])

        // the same one while ur doesn't answer
        session.set(SidecarDaemonStanding(state: "reconnecting", reason: "no_daemon", action: "retry"))
        world.run()
        #expect(world.connection.ready?.id == first.id)

        session.attach(generation: 2)
        world.run()
        let second = try #require(world.connection.ready)
        #expect(second.id != first.id)
        #expect(second.sidecar === session.held)
        #expect(session.calls == ["handed", "handed"])

        session.set(SidecarDaemonStanding(state: "unavailable", reason: "locked", action: "unlock"))
        world.run()
        #expect(world.connection.ready == nil)
    }

    @Test func aSidecarThatWentBetweenTheTwoReadsIsNotShown() {
        let world = World()
        world.start(Self.networkA)
        world.sessions[0].attach(generation: 1)
        world.sessions[0].held = nil
        world.run()
        #expect(world.connection.ready == nil)
        #expect(world.connection.state.isWorking)
    }

    @Test func aNewDeviceObjectOfTheSameSignInTakesOverTheForwarding() throws {
        let world = World()
        world.start(Self.networkA)
        world.sessions[0].attach(generation: 1)
        world.run()
        let id = try #require(world.connection.ready).id
        let next = world.account(Self.networkA)
        world.connection.setAccount(next)
        #expect(world.sessions.count == 1)
        #expect(world.sessions[0].calls == ["handed", "handed"])
        #expect(world.connection.ready?.id == id)
        #expect(world.connection.ready?.account.device === next.device)
    }

    @Test func theButtonsAndTheForegroundReachTheSdk() {
        let world = World()
        world.start(Self.networkA)
        world.connection.setForeground(true)
        world.connection.setForeground(false)
        world.connection.perform(.pair)
        world.connection.perform(.restart)
        world.connection.perform(.retry)
        #expect(world.sessions[0].calls == ["retry", "pair", "restart", "retry"])
    }

    // MARK: Support's form and the switch

    @Test func supportHasTheReasonWhileThereIsNoSidecarAndWhetherTheMacIsOffline() {
        let world = World()
        world.connection.setOffline(true)
        #expect(world.connection.help == SidecarHelp(reasonId: "", isOffline: true))
        world.start(Self.networkA)
        #expect(world.connection.help.reasonId.isEmpty)
        world.sessions[0].helpReasonId = "not_installed"
        world.sessions[0].set(SidecarDaemonStanding(state: "unavailable", reason: "not_installed"))
        world.run()
        #expect(world.connection.help == SidecarHelp(reasonId: "not_installed", isOffline: true))

        // the reason stays while it starts again, and the sdk says when it goes
        world.sessions[0].set(SidecarDaemonStanding(state: "starting"))
        world.run()
        #expect(world.connection.help.reasonId == "not_installed")
        world.connection.setOffline(false)
        #expect(!world.connection.help.isOffline)

        world.connection.setAccount(nil)
        #expect(world.connection.help == SidecarHelp())
    }

    @Test func supportHasAReasonWhereTheSdkOpensNone() {
        let world = World()
        world.opensNone = true
        world.start(Self.networkA)
        #expect(world.connection.help.reasonId == SidecarPhoneName.unavailableOpenFailed)
    }

    @Test func thePressMovesTheSwitchAndUrsAnswerKeepsOrReturnsIt() {
        let world = World()
        world.start(Self.networkA)
        let session = world.sessions[0]
        #expect(!world.connection.background.isShown)
        session.backgroundId = "off"
        session.attach(generation: 1)
        world.run()
        #expect(world.connection.background.isShown)
        #expect(!world.connection.background.isOn)
        #expect(world.connection.background.canChange)

        world.connection.setBackground(true)
        #expect(session.calls == ["handed", "background true"])
        session.set(SidecarDaemonStanding(state: "ready", busy: "background"))
        world.run()
        #expect(world.connection.background.isOn)
        #expect(!world.connection.background.canChange)

        // ur refused
        session.backgroundErrorId = "failed"
        session.set(SidecarDaemonStanding(state: "ready"))
        world.run()
        #expect(!world.connection.background.isOn)
        #expect(world.connection.background.errorId == "failed")
        #expect(world.connection.background.canChange)
    }

    @Test func theSwitchIsLeftAloneWhereAnothersUrRunsOrNoneAnswers() {
        let ready = SidecarDaemonStanding(state: "ready")
        let own = SidecarBackground(stateId: "own_ur", errorId: "", standing: ready)
        #expect(own.isShown && own.isOn && !own.canChange)
        let lost = SidecarBackground(
            stateId: "on", errorId: "", standing: SidecarDaemonStanding(state: "reconnecting", reason: "no_daemon")
        )
        #expect(lost.isShown && lost.isOn && !lost.canChange)
        let restarting = SidecarBackground(
            stateId: "on", errorId: "", standing: SidecarDaemonStanding(state: "ready", busy: "restart")
        )
        #expect(restarting.isOn && !restarting.canChange)
        #expect(!SidecarBackground(stateId: "", errorId: "", standing: ready).canChange)
    }

    // MARK: the words

    @Test func eachReasonHasItsWordsAndOnlyTheAppsOwnActionsAButton() {
        func standing(_ reason: String, _ action: String = "") -> SidecarHostState {
            .daemon(SidecarDaemonStanding(state: "unavailable", reason: reason, action: action))
        }
        #expect(standing("not_installed", "install").wordsId == "ur_not_installed")
        #expect(standing("not_installed", "install").action == nil)
        #expect(standing("no_daemon", "retry").wordsId == "ur_not_running")
        #expect(standing("no_daemon", "retry").action == .retry)
        #expect(standing("other_version", "restart").wordsId == "ur_restart_needed")
        #expect(standing("other_version", "restart").action == .restart)
        #expect(standing("other_version", "update_ur").wordsId == "ur_older_than_app")
        #expect(standing("other_version", "update_ur").action == nil)
        #expect(standing("other_version", "update_app").wordsId == "ur_newer_than_app")
        #expect(standing("locked", "unlock").wordsId == "ur_locked")
        #expect(standing("locked", "unlock").action == nil)
        #expect(standing("not_paired", "pair").wordsId == "ur_not_set_up")
        #expect(standing("not_paired", "pair").action == .pair)
        #expect(standing("other_sign_in", "pair").wordsId == "ur_other_sign_in")
        // a newer sdk's reason, action and version are never taken for working
        #expect(standing("moved_house", "call_someone").wordsId == "sidecar_state_unavailable")
        #expect(standing("moved_house", "call_someone").action == nil)
        #expect(standing("other_version", "downgrade").wordsId == "sidecar_state_unavailable")
        #expect(!SidecarDaemonStanding(state: "napping").isAttached)
    }

    @Test func anActionUnderWaySaysSoAndHasNoButtonUntilItEnds() {
        var standing = SidecarDaemonStanding(state: "unavailable", reason: "not_paired", action: "pair", busy: "pair")
        #expect(standing.wordsId == "sidecar_state_setting_up")
        #expect(standing.button == nil)
        standing.busy = ""
        standing.errorId = "pair_limit"
        #expect(standing.button == .pair)
        #expect(standing.errorWordsId == "ur_set_up_limit")
        standing.errorId = "something_new"
        #expect(standing.errorWordsId == "sidecar_state_enroll_refused")

        let starting = SidecarDaemonStanding(state: "starting", busy: "start")
        #expect(starting.wordsId == "ur_starting")
        #expect(!starting.isWorking)
        #expect(SidecarDaemonStanding(state: "starting").isWorking)
    }
}

private final class FakeDevice {}
private final class FakeSidecar {}

private final class FakeDaemon: SidecarDaemonSession {
    var calls: [String] = []
    var isClosed = false
    var held: FakeSidecar?
    var helpReasonId = ""
    var backgroundId = ""
    var backgroundErrorId = ""
    private var reading = SidecarDaemonReading(standing: SidecarDaemonStanding(state: "starting"))
    private let changed: () -> Void

    init(changed: @escaping () -> Void) {
        self.changed = changed
    }

    func set(_ standing: SidecarDaemonStanding) {
        reading.standing = standing
        reading.helpReasonId = helpReasonId
        reading.background = SidecarBackground(stateId: backgroundId, errorId: backgroundErrorId, standing: standing)
        changed()
    }

    func attach(generation: Int64) {
        held = FakeSidecar()
        reading.generation = generation
        set(SidecarDaemonStanding(state: "ready"))
    }

    func read() -> SidecarDaemonReading { reading }
    func sidecar() -> FakeSidecar? { held }
    func hand(_ device: FakeDevice, to sidecar: FakeSidecar) { calls.append("handed") }
    func retry() { calls.append("retry") }
    func restart() { calls.append("restart") }
    func pair() { calls.append("pair") }
    func setBackground(_ on: Bool) { calls.append("background \(on)") }
    func close() { isClosed = true }
}

@MainActor
private final class World {
    private(set) var sessions: [FakeDaemon] = []
    var opensNone = false
    private var blocks: [@MainActor () -> Void] = []

    private(set) lazy var connection = SidecarDaemonConnection<FakeDaemon>(
        open: { [unowned self] _, changed in
            MainActor.assumeIsolated {
                guard !self.opensNone else { return nil }
                let session = FakeDaemon(changed: changed)
                self.sessions.append(session)
                return session
            }
        },
        post: { [unowned self] block in
            MainActor.assumeIsolated { self.blocks.append(block) }
        }
    )

    func account(_ networkId: String) -> SidecarAccount<FakeDevice> {
        SidecarAccount(networkId: networkId, deviceClientId: "client-1", device: FakeDevice())
    }

    func start(_ networkId: String) {
        connection.setGateOpen(true)
        connection.setAccount(account(networkId))
    }

    func run() {
        while !blocks.isEmpty {
            blocks.removeFirst()()
        }
    }
}
