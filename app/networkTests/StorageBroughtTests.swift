//
//  StorageBroughtTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Files that come into the network's storage: this device's own, those of an
/// export or a takeout, and the full copies on further devices (owner decision
/// 1593).
struct StorageBroughtTests {

    // MARK: what both pages say alike

    @Test func everyReasonToWaitAndToStayHasItsOwnWords() {
        let waits = [
            SdkSidecarStorageBringWaitsHolder, SdkSidecarStorageBringWaitsRoom, SdkSidecarStorageBringWaitsRoomHere,
            SdkSidecarStorageBringWaitsApp, SdkSidecarStorageBringWaitsUnmetered,
            SdkSidecarStorageBringWaitsReaders, SdkSidecarStorageBringWaitsRetry,
        ]
        #expect(Set(waits.compactMap { StorageBroughtWords.waits($0, holderName: "nas") }).count == waits.count)
        #expect(StorageBroughtWords.waits(SdkSidecarStorageBringWaitsNone, holderName: "nas") == nil)
        let stays = [
            SdkSidecarStorageStaysOtherMember, SdkSidecarStorageStaysNotAdmin, SdkSidecarStorageStaysReaders,
            SdkSidecarStorageStaysNewReaders,
            SdkSidecarStorageStaysRules, SdkSidecarStorageStaysDiffers, SdkSidecarStorageStaysLeftOut,
            SdkSidecarStorageStaysAccess, SdkSidecarStorageStaysUnfinished, SdkSidecarStorageStaysGit,
            SdkSidecarStorageStaysGitFile,
        ]
        #expect(Set(stays.compactMap(StorageBroughtWords.stays)).count == stays.count)
        #expect(StorageBroughtWords.stays("newer") == nil)
    }

