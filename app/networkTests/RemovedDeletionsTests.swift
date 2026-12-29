//
//  RemovedDeletionsTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/// What removed devices had deleted, which the person is asked about.
struct RemovedDeletionsTests {

    private func screen(_ set: (SdkSidecarRemovedDeletionsSnapshot) -> Void) -> RemovedDeletionsScreen {
        let snapshot = SdkSidecarRemovedDeletionsSnapshot()
        set(snapshot)
        return RemovedDeletionsScreen(snapshot)
    }

    private let row = RemovedDeletionsScreen.Deletion(id: "0190a1", review: "r1", deviceName: "Old phone", shortId: "0190")

    // MARK: the row that leads there

    @Test func theRowIsThereOnlyWhereThereIsSomethingToCheck() {
        var screen = RemovedDeletionsScreen()
        #expect(RemovedDeletionsWords.row(nil, tellsFailed: true) == nil)
        #expect(RemovedDeletionsWords.row(screen, tellsFailed: true) == nil)
        screen.shown = KitShown(body: .content)
        #expect(RemovedDeletionsWords.row(screen, tellsFailed: true) == nil)
        screen.rows = [row]
        #expect(RemovedDeletionsWords.row(screen, tellsFailed: false)?.count == 1.formatted())
        for body in [KitBody.empty, .skeleton] {
            screen.shown = KitShown(body: body)
            #expect(RemovedDeletionsWords.row(screen, tellsFailed: true) == nil)
        }
    }

    /// Other devices says that it couldn't be read, and the pages of the mail
    /// say nothing of it.
    @Test func onlyOnePageSaysThatItCouldNotBeRead() {
        var screen = RemovedDeletionsScreen()
        screen.shown = KitShown(body: .failed)
        #expect(RemovedDeletionsWords.row(screen, tellsFailed: true)?.failed == sidecarText("removed_deletions_failed"))
        #expect(RemovedDeletionsWords.row(screen, tellsFailed: false) == nil)
    }

    // MARK: an entry

    @Test func aDeviceWithoutANameIsToldApart() {
        #expect(RemovedDeletionsWords.device(row) == sidecarName("Old phone"))
        var unnamed = row
        unnamed.deviceName = ""
        #expect(RemovedDeletionsWords.device(unnamed).contains(sidecarText("remote_harnesses_unnamed")))
        #expect(RemovedDeletionsWords.device(unnamed).contains("0190"))
    }

    @Test func theLoginsAreNamedAndTheRestCounted() {
        #expect(RemovedDeletionsWords.logins(row) == nil)
        var some = row
        some.loginNames = ["Shop", "Forum"]
        #expect(RemovedDeletionsWords.logins(some) == [sidecarName("Shop"), sidecarName("Forum")].joined(separator: "\n"))
        some.loginMoreCount = 4
        #expect(RemovedDeletionsWords.logins(some)?.hasSuffix(sidecarText("bridge_holds_more", Int64(4))) == true)
    }

    // MARK: the answers

    @Test func oneAnswerAtATime() {
        #expect(screen { _ in }.canAnswer)
        let deletes = screen {
            $0.actId = SdkSidecarRemovedDeletionsActDelete
            $0.actKey = row.id
        }
        #expect(!deletes.canAnswer)
        #expect(deletes.isBusy(row, with: SdkSidecarRemovedDeletionsActDelete))
        #expect(!deletes.isBusy(row, with: SdkSidecarRemovedDeletionsActKeep))
        #expect(!screen { $0.unlockNumber = 3 }.canAnswer)
    }

    @Test func eachOutcomeHasItsWords() {
        #expect(RemovedDeletionsWords.notice(screen { _ in }) == nil)
        for (id, key) in [
            (SdkSidecarRemovedDeletionsNoticeDeleted, "removed_deletions_deleted"),
            (SdkSidecarRemovedDeletionsNoticeDeletedPart, "removed_deletions_deleted_part"),
            (SdkSidecarRemovedDeletionsNoticeKept, "removed_deletions_kept"),
            (SdkSidecarRemovedDeletionsNoticeChanged, "removed_deletions_changed"),
            (SdkSidecarRemovedDeletionsNoticeCheck, "connections_check"),
            ("a newer outcome", "connections_refused"),
        ] {
            #expect(RemovedDeletionsWords.notice(screen { $0.noticeId = id }) == sidecarText(key))
        }
    }

    /// Whoever closed the prompt knows, and a prompt that can't show says why.
    @Test func aRefusedUnlockSaysWhyWhereThePersonCannotKnow() {
        func refused(_ errorId: String) -> String? {
            RemovedDeletionsWords.notice(screen {
                $0.noticeId = SdkSidecarRemovedDeletionsNoticeRefused
                $0.noticeErrorId = errorId
            })
        }
        #expect(refused(SdkSidecarUnlockDeclined) == nil)
        #expect(refused(SdkSidecarUnlockNotSetUp) == sidecarText("unlock_not_set_up"))
        #expect(refused(SdkSidecarUnlockTooMany) == sidecarText("unlock_too_many"))
        for errorId in [SdkSidecarUnlockNoAgent, SdkSidecarUnlockNotInstalled, SdkSidecarUnlockUnsupported] {
            #expect(refused(errorId) == sidecarText("approval_unlock_unsupported"))
        }
        #expect(refused("") == sidecarText("connections_refused"))
    }

    // MARK: erased conversations

    @Test func eachStateOfTheErasedConversations() {
        var screen = HiddenTextsScreen()
        #expect(HiddenTextsWords.notice(screen) == nil)
        #expect(!HiddenTextsWords.closesSheet(screen))
        screen.shown = KitShown(body: .empty)
        #expect(HiddenTextsWords.closesSheet(screen))
        screen.noticeId = SdkSidecarHiddenTextsNoticeShownLater
        #expect(HiddenTextsWords.notice(screen) == sidecarText("hidden_texts_shown_later"))
        #expect(!HiddenTextsWords.closesSheet(screen))
        screen.noticeId = SdkSidecarHiddenTextsNoticeErased
        #expect(HiddenTextsWords.closesSheet(screen))
        screen.noticeId = SdkSidecarHiddenTextsNoticeRefused
        screen.noticeErrorId = SdkSidecarHiddenTextsErrorDevice
        #expect(HiddenTextsWords.notice(screen) == sidecarText("hidden_texts_other_device"))

        let device = HiddenTextsScreen.Device(id: "0190a1", review: "r1", shortId: "0190")
        #expect(HiddenTextsWords.hidden(device) == sidecarText("hidden_texts_notes"))
        screen.actId = SdkSidecarHiddenTextsActShow
        screen.actKey = device.id
        #expect(!screen.canAnswer)
        #expect(screen.isBusy(device, with: SdkSidecarHiddenTextsActShow))
        #expect(!screen.isBusy(device, with: SdkSidecarHiddenTextsActErase))
    }
}
