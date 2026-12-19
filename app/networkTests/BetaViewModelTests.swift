import Foundation
import Testing
@testable import URnetwork

/**
 * Account › Beta's actions: a request and a leave go to the server, the
 * plan is read again after either, and each sends its event. A guest the
 * server refuses gets the guest line (Q18); leaving only asks the server
 * and deletes nothing on the device (Q19).
 */
@MainActor
struct BetaViewModelTests {

    private final class FakeCalls: EarlyAccessCalling {
        var requestResult: EarlyAccessCallResult = .done
        var leaveResult: EarlyAccessCallResult = .done
        var onRequest: (() -> Void)?
        var requests: [String] = []
        var leaves: [String] = []

        func request(program: String) async -> EarlyAccessCallResult {
            requests.append(program)
            onRequest?()
            return requestResult
        }

        func leave(program: String) async -> EarlyAccessCallResult {
            leaves.append(program)
            return leaveResult
        }
    }

    private final class Recorder {
        var events: [BetaEvents.Event] = []
        var planReads = 0
    }

    private static func model(_ calls: FakeCalls, _ recorder: Recorder) -> BetaViewModel {
        BetaViewModel(
            calls: calls,
            readPlan: { recorder.planReads += 1 },
            send: { recorder.events.append($0) }
        )
    }

    private static let waiting = BetaCard.waiting(BetaWaiting(
        requestTime: nil,
        place: BetaPlace(position: 4, waiting: 10),
        pause: nil,
        dailyAdmit: nil
    ))

    private static let member = BetaCard.member(BetaMember(links: [BetaLink(platform: .web, url: BetaCard.webAppURL)]))

    @Test func aRequestAsksTheServerReadsThePlanAndSendsItsEvent() async {
        let calls = FakeCalls()
        let recorder = Recorder()
        let model = Self.model(calls, recorder)
        await model.request()
        #expect(calls.requests == ["sidecar"])
        #expect(recorder.planReads == 1)
        #expect(recorder.events == [BetaEvents.requested()])
        #expect(!model.failed)
        #expect(!model.inFlight)
    }

    @Test func aGuestRefusalShowsTheGuestLine() async {
        let calls = FakeCalls()
        calls.requestResult = .guest
        let recorder = Recorder()
        let model = Self.model(calls, recorder)
        await model.request()
        #expect(model.refusedAsGuest)
        #expect(model.shownCard(.request(dailyAdmit: nil)) == .guest)
        // nothing shows where the build shows nothing
        #expect(model.shownCard(.hidden) == .hidden)
        #expect(recorder.events.isEmpty)
        #expect(recorder.planReads == 0)
    }

    @Test func aFailedRequestChangesNothing() async {
        let calls = FakeCalls()
        calls.requestResult = .failed
        let recorder = Recorder()
        let model = Self.model(calls, recorder)
        await model.request()
        #expect(model.failed)
        #expect(recorder.events.isEmpty)
        #expect(recorder.planReads == 0)
    }

    @Test func leavingTheWaitlistSendsFromWaitlist() async {
        let calls = FakeCalls()
        let recorder = Recorder()
        let model = Self.model(calls, recorder)
        model.confirmingLeave = true
        await model.leave(from: Self.waiting)
        #expect(calls.leaves == ["sidecar"])
        #expect(recorder.events == [BetaEvents.left(from: .waitlist)])
        #expect(recorder.planReads == 1)
        #expect(!model.confirmingLeave)
    }

    /// Leaving the beta asks the server only: the view model holds no store
    /// of the device's, so nothing on the device can be deleted by it (Q19).
    @Test func leavingTheBetaSendsFromBeta() async {
        let calls = FakeCalls()
        let recorder = Recorder()
        let model = Self.model(calls, recorder)
        await model.leave(from: Self.member)
        #expect(calls.leaves == ["sidecar"])
        #expect(recorder.events == [BetaEvents.left(from: .beta)])
        #expect(recorder.planReads == 1)
    }

