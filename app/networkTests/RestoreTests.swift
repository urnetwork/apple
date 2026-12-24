//
//  RestoreTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What the page of a restore from an export shows at each point, and says.
struct RestoreTests {

    private let made = RestoreScreen.Export(madeAt: Date(timeIntervalSince1970: 1_760_000_000))

    @Test func theFolderIsPickedFirstAndAgainAfterAStop() {
        #expect(RestoreScreen(stateId: SdkSidecarStorageRestoreReady).step == .pick)
        #expect(RestoreScreen(stateId: SdkSidecarStorageRestoreStopped).step == .pick)
        #expect(RestoreScreen(stateId: SdkSidecarStorageRestoreReady, export: made).step == .offer(made))
        #expect(RestoreScreen(stateId: SdkSidecarStorageRestoreStopped).takesExport)
        #expect(
            !RestoreScreen(
                stateId: SdkSidecarStorageRestoreStopped, actId: SdkSidecarStorageRestoreActGiveUp
            ).takesExport
        )
        #expect(!RestoreScreen(stateId: SdkSidecarStorageRestoreNone).takesExport)
    }

    /// What runs comes before what was there: a second press would do nothing.
    @Test func whatRunsIsShownWithHowFarItIs() {
        let bytes = sidecarText("bot_work_of", sidecarSize(1_000_000), sidecarSize(4_000_000))
        let restoring = RestoreScreen(
            stateId: SdkSidecarStorageRestoreReady, export: made, actId: SdkSidecarStorageRestoreActRestore,
            doneByteCount: 1_000_000, totalByteCount: 4_000_000
        )
        #expect(
            restoring.step == .working(
                .filled(KitPart(filled: 0.25)), count: bytes, line: sidecarText("storage_restore_running")
            )
        )
        // nobody knows how much it is yet
        #expect(
            RestoreScreen(stateId: SdkSidecarStorageRestoreReady, actId: SdkSidecarStorageRestoreActCheck).step
                == .working(.indefinite, count: "", line: sidecarText("storage_restore_checking"))
        )
    }

    @Test func theWordsAreAskedForAgainWithTheReason() {
        for (state, words) in [
            (SdkSidecarStorageRestoreUnfiled, "storage_restore_unfiled"),
            (SdkSidecarStorageRestoreLapsed, "storage_restore_lapsed"),
            (SdkSidecarStorageRestoreAdmitted, "storage_restore_admitted"),
        ] {
            #expect(RestoreScreen(stateId: state).step == .words(line: sidecarText(words)))
            // the field stays, and its button is busy
            let going = RestoreScreen(stateId: state, actId: SdkSidecarStorageRestoreActGoOn)
            #expect(going.step == .words(line: sidecarText(words)))
            #expect(going.isGoingOn)
        }
    }

    /// Known before anything is written, so no words are asked for.
    @Test func anExportThatCannotBeRestoredHereSaysWhy() {
        #expect(made.refusalId.isEmpty)
        #expect(RestoreScreen.Export(memberCount: 2, hasCode: false).refusalId == SdkSidecarStorageRestoreErrorMembers)
        #expect(RestoreScreen.Export(hasCode: false).refusalId == SdkSidecarStorageRestoreErrorNoWords)
        #expect(RestoreScreen.Export(hasRoom: false).refusalId == SdkSidecarStorageRestoreErrorNoRoom)
    }

    @Test func aReasonOfALaterSdkMayBeTriedAgain() {
        #expect(RestoreScreen().error == nil)
        #expect(RestoreScreen(errorId: "a newer reason").error == sidecarText("storage_restore_retry"))
    }

    /// The request ends at an hour of its last day, so the day before is the
    /// last whole one, also where a clock is set back.
    @Test func theLastDayIsAWholeOne() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        func date(_ month: Int, _ day: Int, _ hour: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: 30)))
        }
        #expect(RestoreWait(lapsesAt: try date(6, 10, 0)).lastDay(in: calendar) == (try date(6, 9, 0)))
        #expect(RestoreWait(lapsesAt: try date(10, 25, 23)).lastDay(in: calendar) == (try date(10, 24, 23)))
        #expect(RestoreWait().line == nil)
    }

    /// A page with an error on it stays until the person has read it.
    @Test func thePageEndsWhereThereIsNothingToRestoreInto() {
        #expect(RestoreScreen(stateId: SdkSidecarStorageRestoreNone).isOver)
        #expect(!RestoreScreen(stateId: SdkSidecarStorageRestoreNone, errorId: SdkSidecarStorageRestoreErrorInUse).isOver)
        #expect(!RestoreScreen().isOver)
    }
}
