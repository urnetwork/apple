import SwiftUI
import Testing
@testable import URnetwork

struct IntroductionGateTests {

    @Test func aNewNetworkSeesTheIntroductionUntilItIsComplete() {
        #expect(IntroductionGate.shouldDisplay(introductionComplete: false, isPro: false))
        #expect(!IntroductionGate.shouldDisplay(introductionComplete: true, isPro: false))
    }

    @Test func proNetworksAndAnUnknownBalanceNeverSeeIt() {
        #expect(!IntroductionGate.shouldDisplay(introductionComplete: false, isPro: true))
        #expect(!IntroductionGate.shouldDisplay(
            introductionComplete: false,
            isPro: false,
            balanceUnavailable: true
        ))
    }

    @Test func finishingPersistsAndKeepsTheIntroductionAwayOnRebuild() {
        var complete = false
        var persisted = 0
        let binding = Binding(get: { complete }, set: { complete = $0 })

        IntroductionGate.finish(introductionComplete: binding, persist: { persisted += 1 })

        #expect(complete)
        #expect(persisted == 1)
        // a rebuilt navigation root re-evaluates the gate from the same state
        #expect(!IntroductionGate.shouldDisplay(introductionComplete: complete, isPro: false))
    }

    @Test func finishingAgainStillPersistsWithoutReEmittingTheBinding() {
        var complete = true
        var writes = 0
        var persisted = 0
        let binding = Binding(get: { complete }, set: { complete = $0; writes += 1 })

        IntroductionGate.finish(introductionComplete: binding, persist: { persisted += 1 })

        #expect(complete)
        #expect(writes == 0)
        #expect(persisted == 1)
    }
}

#if os(macOS)
/// A click outside or Escape on the Mac: neither Skip nor the end.
@MainActor
struct IntroductionReturnTests {

    /// This Mac's memory, and a start of the app on it.
    private final class Mac {
        private let suite: String
        private let defaults: UserDefaults

        init() throws {
            let suite = "introduction-return-test-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            self.suite = suite
            self.defaults = defaults
        }

        deinit {
            defaults.removePersistentDomain(forName: suite)
        }

        @MainActor
        func start() -> IntroductionReturn {
            IntroductionReturn(defaults: defaults, start: IntroductionReturn.Start())
        }
    }

    @Test func aFirstCloseComesBackOnceAtTheNextStart() throws {
        let mac = try Mac()
        let first = mac.start()
        #expect(!first.isDue(networkId: "a"))
        #expect(first.closed(networkId: "a", introductionComplete: false) == .returns)
        // not again in the same start, in any window
        #expect(!first.isDue(networkId: "a"))

        let second = mac.start()
        #expect(second.isDue(networkId: "a"))
        #expect(second.closed(networkId: "a", introductionComplete: true) == .finishes)
        second.clear()
        #expect(!mac.start().isDue(networkId: "a"))
    }

    @Test func aFinishedIntroductionClosesForGood() throws {
        let mac = try Mac()
        let start = mac.start()
        start.clear()
        #expect(start.closed(networkId: "a", introductionComplete: true) == .nothing)
        #expect(!mac.start().isDue(networkId: "a"))
    }

    // skipped at its return: finished, not closed again
    @Test func skippingTheReturnFinishesIt() throws {
        let mac = try Mac()
        _ = mac.start().closed(networkId: "a", introductionComplete: false)
        let second = mac.start()
        second.clear()
        #expect(second.closed(networkId: "a", introductionComplete: true) == .nothing)
        #expect(!mac.start().isDue(networkId: "a"))
    }

    @Test func itComesBackOnlyToTheNetworkThatClosedIt() throws {
        let mac = try Mac()
        _ = mac.start().closed(networkId: "a", introductionComplete: false)
        #expect(!mac.start().isDue(networkId: "b"))
        #expect(!mac.start().isDue(networkId: nil))
    }

    // bought after the close: it doesn't come back when Pro ends, a year later
    @Test func proEndsTheReturn() throws {
        let mac = try Mac()
        _ = mac.start().closed(networkId: "a", introductionComplete: false)
        // another network's Pro says nothing about this one
        mac.start().hasPro(networkId: "b")
        mac.start().hasPro(networkId: nil)
        #expect(mac.start().isDue(networkId: "a"))
        mac.start().hasPro(networkId: "a")
        #expect(!mac.start().isDue(networkId: "a"))
    }

    // with no network to come back to, a close finishes, as it always did
    @Test func withoutANetworkACloseFinishes() throws {
        #expect(try Mac().start().closed(networkId: nil, introductionComplete: false) == .finishes)
    }
}
#endif
