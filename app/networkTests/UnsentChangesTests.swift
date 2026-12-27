//
//  UnsentChangesTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Changes that aren't in the storage, which the person decides about
/// (owner decisions 1466 and 1480).
struct UnsentChangesTests {
    typealias Change = UnsentChangesScreen.Change
    typealias Version = UnsentChangesScreen.Version

    private let at = Date(timeIntervalSince1970: 1_800_000_000)

    private func mine(isRemoved: Bool = false, isByAgent: Bool = false, textStateId: String = "") -> Version {
        Version(
            isHere: true, at: at, byteCount: 12_000, isRemoved: isRemoved, isByAgent: isByAgent, textStateId: textStateId
        )
    }

    private func theirs(name: String = "Studio", isRemoved: Bool = false, textStateId: String = "") -> Version {
        Version(isHere: false, deviceName: name, at: at, isRemoved: isRemoved, textStateId: textStateId)
    }

    private func changed(mine: Version? = nil, theirs: Version? = nil) -> Change {
        Change(
            id: "q1", versionKey: "v1", name: "notes.md", folderPath: "work", mine: mine ?? self.mine(), theirs: theirs,
            canTakeMine: true, canTakeTheirs: true, canTakeBoth: true
        )
    }

    private func refused(_ reasonId: String, isRemoved: Bool = false) -> Change {
        Change(
            id: "q1", versionKey: "v1", name: "notes.md", reasonId: reasonId, mine: mine(isRemoved: isRemoved),
            canTakeAgain: true, canDelete: true, canSave: true
        )
    }

    private func choice(_ change: Change, _ id: String) throws -> UnsentChoice {
        try #require(UnsentChangesWords.choices(change).first { $0.id == id })
    }

    // MARK: what it is and why

    @Test func aMessageAndWhatWasLeftForSomebodyHaveNoName() {
        var change = refused(SdkSidecarStorageConflictReasonRefused)
        #expect(UnsentChangesWords.title(change) == sidecarName("notes.md"))
        change.kindId = SdkSidecarStorageConflictKindMail
        #expect(UnsentChangesWords.title(change) == sidecarText("unsent_mail"))
        change.kindId = SdkSidecarStorageConflictKindDeposit
        #expect(UnsentChangesWords.title(change) == sidecarText("unsent_deposit"))
        // one that a newer sdk names
        change.kindId = "a newer kind"
        #expect(UnsentChangesWords.title(change) == sidecarText("unsent_mail"))
    }

    @Test(arguments: [
        SdkSidecarStorageConflictReasonChanged, SdkSidecarStorageConflictReasonNotAllowed,
        SdkSidecarStorageConflictReasonRepositoryGone, SdkSidecarStorageConflictReasonNoRoom,
        SdkSidecarStorageConflictReasonNotStorable, SdkSidecarStorageConflictReasonFailed,
        SdkSidecarStorageConflictReasonUncertain, SdkSidecarStorageConflictReasonContentLost,
        SdkSidecarStorageConflictReasonRefused,
    ])
    func eachReasonHasItsWords(reasonId: String) {
        #expect(UnsentChangesWords.reason(refused(reasonId)) == sidecarText("unsent_reason_\(reasonId)"))
    }

    @Test func aReasonThatThisAppDoesNotKnowSaysThatItWasRefused() {
        #expect(UnsentChangesWords.reason(refused("a newer reason")) == sidecarText("unsent_reason_refused"))
    }

