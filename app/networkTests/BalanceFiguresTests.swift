import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/**
 * The usage bar's figures before a balance loaded (monitor alert 213). They
 * printed "0 B" until the server answered, a balance the server never gave,
 * and had no failed state: a read that failed, or whose answer never came back
 * (the sdk now fails it at its deadline, sdk
 * TestABalanceFetchWithNoAnswerFailsAtItsDeadline), left them there for the
 * session with no retry. Now they load, fail with a retry, or show the balance,
 * and a balance that loaded stays through a later failure.
 */
@MainActor
struct BalanceFiguresTests {

    private func makeViewModel(_ controller: FakeSubscriptionBalanceController) -> SubscriptionBalanceViewModel {
        SubscriptionBalanceViewModel(
            urApiService: MockUrApiService(),
            refreshJwt: {},
            balanceController: controller
        )
    }

    private static func balance() -> SdkSubscriptionBalanceResult {
        let result = SdkSubscriptionBalanceResult()
        result.startBalanceByteCount = 100
        result.balanceByteCount = 60
        result.openTransferByteCount = 10
        return result
    }

    @Test func theFiguresLoadUntilTheFirstReadAnswers() {
        let viewModel = makeViewModel(FakeSubscriptionBalanceController())
        #expect(viewModel.balanceFiguresLoad == .loading)
    }

    /// The root cause: a failed read with no balance had no state of its own,
    /// so the figures kept their placeholder.
    @Test func aFailedReadWithNoBalanceFailsTheFigures() {
        let controller = FakeSubscriptionBalanceController()
        let viewModel = makeViewModel(controller)
        controller.onFetchFailed?("balance read timed out")
        #expect(viewModel.balanceFiguresLoad == .failed)

        // the retry's read loads them
        controller.onBalance?(Self.balance())
        #expect(viewModel.balanceFiguresLoad == .loaded)
        #expect(viewModel.availableByteCount == 60)
    }

    @Test func aLoadedBalanceStaysThroughALaterFailure() {
        let controller = FakeSubscriptionBalanceController()
        let viewModel = makeViewModel(controller)
        controller.onBalance?(Self.balance())
        controller.onFetchFailed?("503 Service Unavailable")
        #expect(viewModel.balanceFiguresLoad == .loaded)
        #expect(viewModel.availableByteCount == 60)
    }

    /// One retry for the plan and the figures: the figures offer theirs only
    /// when the plan row shows none (a Pro claim, a guest).
    @Test func theFiguresOfferTheRetryOnlyWhenThePlanRowDoesNot() {
        #expect(UsageBar.figuresOfferRetry(figuresLoad: .failed, planLoad: .loaded, planShowsGuest: false))
        #expect(UsageBar.figuresOfferRetry(figuresLoad: .failed, planLoad: .failed, planShowsGuest: true))
        #expect(!UsageBar.figuresOfferRetry(figuresLoad: .failed, planLoad: .failed, planShowsGuest: false))
        #expect(!UsageBar.figuresOfferRetry(figuresLoad: .loading, planLoad: .loaded, planShowsGuest: false))
        #expect(!UsageBar.figuresOfferRetry(figuresLoad: .loaded, planLoad: .failed, planShowsGuest: true))
    }
}
