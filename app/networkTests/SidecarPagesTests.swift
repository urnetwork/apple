//
//  SidecarPagesTests.swift
//  networkTests
//

import Foundation
import SwiftUI
import Testing
@testable import URnetwork

/** What a page with a detail keeps, and what it lets go of (UI-KIT "List beside detail"). */
@MainActor
struct SidecarPagesTests {

    @Test func theNextItemStartsWithoutTheFieldsOfTheLast() {
        let fields = SidecarFields()
        fields.belong(to: "a")
        fields.binding("reason", "lost").wrappedValue = "used"
        fields.belong(to: "a")
        #expect(fields.binding("reason", "lost").wrappedValue == "used")

        // straight from one to the other, beside the list
        fields.belong(to: "b")
        #expect(fields.binding("reason", "lost").wrappedValue == "lost")
    }

    @Test func aClosedItemKeepsItsFieldsUntilOneOpensAgain() {
        let fields = SidecarFields()
        fields.belong(to: "a")
        fields.binding("reason", "lost").wrappedValue = "used"
        fields.belong(to: nil)
        #expect(fields.binding("reason", "lost").wrappedValue == "used")
        fields.belong(to: "a")
        #expect(fields.binding("reason", "lost").wrappedValue == "lost")
    }

    @Test func aFieldTakenAwayIsNotTheOneItStartedWith() {
        let fields = SidecarFields()
        fields.belong(to: "a")
        let start: Date? = Date(timeIntervalSince1970: 0)
        #expect(fields.binding("held", start).wrappedValue == start)
        fields.binding("held", start).wrappedValue = nil
        #expect(fields.binding("held", start).wrappedValue == nil)
    }

    private struct Screen: SidecarScreenValue {
        let version: Int64
    }

    private final class Controller: SidecarScreenController {
        func listen(_ changed: @escaping () -> Void) -> () -> Void { {} }
        func start() {}
        func stop() {}
        func close() {}
        func read(after held: Screen?) -> Screen? { nil }
    }

    @Test func anotherSidecarStartsWithNothingOfTheOneBefore() {
        let state = SidecarDetailState<Controller>()
        state.follow(nil, id: 1, isShown: false)
        state.openKey = "cap"
        state.last.keep((screen: Screen(version: 1), openKey: "cap"))
        state.leftInnerId = "endpoint"
        state.lastInner.keep(Screen(version: 1))
        state.fields.belong(to: "cap")
        state.fields.binding("cap", 0).wrappedValue = 5

        state.follow(nil, id: 1, isShown: true)
        #expect(state.openKey == "cap")
        #expect(state.fields.binding("cap", 0).wrappedValue == 5)

        // it may be another person's
        state.follow(nil, id: 2, isShown: true)
        #expect(state.openKey == nil)
        #expect(state.last.value == nil)
        #expect(state.leftInnerId == nil)
        #expect(state.lastInner.value == nil)
        #expect(state.fields.binding("cap", 0).wrappedValue == 0)
    }

    private final class PageState {}

    @Test func aPageBuiltAnewGoesOnWithTheSameState() {
        let pages = SidecarPages()
        let old = SidecarTaken<PageState>()
        let new = SidecarTaken<PageState>()
        let state = old.take(from: pages) { PageState() }
        #expect(new.take(from: pages) { PageState() } === state)
        // a page that nobody rebuilds has its own
        #expect(SidecarTaken<PageState>().take(from: nil) { PageState() } !== state)
    }

    @Test func aPageThatIsGoneIsNotKept() {
        let pages = SidecarPages()
        weak var gone: PageState?
        do {
            let view = SidecarTaken<PageState>()
            gone = view.take(from: pages) { PageState() }
            #expect(gone != nil)
        }
        #expect(gone == nil)
    }

    @Test func pagesOfOneKindAreToldApartByTheirId() {
        let pages = SidecarPages()
        let one = SidecarTaken<PageState>()
        let other = SidecarTaken<PageState>()
        let state = one.take(from: pages, id: "a") { PageState() }
        #expect(other.take(from: pages, id: "b") { PageState() } !== state)
    }

    /// Counts what the holder asks of it.
    private final class RunningController: SidecarScreenController, @unchecked Sendable {
        private let lock = NSLock()
        private var log: [String] = []

