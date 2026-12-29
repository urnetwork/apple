//
//  NamePageTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What the pages about a network's name say.
struct NamePageTests {
    private let at = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func eachStateOfAClaimHasItsWords() {
        let ids = [
            SdkSidecarNameClaimWaiting, SdkSidecarNameClaimPerson, SdkSidecarNameClaimMoved,
            SdkSidecarNameClaimLapsed, SdkSidecarNameClaimCancelled, SdkSidecarNameClaimRefused,
        ]
        let words = ids.map { NameWords.claim(.init(id: "c", name: "ravenwood", stateId: $0, moveAt: at)) }
        #expect(Set(words.compactMap { $0 }).count == ids.count)
        #expect(NameWords.claim(.init(id: "c", name: "ravenwood", stateId: "a newer state")) == nil)
    }

    /// Who claimed the name is said with how.
    @Test func aNameClaimedWithXSaysWhose() {
        var screen = NamePageScreen()
        #expect(NameWords.binding(screen) == nil)
        screen.bindingId = SdkSidecarNameBindingX
        #expect(NameWords.binding(screen) == sidecarText("name_claimed_with_x"))
        screen.handle = "@ravenwood"
        #expect(NameWords.binding(screen) == sidecarText("name_claimed_with_x_handle", sidecarAddress("@ravenwood")))
    }

    /// The day a name moves is in the words before the claim, and what is given up
    /// for it.
    @Test func anOfferSaysWhatItDoes() {
        let held = NameWords.offer(.init(
            handle: "@ravenwood", name: "ravenwood", outcomeId: SdkSidecarNameOfferHeld, moveAt: at,
            currentName: "otter"
        ))
        #expect(held.first?.contains(NameWords.day(at)) == true)
        #expect(held.last == sidecarText("name_offer_gives_up", NameWords.name("otter")))
        let none = NameWords.offer(.init(
            handle: "@ab", outcomeId: SdkSidecarNameOfferNo, reasonId: SdkSidecarNameReasonShort
        ))
        #expect(none == [
            sidecarText("name_offer_no_name", sidecarAddress("@ab")), sidecarText("name_reason_short"),
        ])
    }

    /// Asking for a name that a person decides about is no claim of it.
    @Test func theButtonSaysWhetherItClaimsOrAsks() {
        let free = NameWords.claimLabel(.init(name: "ravenwood", outcomeId: SdkSidecarNameOfferFree))
        let person = NameWords.claimLabel(.init(name: "ravenwood", outcomeId: SdkSidecarNameOfferPerson))
        #expect(free == sidecarText("name_offer_claim", NameWords.name("ravenwood")))
        #expect(person == sidecarText("name_offer_claim_person", NameWords.name("ravenwood")))
    }

    @Test func aNoticeCountsDaysOnlyWhileTheNameMovesByItself() {
        let waiting = NameWords.notice(.init(id: "n", name: "ravenwood", moveAt: at, daysLeft: 5))
        #expect(waiting.contains(sidecarText("name_notice_days", "5")))
        let person = NameWords.notice(.init(
            id: "n", name: "ravenwood", stateId: SdkSidecarNameClaimPerson, daysLeft: 5, isObjected: true
        ))
        #expect(person.contains(sidecarText("name_notice_objected")))
        #expect(!person.contains(sidecarText("name_notice_days", "5")))
        #expect(NameWords.daysLeft(1) == sidecarText("name_notice_day"))
        #expect(NameWords.daysLeft(0) == nil)
    }

    @Test func anErrorIsNeverSilent() {
        #expect(NameWords.error("") == nil)
        #expect(NameWords.error("a newer error") == sidecarText("name_error_failed"))
        #expect(NameWords.error(SdkSidecarNameReasonClaimOpen) == sidecarText("name_error_claim_open"))
        // a limit without a day has no sentence with an empty one
        #expect(NameWords.error(SdkSidecarNameErrorLimit) == sidecarText("name_error_failed"))
        #expect(NameWords.error(SdkSidecarNameErrorLimit, retryAt: at)?.contains(NameWords.day(at)) == true)
        #expect(NameWords.error(SdkSidecarNameErrorNotStartedHere) == sidecarText("name_error_not_started_here"))
    }

    /// Only a web page opens from a case.
    @Test func onlyPagesOpen() {
        #expect(NameWords.page("https://example.com/a") != nil)
        #expect(NameWords.page("urnetwork://oauth/x-name?a=b") == nil)
        #expect(NameWords.page("file:///etc/hosts") == nil)
        #expect(NameWords.page("example.com") == nil)
    }

    /// The attempt that is at X is for the sign-in that began it, and once.
    @Test func anAttemptIsOfOneSignIn() throws {
        let kept = NameAttempt()
        let api = SdkApi()
        let secret = try #require(TeamSecret("attempt"))
        kept.keep(secret, for: api)
        #expect(kept.take(for: SdkApi()) == nil)
        kept.keep(secret, for: api)
        #expect(kept.take(for: api) == secret)
        #expect(kept.take(for: api) == nil)
    }

    @MainActor
    @Test func aReturnWaitsForItsPageAndIsReadOnce() throws {
        let router = DeepLinkRouter()
        router.openNameReturn(try #require(URL(string: "urnetwork://oauth/x-name?state=s")))
        #expect(router.pendingApiBrowserSignIn == nil)
        #expect(router.consumeNameReturn()?.text == "urnetwork://oauth/x-name?state=s")
        #expect(router.consumeNameReturn() == nil)
    }

    @Test func aCaseSaysWhoMayAnswer() {
        let holder = NameWords.state(SdkSidecarNameCaseAnswering, isHolder: true, answerBy: at, decideBy: nil)
        let other = NameWords.state(SdkSidecarNameCaseAnswering, isHolder: false, answerBy: at, decideBy: nil)
        #expect(holder != other)
        // a day that isn't known isn't left empty in a sentence
        #expect(NameWords.state(SdkSidecarNameCaseDeciding, isHolder: true, answerBy: nil, decideBy: nil) == nil)
    }

    // MARK: long lists

    /// The sites are headings only where the list is long enough for them, and
    /// their order is the one given.
    @Test func addressesStandUnderTheirSites() {
        var screen = NameAddressesScreen()
        screen.uses = [
            .init(id: "1", address: "a@x.ur.network", site: "shop.example", startsGroup: true),
            .init(id: "2", address: "b@x.ur.network", site: "shop.example"),
            .init(id: "3", address: "c@x.ur.network", site: "bank.example", startsGroup: true),
        ]
        #expect(screen.groups.map(\.site) == [""])
        screen.sizeId = SdkSidecarNameSizeMedium
        #expect(screen.groups.map(\.site) == ["shop.example", "bank.example"])
        #expect(screen.groups.map { $0.uses.map(\.id) } == [["1", "2"], ["3"]])
        screen.uses = []
        #expect(screen.groups.isEmpty)
    }

    @Test func aLongCaseStandsUnderItsStages() {
        let first = NameCaseScreen.Entry(id: "1", stageId: SdkSidecarNameStageAnswer, startsStage: true)
        let next = NameCaseScreen.Entry(id: "2", stageId: SdkSidecarNameStageAnswer)
        #expect(NameWords.heading(first, sizeId: SdkSidecarNameSizeSmall) == nil)
        #expect(NameWords.heading(first, sizeId: SdkSidecarNameSizeLarge) == sidecarText("name_case_stage_answer"))
        #expect(NameWords.heading(next, sizeId: SdkSidecarNameSizeLarge) == nil)
    }
}
