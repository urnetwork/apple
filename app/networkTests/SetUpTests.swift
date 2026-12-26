//
//  SetUpTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * What the pages say that bring a device into its network: the first set-up
 * with its recovery code, and the page of a device that waits. The words and
 * the rules are Android's (SetUpTest.kt, WaitingTest.kt).
 */
struct SetUpTests {

    private func said(_ ids: String...) -> [String] { ids.map { sidecarText($0) } }

    @Test func theFirstPageSaysWhatIsMadeHereAndWhatTheFreePlanMeans() {
        #expect(SetUpScreen(stateId: "intro").lines == said("set_up_intro"))
        #expect(SetUpScreen(stateId: "intro", hasOwnStore: true).lines.count == 2)
        #expect(SetUpScreen(stateId: "owner_first").lines == said("set_up_owner_first"))
        #expect(SetUpScreen(stateId: "reading").lines.isEmpty)
        // a step of a later sdk is one on its way
        #expect(SetUpScreen(stateId: "a newer step").lines == said("sidecar_state_setting_up"))
    }

    @Test func thePageOfACodeSaysWhenItWasMade() {
        let madeAt = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(SetUpScreen(stateId: "done", codeId: "on").notes.isEmpty)
        #expect(SetUpScreen(stateId: "done", codeId: "on", codeMadeAt: madeAt).notes
            == [sidecarText("recovery_code_made", madeAt.formatted(date: .abbreviated, time: .omitted))])
        #expect(SetUpScreen(stateId: "words", codeMadeAt: madeAt).notes.isEmpty)
    }

    /// Without words the set-up begins with the first press, so the device's
    /// lock is asked before it and not after.
    @Test func theLockIsAskedBeforeWhateverSetsUp() {
        #expect(SetUpScreen(stateId: "intro", hasOwnStore: true).setsUpAtOnce)
        #expect(!SetUpScreen(stateId: "intro").setsUpAtOnce)
        #expect(!SetUpScreen(stateId: "words", hasOwnStore: true).setsUpAtOnce)
    }

    @Test func theWordsSayWhatTheyAreGoodFor() {
        #expect(SetUpScreen(stateId: "words").lines == said("set_up_words", "recovery_code_three_days"))
        #expect(
            SetUpScreen(stateId: "words", hasOwnStore: true).lines == said("set_up_words", "recovery_code_free_plan")
        )
        #expect(SetUpScreen(stateId: "words", isCodeOnly: true).lines == said("set_up_words"))
        #expect(
            SetUpScreen(stateId: "words", isCodeOnly: true, replacesCode: true).lines
                == said("set_up_words", "recovery_code_old_until")
        )
    }

    /// A code never shows as on before the sdk said so.
    @Test func theEndSaysWhetherTheCodeCounts() {
        for (code, id) in [
            ("on", "recovery_code_active"),
            ("approval", "recovery_code_waits"),
            ("unknown", "recovery_code_active_unknown"),
            ("off", "recovery_code_not_active"),
            ("none", "only_device_hosted"),
            ("a newer one", "only_device_hosted"),
        ] {
            #expect(SetUpScreen(stateId: "done", codeId: code).lines == said(id))
        }
        #expect(SetUpScreen(stateId: "done", codeId: "none", hasOwnStore: true).lines == [SetUpScreen.onlyDeviceStore])
        #expect(
            SetUpScreen(stateId: "done", codeId: "off", replacesCode: true).lines
                == said("recovery_code_not_active", "recovery_code_old_stays")
        )
        #expect(
            SetUpScreen(stateId: "done", codeId: "approval", replacesCode: true).lines
                == said("recovery_code_waits", "recovery_code_old_until")
        )
    }

    /// One that waits for an Owner or admin is the page's own beginning too, and
    /// another takes its place.
    @Test func aCodeThatWaitsSaysWhatAnotherOneDoesToIt() {
        let waiting = SetUpScreen(stateId: "done", codeId: "approval", canCreateCode: true)
        #expect(waiting.createNote == sidecarText("recovery_code_waits_replace"))
        // the one that was made just now
        #expect(SetUpScreen(stateId: "done", codeId: "approval").createNote == nil)
        #expect(SetUpScreen(stateId: "done", codeId: "on", canCreateCode: true).createNote == nil)
        #expect(SetUpScreen(stateId: "done", codeId: "none", canCreateCode: true).createNote == nil)
    }

    @Test func leavingAsksWhereItTakesWordsAwayThatCount() {
        #expect(SetUpScreen(stateId: "words", isCodeOnly: true).asksBeforeLeaving)
        #expect(!SetUpScreen(stateId: "words").asksBeforeLeaving)
        #expect(!SetUpScreen(stateId: "done", isCodeOnly: true).asksBeforeLeaving)
        #expect(SetUpScreen(stateId: "words").leavingLines == said("set_up_later_text"))
        #expect(
            SetUpScreen(stateId: "words", isCodeOnly: true, replacesCode: true).leavingLines
                == said("recovery_code_leave", "recovery_code_leave_words", "recovery_code_old_stays")
        )
    }

    @Test func anotherDeviceThatWasFirstIsNamedOnceItIsKnown() {
        #expect(SetUpScreen(stateId: "other_first").notes == said("set_up_not_yours"))
        #expect(SetUpScreen(stateId: "other_first", starterName: "Tablet").notes.count == 2)
        #expect(SetUpScreen(stateId: "done", starterName: "Tablet").notes.isEmpty)
    }

    /// The page's own line says that there is no connection, once.
    @Test func aPressThatChangedNothingSaysWhy() {
        #expect(SetUpScreen(errorId: "").error == nil)
        #expect(SetUpScreen(errorId: "presence").error == sidecarText("set_up_error_presence"))
        #expect(SetUpScreen(errorId: "no_unlock").error == sidecarText("set_up_error_no_unlock"))
        #expect(SetUpScreen(errorId: "offline").error == sidecarText("sidecar_state_no_connection"))
        #expect(SetUpScreen(errorId: "offline", isOffline: true).error == nil)
        #expect(SetUpScreen(errorId: "sign_in").error == sidecarText("set_up_error_sign_in"))
        #expect(SetUpScreen(errorId: "a newer one").error == sidecarText("set_up_error_failed"))
    }

    @Test func nothingPrintsTheWords() {
        let words = SetUpWords(["abandon", "ability"])
        let screen = SetUpScreen(stateId: "words", words: words)
        #expect(screen.holdsOnceGiven)
        for printed in ["\(screen)", String(describing: words), String(reflecting: screen)] {
            #expect(!printed.contains("abandon"))
        }
        var dumped = ""
        dump(screen, to: &dumped)
        #expect(!dumped.contains("ability"))
        #expect(SetUpWords([]) == nil)
    }
}

