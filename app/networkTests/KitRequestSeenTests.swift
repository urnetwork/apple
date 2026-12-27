//
//  KitRequestSeenTests.swift
//  networkTests
//

import Foundation
import SwiftUI
import Testing
@testable import URnetwork

/**
 * Approve waits until the end of a request was on the screen (decision 1155):
 * an agent could put the harmful part where the request is cut.
 */
struct KitRequestSeenTests {

    /// What shows after the person scrolled to `top` in a part 200 high.
    private func scroll(_ seen: inout KitRequestSeen<String>, _ request: String, height: Double, to top: Double) {
        seen.see(KitSight.of(height: height, top: top, window: 200), of: request)
        seen.stood(request)
    }

    @Test func aLongRequestWaitsForItsEnd() {
        var seen = KitRequestSeen<String>()
        #expect(!seen.allows("rm"))
        scroll(&seen, "rm", height: 800, to: 0)
        #expect(!seen.allows("rm"))
        #expect(seen.isLong("rm"))
        scroll(&seen, "rm", height: 800, to: 598)
        #expect(!seen.allows("rm"))
        scroll(&seen, "rm", height: 800, to: 599.5)
        #expect(seen.allows("rm"))
        // and stays so, back at its beginning
        scroll(&seen, "rm", height: 800, to: 0)
        #expect(seen.allows("rm"))
        #expect(seen.isLong("rm"))
    }

    @Test func aShortRequestWaitsForNothing() {
        var seen = KitRequestSeen<String>()
        seen.see(KitSight.of(height: 200, top: 0, window: 200), of: "ls")
        #expect(seen.allows("ls"))
        #expect(!seen.isLong("ls"))
    }

    /// A keyboard came up over a request that was whole on the screen.
    @Test func whatWasWholeOnceDoesNotWaitAgain() {
        var seen = KitRequestSeen<String>()
        scroll(&seen, "ls", height: 180, to: 0)
        seen.see(KitSight.of(height: 180, top: 0, window: 90), of: "ls")
        #expect(seen.allows("ls"))
    }

    @Test func aChangedRequestStartsAgain() {
        var seen = KitRequestSeen<String>()
        scroll(&seen, "rm a", height: 800, to: 600)
        #expect(seen.allows("rm a"))
        // even before anything of it is measured
        #expect(!seen.allows("rm b"))
        scroll(&seen, "rm b", height: 800, to: 0)
        #expect(!seen.allows("rm b"))
        #expect(!seen.allows("rm a"))
    }

    /// While a page finds its sizes, a request may look shorter than it is.
    @Test func anEndThatDidNotStandCountsForNothing() {
        var seen = KitRequestSeen<String>()
        seen.see(KitSight.of(height: 150, top: 0, window: 200), of: "rm")
        seen.see(KitSight.of(height: 800, top: 0, window: 200), of: "rm")
        seen.stood("rm")
        #expect(!seen.allows("rm"))
    }

    @Test func aScreenReaderPastTheLastLineCounts() {
        var seen = KitRequestSeen<String>()
        scroll(&seen, "rm", height: 800, to: 0)
        seen.reached("rm")
        #expect(seen.allows("rm"))
        #expect(!seen.allows("rm -rf"))
    }

    /// Else a long sentence over the buttons reaches out of a small screen, and
    /// the end of the request never comes over the foot.
    @Test func aFootWithoutRoomGivesItsWordsToTheRequest() {
        #expect(!KitFootRoom.isTight(.large, isLow: false))
        #expect(!KitFootRoom.isTight(.xxxLarge, isLow: false))
        #expect(KitFootRoom.isTight(.accessibility1, isLow: false))
        #expect(KitFootRoom.isTight(.large, isLow: true))
    }

    @Test func nothingIsKnownOfWhatIsNotMeasured() {
        #expect(KitSight.of(height: 0, top: 0, window: 200) == .unknown)
        #expect(KitSight.of(height: 800, top: 0, window: 0) == .unknown)
        #expect(!KitSight.unknown.hasEnd)
        #expect(!KitSight.cut.hasEnd)
    }
}
