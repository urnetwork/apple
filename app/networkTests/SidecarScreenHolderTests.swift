//
//  SidecarScreenHolderTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * The holder of a Go view controller, over one that counts its calls: when it
 * opens, runs and closes it, what reaches the main actor, and what doesn't.
 */
@MainActor
struct SidecarScreenHolderTests {

    @Test func opensOnceItShowsAndPublishesTheFirstSnapshot() async {
        let source = FakeSource()
        let holder = makeHolder()
        holder.follow(source, id: 1, isShown: false)
        await holder.settled(source)
        #expect(source.controllers.isEmpty)
        #expect(holder.screen == nil)
        holder.follow(source, id: 1, isShown: true)
        await holder.settled(source)
        #expect(source.controllers.map(\.calls) == [["listen", "start"]])
        #expect(holder.screen?.version == 1)
        #expect(holder.controller === source.controllers[0])
    }

    @Test func aChangeReadsFromTheVersionHeldAndManyChangesAreOneRead() async {
        let source = FakeSource()
        let holder = makeHolder()
        holder.follow(source, id: 1, isShown: true)
        await holder.settled(source)
        let controller = source.controllers[0]
        #expect(controller.readVersions == [0])
        controller.holdReads()
        controller.change(to: 2)
        controller.letOneReadStart()
        for version in 3...50 {
            controller.change(to: Int64(version))
        }
        controller.releaseReads()
        await holder.settled(source)
        #expect(controller.readVersions.count <= 3)
        #expect(holder.screen?.version == 50)
    }

    @Test func aVersionThatIsNotNewerIsDropped() async {
        let source = FakeSource()
        let holder = makeHolder()
        holder.follow(source, id: 1, isShown: true)
        await holder.settled(source)
        let controller = source.controllers[0]
        controller.change(to: 5, text: "new")
        await holder.settled(source)
        controller.change(to: 4, text: "old")
        controller.change(to: 5, text: "same version")
        await holder.settled(source)
        #expect(holder.screen?.text == "new")
    }

    @Test func hidingStopsItAndTakesWhatTheStopClearedOffTheScreen() async {
        let source = FakeSource()
        let holder = makeHolder()
        holder.follow(source, id: 1, isShown: true)
        await holder.settled(source)
        let controller = source.controllers[0]
        controller.change(to: 2, text: "a secret")
        await holder.settled(source)
        #expect(holder.screen?.text == "a secret")
        holder.follow(source, id: 1, isShown: false)
        await holder.settled(source)
        #expect(controller.calls == ["listen", "start", "stop"])
        #expect(holder.screen?.text == "")
        holder.follow(source, id: 1, isShown: true)
        await holder.settled(source)
        #expect(controller.calls == ["listen", "start", "stop", "start"])
        #expect(source.controllers.count == 1)
    }

    @Test func anotherSidecarClosesTheFirstsAndForgetsItsScreenAtOnce() async {
        let first = FakeSource(), second = FakeSource()
        let holder = makeHolder()
        holder.follow(first, id: 1, isShown: true)
        await holder.settled(first)
        holder.follow(second, id: 2, isShown: true)
        #expect(holder.screen == nil)
        #expect(holder.controller == nil)
        first.controllers[0].change(to: 9, text: "late")
        await holder.settled(second)
        #expect(first.controllers[0].calls == ["listen", "start", "end listening", "close"])
        #expect(holder.screen?.text == "")
        #expect(holder.controller === second.controllers[0])
    }

    @Test func noSidecarClosesItAndTheHoldersEndDoesToo() async {
        let source = FakeSource()
        var holder: SidecarScreenHolder<FakeSource, FakeController>? = makeHolder()
        holder?.follow(source, id: 1, isShown: true)
        await holder?.settled(source)
        holder?.follow(nil, id: nil, isShown: true)
        #expect(holder?.screen == nil)
        await holder?.settled(source)
        #expect(source.controllers[0].calls.last == "close")

        holder?.follow(source, id: 2, isShown: true)
        await holder?.settled(source)
        holder = nil
        await source.controllers[1].closed()
        #expect(source.controllers[1].calls == ["listen", "start", "end listening", "close"])
    }

    @Test func aControllerThatDidNotOpenIsOpenedAgainTheNextTimeItShows() async {
        let source = FakeSource()
        source.failsToOpen = true
        let holder = makeHolder()
        holder.follow(source, id: 1, isShown: true)
        await holder.settled(source)
        #expect(holder.controller == nil)
        source.failsToOpen = false
        holder.follow(source, id: 1, isShown: true)
        await holder.settled(source)
        #expect(holder.screen?.version == 1)
    }

    /// Runs the holder as a page does (SidecarScreen) while `scene` is so.
    private func follow(
        _ holder: SidecarScreenHolder<FakeSource, FakeController>, _ source: FakeSource,
        isActive: Bool, scene: SidecarOnceGiven
    ) async {
        let holdsOne = holder.screen?.holdsOnceGiven == true
        holder.follow(source, id: 1, isShown: scene.runs(isActive: isActive, holdsOne: holdsOne))
        await holder.settled(source)
    }