    @Test func thereIsNothingToLeaveWithoutARow() async {
        let calls = FakeCalls()
        let recorder = Recorder()
        let model = Self.model(calls, recorder)
        for card in [BetaCard.hidden, .guest, .request(dailyAdmit: nil)] {
            await model.leave(from: card)
        }
        #expect(calls.leaves.isEmpty)
        #expect(recorder.events.isEmpty)
    }

    @Test func oneImpressionPerAppearanceAndNoneForNothing() {
        let recorder = Recorder()
        let model = Self.model(FakeCalls(), recorder)
        model.cardShown(.hidden)
        #expect(recorder.events.isEmpty)
        model.cardShown(.request(dailyAdmit: nil))
        model.cardShown(.hidden)
        model.cardShown(Self.waiting)
        model.cardShown(Self.member)
        #expect(recorder.events == [BetaEvents.cardShown()])
        model.cardHidden()
        model.cardShown(Self.waiting)
        #expect(recorder.events == [BetaEvents.cardShown(), BetaEvents.cardShown()])
    }

    @Test func aLinkTapSendsItsPlatform() {
        let recorder = Recorder()
        let links = [
            BetaLink(platform: .ios, url: URL(string: "https://example.com/tf")!),
            BetaLink(platform: .android, url: URL(string: "https://example.com/play")!),
            BetaLink(platform: .web, url: BetaCard.webAppURL)
        ]
        let model = BetaViewModel(
            calls: FakeCalls(), readPlan: {},
            currentCard: { .member(BetaMember(links: links)) },
            send: { recorder.events.append($0) }
        )
        var opened: [URL] = []
        for link in links {
            model.openLink(link) { opened.append($0) }
        }
        #expect(opened == links.map { $0.url })
        #expect(recorder.events == [BetaEvents.linkTapped(.ios)!, BetaEvents.linkTapped(.android)!])
    }

    @Test func aRetiredSignInOrAnOldMemberLinkCannotNavigate() {
        let link = BetaLink(platform: .ios, url: URL(string: "https://example.com/tf")!)
        var current = false
        var card = BetaCard.member(BetaMember(links: [link]))
        let recorder = Recorder()
        let model = BetaViewModel(
            calls: FakeCalls(), readPlan: {}, isCurrent: { current },
            currentCard: { card }, send: { recorder.events.append($0) }
        )
        var opened: [URL] = []
        model.openLink(link) { opened.append($0) }
        current = true
        let other = BetaLink(platform: .ios, url: URL(string: "https://example.com/new")!)
        for next in [BetaCard.hidden, .guest, Self.waiting, Self.member, .member(BetaMember(links: [other]))] {
            card = next
            model.openLink(link) { opened.append($0) }
        }
        #expect(opened.isEmpty)
        #expect(recorder.events.isEmpty)
    }

    @Test func replacingTheDeviceInvalidatesTheAnswerAndLeaveConfirmation() async {
        let calls = FakeCalls()
        let recorder = Recorder()
        var current = true
        calls.onRequest = { current = false }
        let model = BetaViewModel(
            calls: calls,
            readPlan: { recorder.planReads += 1 },
            isCurrent: { current },
            send: { recorder.events.append($0) }
        )
        await model.request()
        await model.leave(from: Self.member)
        model.cardShown(Self.waiting)
        #expect(model.shownCard(Self.member) == .hidden)
        #expect(!model.inFlight)
        #expect(calls.requests == ["sidecar"])
        #expect(calls.leaves.isEmpty)
        #expect(recorder.events.isEmpty)
        #expect(recorder.planReads == 0)
    }

    @Test func aGuestRefusalEndsAfterTheSignInMethodAndFreshPlan() async {
        let calls = FakeCalls()
        calls.requestResult = .guest
        let recorder = Recorder()
        let model = Self.model(calls, recorder)
        await model.request()
        #expect(model.refusedAsGuest)
        await model.signInMethodAdded()
        #expect(recorder.planReads == 1)
        #expect(!model.refusedAsGuest)
        #expect(model.shownCard(.request(dailyAdmit: 0)) == .request(dailyAdmit: 0))
        #expect(model.shownCard(.guest) == .guest)
        #expect(recorder.events.isEmpty)
    }
}
