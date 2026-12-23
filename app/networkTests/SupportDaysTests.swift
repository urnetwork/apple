//
//  SupportDaysTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/** The days over a conversation with support. */
struct SupportDaysTests {

    @Test func aMessageWithNoTimeStandsWithTheOneBefore() {
        let first = Date(timeIntervalSince1970: 0)
        let second = Date(timeIntervalSince1970: 200_000)
        let days = SupportDays.names(
            [(id: "a", at: nil), (id: "b", at: first), (id: "c", at: nil), (id: "d", at: second)],
            name: { $0 == first ? "first" : "second" }
        )
        #expect(days == ["a": "", "b": "first", "c": "first", "d": "second"])
    }

    @Test func todayIsSaidInWords() {
        let days = Set([Date(), Date(timeIntervalSinceNow: -86_400 * 40)].map(SupportDays.name))
        #expect(days.count == 2)
    }
}
