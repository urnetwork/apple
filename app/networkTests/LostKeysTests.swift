//
//  LostKeysTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * What the page of a device that lost its keys says and offers, and the way
 * back from having started new. The words and the rules are Android's
 * (LostKeysTest.kt, TakeBackTest.kt).
 */
struct LostKeysTests {

    private func said(_ ids: String...) -> String { ids.map { sidecarText($0) }.joined(separator: " ") }

    @Test func itSaysWhoLetsTheDeviceInOnceItStartedNew() {
        for (admitter, id) in [
            ("nobody", "lost_keys_admit_nobody"), ("device", "lost_keys_admit_device"), ("admin", "lost_keys_admit_admin"),
            ("code", "lost_keys_admit_code"), ("unknown", "lost_keys_admit_unknown"),
        ] {
            #expect(LostKeysScreen(admitterId: admitter).admitterLine == said(id))
        }
        // not known yet, the device itself, and one of a later sdk
        for admitter in ["", "itself", "a newer one"] {
            #expect(LostKeysScreen(admitterId: admitter).admitterLine == nil)
        }
        #expect(LostKeysScreen(admitterId: "admin", codeNeeded: true).admitterLine == said("lost_keys_admit_admin_and_code"))
        #expect(LostKeysScreen(admitterId: "code", codeAdmits: true, codeWaits: true).admitterLine == said("lost_keys_admit_code_later"))
    }

    @Test func theRecoveryCodeIsNamedBesideWhoElseLetsItIn() {
        #expect(
            LostKeysScreen(admitterId: "device", codeAdmits: true).admitterLine
                == said("lost_keys_admit_device", "lost_keys_admit_or_code")
        )
        #expect(
            LostKeysScreen(admitterId: "admin", codeAdmits: true, codeWaits: true).admitterLine
                == said("lost_keys_admit_admin", "lost_keys_admit_or_code_later")
        )
    }

    /// Before anybody answered it stands there and can't be pressed yet.
    @Test func startingNewIsOfferedWhereSomebodyCanLetTheDeviceIn() {
        #expect(!LostKeysScreen(admitterId: "nobody").offersStart)
        for admitter in ["", "itself", "device", "admin", "code", "unknown"] {
            #expect(LostKeysScreen(admitterId: admitter).offersStart)
        }
        #expect(!LostKeysScreen().canStartNew)
    }

    /// Where the old device can come back for a while, the question says until
    /// when, and not that it is lost.
    @Test func theQuestionSaysWhatItCostsAndWhoLetsTheDeviceIn() {
        #expect(LostKeysScreen().question == sidecarText("lost_keys_start_body"))
        #expect(
            LostKeysScreen(admitterId: "device").question
                == sidecarText("lost_keys_start_body") + "\n\n" + sidecarText("lost_keys_admit_device")
        )
        #expect(LostKeysScreen(hasCodeField: true, canComeBack: true).question == sidecarText("lost_keys_start_back"))
        #expect(LostKeysScreen(hasPassField: true, canComeBack: true).question == sidecarText("lost_keys_start_back_pass"))
    }

    @Test func whatOpenedNothingSaysWhy() {
        func error(_ id: String, _ position: Int = 0) -> String? {
            LostKeysScreen(codeErrorId: id, wordPosition: position).codeError { _ in "at" }
        }
        #expect(error("") == nil)
        #expect(error("RECOVERY_CODE_WORDS") == sidecarText("recovery_code_length"))
        #expect(error("RECOVERY_CODE_WORDS", 4) == sidecarText("recovery_code_word", 4))
        #expect(error("RECOVERY_CODE_CHECKSUM") == sidecarText("recovery_code_checksum"))
        #expect(error("RECOVERY_UNLOCK_WRONG_CODE") == sidecarText("recovery_code_wrong"))
        #expect(error("other_member") == sidecarText("sidecar_state_other_sign_in"))
        #expect(error("a newer one") == sidecarText("lost_keys_open_failed"))
        // the tries are used up: when the next is taken comes first
        let screen = LostKeysScreen(codeErrorId: "RECOVERY_UNLOCK_WRONG_CODE", retryAt: Date(timeIntervalSince1970: 0))
        #expect(screen.codeError { _ in "at" } == sidecarText("recovery_code_too_many", "at"))
        #expect(LostKeysScreen(passErrorId: "LOST_KEYS_WRONG_PASS").passError == sidecarText("take_back_wrong_pass"))
        #expect(LostKeysScreen().passError == nil)
    }

    @Test func aStartThatChangedNothingSaysWhy() {
        #expect(LostKeysScreen().startError == nil)
        for (error, id) in [
            ("START_OVER_CHANGED", "lost_keys_start_changed"), ("START_OVER_REVOKED", "sidecar_state_revoked"),
            ("other_member", "sidecar_state_other_sign_in"), ("START_OVER_RETRY", "lost_keys_start_failed"),
        ] {
            #expect(LostKeysScreen(startErrorId: error).startError == sidecarText(id))
        }
        // the page's own line says it, once
        #expect(LostKeysScreen(isOffline: true, startErrorId: "START_OVER_UNREACHABLE").startError == nil)
    }

    @Test func thePageGoesOnceItWorkedOrNothingIsLost() {
        #expect(LostKeysScreen(stateId: "opened").isOver)
        #expect(LostKeysScreen(stateId: "started").isOver)
        #expect(LostKeysScreen(shown: KitShown(body: .empty)).isOver)
        for state in ["choose", "opening", "starting"] {
            #expect(!LostKeysScreen(shown: KitShown(body: .content), stateId: state).isOver)
        }
        #expect(!LostKeysScreen().isOver)
    }
}

