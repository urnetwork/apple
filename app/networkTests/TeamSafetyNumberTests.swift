//
//  TeamSafetyNumberTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

struct TeamSafetyNumberTests {

    /// Both devices have to show it the same way, or nobody can compare it.
    @Test func theSafetyNumberIsThreeLinesOfFourGroups() {
        let groups = (1...12).map { String(format: "%05d", $0) }
        #expect(TeamSafetyNumber.lines(of: groups) == """
            00001 00002 00003 00004
            00005 00006 00007 00008
            00009 00010 00011 00012
            """)
    }

    @Test func aNumberOfAnotherLengthLosesNothing() {
        #expect(TeamSafetyNumber.lines(of: ["1", "2", "3", "4", "5"]) == "1 2 3 4\n5")
        #expect(TeamSafetyNumber.lines(of: []) == "")
    }
}
