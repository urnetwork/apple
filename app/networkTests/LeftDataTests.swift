//
//  LeftDataTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// "Erase this device's data", which a signed-out device offers. What is asked
/// and erased is the sdk's, with its own tests.
struct LeftDataTests {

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

    /// The button is no question, and neither is nothing.
    @Test func theQuestionStaysOpenUntilItIsAnswered() {
        #expect(!LeftDataScreen().isOpen)
        #expect(!LeftDataScreen(stateId: SdkSidecarLeftDataOffer).isOpen)
        for stateId in [SdkSidecarLeftDataAsked, SdkSidecarLeftDataFailed] {
            let screen = LeftDataScreen(stateId: stateId, canChoose: true)
            #expect(screen.isOpen && !screen.isErasing)
        }
        #expect(LeftDataScreen(stateId: SdkSidecarLeftDataErasing).isOpen)
        #expect(LeftDataScreen(stateId: SdkSidecarLeftDataErased).isOpen)
    }

    /// Where a Mac's own ur has the data, the button stays and names ur logout:
    /// before, the page said nothing.
    @Test func whatAMacsOwnUrHasIsNotHidden() {
        let screen = LeftDataScreen(stateId: SdkSidecarLeftDataOffersUrLogout)
        #expect(screen.hasButton && screen.isUrs && !screen.isOpen)
        #expect(LeftDataScreen(stateId: SdkSidecarLeftDataOffer).hasButton)
        #expect(!LeftDataScreen(stateId: SdkSidecarLeftDataOffer).isUrs)
        #expect(!LeftDataScreen().hasButton)
    }

    #if os(macOS)
    /// The erase signs the ur of the terminal out of a chosen network that this
    /// Mac is still in.
    @Test func theQuestionSaysThatUrIsSignedOutToo() {
        var network = LeftDataScreen.Network(id: "x", name: "home", isEnrolled: true)
        #expect(LeftDataScreen(stateId: SdkSidecarLeftDataAsked, networks: [network]).signsUrOut)
        network.isChosen = false
        #expect(!LeftDataScreen(stateId: SdkSidecarLeftDataAsked, networks: [network]).signsUrOut)
        let left = LeftDataScreen.Network(id: "y", name: "work")
        #expect(!LeftDataScreen(stateId: SdkSidecarLeftDataAsked, networks: [network, left]).signsUrOut)
    }
    #endif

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
