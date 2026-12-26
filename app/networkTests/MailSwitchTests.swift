//
//  MailSwitchTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// What Burner's settings say of mail that is off or on, on this device and for
/// the whole network (DESIGN-UI B21; owner decisions 1166 and 1257).
struct MailSwitchTests {

    private func off(_ change: (inout RecordsScreen) -> Void = { _ in }) -> RecordsScreen {
        var screen = RecordsScreen()
        screen.mailState = SdkSidecarNetworkMailOff
        change(&screen)
        return screen
    }

    @Test func mailThatWasTurnedOffIsntMailThatNeverWasOn() {
        #expect(RecordsWords.mail(off()) == sidecarText("burner_mail_off"))
        #expect(RecordsWords.mail(off { $0.isTurnedOff = true }) == sidecarText("burner_mail_turned_off"))
        #expect(RecordsWords.mail(nil) == sidecarText("burner_records_checking"))
    }

    @Test func onlyWhoCantTurnItOnIsToldWhoCan() {
        #expect(RecordsWords.mailMore(off()) == nil)
        #expect(RecordsWords.mailMore(off { $0.isTurnedOff = true }) == sidecarText("burner_mail_turned_off_ask"))
        #expect(RecordsWords.mailMore(off { $0.isTurnedOff = true; $0.canTurnOn = true }) == nil)
        // the person who can is turning it on
        let turningOn = off {
            $0.isTurnedOff = true
            $0.act = SdkSidecarMailRecordsActTurnOn
            $0.task.state = SdkSidecarMailTaskRunning
        }
        #expect(RecordsWords.mailMore(turningOn) == nil)
    }

    @Test func whatAnotherDeviceBeganIsNamed() {
        let elsewhere = sidecarText("burner_records_unfinished_elsewhere")
        let unnamed = off { $0.unfinished = .init(id: "a") }
        #expect(RecordsWords.mailMore(unnamed) == sidecarText("burner_records_unfinished_unnamed") + "\n" + elsewhere)
        let mine = off { $0.unfinished = .init(id: "a", device: "laptop", canStartAgain: true) }
        #expect(RecordsWords.mailMore(mine) == sidecarText("burner_records_unfinished", sidecarName("laptop")))
    }

    @Test func whetherAnotherDeviceReceivesIsNeverAGuess() {
        let ids = [SdkSidecarMailOthersNone, SdkSidecarMailOthersReceive, SdkSidecarMailOthersUnknown, "new_state"]
        let after = ids.map { others in
            var screen = RecordsScreen()
            screen.hereState = SdkSidecarMailHereOff
            screen.others = others
            return RecordsWords.here(screen)
        }
        #expect(after == [
            sidecarText("burner_mail_off_here_nobody_receives"),
            sidecarText("burner_mail_off_here_other_receives"),
            sidecarText("burner_mail_off_here"),
            sidecarText("burner_mail_off_here"),
        ])
        #expect(ids.map(RecordsWords.turnOffHereNote) == [
            sidecarText("burner_mail_turn_off_here_nobody_receives"),
            sidecarText("burner_mail_turn_off_here_other_receives"),
            "",
            "",
        ])
    }

    @Test func aDeviceThatCantReceiveAfterAllSaysWhy() {
        var refused = BurnerTask()
        refused.state = SdkSidecarMailTaskRefused
        refused.errorId = SdkSidecarMailErrorReceiveHere
        #expect(
            RecordsWords.task(refused, others: SdkSidecarMailOthersReceive)
                == sidecarText("burner_mail_off_here_other_receives")
        )
        // who receives isn't known: nothing is guessed
        #expect(RecordsWords.task(refused, others: SdkSidecarMailOthersUnknown) == sidecarText("burner_unavailable"))
    }

    @Test func theQuestionGoesOnceTheOtherDeviceIsBack() {
        var gone = RecordsScreen()
        gone.canReceiveHere = true
        var back = gone
        back.canReceiveHere = false
        #expect(gone.asked != back.asked)
        // while it is done the row stays, and can't be pressed again
        back.act = SdkSidecarMailRecordsActReceiveHere
        back.task.state = SdkSidecarMailTaskRunning
        #expect(back.isReceivingHere)
    }

    @Test func aDeviceThatWaitsSaysFromWhen() {
        var screen = RecordsScreen()
        screen.hereState = SdkSidecarMailHereOn
        let startsAt = Date(timeIntervalSince1970: 1_700_000_000)
        screen.startsAt = startsAt
        #expect(RecordsWords.here(screen) == RecordsWords.starts(startsAt))
        #expect(RecordsWords.starts(startsAt).contains(startsAt.formatted(date: .omitted, time: .shortened)))
    }

    @Test func everyDomainOfTheirOwnIsNamedBeforeMailGoesOff() {
        #expect(RecordsWords.turnOffNote([]) == sidecarText("burner_mail_turn_off_network_note") + "\n\n"
            + sidecarText("burner_mail_turn_off_network_waiting"))
        #expect(RecordsWords.turnOnAgainNote([]) == sidecarText("burner_mail_turn_on_again_note"))
        let domains = ["one.example", "two.example", "three.example"]
        for note in [RecordsWords.turnOffNote(domains), RecordsWords.turnOnAgainNote(domains)] {
            #expect(domains.allSatisfy(note.contains))
        }
    }

    @Test func aQuestionGoesOnceWhatItSaysIsntTrue() {
        let before = off()
        #expect(before.asked == off { $0.canCheck = true }.asked)
        #expect(before.asked != off { $0.isTurnedOff = true }.asked)
        #expect(before.asked != off { $0.others = SdkSidecarMailOthersNone }.asked)
        #expect(before.asked != off { $0.ownDomains = ["one.example"] }.asked)
        #expect(before.asked != off { $0.unfinished = .init(id: "a") }.asked)
    }

    @Test func aRefusalSaysWhy() {
        func said(_ errorId: String) -> String? {
            var task = BurnerTask()
            task.state = SdkSidecarMailTaskRefused
            task.errorId = errorId
            return RecordsWords.task(task)
        }
        #expect(said(RecordsWords.turnedOffCode) == sidecarText("burner_mail_turned_off"))
        #expect(said(SdkSidecarMailErrorBegunElsewhere) == sidecarText("burner_records_unfinished_unnamed"))
        // an old sign-in: nothing was done, and the person can help it
        #expect(said(SdkSidecarTeamErrorSignInAgain) == String(localized: "Sign in again, then try once more."))
        #expect(said("new_error") == sidecarText("burner_unavailable"))
    }
}
