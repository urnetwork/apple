//
//  LeftDataTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// "Erase this device's data", which a signed-out device offers.
@MainActor
struct LeftDataTests {

    private func offered() -> LeftDataOffer {
        let offer = LeftDataOffer()
        offer.look { $0(LeftDataScreen(byteCount: 5_000_000, lastUsedAt: Date(timeIntervalSince1970: 1_800_000_000))) }
        return offer
    }

    @Test func nothingLeftIsNoButton() {
        let offer = LeftDataOffer()
        offer.look { $0(nil) }
        #expect(offer.screen == nil)
        // and nothing to ask about
        offer.ask()
        offer.erase({ _ in Issue.record("erased without a question") }, again: {})
        #expect(offer.screen == nil)
    }

    @Test func onlyTheRedButtonErases() {
        let offer = offered()
        // not before the question
        offer.erase({ _ in Issue.record("erased without a question") }, again: {})
        #expect(offer.screen?.step == .offered)
        offer.ask()
        #expect(offer.screen?.step == .asked)
        offer.close()
        #expect(offer.screen?.step == .offered)
    }

    @Test func itCannotBeClosedWhileItRuns() {
        let offer = offered()
        offer.ask()
        var answer: (@MainActor (String) -> Void)?
        offer.erase({ answer = $0 }, again: {})
        #expect(offer.screen?.step == .erasing)
        #expect(offer.screen?.canClose == false)
        offer.close()
        #expect(offer.screen?.step == .erasing)
        // nor begun a second time
        offer.erase({ _ in Issue.record("began twice") }, again: {})
        answer?("")
        #expect(offer.screen?.step == .erased)
        offer.close()
        #expect(offer.screen == nil)
    }

    @Test func whatIsLeftGoesOnWithTheSamePress() {
        let offer = offered()
        offer.ask()
        offer.erase({ $0("failed") }, again: {})
        #expect(offer.screen?.step == .failed)
        #expect(offer.screen?.isOpen == true)
        offer.erase({ $0("") }, again: {})
        #expect(offer.screen?.step == .erased)
    }

    @Test func aSignInMeanwhileEndsTheQuestion() {
        let offer = offered()
        offer.ask()
        var asked = 0
        offer.erase({ $0(SdkSidecarLeftDataInUse) }, again: { asked += 1 })
        #expect(offer.screen == nil)
        #expect(asked == 1)
    }

    /// What is read meanwhile changes nothing of an open question.
    @Test func anOpenQuestionStays() {
        let offer = offered()
        var late: (@MainActor (LeftDataScreen?) -> Void)?
        offer.look { late = $0 }
        offer.ask()
        late?(nil)
        #expect(offer.screen?.step == .asked)
    }

    @Test func theDayAndTheSizeStandOnlyWhereTheyAreKnown() {
        #expect(LeftDataScreen().facts == nil)
        #expect(LeftDataScreen(byteCount: 5_000_000).facts == sidecarSize(5_000_000))
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(LeftDataScreen(lastUsedAt: day).facts?.contains(day.formatted(date: .abbreviated, time: .omitted)) == true)
    }
}
