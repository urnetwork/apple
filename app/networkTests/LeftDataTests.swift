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

    private func offered(_ ids: [String] = ["a"]) -> LeftDataOffer {
        let offer = LeftDataOffer()
        offer.look { $0(LeftDataScreen(networks: ids.map { LeftDataScreen.Network(id: $0, networkId: $0) })) }
        return offer
    }

    /// Nobody loses a second network by an answer about the first.
    @Test func onlyTheChosenRowsAreErased() {
        let offer = offered(["a", "b"])
        offer.ask()
        #expect(offer.screen?.chosenIds == ["a", "b"])
        offer.choose("b", false)
        var erased: [[String]] = []
        offer.erase({ answered, answer in
            erased.append(answered.chosenIds)
            // too late for what is on its way
            offer.choose("b", true)
            answer("failed")
        }, again: {})
        // the same press goes on with the same rows
        offer.erase({ answered, answer in
            erased.append(answered.chosenIds)
            answer("")
        }, again: {})
        #expect(erased == [["a"], ["a"]])
        #expect(offer.screen?.step == .erased)
    }

    /// What the app keeps beside the sdk goes for the same rows.
    @Test func aNetworkLeftOutKeepsWhatTheAppHasOfIt() {
        func answered(_ rows: [(networkId: String, isChosen: Bool)]) -> LeftDataScreen {
            LeftDataScreen(networks: rows.enumerated().map {
                LeftDataScreen.Network(id: "\($0.offset)", networkId: $0.element.networkId, isChosen: $0.element.isChosen)
            })
        }
        let one = answered([("a", true), ("b", false)])
        #expect(!one.isAllChosen)
        #expect(one.chosenNetworkIds == ["a"])
        #expect(answered([("a", true), ("b", true)]).isAllChosen)
        // data that can't be read names no network
        #expect(answered([("", true), ("b", false)]).chosenNetworkIds.isEmpty)
        // two rows of one network, and one of them stays
        #expect(answered([("a", true), ("a", false)]).chosenNetworkIds.isEmpty)
    }

    @Test func withoutARowNothingIsErased() {
        let offer = offered(["a", "b"])
        offer.ask()
        offer.choose("a", false)
        offer.choose("b", false)
        offer.erase({ _, _ in Issue.record("erased what nobody chose") }, again: {})
        #expect(offer.screen?.step == .asked)
        // all are chosen again as the question opens anew
        offer.close()
        offer.ask()
        #expect(offer.screen?.chosenIds == ["a", "b"])
    }

    @Test func aRowNamesItsNetwork() {
        let id = "0190a1b2-c3d4-7000-8000-000000000001"
        func title(_ networkId: String, _ name: String) -> String {
            LeftDataScreen.Network(id: "x", networkId: networkId, name: name).title
        }
        #expect(title(id, "home").contains("home"))
        #expect(title(id, "home").contains("0190a1b2"))
        #expect(!title(id, "home").contains(id))
        #expect(title(id, "") == sidecarAddress(id))
        #expect(title("", "") == sidecarText("left_data_unknown"))
    }

    @Test func nothingLeftIsNoButton() {
        let offer = LeftDataOffer()
        offer.look { $0(nil) }
        #expect(offer.screen == nil)
        // and nothing to ask about
        offer.ask()
        offer.erase({ _, _ in Issue.record("erased without a question") }, again: {})
        #expect(offer.screen == nil)
    }

    @Test func onlyTheRedButtonErases() {
        let offer = offered()
        // not before the question
        offer.erase({ _, _ in Issue.record("erased without a question") }, again: {})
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
        offer.erase({ answer = $1 }, again: {})
        #expect(offer.screen?.step == .erasing)
        #expect(offer.screen?.canClose == false)
        offer.close()
        #expect(offer.screen?.step == .erasing)
        // nor begun a second time
        offer.erase({ _, _ in Issue.record("began twice") }, again: {})
        answer?("")
        #expect(offer.screen?.step == .erased)
        offer.close()
        #expect(offer.screen == nil)
    }

    @Test func whatIsLeftGoesOnWithTheSamePress() {
        let offer = offered()
        offer.ask()
        offer.erase({ $1("failed") }, again: {})
        #expect(offer.screen?.step == .failed)
        #expect(offer.screen?.isOpen == true)
        offer.erase({ $1("") }, again: {})
        #expect(offer.screen?.step == .erased)
    }

    @Test func aSignInMeanwhileEndsTheQuestion() {
        let offer = offered()
        offer.ask()
        var asked = 0
        offer.erase({ $1(SdkSidecarLeftDataInUse) }, again: { asked += 1 })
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
        func facts(_ byteCount: Int64, _ day: Date?) -> String? {
            LeftDataScreen.Network(id: "x", byteCount: byteCount, lastUsedAt: day).facts
        }
        #expect(facts(0, nil) == nil)
        #expect(facts(5_000_000, nil) == sidecarSize(5_000_000))
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(facts(0, day)?.contains(day.formatted(date: .abbreviated, time: .omitted)) == true)
    }
}