    @Test func aVersionSaysWhoseItIs() {
        let when = sidecarWhen(at)
        let size = sidecarSize(12_000)
        #expect(UnsentChangesWords.version(mine()) == sidecarText("unsent_here", when, size))
        #expect(UnsentChangesWords.version(mine(isByAgent: true)) == sidecarText("unsent_here_agent", when, size))
        #expect(UnsentChangesWords.version(mine(isRemoved: true)) == sidecarText("unsent_here_deleted", when))
        #expect(
            UnsentChangesWords.version(mine(isRemoved: true, isByAgent: true))
                == sidecarText("unsent_here_deleted_agent", when)
        )
        #expect(UnsentChangesWords.version(theirs()) == sidecarText("unsent_there", sidecarName("Studio"), when))
        #expect(
            UnsentChangesWords.version(theirs(isRemoved: true))
                == sidecarText("unsent_there_deleted", sidecarName("Studio"), when)
        )
        #expect(
            UnsentChangesWords.version(theirs(name: "", isRemoved: true))
                == sidecarText("unsent_there_deleted_unnamed", when)
        )
        // with no time the name alone, and a deletion is never left out
        var unknown = theirs(name: "")
        unknown.at = nil
        #expect(UnsentChangesWords.version(unknown) == sidecarText("bot_sessions_another_device"))
        unknown.isRemoved = true
        #expect(UnsentChangesWords.version(unknown) != sidecarText("bot_sessions_another_device"))
    }

    @Test func aVersionThatCannotBeReadSaysWhy() {
        var change = changed()
        #expect(UnsentChangesWords.missing(change) == sidecarText("unsent_there_unread"))
        change.isTheirsOffline = true
        #expect(UnsentChangesWords.missing(change) == sidecarText("unsent_there_offline"))
        #expect(UnsentChangesWords.missing(changed(theirs: theirs())) == nil)
        // what was refused never had another version
        #expect(UnsentChangesWords.missing(refused(SdkSidecarStorageConflictReasonNoRoom)) == nil)
    }

    // MARK: the choices

    @Test func onlyWhatTheSdkAllowsIsOfferedAndInItsOrder() {
        let nothing = Change(id: "q1", versionKey: "v1", mine: mine())
        #expect(UnsentChangesWords.choices(nothing).isEmpty)
        #expect(UnsentChangesWords.choices(changed(theirs: theirs())).map(\.id) == [
            SdkSidecarStorageConflictTakeMine, SdkSidecarStorageConflictTakeTheirs, SdkSidecarStorageConflictTakeBoth,
        ])
        #expect(UnsentChangesWords.choices(refused(SdkSidecarStorageConflictReasonFailed)).map(\.id) == [
            SdkSidecarStorageConflictTakeAgain, SdkSidecarStorageConflictTakeDelete,
        ])
    }

    /// Nothing that somebody wrote goes without a question.
    @Test func aVersionThatIsLostIsAskedAboutFirst() throws {
        let change = changed(theirs: theirs())
        let keep = try choice(change, SdkSidecarStorageConflictTakeMine)
        #expect(keep.question == .init(title: sidecarText("unsent_keep_title"), message: sidecarText("unsent_keep_line")))
        #expect(!keep.isDanger)
        let take = try choice(change, SdkSidecarStorageConflictTakeTheirs)
        #expect(take.question == .init(title: sidecarText("unsent_take_title"), message: sidecarText("unsent_take_line")))
        #expect(take.isDanger)
        #expect(try choice(change, SdkSidecarStorageConflictTakeBoth).question == nil)
        let delete = try choice(refused(SdkSidecarStorageConflictReasonNoRoom), SdkSidecarStorageConflictTakeDelete)
        #expect(delete.question?.message == sidecarText("unsent_delete_line"))
        #expect(delete.isDanger)
    }

    @Test func theQuestionSaysWhatCannotBeBroughtBack() throws {
        var change = changed(theirs: theirs())
        change.keepsNoOldVersions = true
        #expect(
            try choice(change, SdkSidecarStorageConflictTakeMine).question?.message == sidecarText("unsent_keep_line_none")
        )
        // the person never saw what they would take
        let unseen = try choice(changed(), SdkSidecarStorageConflictTakeTheirs)
        #expect(unseen.question?.message.contains(sidecarText("unsent_take_unseen")) == true)
        #expect(unseen.question?.message.contains(sidecarText("unsent_take_line")) == true)
    }

    @Test func aFileThatWasDeletedHereHasOtherWords() throws {
        let change = changed(mine: mine(isRemoved: true), theirs: theirs())
        let keep = try choice(change, SdkSidecarStorageConflictTakeMine)
        #expect(keep.label == sidecarText("unsent_keep_deleted"))
        #expect(keep.isDanger)
        #expect(keep.question?.title == sidecarText("unsent_keep_deleted_title"))
        let take = try choice(change, SdkSidecarStorageConflictTakeTheirs)
        #expect(take.label == sidecarText("unsent_take_kept"))
        #expect(take.question == nil)
        #expect(!take.isDanger)
        let forget = try choice(
            refused(SdkSidecarStorageConflictReasonNotAllowed, isRemoved: true), SdkSidecarStorageConflictTakeDelete
        )
        #expect(forget.label == sidecarText("unsent_forget"))
        #expect(forget.question == nil)
    }

    @Test func aFileThatWasDeletedThereIsPutBack() throws {
        let keep = try choice(changed(theirs: theirs(isRemoved: true)), SdkSidecarStorageConflictTakeMine)
        #expect(keep.label == sidecarText("unsent_keep_back"))
        #expect(keep.question == nil)
        #expect(!keep.isDanger)
    }

    /// Sent again it may arrive twice, and only there.
    @Test func sendingAgainSaysWhereItMayArriveTwice() throws {
        let uncertain = try choice(refused(SdkSidecarStorageConflictReasonUncertain), SdkSidecarStorageConflictTakeAgain)
        #expect(uncertain.note == sidecarText("unsent_again_twice"))
        #expect(uncertain.question == nil)
        #expect(!uncertain.isDanger)
        let failed = try choice(refused(SdkSidecarStorageConflictReasonFailed), SdkSidecarStorageConflictTakeAgain)
        #expect(failed.note == nil)
    }

    // MARK: looking at it, and what came of it

    @Test func whatTheySayIsOfferedUntilItWasRead() {
        #expect(changed(theirs: theirs()).canCompare)
        // two deletions say nothing
        #expect(!changed(mine: mine(isRemoved: true), theirs: theirs(isRemoved: true)).canCompare)
        let reading = SdkSidecarStorageConflictTextReading
        #expect(changed(mine: mine(textStateId: reading), theirs: theirs(textStateId: reading)).isComparing)
        let shown = SdkSidecarStorageConflictTextShown
        let read = changed(mine: mine(textStateId: shown), theirs: theirs(textStateId: SdkSidecarStorageConflictTextOther))
        #expect(!read.canCompare)
        #expect(!read.isComparing)
        #expect(changed(mine: mine(textStateId: SdkSidecarStorageConflictTextFailed)).canCompare)
    }

    /// The save may fail, and then nothing else has the change.
    @Test func nothingElseCanBeChosenWhileItIsSaved() {
        var change = refused(SdkSidecarStorageConflictReasonNoRoom)
        #expect(change.isFree)
        change.isSaving = true
        #expect(!change.isFree)
        change.isSaving = false
        change.takingId = SdkSidecarStorageConflictTakeAgain
        #expect(!change.isFree)
    }

    @Test func savingSaysHowManyAndWhere() {
        #expect(UnsentChangesWords.save(changed(theirs: theirs())) == sidecarText("unsent_save_both"))
        // a deletion makes no file
        #expect(UnsentChangesWords.save(changed(theirs: theirs(isRemoved: true))) == sidecarText("unsent_save_one"))
        #expect(UnsentChangesWords.save(changed(mine: mine(isRemoved: true), theirs: theirs())) == sidecarText("unsent_save_one"))
        var change = refused(SdkSidecarStorageConflictReasonNoRoom)
        #expect(UnsentChangesWords.save(change) == sidecarText("unsent_save_one"))
        #expect(UnsentChangesWords.saved(change) == nil)
        change.savedPaths = ["/a/person/Documents/kept/notes.md"]
        #expect(UnsentChangesWords.saved(change) == sidecarText("unsent_saved", sidecarName("kept")))
    }

    @Test func whatWasNotDoneSaysWhy() {
        var change = changed(theirs: theirs())
        #expect(UnsentChangesWords.error(change) == nil)
        for id in [
            SdkSidecarStorageConflictErrorMoved, SdkSidecarStorageConflictErrorWaits,
            SdkSidecarStorageConflictErrorHolderOffline, SdkSidecarStorageConflictErrorFolder,
            SdkSidecarStorageConflictErrorUnsure,
        ] {
            change.errorId = id
            #expect(UnsentChangesWords.error(change) == sidecarText("unsent_error_\(id)"))
        }
        change.errorId = "a newer error"
        #expect(UnsentChangesWords.error(change) == sidecarText("unsent_error_failed"))
    }

    @Test func aChoiceThatOnlyTookItsChangeAwaySaysNothing() {
        #expect(UnsentChangesWords.done(nil) == nil)
        #expect(UnsentChangesWords.done(.init(copyName: "", isWaiting: false)) == nil)
        #expect(
            UnsentChangesWords.done(.init(copyName: "notes 2.md", isWaiting: false))
                == sidecarText("unsent_done_copy", sidecarName("notes 2.md"))
        )
        #expect(UnsentChangesWords.done(.init(copyName: "", isWaiting: true)) == sidecarText("unsent_done_waits"))
    }

    /// A question ends with the versions it was asked about.
    @Test func aNewerVersionIsAnotherQuestion() {
        let change = changed(theirs: theirs())
        let newer = Change(id: change.id, versionKey: "v2")
        #expect(change.shownKey != newer.shownKey)
    }

    // MARK: Storage

    @Test func whatWaitsSaysWhatItWaitsFor() {
        func sync(_ waitsId: String) -> String {
            StorageWords.sync(.init(isOffline: false, holderName: "nas", queuedCount: 2, waitsId: waitsId))
        }
        #expect(sync(SdkSidecarStorageWaitsFull) == sidecarText("unsaved_waits_full", 2))
        #expect(sync(SdkSidecarStorageWaitsLocked) == sidecarText("unsaved_waits_locked", 2))
        #expect(sync("") == sidecarText("storage_sync_waiting_for_holder", 2, sidecarName("nas")))
        #expect(sync("a newer reason") == sync(""))
    }
}
