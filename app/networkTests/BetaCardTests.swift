import Foundation
import Testing
@testable import URnetwork

/**
 * Account › Beta's card in the TestFlight build, one test per state of
 * mmm/SIDECAR-BETA.md §4 (the mockup's out, requested, paused, admitted and
 * guest), and nothing at all where the build or the server says the beta is
 * not here (Q3, Q15).
 */
struct BetaCardTests {

    private static let asked = Date(timeIntervalSince1970: 1_797_000_000)

    @Test func theAppStoreBuildShowsNothingForAnyState() {
        let states: [EarlyAccessState] = [
            EarlyAccessState(membership: .notRequested),
            EarlyAccessState(membership: .waitlisted, requestTime: Self.asked, position: 3, waiting: 40),
            EarlyAccessState(membership: .admitted, links: EarlyAccessLinks(testflight: URL(string: "https://example.com/tf")!)),
        ]
        for state in states {
            #expect(BetaCard.card(showsBeta: false, isGuest: false, state: state) == .hidden)
            #expect(BetaCard.card(showsBeta: false, isGuest: true, state: state) == .hidden)
        }
    }

    /// The plan field is absent while the program is absent or off: built
    /// dark, the beta shows nowhere, a guest's line included.
    @Test func anAbsentProgramShowsNothing() {
        #expect(BetaCard.card(showsBeta: true, isGuest: false, state: nil) == .hidden)
        #expect(BetaCard.card(showsBeta: true, isGuest: true, state: nil) == .hidden)
        #expect(!BetaCard.hidden.shows)
    }

    @Test func notOnTheListShowsTheRequestCard() {
        let card = BetaCard.card(showsBeta: true, isGuest: false, state: EarlyAccessState(membership: .notRequested))
        #expect(card == .request(dailyAdmit: nil))
        #expect(card.shows)
    }

    /// "How people get in" carries the server's daily number only when the
    /// plan read sends one; the app never types it.
    @Test func theRequestCardCarriesOnlyTheServersDailyNumber() {
        let card = BetaCard.card(showsBeta: true, isGuest: false, state: EarlyAccessState(membership: .notRequested, dailyAdmit: 25))
        #expect(card == .request(dailyAdmit: 25))
    }

    @Test func aGuestGetsTheGuestLine() {
        #expect(BetaCard.card(showsBeta: true, isGuest: true, state: EarlyAccessState(membership: .notRequested)) == .guest)
    }