struct WaitingTests {

    private func waiting(_ by: String, code: String = "", canEnter: Bool = false) -> WaitingScreen {
        WaitingScreen(stateId: "waiting", byId: by, codeId: code, canEnterCode: canEnter)
    }

    @Test func itSaysWhoLetsTheDeviceIn() {
        #expect(waiting("device").line == sidecarText("waiting_line_device"))
        #expect(waiting("admin").line == sidecarText("waiting_line_admin"))
        #expect(waiting("nobody").line == sidecarText("waiting_nobody"))
        // the lines about the code say it
        #expect(waiting("code").line == nil)
        #expect(waiting("").line == nil)
        #expect(WaitingScreen(stateId: "let_in").line == sidecarText("waiting_let_in"))
        #expect(WaitingScreen(stateId: "let_in", codeId: "again").line == nil)
    }

    /// The device that waits shows its number, wherever somebody compares it.
    @Test func theNumberStandsWhereSomebodyComparesIt() {
        #expect(waiting("device").hasNumber)
        #expect(waiting("admin").hasNumber)
        #expect(waiting("").hasNumber)
        #expect(!waiting("code").hasNumber)
        #expect(!waiting("nobody").hasNumber)
        #expect(!WaitingScreen(stateId: "let_in", byId: "device").hasNumber)

        var screen = waiting("device")
        #expect(screen.numberNote(settings: "Settings") == sidecarText("waiting_no_number"))
        screen.safetyNumber = "12345 67890"
        #expect(screen.numberNote(settings: "Settings") != sidecarText("waiting_no_number"))
        screen.byId = "admin"
        #expect(screen.numberNote(settings: "Settings") == sidecarText("waiting_ask_admin"))
        screen.byId = ""
        #expect(screen.numberNote(settings: "Settings") == sidecarText("team_wait_number"))
    }