    @Test func aSecretGivenOnceStaysWhileTheMacsWindowIsCovered() async {
        let source = FakeSource()
        let holder = makeHolder()
        let open = SidecarOnceGiven.ofWindow(isOpen: true, isLocked: false)
        await follow(holder, source, isActive: true, scene: open)
        source.controllers[0].change(to: 2, text: FakeScreen.onceGiven)
        await holder.settled(source)

        // another window over it for a minute, and off again
        await follow(holder, source, isActive: false, scene: open)
        #expect(holder.screen?.text == FakeScreen.onceGiven)
        await follow(holder, source, isActive: true, scene: open)
        #expect(holder.screen?.text == FakeScreen.onceGiven)
        #expect(source.controllers[0].calls == ["listen", "start"])
    }

    @Test func aSecretGivenOnceGoesAtTheLockAndWithTheWindow() async {
        for ended in [
            SidecarOnceGiven.ofWindow(isOpen: true, isLocked: true),
            SidecarOnceGiven.ofWindow(isOpen: false, isLocked: false),
        ] {
            let source = FakeSource()
            let holder = makeHolder()
            let open = SidecarOnceGiven.ofWindow(isOpen: true, isLocked: false)
            await follow(holder, source, isActive: true, scene: open)
            source.controllers[0].change(to: 2, text: FakeScreen.onceGiven)
            await holder.settled(source)
            await follow(holder, source, isActive: false, scene: open)

            await follow(holder, source, isActive: false, scene: ended)
            #expect(holder.screen?.text == "")
            await follow(holder, source, isActive: true, scene: open)
            #expect(holder.screen?.text == "")
        }
    }

    @Test func aPhoneLetsGoOfItAsTheAppIsLeftAndTheMacOfEveryOtherPage() {
        #expect(!SidecarOnceGiven.stops.runs(isActive: false, holdsOne: true))
        #expect(SidecarOnceGiven.stops.runs(isActive: true, holdsOne: true))
        #expect(!SidecarOnceGiven.stays.runs(isActive: false, holdsOne: false))
        // the lock ends it even where the window still counts as shown
        #expect(!SidecarOnceGiven.ends.runs(isActive: true, holdsOne: true))
        #expect(SidecarOnceGiven.ends.runs(isActive: true, holdsOne: false))
    }

    private func makeHolder() -> SidecarScreenHolder<FakeSource, FakeController> {
        SidecarScreenHolder { $0.open() }
    }
}

private extension SidecarScreenHolder {
    /// The holder's queue and the main queue have run what was asked so far.
    func settled(_ source: FakeSource) async {
        for _ in 0..<4 {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }
}

private struct FakeScreen: SidecarScreenValue {
    static let onceGiven = "given once"

    let version: Int64
    let text: String

    var holdsOnceGiven: Bool { text == Self.onceGiven }
}

private final class FakeSource: @unchecked Sendable {
    private let lock = NSLock()
    private var opened: [FakeController] = []
    var failsToOpen = false

    var controllers: [FakeController] {
        lock.withLock { opened }
    }

    func open() -> FakeController? {
        guard !failsToOpen else { return nil }
        let controller = FakeController()
        lock.withLock { opened.append(controller) }
        return controller
    }
}

private final class FakeController: SidecarScreenController, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [String] = []
    private var reads: [Int64] = []
    private var version: Int64 = 1
    private var text = ""
    private var changed: (() -> Void)?
    private var gate: DispatchSemaphore?
    private let readStarted = DispatchSemaphore(value: 0)

    var calls: [String] { lock.withLock { log } }
    var readVersions: [Int64] { lock.withLock { reads } }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        lock.withLock {
            log.append("listen")
            self.changed = changed
        }
        return { [weak self] in
            self?.lock.withLock { self?.log.append("end listening") }
        }
    }

    func start() {
        lock.withLock { log.append("start") }
    }

    func stop() {
        lock.withLock {
            log.append("stop")
            version += 1
            text = ""
        }
    }

    func close() {
        lock.withLock { log.append("close") }
    }

    func read(after held: FakeScreen?) -> FakeScreen? {
        let gate = lock.withLock {
            reads.append(held?.version ?? 0)
            return self.gate
        }
        if let gate {
            readStarted.signal()
            gate.wait()
            gate.signal()
        }
        return lock.withLock { FakeScreen(version: version, text: text) }
    }

    func change(to version: Int64, text: String = "") {
        let changed = lock.withLock {
            self.version = version
            self.text = text
            return self.changed
        }
        changed?()
    }

    func holdReads() {
        lock.withLock { gate = DispatchSemaphore(value: 0) }
    }

    func letOneReadStart() {
        readStarted.wait()
    }

    func releaseReads() {
        lock.withLock { () -> DispatchSemaphore? in
            defer { gate = nil }
            return gate
        }?.signal()
    }

    func closed() async {
        while calls.last != "close" {
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
    }
}
