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
            choices: [
                .init(id: SdkSidecarStorageConflictTakeMine, labelId: SdkSidecarStorageConflictTakeMine,
                      asksId: SdkSidecarStorageConflictAsksKeep),
                .init(id: SdkSidecarStorageConflictTakeTheirs, labelId: SdkSidecarStorageConflictTakeTheirs,
                      asksId: SdkSidecarStorageConflictAsksTake, isDanger: true),
                .init(id: SdkSidecarStorageConflictTakeBoth, labelId: SdkSidecarStorageConflictTakeBoth),
            ]
        )
    }

    private func refused(_ reasonId: String, isRemoved: Bool = false) -> Change {
        Change(
            id: "q1", versionKey: "v1", name: "notes.md", reasonId: reasonId, mine: mine(isRemoved: isRemoved),
            choices: [
                .init(id: SdkSidecarStorageConflictTakeAgain, labelId: SdkSidecarStorageConflictTakeAgain),
                .init(id: SdkSidecarStorageConflictTakeDelete, labelId: SdkSidecarStorageConflictTakeDelete,
                      asksId: SdkSidecarStorageConflictAsksDelete, isDanger: true),
            ],
            canSave: true
        )
    }

    private func shown(_ choice: Change.Choice) throws -> UnsentChoice {
        try #require(UnsentChangesWords.choices(Change(id: "q1", versionKey: "v1", mine: mine(), choices: [choice])).first)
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

    @Test func onlyWhatTheSdkOffersIsShownAndInItsOrder() {
        #expect(UnsentChangesWords.choices(Change(id: "q1", versionKey: "v1", mine: mine())).isEmpty)
        #expect(UnsentChangesWords.choices(changed(theirs: theirs())).map(\.id) == [
            SdkSidecarStorageConflictTakeMine, SdkSidecarStorageConflictTakeTheirs, SdkSidecarStorageConflictTakeBoth,
        ])
        #expect(UnsentChangesWords.choices(refused(SdkSidecarStorageConflictReasonFailed)).map(\.id) == [
            SdkSidecarStorageConflictTakeAgain, SdkSidecarStorageConflictTakeDelete,
        ])
    }

    /// Whatever the sdk asks before has its question here, and what it doesn't
    /// ask before has none.
    @Test func everyQuestionOfTheSdkIsAsked() throws {
        let titles = [
            SdkSidecarStorageConflictAsksKeep: "unsent_keep_title",
            SdkSidecarStorageConflictAsksKeepDeleted: "unsent_keep_deleted_title",
            SdkSidecarStorageConflictAsksTake: "unsent_take_title",
            SdkSidecarStorageConflictAsksDelete: "unsent_delete_title",
        ]
        for (asksId, title) in titles {
            let choice = try shown(.init(
                id: SdkSidecarStorageConflictTakeMine, labelId: SdkSidecarStorageConflictTakeMine, asksId: asksId, isDanger: true
            ))
            #expect(choice.question?.title == sidecarText(title))
            #expect(choice.isDanger)
        }
        let both = try shown(.init(id: SdkSidecarStorageConflictTakeBoth, labelId: SdkSidecarStorageConflictTakeBoth))
        #expect(both.question == nil)
        #expect(!both.isDanger)
    }

    @Test func theQuestionSaysWhatCannotBeBroughtBack() throws {
        let mine = SdkSidecarStorageConflictTakeMine
        let keep = try shown(.init(id: mine, labelId: mine, asksId: SdkSidecarStorageConflictAsksKeep))
        #expect(keep.question?.message == sidecarText("unsent_keep_line"))
        let gone = try shown(.init(
            id: mine, labelId: mine, asksId: SdkSidecarStorageConflictAsksKeep, keepsNoOldVersions: true
        ))
        #expect(gone.question?.message == sidecarText("unsent_keep_line_none"))
        // the person never saw what they would take
        let theirs = SdkSidecarStorageConflictTakeTheirs
        let unseen = try shown(.init(
            id: theirs, labelId: theirs, asksId: SdkSidecarStorageConflictAsksTake, isTheirsUnseen: true
        ))
        #expect(unseen.question?.message.contains(sidecarText("unsent_take_unseen")) == true)
        #expect(unseen.question?.message.contains(sidecarText("unsent_take_line")) == true)
        let seen = try shown(.init(id: theirs, labelId: theirs, asksId: SdkSidecarStorageConflictAsksTake))
        #expect(seen.question?.message == sidecarText("unsent_take_line"))
    }

    /// The same choice does something else where one version is a deletion, and
    /// its button says so.
    @Test func aDeletionHasOtherWords() throws {
        let labels = [
            SdkSidecarStorageConflictTakeMine: "bot_file_keep",
            SdkSidecarStorageConflictLabelKeepDeleted: "unsent_keep_deleted",
            SdkSidecarStorageConflictLabelBringBack: "unsent_keep_back",
            SdkSidecarStorageConflictTakeTheirs: "bot_file_take",
            SdkSidecarStorageConflictLabelKeepFile: "unsent_take_kept",
            SdkSidecarStorageConflictTakeBoth: "bot_file_copy",
            SdkSidecarStorageConflictTakeAgain: "unsent_again",
            SdkSidecarStorageConflictLabelForget: "unsent_forget",
        ]
        for (labelId, text) in labels {
            #expect(try shown(.init(id: "take", labelId: labelId)).label == sidecarText(text))
        }
    }

    /// Sent again it may arrive twice, and only there.
    @Test func sendingAgainSaysWhereItMayArriveTwice() throws {
        let again = SdkSidecarStorageConflictTakeAgain
        #expect(try shown(.init(id: again, labelId: again, mayBeTwice: true)).note == sidecarText("unsent_again_twice"))
        #expect(try shown(.init(id: again, labelId: again)).note == nil)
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
        change.errorId = SdkSidecarStorageConflictErrorNoRoom
        #expect(UnsentChangesWords.error(change) == sidecarText("unsaved_queue_full"))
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