    /// The vault has no name of its own, and a row never stands empty.
    @Test func aRowWithoutANameGoesByItsKind() {
        #expect(StorageBroughtWords.title("notes", kindId: SdkSidecarStorageBroughtRepositories) == "notes")
        #expect(
            StorageBroughtWords.title("", kindId: SdkSidecarStorageBroughtVault)
                == sidecarText("storage_brought_vault")
        )
        #expect(StorageBroughtWords.part(.init(id: "newer", count: 2, byteCount: 0)) == nil)
    }

    @Test func aBarWithoutASizeSaysNone() {
        #expect(StorageBroughtWords.sizes(.init()) == nil)
        #expect(StorageBroughtWords.sizes(.init(doneByteCount: 1, totalByteCount: 2)) != nil)
    }

    // MARK: this device's files

    private func join(_ stateId: String, stays: [StorageBrought.Stay] = []) -> StorageJoinScreen {
        StorageJoinScreen(
            shown: .init(body: .content), stateId: stateId, holderKindId: SdkSidecarStorageHolderDevice,
            holderName: "nas", names: [.init(name: "notes", asName: "notes 2")], stays: stays
        )
    }

    /// What is compared and with which device, before the person says yes.
    @Test func theQuestionNamesTheOtherDevice() {
        let lines = StorageJoinWords.lines(join(SdkSidecarStorageJoinCompare))
        #expect(lines.count == 2)
        #expect(lines.allSatisfy { $0.contains("nas") })
        var hosted = join(SdkSidecarStorageJoinAsk)
        hosted.holderKindId = SdkSidecarStorageHolderHosted
        #expect(StorageJoinWords.lines(hosted) == [sidecarText("storage_join_about_hosted")])
    }

    /// Where something stayed here, the end doesn't say that everything is there.
    @Test func theEndSaysWhereSomethingStayed() {
        #expect(StorageJoinWords.lines(join(SdkSidecarStorageJoinDone)) == [sidecarText("storage_join_done")])
        #expect(StorageJoinWords.lines(join(SdkSidecarStorageJoinDoneSome)) == [sidecarText("storage_join_done_some")])
        // and so does the row in Storage
        let row = { StorageJoinWords.row(.init(stateId: $0, holderKindId: "", holderName: "nas")) }
        #expect(row(SdkSidecarStorageJoinDoneSome) == sidecarText("storage_join_done_some"))
        #expect(row(SdkSidecarStorageJoinDone) == sidecarText("storage_join_done"))
    }

    @Test func aNameThatChangesIsToldBeforeAndAfter() throws {
        let before = try #require(StorageJoinWords.names(join(SdkSidecarStorageJoinCompare)).first)
        let after = try #require(StorageJoinWords.names(join(SdkSidecarStorageJoinDone)).first)
        #expect(before != after)
        #expect(before.contains("notes 2") && after.contains("notes 2"))
    }

    /// Whoever could read it from then on is named, and the rest are counted.
    @Test func theReadersAreNamed() {
        let few = StorageJoinWords.reader(.init(id: "r", kindId: SdkSidecarStorageBroughtRepositories, name: "notes", peopleNames: ["Ann", "Ben"], moreCount: 0))
        #expect(few.contains("Ann") && few.contains("Ben") && few.contains("notes"))
        let many = StorageJoinWords.reader(.init(id: "r", kindId: SdkSidecarStorageBroughtRepositories, name: "notes", peopleNames: ["Ann", "Ben"], moreCount: 3))
        #expect(many.contains("Ann") && many.contains("Ben") && many.contains("notes") && many.contains("3"))
        // one of a kind that there is one of has no name of its own
        let mail = StorageJoinWords.reader(
            .init(id: "m", kindId: SdkSidecarStorageBroughtMail, name: "", peopleNames: ["Ann"], moreCount: 0)
        )
        #expect(mail.contains(sidecarText("storage_brought_mail")))
    }

    /// The page leaves only once the storage said that there is nothing.
    @Test func aPageThatStillReadsStays() {
        #expect(!StorageJoinScreen().isOver)
        #expect(!join(SdkSidecarStorageJoinDone).isOver)
        #expect(join(SdkSidecarStorageJoinNone).isOver)
    }

    // MARK: an export or a takeout

    private func row(_ stateId: String, asName: String = "", stayedId: String = "") -> StorageBringBackScreen.Row {
        .init(
            id: stateId, kindId: SdkSidecarStorageBroughtRepositories, name: "notes", stateId: stateId, count: 3,
            asName: asName, isChosen: false, canChoose: true, stayedId: stayedId
        )
    }

    /// What was deleted for good is told apart from what is only missing.
    @Test func everyRowSaysHowItStands() {
        let ids = [
            SdkSidecarStorageBringBackMissing, SdkSidecarStorageBringBackDiffers, SdkSidecarStorageBringBackErased,
            SdkSidecarStorageBringBackSame, SdkSidecarStorageBringBackClosed,
        ]
        #expect(Set(ids.compactMap { StorageBringBackWords.row(row($0)) }).count == ids.count)
        #expect(
            StorageBringBackWords.row(row(SdkSidecarStorageBringBackDiffers, asName: "notes (export)"))?
                .contains("notes (export)") == true
        )
    }

    /// That somebody new could read it, and that git's history can't come back
    /// yet, is said in the list, not only at the end.
    @Test func whatCantComeBackSaysWhyInTheList() {
        for id in [SdkSidecarStorageStaysNewReaders, SdkSidecarStorageStaysGit, SdkSidecarStorageStaysGitFile] {
            let said = StorageBringBackWords.row(row(SdkSidecarStorageBringBackMissing, stayedId: id))
            #expect(StorageBroughtWords.stays(id).map { said?.contains($0) == true } == true)
        }
        #expect(
            StorageBringBackWords.row(row(SdkSidecarStorageBringBackMissing, stayedId: SdkSidecarStorageStaysRules))
                == StorageBringBackWords.row(row(SdkSidecarStorageBringBackMissing))
        )
    }

    @Test func everyErrorSaysWhatToDo() {
        let ids = [
            SdkSidecarStorageBringBackErrorFiles, SdkSidecarStorageBringBackErrorFolder,
            SdkSidecarStorageBringBackErrorNetwork, SdkSidecarStorageBringBackErrorWords,
            SdkSidecarStorageBringBackErrorRoom, SdkSidecarStorageBringBackErrorRoomThere,
            SdkSidecarStorageBringBackErrorRules, SdkSidecarStorageBringBackErrorRetry,
        ]
        #expect(Set(ids.compactMap(StorageBringBackWords.error)).count == ids.count)
        #expect(StorageBringBackWords.error(SdkSidecarStorageBringBackErrorNone) == nil)
        #expect(StorageBringBackWords.error("newer") == sidecarText("storage_back_error_retry"))
    }

    @Test func whatStayedOutIsListedAtTheEnd() {
        let screen = StorageBringBackScreen(
            stateId: SdkSidecarStorageBringBackDone,
            rows: [
                row(SdkSidecarStorageBringBackMissing),
                row(SdkSidecarStorageBringBackDiffers, stayedId: SdkSidecarStorageStaysRules),
            ]
        )
        #expect(screen.stays.map(\.reasonId) == [SdkSidecarStorageStaysRules])
    }

    @Test func itSaysWhenAndWhereItWasMade() {
        #expect(StorageBringBackWords.made(StorageBringBackScreen()) == nil)
        let at = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(StorageBringBackWords.made(StorageBringBackScreen(madeAt: at, deviceName: "nas"))?.contains("nas") == true)
        #expect(StorageBringBackWords.made(StorageBringBackScreen(madeAt: at)) != nil)
    }

    // MARK: full copies

    private func copy(_ stateId: String, currentAt: Date? = nil, unreadCount: Int64 = 0) -> StorageCopiesScreen.Row {
        .init(
            id: "c", groupId: SdkSidecarStorageCopyGroupCopies, deviceName: "desk", isThisDevice: false,
            stateId: stateId, doneByteCount: 1, totalByteCount: 2, unreadCount: unreadCount, currentAt: currentAt,
            actionId: SdkSidecarStorageCopyActionTakeOver, canRemove: true
        )
    }

    /// A copy without a time says none, never that it has everything.
    @Test func aCopySaysUntilWhenItHasEverything() throws {
        let at = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(StorageCopiesWords.row(copy(SdkSidecarStorageCopyCurrent)) == nil)
        let current = try #require(StorageCopiesWords.row(copy(SdkSidecarStorageCopyCurrent, currentAt: at)))
        let behind = try #require(StorageCopiesWords.row(copy(SdkSidecarStorageCopyBehind, currentAt: at)))
        #expect(current != behind)
        #expect(current.contains(StorageCopiesWords.until(at)))
        #expect(StorageCopiesWords.row(copy(SdkSidecarStorageCopyLeaving)) == sidecarText("storage_copy_leaving"))
        // what it can't read isn't in it
        #expect(StorageCopiesWords.row(copy(SdkSidecarStorageCopyCurrent, currentAt: at, unreadCount: 2)) != current)
    }

    @Test func aCopyThatIsAheadSaysThatItStays() {
        #expect(StorageCopiesWords.row(copy(SdkSidecarStorageCopyAhead)) == sidecarText("storage_copy_ahead"))
        #expect(StorageCopiesWords.row(copy(SdkSidecarStorageCopyLeft)) == sidecarText("storage_copy_left"))
    }

    /// Its changes may be nowhere else: the question says so, and asking alone
    /// deletes nothing.
    @Test func deletingACopyAsksFirstAndSaysWhatIsLost() {
        var deletions = 0
        let question = StorageCopiesWords.deletion(of: copy(SdkSidecarStorageCopyAhead)) { deletions += 1 }
        #expect(question.title.contains("desk"))
        #expect(question.message == sidecarText("storage_copy_delete_body"))
        #expect(question.action.isDanger && deletions == 0)
        question.action.run()
        #expect(deletions == 1)
    }

    /// The question names both devices and the last moment that isn't lost, with
    /// its time on another day too.
    @Test func takingOverSaysWhatIsLost() {
        let at = Date(timeIntervalSince1970: 1_700_000_000)
        let question = { (currentAt: Date?) in
            StorageCopiesScreen.TakeOver(
                version: 1, key: "c", deviceName: "desk", oldName: "nas", currentAt: currentAt, isMissingKnown: true,
                missingCount: 0, missingNames: [], moreCount: 0, canConfirm: true
            )
        }
        let body = StorageCopiesWords.takeOverBody(question(at))
        #expect(body.contains("desk") && body.contains("nas"))
        let lost = StorageCopiesWords.takeOverTime(question(at))
        #expect(lost.contains(StorageCopiesWords.until(at)) && lost.contains("nas"))
        // a copy that was never finished has no time to name
        #expect(StorageCopiesWords.takeOverTime(question(nil)) == sidecarText("storage_copy_take_over_unfinished"))
        let time = at.formatted(date: .omitted, time: .shortened)
        #expect(StorageCopiesWords.until(at, now: at) == time)
        #expect(StorageCopiesWords.until(at, now: at.addingTimeInterval(200_000)) != time)
    }

    /// Once the storage moved nothing says that it still moves, also while the
    /// lost device waits to be removed.
    @Test(arguments: [SdkSidecarStorageTakeOverWaits, SdkSidecarStorageTakeOverDone])
    func aCopyThatTookOverIsNoLongerTakingOver(takeOverId: String) {
        let screen = StorageCopiesScreen(isOffered: true, takeOverId: takeOverId, takeOverName: "desk")
        #expect(StorageCopiesWords.takeOver(screen) == sidecarText("storage_copy_took_over", sidecarName("desk")))
    }

    @Test func aHolderThatIsGoneSaysSo() {
        var screen = StorageCopiesScreen(isOffered: true, holderName: "nas")
        #expect(StorageCopiesWords.about(screen).count == 1)
        screen.awaySince = Date(timeIntervalSince1970: 1_700_000_000)
        let away = StorageCopiesWords.about(screen)
        screen.isHolderRemoved = true
        let removed = StorageCopiesWords.about(screen)
        #expect(away.count == 2 && removed.count == 2 && away != removed)
        #expect(StorageCopiesWords.takeOver(screen) == nil)
    }

    /// An enclave that may only be locked isn't lost, and no copy can take its
    /// place until the person says that it is.
    @Test func aHolderThatMayOnlyBeLockedSaysSo() {
        var screen = StorageCopiesScreen(isOffered: true, holderName: "vault")
        screen.awaySince = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(StorageCopiesWords.about(screen).count == 2)
        screen.isHolderLocked = true
        #expect(StorageCopiesWords.about(screen).last == sidecarText("storage_copy_holder_locked", sidecarName("vault")))
    }

    /// Once the storage is hosted a copy that stayed has its row, and nothing
    /// speaks of a device that may be lost.
    @Test func hostedStorageIsNoDeviceThatCanBeLost() {
        var screen = StorageCopiesScreen(isOffered: true, holderKindId: SdkSidecarStorageHolderDevice, holderName: "nas")
        #expect(StorageCopiesWords.about(screen) == [sidecarText("storage_copy_about", sidecarName("nas"))])
        screen.holderKindId = SdkSidecarStorageHolderHosted
        screen.holderName = "URnetwork"
        #expect(StorageCopiesWords.about(screen).isEmpty)
    }
}