struct TakeBackTests {

    @Test func itSaysFirstWhatIsDeleted() {
        let since = Date(timeIntervalSince1970: 0)
        #expect(TakeBackScreen(startedAt: since, losesSince: true).loses { _ in "day" } == sidecarText("take_back_loses", "day"))
        #expect(TakeBackScreen(startedAt: since).loses { _ in "day" } == nil)
    }

    /// Nothing is deleted to go back (owner decision 1245).
    @Test func aStorageThatHoldsSomethingStaysAndSaysSo() {
        let since = Date(timeIntervalSince1970: 0)
        #expect(TakeBackScreen(startedAt: since, isStored: true).loses { _ in "day" } == sidecarText("take_back_stored", "day"))
        // one that couldn't be read is no yes
        let read = KitShown(body: .content)
        #expect(TakeBackScreen(shown: read).page == read)
        #expect(TakeBackScreen(shown: read, isUnread: true).page == KitShown(body: .failed, canRetry: true))
        #expect(TakeBackScreen(isUnread: true).page == .loading)
    }

    @Test func aTryThatChangedNothingSaysWhy() {
        #expect(TakeBackScreen().error == nil)
        for (error, id) in [
            ("TAKE_BACK_NOTHING_KEPT", "take_back_admitted"), ("TAKE_BACK_ADMITTED", "take_back_admitted"),
            ("TAKE_BACK_UNCHECKED", "take_back_unchecked"), ("TAKE_BACK_MACHINES", "take_back_machines"),
            ("TAKE_BACK_REVOKED", "take_back_revoked"), ("TAKE_BACK_WRONG_PASS", "take_back_wrong_pass"),
            ("RECOVERY_UNLOCK_WRONG_CODE", "recovery_code_wrong"), ("START_OVER_RETRY", "lost_keys_open_failed"),
        ] {
            #expect(TakeBackScreen(errorId: error).error == sidecarText(id))
        }
    }

    /// Each error stands under the field it is of, and once.
    @Test func theErrorStandsUnderItsField() {
        let time: (Date) -> String = { _ in "at" }
        let both = TakeBackScreen(hasPassField: true, hasCodeField: true, errorId: "TAKE_BACK_WRONG_PASS")
        #expect(both.passError(time: time) == sidecarText("take_back_wrong_pass"))
        #expect(both.codeError(time: time) == nil)
        let machines = TakeBackScreen(hasPassField: true, hasCodeField: true, errorId: "TAKE_BACK_MACHINES")
        #expect(machines.passError(time: time) == nil)
        #expect(machines.codeError(time: time) == sidecarText("take_back_machines"))
        #expect(TakeBackScreen(hasPassField: true, errorId: "TAKE_BACK_MACHINES").passError(time: time) == sidecarText("take_back_machines"))
        let used = TakeBackScreen(hasCodeField: true, retryAt: Date(timeIntervalSince1970: 0), errorId: "TAKE_BACK_WRONG_PASS")
        #expect(used.codeError(time: time) == sidecarText("recovery_code_too_many", "at"))
    }

    /// The way is gone: with a reason to read the page stays, without one it
    /// goes.
    @Test func thePageStaysWhereItSaysWhyTheWayIsGone() {
        #expect(TakeBackScreen(shown: KitShown(body: .empty)).isNothing)
        #expect(!TakeBackScreen(shown: KitShown(body: .empty), errorId: "TAKE_BACK_ADMITTED").isNothing)
        #expect(!TakeBackScreen().isNothing)
    }
}
