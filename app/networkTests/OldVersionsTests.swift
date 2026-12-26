//
//  OldVersionsTests.swift
//  networkTests
//
//  Deleting old versions of files: what a person reads before they say yes, and
//  that nothing is chosen for them.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct OldVersionsTests {
    private let day: Int64 = 24 * 60 * 60 * 1000
    private let now: Int64 = 1_798_156_800_000

    /// A file's check as it comes: nothing chosen yet.
    private func check(_ change: (SdkSidecarOldVersionsChoice) -> Void = { _ in }) -> OldVersionsScreen.Choice {
        let choice = SdkSidecarOldVersionsChoice()
        choice.path = "Notes/plan.md"
        choice.checkKey = "c1"
        choice.versionCount = 12
        choice.oldestAtMillis = now - 90 * day
        choice.newestAtMillis = now - day
        choice.freedByteCount = 48_000_000
        choice.confirmName = "plan.md"
        change(choice)
        return OldVersionsScreen.Choice(choice)
    }

    private func stays(_ ids: [String]) -> SdkStringList? {
        let list = SdkNewStringList()
        ids.forEach { list?.add($0) }
        return list
    }

    // MARK: the check

    @Test func nothingIsChosenWhenTheCheckOpens() {
        let choice = check()
        #expect(choice.whenId == SdkSidecarOldVersionsWhenNone)
        #expect(!OldVersionsWords.whens.contains { $0.id == choice.whenId })
        #expect(OldVersionsWords.whens.map(\.id) == [SdkSidecarOldVersionsWhenWeek, SdkSidecarOldVersionsWhenNow])
        #expect(OldVersionsScreen().choice == nil)
    }

    @Test func whatGoesIsSaidInFull() {
        let file = OldVersionsWords.goes(check())
        #expect(file.count == 3)
        #expect(file[0] == sidecarText("old_versions_count", Int64(12)))
        #expect(file[2] == sidecarText("old_versions_frees", sidecarSize(48_000_000)))
        let folder = OldVersionsWords.goes(check { $0.isFolder = true; $0.fileCount = 3 })
        #expect(folder[0].contains(sidecarText("old_versions_files", Int64(3))))
        // a day that isn't known is no day
        #expect(OldVersionsWords.goes(check { $0.oldestAtMillis = 0 }).count == 2)
        #expect(OldVersionsWords.goes(check { $0.freedByteCount = 0 }).last == sidecarText("old_versions_frees_none"))
    }

    /// What only this device has can't be read again anywhere: it is said right
    /// after the counts, whatever else is known.
    @Test func whatOnlyThisDeviceHasIsSaidToGoToo() {
        let choice = check {
            $0.isFolder = true
            $0.versionCount = 4
            $0.fileCount = 2
            $0.unsentCount = 3
        }
        let goes = OldVersionsWords.goes(choice)
        #expect(goes.count > 2)
        #expect(goes[1] == sidecarText("old_versions_unsent", Int64(3)))
        let none = OldVersionsWords.goes(check { $0.versionCount = 4 })
        #expect(!none.contains(sidecarText("old_versions_unsent", Int64(0))))
    }

    @Test func whatStaysIsSaidInTheOrderItCame() {
        let ids = [
            SdkSidecarOldVersionsStaySmallFiles, SdkSidecarOldVersionsStayFullCopies,
            SdkSidecarOldVersionsStayMayFullCopies, SdkSidecarOldVersionsStayOffline,
            SdkSidecarOldVersionsStayUndoCopies,
        ]
        let choice = check {
            $0.stayIds = stays(ids)
            $0.sharedByteCount = 1_000_000
            $0.keptByteCount = 2_000
        }
        #expect(OldVersionsWords.stays(choice) == [
            sidecarText("old_versions_stays_small_files"), sidecarText("old_versions_stays_full_copies"),
            sidecarText("old_versions_stays_may_full_copies"), sidecarText("old_versions_stays_offline_devices"),
            sidecarText("old_versions_stays_undo_copies"),
            sidecarText("old_versions_shared", sidecarSize(1_000_000)),
            sidecarText("old_versions_kept", sidecarSize(2_000)),
        ])
        #expect(OldVersionsWords.isTold(choice))
        #expect(OldVersionsWords.reason(choice) == nil)
        #expect(OldVersionsWords.stays(check()).isEmpty)
    }

    /// The person can't say yes to what the page doesn't say.
    @Test func somethingThatStaysWithoutWordsKeepsDeleteOff() {
        let choice = check { $0.stayIds = stays([SdkSidecarOldVersionsStayOffline, "of a newer sdk"]) }
        #expect(!OldVersionsWords.isTold(choice))
        #expect(OldVersionsWords.stays(choice).count == 1)
        #expect(OldVersionsWords.reason(choice) == sidecarText("old_versions_stays_unknown"))
    }

    @Test func aPartThatWasDeletedStandsBesideTheError() {
        let choice = check {
            $0.checkKey = ""
            $0.errorId = SdkSidecarOldVersionsErrorUnsure
            $0.partly = true
        }
        let reason = OldVersionsWords.reason(choice)
        #expect(reason?.contains(sidecarText("old_versions_error_unsure")) == true)
        #expect(reason?.contains(sidecarText("old_versions_partly")) == true)
    }

    @Test func everyErrorHasWords() {
        let failed = sidecarText("old_versions_error_failed")
        for id in [
            SdkSidecarOldVersionsErrorChanged, SdkSidecarOldVersionsErrorGone, SdkSidecarOldVersionsErrorHolderOffline,
            SdkSidecarOldVersionsErrorLimit, SdkSidecarOldVersionsErrorLocked, SdkSidecarOldVersionsErrorNotAllowed,
            SdkSidecarOldVersionsErrorNothing, SdkSidecarOldVersionsErrorStorageFull,
            SdkSidecarOldVersionsErrorTooLarge, SdkSidecarOldVersionsErrorTooLate, SdkSidecarOldVersionsErrorTyped,
            SdkSidecarOldVersionsErrorUnavailable, SdkSidecarOldVersionsErrorUnfollowed,
            SdkSidecarOldVersionsErrorUnlock, SdkSidecarOldVersionsErrorUnsure,
        ] {
            #expect(OldVersionsWords.error(id) == sidecarText("old_versions_error_\(id)"), "\(id)")
            #expect(OldVersionsWords.error(id) != failed, "\(id)")
        }
        #expect(OldVersionsWords.error(SdkSidecarOldVersionsErrorFailed) == failed)
        #expect(OldVersionsWords.error("of a newer sdk") == failed)
        // a read that says no more changed nothing and failed at nothing
        #expect(OldVersionsWords.unread(KitShown(body: .failed)) == sidecarText("old_versions_error_unavailable"))
    }

    // MARK: a folder

    private func row(_ change: (SdkSidecarOldVersionsRow) -> Void) -> OldVersionsScreen.Row? {
        let row = SdkSidecarOldVersionsRow()
        row.path = "Notes"
        row.name = "Notes"
        change(row)
        return folder { $0.rows?.add(row) }?.rows.first
    }

    private func folder(_ change: (SdkSidecarOldVersionsFolder) -> Void) -> OldVersionsScreen.Folder? {
        let folder = SdkSidecarOldVersionsFolder()
        let place = SdkSidecarOldVersionsPlace()
        place.key = "p1"
        place.shortId = "3f9a21c4"
        folder.place = place
        folder.read = SdkSidecarReadState()
        folder.read?.state = SdkSidecarReadContent
        folder.counted = true
        folder.rows = SdkNewSidecarOldVersionsRowList()
        change(folder)
        return OldVersionsScreen.Folder(folder)
    }

    @Test func aRowSaysNothingOfWhatWasNotCounted() throws {
        let bare = try #require(row { $0.isFolder = true })
        #expect(OldVersionsWords.row(bare) == nil)
        let counted = try #require(row {
            $0.isFolder = true
            $0.fileCount = 2
            $0.versionCount = 9
            $0.byteCount = 5_000_000
            $0.dropping = true
        })
        let facts = try #require(OldVersionsWords.row(counted))
        for words in [
            sidecarText("old_versions_count", Int64(9)), sidecarText("old_versions_files", Int64(2)),
            sidecarText("old_versions_total", sidecarSize(5_000_000)), sidecarText("old_versions_dropping"),
        ] {
            #expect(facts.contains(words))
        }
        // a file has no files of its own
        let file = try #require(row { $0.fileCount = 1; $0.removed = true })
        #expect(OldVersionsWords.row(file) == sidecarText("old_versions_removed"))
        // a deleted file and a folder of the same path are two rows
        #expect(file.id != counted.id)
    }

    @Test func aFolderSaysWhyItIsNotAsElsewhere() throws {
        let plain = try #require(folder { _ in })
        #expect(OldVersionsWords.notes(plain).isEmpty)
        let uncounted = try #require(folder { $0.counted = false })
        #expect(OldVersionsWords.notes(uncounted) == [sidecarText("old_versions_uncounted")])
        let locked = try #require(folder { $0.place?.locked = true })
        #expect(OldVersionsWords.notes(locked) == [sidecarText("old_versions_locked")])
        let loading = try #require(folder { $0.read = nil; $0.counted = false })
        #expect(OldVersionsWords.notes(loading) == [sidecarText("old_versions_counting")])
    }

    @Test func aFolderIsCalledByItsOwnName() throws {
        let top = try #require(folder { _ in })
        #expect(OldVersionsWords.title(top).contains("3f9a21c4"))
        let named = try #require(folder { $0.place?.name = "Notes" })
        #expect(OldVersionsWords.title(named) == sidecarName("Notes"))
        let deep = try #require(folder { $0.path = "a/b"; $0.parentPath = "a" })
        #expect(OldVersionsWords.title(deep) == sidecarName("b"))
        #expect(deep.id != top.id)
    }

    // MARK: the deletions

    private func deletion(_ change: (SdkSidecarOldVersionsDeletion) -> Void) -> OldVersionsScreen.Deletion {
        let deletion = SdkSidecarOldVersionsDeletion()
        deletion.key = "d1"
        deletion.runsAtMillis = now
        change(deletion)
        return OldVersionsScreen.Deletion(deletion)
    }

    @Test func aStateWithoutWordsIsNotSaidToBeDone() {
        let unsure = sidecarText("old_versions_state_unsure")
        #expect(OldVersionsWords.state(deletion { $0.stateId = "of a newer sdk" }) == unsure)
        #expect(OldVersionsWords.state(deletion { $0.stateId = SdkSidecarOldVersionsStateUnsure }) == unsure)
        let others = [
            SdkSidecarOldVersionsStatePending, SdkSidecarOldVersionsStateRunning, SdkSidecarOldVersionsStateDone,
            SdkSidecarOldVersionsStateStopped, SdkSidecarOldVersionsStateRefused,
        ].map { id in OldVersionsWords.state(deletion { $0.stateId = id }) }
        #expect(Set(others).count == others.count && !others.contains(unsure))
    }

    @Test func aDeletionNamesItsFirstFilesAndCountsTheRest() {
        let paths = stays(["a.md", "b.md", "c.md"])
        let facts = OldVersionsWords.facts(deletion { $0.paths = paths; $0.morePathCount = 4 })
        #expect(facts?.contains("a.md") == true)
        #expect(facts?.hasSuffix(sidecarText("old_versions_more", Int64(4))) == true)
        // files that this device can't name are only counted
        #expect(OldVersionsWords.facts(deletion { $0.morePathCount = 4 }) == sidecarText("old_versions_files", Int64(4)))
        #expect(OldVersionsWords.facts(deletion { _ in }) == nil)
        // its files can't be named here: the row still says of what it is
        let unnamed = deletion { $0.stateId = SdkSidecarOldVersionsStateRunning }
        #expect(OldVersionsWords.title(unnamed) == sidecarText("old_versions_title"))
        #expect(OldVersionsWords.supporting(unnamed) == sidecarText("old_versions_state_running"))
        let failed = deletion { $0.errorId = SdkSidecarOldVersionsErrorTooLate }
        #expect(OldVersionsWords.facts(failed) == sidecarText("old_versions_error_too_late"))
    }

    @Test func theResultSaysWhenAndWhatStays() {
        let done = SdkSidecarOldVersionsDone()
        done.path = "Notes/plan.md"
        done.runsAtMillis = now + 7 * day
        let week = OldVersionsWords.done(OldVersionsScreen.Done(done))
        done.now = true
        done.smallFilesStay = true
        let once = OldVersionsWords.done(OldVersionsScreen.Done(done))
        #expect(week != once && !week.contains(sidecarText("old_versions_done_small")))
        #expect(once.contains(sidecarText("old_versions_done_now")))
        #expect(once.contains(sidecarText("old_versions_done_small")))
        // the file's name is on the page, and not in what is read aloud
        #expect(!week.contains("plan.md") && !once.contains("plan.md"))
    }
}
