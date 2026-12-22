import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/**
 * The balance and the post-purchase confirmation (finding A2 in
 * server/UPGRADE.md §3) run on the SDK SubscriptionBalanceViewController (owner
 * 2026-12-08: every app onto it). The view model starts it for the session,
 * forwards the app's active state (which pauses its poll and the confirmation
 * budget, and reads again on every return, Pro or not), applies what it reads,
 * starts a plan purchase's confirmation and gives up only when the controller
 * says so. The controller is a fake that records calls and emits states on
 * demand, so nothing here polls, waits or reads a clock.
 */
@MainActor
struct PurchaseConfirmationTests {

    private func makeViewModel(
        _ controller: FakeSubscriptionBalanceController,
        planReadFailed: @escaping () -> Void = {}
    ) -> SubscriptionBalanceViewModel {
        SubscriptionBalanceViewModel(
            urApiService: MockUrApiService(),
            refreshJwt: {},
            planReadFailed: planReadFailed,
            balanceController: controller
        )
    }

    // MARK: the session's poll

    /// The poll is the sdk's: started with the session and paused until the
    /// app is active. The app polled only while the network was not Pro, so a
    /// plan bought or lapsed on the web stayed stale; the controller reads on
    /// every return to the foreground, Pro or not.
    @Test func theSessionPollIsTheSdksAndFollowsTheApp() {
        let controller = FakeSubscriptionBalanceController()
        let viewModel = makeViewModel(controller)
        #expect(controller.calls == [.setForeground(false), .start])
        controller.calls.removeAll()

        viewModel.setActive(true)
        viewModel.setActive(false)
        viewModel.setActive(true)
        #expect(controller.calls.filter { $0 != .refresh } == [.setForeground(true), .setForeground(false), .setForeground(true)])
    }

    @Test func aReadIsApplied() {
        let controller = FakeSubscriptionBalanceController()
        let viewModel = makeViewModel(controller)

        let result = SdkSubscriptionBalanceResult()
        result.startBalanceByteCount = 100
        result.balanceByteCount = 60
        result.openTransferByteCount = 10
        result.guest = true
        controller.onBalance?(result)

        #expect(viewModel.availableByteCount == 60)
        #expect(viewModel.pendingByteCount == 10)
        #expect(viewModel.startBalanceByteCount == 100)
        #expect(viewModel.isGuest)
        #expect(!viewModel.errorFetchingSubscriptionBalance)
    }

    /// A read that failed keeps the last balance and reports the plan as not
    /// known, never Free (support inbox 4074).
    @Test func aFailedReadReachesThePlanDecision() {
        let controller = FakeSubscriptionBalanceController()
        var failures = 0
        let viewModel = makeViewModel(controller, planReadFailed: { failures += 1 })

        controller.onFetchFailed?("503 Service Unavailable")

        #expect(viewModel.errorFetchingSubscriptionBalance)
        #expect(failures == 1)
    }

    @Test func anAwaitedReadAsksTheController() async {
        let result = SdkSubscriptionBalanceResult()
        result.balanceByteCount = 42
        let controller = FakeSubscriptionBalanceController(read: { _ in result })
        let viewModel = makeViewModel(controller)
        controller.calls.removeAll()

        await viewModel.fetchSubscriptionBalance()

        #expect(controller.calls.contains(.refresh))
        #expect(viewModel.availableByteCount == 42)
        #expect(!viewModel.isLoading)
    }

    // MARK: the confirmation

    @Test func aPurchaseStartsTheSdkConfirmation() {
        let controller = FakeSubscriptionBalanceController()
        let viewModel = makeViewModel(controller)
        viewModel.setActive(true)
        controller.calls.removeAll()

        viewModel.startPolling()

        // a plan purchase: confirmed on the server's Pro with data left, so a
        // network already Pro (a renewal) confirms at the next read
        #expect(controller.calls == [.startPlanPurchaseConfirmation])
        #expect(viewModel.isPolling)
        #expect(!viewModel.purchaseConfirmationTimedOut)

        // a second purchase hand-back while confirming does not restart it
        viewModel.startPolling()
        #expect(controller.calls == [.startPlanPurchaseConfirmation])
    }

    /// An account that already was Pro (a plan beside another) reads Pro at
    /// the first read, so the plan rule confirmed its payment before anyone
    /// had: the balance has to change, or the payment be reported credited.
    @Test func aPaymentBesideAPlanIsNotConfirmedByThePro() {
        let controller = FakeSubscriptionBalanceController()
        let viewModel = makeViewModel(controller)
        var confirmed = 0
        viewModel.purchaseAwaitsCredit = { true }
        viewModel.onPurchaseConfirmed = { confirmed += 1 }
        viewModel.setActive(true)
        controller.calls.removeAll()

        viewModel.startPolling()
        #expect(controller.calls == [.startPurchaseConfirmation])

        // the store heard that the payment is credited: the next read ends it
        viewModel.purchaseCredited()
        #expect(controller.calls == [.startPurchaseConfirmation, .startPlanPurchaseConfirmation])
        #expect(viewModel.isPolling)
        controller.emit(SdkPurchaseConfirmationStateConfirmed)
        #expect(!viewModel.isPolling)
        #expect(confirmed == 1)
    }

