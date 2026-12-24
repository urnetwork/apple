//
//  LeftStorageTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/// What the row of a storage from an earlier sign-in says.
struct LeftStorageTests {

    @Test func itSaysTheDayAndTheSizeAsFarAsTheyAreKnown() {
        let day = Date(timeIntervalSince1970: 1_760_000_000)
        let when = day.formatted(date: .abbreviated, time: .omitted)
        #expect(LeftStorage(id: "a", leftAt: day, byteCount: 5_000_000).line == KitRules.facts([when, sidecarSize(5_000_000)]))
        // a size that nobody knows is no size of nothing
        #expect(LeftStorage(id: "a", leftAt: day).line == when)
        #expect(LeftStorage(id: "a").line == nil)
    }

    /// It is still here, so it says that beside what it is.
    @Test func aDeleteThatFailedIsSaid() {
        let line = LeftStorage(id: "a", byteCount: 5_000_000, isFailed: true).line
        #expect(line == KitRules.facts([sidecarSize(5_000_000), sidecarText("storage_act_refused")]))
    }

    /// Whoever is signed in now may be somebody else.
    @Test func itNamesNobody() {
        #expect(LeftStorage(id: "0197-network", byteCount: 1, isFailed: true).line?.contains("0197") == false)
    }
}