        var calls: [String] { lock.withLock { log } }

        func listen(_ changed: @escaping () -> Void) -> () -> Void { {} }
        func start() { lock.withLock { log.append("start") } }
        func stop() { lock.withLock { log.append("stop") } }
        func close() { lock.withLock { log.append("close") } }
        func read(after held: Screen?) -> Screen? { nil }
    }

    /// One page on its controller, as SidecarPageFollowing runs it.
    @MainActor
    private struct Page {
        let state = SidecarScreenState<RunningController>()
        let controller = RunningController()

        func enter(_ viewId: UUID, isActive: Bool = true) {
            state.presence.enter(viewId, isActive: isActive)
            follow()
        }

        func set(isActive: Bool) {
            state.presence.set(isActive: isActive)
            follow()
        }

        private func follow() {
            let controller = controller
            state.follow({ controller }, id: 1, isShown: state.presence.isRunning)
        }

        func settled(after seconds: Double = 0) async {
            try? await Task.sleep(nanoseconds: UInt64((seconds + 0.05) * 1_000_000_000))
        }
    }

    @Test func aPageThatComesBackAtOnceNeverStopped() async {
        let page = Page()
        let view = UUID()
        page.enter(view)
        await page.settled()
        page.state.presence.leave(view)
        page.enter(view)
        await page.settled()
        #expect(page.controller.calls == ["start"])

        page.state.presence.leave(view)
        await page.settled()
        #expect(page.controller.calls == ["start", "stop"])
        page.enter(view)
        await page.settled()
        #expect(page.controller.calls == ["start", "stop", "start"])
    }

    @Test func aPageWithASecretWaitsForTheOtherLayoutAndGoesIfItIsLeft() async {
        let page = Page()
        let old = UUID()
        let new = UUID()
        page.enter(old)
        page.state.presence.leave(old, of: page.state, holdsOnceGiven: true)
        // some turns of the main loop, and then the other layout's view
        await page.settled()
        page.enter(new)
        await page.settled(after: SidecarScreenPresence.onceGivenGrace)
        #expect(page.controller.calls == ["start"])

        page.state.presence.leave(new, of: page.state, holdsOnceGiven: true)
        await page.settled(after: SidecarScreenPresence.onceGivenGrace)
        #expect(page.controller.calls == ["start", "stop"])
    }

    @Test func aPageThatLeftLateDoesNotRunBehindTheLock() async {
        let page = Page()
        let old = UUID()
        let new = UUID()
        page.enter(old)
        page.state.presence.leave(old, holdsOnceGiven: true)
        page.enter(new)
        page.set(isActive: false)
        await page.settled(after: SidecarScreenPresence.onceGivenGrace)
        #expect(page.controller.calls == ["start", "stop"])
    }

    @Test func aSheetKeepsThePageUnderItRunning() async {
        let page = Page()
        let view = UUID()
        let sheet = UUID()
        page.enter(view)
        page.state.presence.enter(sheet)
        page.state.presence.leave(view)
        await page.settled()
        #expect(page.controller.calls == ["start"])
        page.enter(view)
        page.state.presence.leave(sheet)
        await page.settled()
        #expect(page.controller.calls == ["start"])
    }

    @Test func aSheetThatWentWithItsPageIsNotOneThePersonClosed() async {
        var closed = 0
        let gone = SidecarSheetClosing()
        gone.set(isOnScreen: true)
        gone.ask { closed += 1 }
        gone.set(isOnScreen: false)
        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect(closed == 0)

        let stays = SidecarSheetClosing()
        stays.set(isOnScreen: true)
        stays.ask { closed += 1 }
        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect(closed == 1)

        // the sheet had covered the page, which is back a moment later
        stays.set(isOnScreen: false)
        stays.ask { closed += 1 }
        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect(closed == 1)
        stays.set(isOnScreen: true)
        #expect(closed == 2)
    }

    @Test func aViewThatLeavesLateDoesNotTakeTheNewOneOffTheScreen() {
        let presence = SidecarScreenPresence()
        let old = UUID()
        let new = UUID()
        presence.enter(old, isActive: true)
        presence.enter(new, isActive: true)
        presence.leave(old)
        #expect(presence.isOnScreen)
        presence.leave(new)
        #expect(!presence.isOnScreen)
    }
}
