//
//  StorageTimeLeftTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/** The time a move still takes, rounded as Android's page rounds it. */
struct StorageTimeLeftTests {

    @Test func whatIsNotKnownSaysNothing() {
        #expect(StorageTimeLeft(millis: 0) == nil)
        #expect(StorageTimeLeft(millis: -1) == nil)
    }

    @Test func aShortMoveIsInWholeMinutesRoundedUp() {
        #expect(StorageTimeLeft(millis: 1)?.seconds == 60)
        #expect(StorageTimeLeft(millis: 60_000)?.seconds == 60)
        #expect(StorageTimeLeft(millis: 60_001)?.seconds == 120)
        #expect(StorageTimeLeft(millis: 90 * 60_000)?.isInHours == false)
    }

    @Test func aLongOneIsInTheNearestHours() {
        let left = StorageTimeLeft(millis: 91 * 60_000)
        #expect(left?.isInHours == true)
        #expect(left?.seconds == 2 * 3600)
        #expect(StorageTimeLeft(millis: 149 * 60_000)?.seconds == 2 * 3600)
        #expect(StorageTimeLeft(millis: 150 * 60_000)?.seconds == 3 * 3600)
    }
}