    /// The credit is reported after the poll gave up: the give-up goes.
    @Test func aCreditAfterTheGiveUpClearsIt() {
        let controller = FakeSubscriptionBalanceController()
        let viewModel = makeViewModel(controller)
        viewModel.purchaseAwaitsCredit = { true }
        viewModel.setActive(true)
        viewModel.startPolling()
        controller.emit(SdkPurchaseConfirmationStateConfirmationGaveUp)
        #expect(viewModel.purchaseConfirmationTimedOut)
        controller.calls.removeAll()

        viewModel.purchaseCredited()
        #expect(!viewModel.purchaseConfirmationTimedOut)
        #expect(controller.calls.isEmpty)
    }

    @Test func timeInactiveDoesNotRunOutTheConfirmation() {
        let controller = FakeSubscriptionBalanceController()
        let viewModel = makeViewModel(controller)
        viewModel.setActive(true)
        viewModel.startPolling()
        controller.calls.removeAll()

        // the buyer leaves the app (an SCA step, the App Store's sheets) and
        // comes back: the controller's budget is paused and resumed with it
        viewModel.setActive(false)
        viewModel.setActive(true)

        #expect(controller.calls.filter { $0 != .refresh } == [.setForeground(false), .setForeground(true)])
        // the view model has no deadline of its own: still waiting
        #expect(viewModel.isPolling)
        #expect(!viewModel.purchaseConfirmationTimedOut)
    }

    @Test func theControllerGivingUpIsSurfaced() {
        let controller = FakeSubscriptionBalanceController()
        let viewModel = makeViewModel(controller)
        viewModel.setActive(true)
        viewModel.startPolling()
        controller.calls.removeAll()

        controller.emit(SdkPurchaseConfirmationStateWaitingForConfirmation)
        #expect(!viewModel.purchaseConfirmationTimedOut)

        controller.emit(SdkPurchaseConfirmationStateConfirmationGaveUp)
        #expect(viewModel.purchaseConfirmationTimedOut)
        #expect(!viewModel.isPolling)
        // the terminal state is acknowledged; the session poll goes on
        #expect(controller.calls == [.clearPurchaseConfirmation])

        // the idle that follows changes nothing
        controller.emit(SdkPurchaseConfirmationStateIdle)
        #expect(viewModel.purchaseConfirmationTimedOut)

        // a new attempt starts clean
        viewModel.startPolling()
        #expect(!viewModel.purchaseConfirmationTimedOut)
        #expect(viewModel.isPolling)
        #expect(controller.calls == [.clearPurchaseConfirmation, .startPlanPurchaseConfirmation])
    }

    @Test func aConfirmedPurchaseEndsTheConfirmation() {
        let controller = FakeSubscriptionBalanceController()
        let viewModel = makeViewModel(controller)
        viewModel.setActive(true)
        viewModel.startPolling()
        controller.calls.removeAll()

        controller.emit(SdkPurchaseConfirmationStateConfirmed)

        #expect(!viewModel.isPolling)
        #expect(!viewModel.purchaseConfirmationTimedOut)
        #expect(controller.calls == [.clearPurchaseConfirmation])
    }

    @Test func aStateWithNoConfirmationRunningIsIgnored() {
        let controller = FakeSubscriptionBalanceController()
        let viewModel = makeViewModel(controller)
        viewModel.setActive(true)

        controller.emit(SdkPurchaseConfirmationStateConfirmationGaveUp)

        #expect(!viewModel.purchaseConfirmationTimedOut)
        #expect(!controller.calls.contains(.clearPurchaseConfirmation))
    }

    // MARK: a refused card

    /// The server refused the card payment being confirmed (a yearly trial
    /// whose card failed its CVC check): no Pro is coming, so the
    /// confirmation ends at once rather than giving up two minutes later and
    /// saying the purchase may still land.
    @Test func aRefusedPurchaseEndsTheConfirmationWithoutAGiveUp() {
        let controller = FakeSubscriptionBalanceController()
        let viewModel = makeViewModel(controller)
        viewModel.setActive(true)
        viewModel.startPolling()
        controller.calls.removeAll()

        viewModel.cancelPurchaseConfirmation()

        #expect(!viewModel.isPolling)
        #expect(!viewModel.purchaseConfirmationTimedOut)
        #expect(controller.calls == [.cancelPurchaseConfirmation])

        // a late state from the cancelled confirmation changes nothing
        controller.emit(SdkPurchaseConfirmationStateConfirmationGaveUp)
        #expect(!viewModel.purchaseConfirmationTimedOut)
    }

    /// The hosted checkout's refusal can come after the poll's budget ran out
    /// (the sdk asks again every five minutes): the refusal replaces the
    /// give-up.
    @Test func aRefusalAfterTheGiveUpClearsIt() {
        let controller = FakeSubscriptionBalanceController()
        let viewModel = makeViewModel(controller)
        viewModel.setActive(true)
        viewModel.startPolling()
        controller.emit(SdkPurchaseConfirmationStateConfirmationGaveUp)
        #expect(viewModel.purchaseConfirmationTimedOut)
        controller.calls.removeAll()

        viewModel.cancelPurchaseConfirmation()

        #expect(!viewModel.purchaseConfirmationTimedOut)
        #expect(!viewModel.isPolling)
        // nothing was running to cancel
        #expect(controller.calls.isEmpty)
    }
}