    @Test func theFieldOpensOnAPressOrWhereTheCodeIsAllThereIs() {
        #expect(!waiting("device", canEnter: true).showsField(isOpened: false))
        #expect(waiting("device", canEnter: true).showsField(isOpened: true))
        #expect(waiting("code", canEnter: true).showsField(isOpened: false))
        for code in ["again", "ended", "expired"] {
            #expect(waiting("device", code: code, canEnter: true).showsField(isOpened: false))
        }
        // it stands while it is tried, and goes where no code can be entered
        #expect(waiting("device", code: "trying").showsField(isOpened: false))
        #expect(!waiting("code").showsField(isOpened: true))
    }

    @Test func itSaysWhereTheCodeStands() {
        func line(_ code: String) -> String? { waiting("device", code: code).codeLine(sending: "sending", at: "at", until: "until") }
        #expect(line("") == nil)
        #expect(line("trying") == nil)
        #expect(line("sent") == "sending")
        for (code, id) in [
            ("admin", "waiting_code_admin"), ("signature", "waiting_code_signature"), ("again", "waiting_code_again"), ("stopped", "waiting_code_stopped"),
            ("ended", "waiting_code_ended"), ("removed", "waiting_code_removed"), ("expired", "waiting_code_unanswered"),
            ("other_network", "waiting_code_other_network"), ("a newer one", "waiting_code_ended"),
        ] {
            #expect(line(code) == sidecarText(id))
        }
        #expect(line("counts") == sidecarText("waiting_code_counts", "at"))
        #expect(line("counts_by_holder") == sidecarText("waiting_code_counts_holder", "at", "until"))
    }

    /// An admin or another Owner signs, and then it counts: until then no field
    /// opens by itself, and the number that they compare stays.
    @Test func aCodeThatNeedsASignatureLeavesTheRestOfThePage() {
        var screen = waiting("admin", code: "signature")
        screen.safetyNumber = "12345 67890"
        #expect(!screen.asksForCode)
        #expect(!screen.showsField(isOpened: true))
        #expect(screen.hasNumber)
        #expect(screen.numberNote(settings: "Settings") == sidecarText("waiting_ask_admin"))
        #expect(screen.line == sidecarText("waiting_line_admin"))
    }

    @Test func itSaysWhatTheCodeDoesBeforeItIsEntered() {
        var screen = waiting("device", canEnter: true)
        #expect(screen.codeNotes == [sidecarText("waiting_code_now")])
        screen.codeWaitHours = 72
        screen.codeNeedsAdmin = true
        #expect(screen.codeNotes == [sidecarText("waiting_code_after", 72), sidecarText("waiting_line_admin")])
        screen.stateId = "let_in"
        #expect(screen.codeNotes.isEmpty)
    }

    @Test func aCodeThatDidNothingSaysWhy() {
        #expect(WaitingScreen(errorId: "").codeError == nil)
        // said at the button it is of
        #expect(WaitingScreen(errorId: "unread").codeError == nil)
        #expect(WaitingScreen(errorId: "words").codeError == sidecarText("recovery_code_length"))
        #expect(WaitingScreen(errorId: "words", wordPosition: 3).codeError == sidecarText("recovery_code_word", 3))
        for (error, id) in [
            ("checksum", "recovery_code_checksum"), ("not_active", "recovery_code_not_yours"),
            ("other_code", "waiting_code_other"), ("refused", "waiting_code_refused"),
            ("failed", "set_up_error_failed"), ("a newer one", "set_up_error_failed"),
        ] {
            #expect(WaitingScreen(errorId: error).codeError == sidecarText(id))
        }
    }
}
