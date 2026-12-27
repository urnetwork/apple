//
//  RecordEraseTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Erasing from the record: what the page says at each step, and when it has
/// its button.
struct RecordEraseTests {
    private func review(_ change: (inout RecordEraseScreen.Plan) -> Void = { _ in }) -> RecordEraseScreen {
        var plan = RecordEraseScreen.Plan(revision: 7, subjectId: SdkSidecarRecordEraseSession)
        change(&plan)
        var screen = RecordEraseScreen(stepId: SdkSidecarRecordEraseStepReview, plan: plan)
        screen.canErase = true
        return screen
    }

    private func isWord(_ text: String) -> Bool { !text.isEmpty && !text.contains("record_erase") }

    // MARK: the button

    /// It stands under a plan that is counted, and names the one that is drawn.
    @Test func theButtonIsOfThePlanThatIsDrawn() {
        var screen = review()
        #expect(screen.asked?.revision == 7)
        screen.canErase = false
        #expect(screen.asked == nil)
        screen.canErase = true
        // the last count is still drawn while another runs
        for stepId in [
            SdkSidecarRecordEraseStepPlanning, SdkSidecarRecordEraseStepErasing, SdkSidecarRecordEraseStepChecking,
            SdkSidecarRecordEraseStepDone, SdkSidecarRecordEraseStepPartial, SdkSidecarRecordEraseStepFailed,
            SdkSidecarRecordEraseStepUnsure, "of a newer sdk",
        ] {
            screen.stepId = stepId
            #expect(screen.asked == nil, "\(stepId)")
        }
    }

    @Test func anErasureUnderWayIsNotGoneBackFrom() {
        var screen = review()
        #expect(screen.canGoBack(from: .find))
        // the way back closes a page that a menu opened
        #expect(!screen.canGoBack(from: .session(runId: "run")))
        #expect(!screen.canGoBack(from: .teamEntry(logId: "log", entryId: "entry")))
        for stepId in [
            SdkSidecarRecordEraseStepFind, SdkSidecarRecordEraseStepErasing, SdkSidecarRecordEraseStepChecking,
        ] {
            screen.stepId = stepId
            #expect(!screen.canGoBack(from: .find), "\(stepId)")
        }
    }

    // MARK: words

    @Test func eachStepSaysWhatItIs() {
        let running = [
            SdkSidecarRecordEraseStepPlanning, SdkSidecarRecordEraseStepErasing, SdkSidecarRecordEraseStepChecking,
        ].compactMap { RecordEraseWords.activity($0) }
        #expect(Set(running).count == 3 && running.allSatisfy(isWord))
        for stepId in [
            SdkSidecarRecordEraseStepRefused, SdkSidecarRecordEraseStepDone, SdkSidecarRecordEraseStepGoesOn,
            SdkSidecarRecordEraseStepPartial, SdkSidecarRecordEraseStepFailed, SdkSidecarRecordEraseStepUnsure,
        ] {
            let lines = RecordEraseWords.outcome(RecordEraseScreen(stepId: stepId))
            #expect(!lines.isEmpty && lines.allSatisfy(isWord), "\(stepId)")
            #expect(RecordEraseWords.activity(stepId) == nil)
        }
        #expect(RecordEraseWords.outcome(RecordEraseScreen(stepId: "of a newer sdk")).isEmpty)
    }

