//
//  SignOutTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * What the question before a sign-out says and offers (D-UI-151). The words
 * and the rules are Android's (SignOutTest.kt).
 */
struct SignOutTests {

    private func said(_ ids: String...) -> [String] { ids.map { sidecarText($0) } }

    @Test func itSaysWhatGoesWithTheDevice() {
        #expect(SignOutScreen(stepId: "ask").lines == said("sign_out_device_leaves"))
        var screen = SignOutScreen(stepId: "ask", unsavedId: "known", unsavedSessionCount: 2, isStorageHosted: true)
        #expect(screen.lines == [
            sidecarText("sign_out_device_leaves"), sidecarText("sign_out_unsaved", 2), sidecarText("sign_out_storage_hosted"),
        ])
        // a folder that couldn't be read to its end is never "nothing unsaved"
        screen.unreadSessionCount = 1
        #expect(screen.lines.contains(sidecarText("sign_out_unsaved_unknown")))
        #expect(SignOutScreen(stepId: "ask", unsavedId: "unknown").lines == said("sign_out_device_leaves", "sign_out_unsaved_unknown"))
        #expect(
            SignOutScreen(stepId: "ask", storageDevice: "nas").lines
                == [sidecarText("sign_out_device_leaves"), sidecarText("sign_out_storage_elsewhere", "nas")]
        )
    }

    /// They are deleted with it, those that nobody could count too.
    @Test func changesThatTheStorageDoesNotHaveAreSaid() {
        var screen = SignOutScreen(stepId: "ask", unsavedId: "known", unsavedChangeCount: 3)
        #expect(screen.lines == [
            sidecarText("sign_out_device_leaves"), sidecarText("sign_out_unsaved_changes", 3),
        ])
        screen.isChangesUnread = true
        #expect(screen.lines == [
            sidecarText("sign_out_device_leaves"), sidecarText("sign_out_unsaved_changes", 3),
            sidecarText("sign_out_unsaved_changes_unknown"),
        ])
    }

    /// On the only device a recovery code comes first, and signing out stands
    /// under it.
    @Test func theLastDeviceIsOfferedACodeFirst() {
        let screen = SignOutScreen(stepId: "ask", isLastDevice: true)
        #expect(screen.lines == said("sign_out_last_device"))
        #expect(screen.primary == .createCode)
        #expect(screen.others == [.signOut])
        #expect(SignOutScreen(stepId: "ask").primary == .signOut)
        #expect(SignOutScreen(stepId: "ask").others.isEmpty)
    }

    /// The page where work can still be pushed, before Sign out.
    @Test func unsavedWorkLeadsToItsPage() {
        #expect(SignOutScreen(stepId: "ask", unsavedId: "known", unsavedSessionCount: 1).others == [.showWork])
        #expect(SignOutScreen(stepId: "ask", unsavedId: "known", unreadSessionCount: 1, isLastDevice: true).others == [.showWork, .signOut])
    }

    /// The storage has a question of its own, whose yes is another call.
    @Test func theStorageIsAskedForByItself() {
        let screen = SignOutScreen(stepId: "storage", folderCount: 12, vaultCount: 1)
        #expect(screen.title == sidecarText("sign_out_storage_title"))
        #expect(screen.primary == .deleteStorage)
        #expect(screen.lines.first == sidecarText("sign_out_storage_own"))
        #expect(screen.lines.count == 2)
        #expect(SignOutScreen(stepId: "storage").lines.count == 1)
        #expect(SignOutScreen(stepId: "ask").title == sidecarText("sign_out_title"))
    }

    @Test func whereTheDeviceCantLeaveItSaysWhyAndSignsOutOfTheAppAlone() {
        for step in ["shared", "moving"] {
            #expect(SignOutScreen(stepId: step).primary == .leave)
        }
        #expect(SignOutScreen(stepId: "moving").lines == said("sign_out_storage_moving", "sign_out_found_again"))
        #expect(SignOutScreen(stepId: "shared", otherNames: ["nas"]).others == [.showDevices])
        #expect(SignOutScreen(stepId: "unreadable").primary == .leaveStorage)
        #expect(SignOutScreen(stepId: "unreadable").others == [.tryAgain])
        for (error, ids) in [
            ("sign_out_offline", said("sign_out_offline")),
            ("sign_out_locked", said("sign_out_unlock_first", "sign_out_device_stays", "sign_out_found_again")),
            ("sign_out_not_open", said("sign_out_device_stays", "sign_out_found_again")),
            ("sign_out_start_over", said("sign_out_device_stays", "sign_out_found_again")),
        ] {
            let screen = SignOutScreen(stepId: "failed", errorId: error)
            #expect(screen.lines == ids)
            #expect(screen.primary == .leave)
            #expect(screen.others.isEmpty)
        }
        let failed = SignOutScreen(stepId: "failed", errorId: "sign_out_failed")
        #expect(failed.lines == said("sign_out_failed"))
        #expect(failed.primary == .tryAgain)
        #expect(failed.others == [.leave])
    }

    /// What it still finds out asks for nothing, and what goes on can't be
    /// answered.
    @Test func aYesIsToAllThatWasSaid() {
        #expect(SignOutScreen().asked == nil)
        for step in ["reading", "signing_out", "done"] {
            #expect(SignOutScreen(stepId: step).asked == nil)
            #expect(SignOutScreen(stepId: step).primary == nil)
        }
        let one = SignOutScreen(stepId: "ask").asked
        #expect(one != nil)
        #expect(SignOutScreen(stepId: "ask", isStorageHosted: true).asked != one)
        #expect(SignOutScreen(stepId: "storage").asked != one)
        #expect(!SignOutScreen(stepId: "done").isAsking)
        #expect(SignOutScreen(stepId: "signing_out").isSigningOut)
    }
}