    @Test func waitingShowsThePlaceAndTheNumberWaiting() {
        let state = EarlyAccessState(membership: .waitlisted, requestTime: Self.asked, position: 12, waiting: 340)
        let card = BetaCard.card(showsBeta: true, isGuest: false, state: state)
        #expect(card == .waiting(BetaWaiting(
            requestTime: Self.asked,
            place: BetaPlace(position: 12, waiting: 340),
            pause: nil,
            dailyAdmit: nil
        )))
    }

    /// No counts, no figures: nothing is invented (G3).
    @Test func waitingWithoutCountsShowsNoPlace() {
        let state = EarlyAccessState(membership: .waitlisted, requestTime: Self.asked)
        guard case .waiting(let waiting) = BetaCard.card(showsBeta: true, isGuest: false, state: state) else {
            Issue.record("expected the waiting card")
            return
        }
        #expect(waiting.place == nil)
        let zero = EarlyAccessState(membership: .waitlisted, requestTime: Self.asked, position: 0, waiting: 0)
        guard case .waiting(let zeroWaiting) = BetaCard.card(showsBeta: true, isGuest: false, state: zero) else {
            Issue.record("expected the waiting card")
            return
        }
        #expect(zeroWaiting.place == nil)
    }

    @Test func pausedShowsItsReason() {
        let state = EarlyAccessState(membership: .waitlisted, requestTime: Self.asked, position: 2, waiting: 9, paused: true, pauseReason: .capacity)
        guard case .waiting(let waiting) = BetaCard.card(showsBeta: true, isGuest: false, state: state) else {
            Issue.record("expected the waiting card")
            return
        }
        #expect(waiting.pause == .capacity)
        #expect(waiting.place == BetaPlace(position: 2, waiting: 9))
    }

    /// A pause whose reason this build cannot name shows as waiting: only the
    /// approved reason lines are ever shown (G13).
    @Test func aPauseWithAnUnknownReasonShowsAsWaiting() {
        #expect(EarlyAccessPauseReason.parse("capacity") == .capacity)
        #expect(EarlyAccessPauseReason.parse("fixing") == .fixing)
        #expect(EarlyAccessPauseReason.parse("review") == .review)
        #expect(EarlyAccessPauseReason.parse("weather") == nil)
        let state = EarlyAccessState(membership: .waitlisted, position: 2, waiting: 9, paused: true, pauseReason: nil)
        guard case .waiting(let waiting) = BetaCard.card(showsBeta: true, isGuest: false, state: state) else {
            Issue.record("expected the waiting card")
            return
        }
        #expect(waiting.paused)
        #expect(waiting.pause == nil)
    }

    @Test func snapshotGuestWinsOverAnOldMembership() {
        let old = EarlyAccessState(membership: .admitted, guest: true)
        #expect(BetaCard.card(showsBeta: true, isGuest: false, state: old) == .guest)
    }

    @Test func aPlaceAboveTheWaitingCountIsNeverDisplayed() {
        let state = EarlyAccessState(membership: .waitlisted, position: 3, waiting: 2)
        guard case .waiting(let card) = BetaCard.card(showsBeta: true, isGuest: false, state: state) else {
            Issue.record("expected the waiting card")
            return
        }
        #expect(card.place == nil)
    }

    @Test func aMemberGetsTheLinksForOtherDevices() {
        let testflight = URL(string: "https://example.com/tf")!
        let play = URL(string: "https://example.com/play")!
        let state = EarlyAccessState(membership: .admitted, links: EarlyAccessLinks(testflight: testflight, play: play))
        let card = BetaCard.card(showsBeta: true, isGuest: false, state: state)
        #expect(card == .member(BetaMember(links: [
            BetaLink(platform: .ios, url: testflight),
            BetaLink(platform: .android, url: play),
            BetaLink(platform: .web, url: BetaCard.webAppURL),
        ])))
    }

    /// The TestFlight link comes only from the server: without it there is
    /// no TestFlight row.
    @Test func aMemberWithoutLinksGetsOnlyTheWebRow() {
        let card = BetaCard.card(showsBeta: true, isGuest: false, state: EarlyAccessState(membership: .admitted))
        #expect(card == .member(BetaMember(links: [BetaLink(platform: .web, url: BetaCard.webAppURL)])))
    }

    /// ur.io/app suggests the desktop app on a computer, and skips that for
    /// who comes from an app.
    @Test func theWebRowSaysItComesFromTheApp() {
        #expect(BetaCard.webAppURL.absoluteString == "https://ur.io/app?from=app")
    }

    /// No desktop beta build ships (Q12): a desktop link gets no row here.
    @Test func aDesktopLinkGetsNoRow() {
        let desktop = URL(string: "https://example.com/desktop")!
        let links = BetaCard.memberLinks(EarlyAccessLinks(desktop: desktop))
        #expect(links == [BetaLink(platform: .web, url: BetaCard.webAppURL)])
    }

    @Test func thePlaceBarRunsFromTheFrontToTheNewest() {
        #expect(BetaPlace(position: 1, waiting: 1).barFraction == 0)
        #expect(BetaPlace(position: 1, waiting: 100).barFraction == 0)
        #expect(BetaPlace(position: 100, waiting: 100).barFraction == 1)
        #expect(BetaPlace(position: 51, waiting: 101).barFraction == 0.5)
        // the number waiting is cached a minute: a place past it sits at the end
        #expect(BetaPlace(position: 120, waiting: 100).barFraction == 1)
    }

    @Test func theEventsAreClosedSchemaWithSurfaceBuild() {
        #expect(BetaEvents.cardShown() == BetaEvents.Event(name: "early_access.card_shown", props: ["program": "sidecar", "surface": "build"]))
        #expect(BetaEvents.requested() == BetaEvents.Event(name: "early_access.requested", props: ["program": "sidecar", "surface": "build"]))
        #expect(BetaEvents.left(from: .waitlist) == BetaEvents.Event(name: "early_access.left", props: ["program": "sidecar", "from": "waitlist"]))
        #expect(BetaEvents.left(from: .beta) == BetaEvents.Event(name: "early_access.left", props: ["program": "sidecar", "from": "beta"]))
        #expect(BetaEvents.linkTapped(.ios) == BetaEvents.Event(name: "early_access.link_tapped", props: ["program": "sidecar", "platform": "ios"]))
        #expect(BetaEvents.linkTapped(.android)?.props["platform"] == "android")
        // ur.io/app is no beta link: the schema's platforms are ios, android and desktop
        #expect(BetaEvents.linkTapped(.web) == nil)
    }

    @Test func zeroKeepsTheWaitlistWithoutClaimingDailySelections() {
        for count in [nil, 0, 25] as [Int?] {
            let request = BetaCard.request(dailyAdmit: count)
            #expect(request.ruleCount == (count == 25 ? 25 : nil))
            let state = EarlyAccessState(
                membership: .waitlisted,
                position: 3,
                waiting: 20,
                paused: true,
                pauseReason: .fixing,
                dailyAdmit: count
            )
            guard case .waiting(let waiting) = BetaCard.card(showsBeta: true, isGuest: false, state: state) else {
                Issue.record("expected the waiting card")
                return
            }
            #expect(waiting.dailyAdmit == count)
            #expect(waiting.dailySelections == (count != 0))
            #expect(waiting.place == BetaPlace(position: 3, waiting: 20))
            #expect(waiting.pause == .fixing)
        }
    }
}
