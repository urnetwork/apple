//
//  LeftStorageTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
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

    /// It has no day of a sign-out: only when it was used last is known.
    @Test func whatSomebodyElseLeftSaysWhenItWasUsedAndHasNoDelete() {
        let day = Date(timeIntervalSince1970: 1_760_000_000)
        let used = String(
            format: String(localized: "Last used %@"), day.formatted(date: .abbreviated, time: .omitted)
        )
        let theirs = LeftStorage(
            id: "a", reasonId: SdkSidecarKeptStorageLeftSignedIn, lastUsedAt: day, byteCount: 5_000_000
        )
        #expect(theirs.title == sidecarText("storage_left_row"))
        #expect(theirs.line == KitRules.facts([used, sidecarSize(5_000_000)]))
        #expect(!theirs.canDelete)
        // one that this device can tell nothing of but that it is here
        #expect(LeftStorage(id: "b", reasonId: SdkSidecarKeptStorageLeftSignedIn).line == nil)

        let own = LeftStorage(id: "c", leftAt: day, canDelete: true)
        let screen = LeftStorageScreen(version: 1, rows: [own, theirs])
        #expect(screen.own == [own])
        #expect(screen.theirs == [theirs])
        #expect(screen.startedOwn == nil)
    }

    @Test func theOldDevicesStorageIsSaidToBeThat() {
        var old = LeftStorage(id: "a", reasonId: SdkSidecarKeptStorageStartOver)
        #expect(old.title == sidecarText("storage_old_row"))
        #expect(old.whatGoes == sidecarText("storage_old_delete_body"))
        // the note says that it can be deleted
        #expect(LeftStorageScreen(version: 1, rows: [old]).startedOwn == nil)
        old.canDelete = true
        #expect(LeftStorageScreen(version: 1, rows: [old]).startedOwn == sidecarText("storage_start_own"))
        // the recovery code could still have opened it
        old.canUse = true
        #expect(old.whatGoes.hasSuffix(sidecarText("storage_old_delete_final")))
    }

    /// Of a kind that a later sdk names, it reads as a sign-out's.
    @Test func aReasonThatIsNewReadsAsASignOuts() {
        let row = LeftStorage(id: "a", reasonId: "new")
        #expect(row.title == sidecarText("storage_left_row"))
        #expect(row.whatGoes == sidecarText("storage_left_delete_body"))
        #expect(!row.isTheirs)
    }

    /// Whoever is signed in now may be somebody else.
    @Test func itNamesNobody() {
        #expect(LeftStorage(id: "0197-network", byteCount: 1, isFailed: true).line?.contains("0197") == false)
    }
}
