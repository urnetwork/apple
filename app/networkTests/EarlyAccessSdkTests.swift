import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

@MainActor
struct EarlyAccessSdkTests {
    private func result(_ state: String) -> SdkSubscriptionBalanceResult {
        let entry = SdkEarlyAccessProgram()
        entry.program = "sidecar"
        entry.state = state
        entry.position = 2
        entry.waiting = 12
        entry.paused = true
        entry.pauseReason = "review"
        entry.dailyAdmit = 0
        entry.requestTime = "2026-12-10T12:00:00Z"
        let links = SdkEarlyAccessLinks()
        links.testflight = "https://example.com/test"
        links.play = "https://example.com/play"
        entry.links = links
        let list = SdkNewEarlyAccessProgramList()
        list?.add(entry)
        let plan = SdkSubscriptionBalanceResult()
        plan.earlyAccess = list
        return plan
    }

    @Test func everyPlanReadReplacesTheCardAndHidesOldLinks() async {
        let controller = FakeSubscriptionBalanceController()
        let model = SubscriptionBalanceViewModel(
            urApiService: MockUrApiService(),
            refreshJwt: {},
            balanceController: controller
        )
        #expect(model.earlyAccess == nil)
        controller.onBalance?(result("out"))
        #expect(model.earlyAccess?.membership == .notRequested)
        #expect(model.earlyAccess?.dailyAdmit == 0)
        #expect(model.earlyAccess?.position == nil)
        #expect(model.earlyAccess?.links == EarlyAccessLinks.none)

        controller.onBalance?(result("waitlisted"))
        #expect(model.earlyAccess?.membership == .waitlisted)
        #expect(model.earlyAccess?.position == 2)
        #expect(model.earlyAccess?.waiting == 12)
        #expect(model.earlyAccess?.pauseReason == .review)
        #expect(model.earlyAccess?.requestTime != nil)
        #expect(model.earlyAccess?.links == EarlyAccessLinks.none)

        controller.onBalance?(result("admitted"))
        #expect(model.earlyAccess?.links.play?.absoluteString == "https://example.com/play")
        #expect(model.earlyAccess?.links.testflight?.absoluteString == "https://example.com/test")
        #expect(model.earlyAccess?.position == nil)

        let guest = result("admitted")
        guest.guest = true
        controller.onBalance?(guest)
        #expect(model.earlyAccess?.guest == true)
        #expect(model.earlyAccess?.links == EarlyAccessLinks.none)

        controller.onBalance?(result("admitted"))
        controller.onBalance?(SdkSubscriptionBalanceResult())
        #expect(model.earlyAccess == nil)
        controller.onBalance?(result("admitted"))
        await model.refreshEarlyAccess()
        #expect(controller.calls.contains(.refresh))
        #expect(model.earlyAccess == nil)
    }

    @Test func providerRefusalsStayDistinctAndEventsStayInTheSdkSchema() {
        let reply = SdkEarlyAccessResult()
        #expect(SdkEarlyAccessCalls.answer(reply, error: nil) == .done)
        #expect(SdkEarlyAccessCalls.answer(nil, error: nil) == .failed)
        let refusal = SdkEarlyAccessError()
        refusal.code = "guest"
        reply.error = refusal
        #expect(SdkEarlyAccessCalls.answer(reply, error: nil) == .guest)
        refusal.code = "closed"
        #expect(SdkEarlyAccessCalls.answer(reply, error: nil) == .failed)
        for event in [BetaEvents.cardShown(), BetaEvents.requested(), BetaEvents.left(from: .beta)] {
            #expect(event.sdkEvent() != nil)
        }
        #expect(BetaEvents.linkTapped(.ios)?.sdkEvent() != nil)
        #expect(BetaEvents.linkTapped(.web) == nil)
    }
}