    /// What went, what is on its way and what stands, each only where there is
    /// some of it.
    @Test func aPartSaysWhatItLeft() {
        var screen = RecordEraseScreen(stepId: SdkSidecarRecordEraseStepPartial)
        screen.erasedCount = 3
        screen.leftCount = 2
        screen.errorId = SdkSidecarRecordEraseErrorOffline
        #expect(RecordEraseWords.outcome(screen) == [
            sidecarText("record_erase_partial"), sidecarText("record_erase_done", 3), sidecarText("record_erase_left", 2),
            sidecarText("record_erase_error_offline"),
        ])
    }

    @Test func eachErrorHasItsSentence() {
        let known = [
            SdkSidecarRecordEraseErrorOffline, SdkSidecarRecordEraseErrorNotAdmin, SdkSidecarRecordEraseErrorNotConfirmed,
            SdkSidecarRecordEraseErrorMissing, SdkSidecarRecordEraseErrorGone, SdkSidecarRecordEraseErrorForever,
            SdkSidecarRecordEraseErrorTooLarge, SdkSidecarRecordEraseErrorIndex, SdkSidecarRecordEraseErrorFailed,
        ].map(RecordEraseWords.error)
        #expect(Set(known).count == known.count && known.allSatisfy(isWord))
        #expect(RecordEraseWords.error(SdkSidecarVaultKeyWaiting) == sidecarText("storage_key_other_device"))
        #expect(RecordEraseWords.error("of a newer sdk") == sidecarText("record_erase_error_failed"))
    }

    @Test func whatGoesAndWhatStaysHaveWords() {
        let goes = [
            SdkSidecarRecordEraseGoesMessages, SdkSidecarRecordEraseGoesFiles, SdkSidecarRecordEraseGoesTools,
            SdkSidecarRecordEraseGoesModels, SdkSidecarRecordEraseGoesOther,
        ].map { RecordEraseWords.goes(.init(id: $0, count: 2)) }
        #expect(Set(goes).count == goes.count && goes.allSatisfy(isWord))
        #expect(RecordEraseWords.goes(.init(id: "of a newer sdk", count: 2)) == sidecarText("record_erase_goes_other", 2))
        let stays = [
            SdkSidecarRecordEraseStaysRest, SdkSidecarRecordEraseStaysRuns, SdkSidecarRecordEraseStaysHelpers,
            SdkSidecarRecordEraseStaysShared, SdkSidecarRecordEraseStaysCalls, SdkSidecarRecordEraseStaysSearch,
            SdkSidecarRecordEraseStaysOpen, SdkSidecarRecordEraseStaysUnsent, SdkSidecarRecordEraseStaysTeam,
            SdkSidecarRecordEraseStaysAuthor, SdkSidecarRecordEraseStaysMemory, SdkSidecarRecordEraseStaysWords,
            SdkSidecarRecordEraseStaysCopies, SdkSidecarRecordEraseStaysFacts,
        ]
        let words = stays.compactMap { RecordEraseWords.stays(.init(id: $0, count: 2)) }
        #expect(words.count == stays.count && Set(words).count == stays.count && words.allSatisfy(isWord))
        #expect(RecordEraseWords.stays(.init(id: "of a newer sdk", count: 2)) == nil)
        let scopes = RecordEraseWords.scopeIds.map(RecordEraseWords.scope)
        #expect(Set(scopes).count == 3 && scopes.allSatisfy(isWord))
    }

    @Test func theTitleSaysWhatIsErased() {
        let titles = [SdkSidecarRecordEraseSession, SdkSidecarRecordEraseMessage, SdkSidecarRecordEraseEntry].map { id in
            RecordEraseWords.title(review { $0.subjectId = id })
        }
        #expect(Set(titles).count == 3 && titles.allSatisfy(isWord))
        #expect(RecordEraseWords.title(RecordEraseScreen()) == sidecarText("record_erase_title"))
    }

    // MARK: finding

    private func row(_ label: String, kindId: String = SdkSidecarRecordEraseSession) -> RecordEraseScreen.Row {
        .init(
            id: "key", kindId: kindId, label: label, deviceName: "", lastAt: nil, byteCount: 0, isInUse: false,
            isHelper: false
        )
    }

    /// A name is someone's or a model's text: one line, whatever it holds.
    @Test func aNameStaysOnItsLine() {
        #expect(RecordEraseWords.title(row("Fix\n the\r\nשלום")) == sidecarName("Fix the שלום"))
        #expect(RecordEraseWords.about(.init(label: "a\nb"))?.contains("\n") == false)
        #expect(RecordEraseWords.title(row(" \n")) == sidecarText("record_erase_session_unnamed"))
        #expect(RecordEraseWords.title(row("", kindId: SdkSidecarRecordEraseEntry))
            == sidecarText("record_erase_entry", sidecarAddress("key")))
    }

    /// While the search still runs, nothing is said to be missing.
    @Test func noMatchIsSaidOnceTheSearchIsOver() {
        var screen = RecordEraseScreen()
        #expect(RecordEraseWords.nothing(screen) == sidecarText("record_erase_empty"))
        screen.query = "invoice"
        screen.searchId = SdkSidecarSessionSearchRunning
        #expect(RecordEraseWords.nothing(screen) == nil)
        screen.searchId = SdkSidecarSessionSearchComplete
        #expect(RecordEraseWords.nothing(screen) == sidecarText("record_erase_no_match"))
        #expect(RecordEraseWords.search(SdkSidecarSessionSearchFailed)?.canRetry == true)
        #expect(RecordEraseWords.search(SdkSidecarSessionSearchPartial)?.canRetry == false)
        #expect(RecordEraseWords.search(SdkSidecarSessionSearchComplete) == nil)
    }
}
