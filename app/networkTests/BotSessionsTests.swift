//
//  BotSessionsTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/** What T9 and T10 say of a session. */
struct BotSessionsTests {

    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func session(
        isCurrent: Bool = false, isInUseHere: Bool = false, isNearFull: Bool = false, holderName: String? = nil,
        deviceName: String = "", isHere: Bool = false
    ) -> BotSessionsScreen.Session {
        .init(
            id: "0123456789", version: 1, label: "", lastAt: now.addingTimeInterval(-60), periodId: "",
            deviceName: deviceName, isHere: isHere, isInUseHere: isInUseHere, isCurrent: isCurrent, contextPercent: 93,
            isContextNearFull: isNearFull, isHeld: holderName != nil, holderName: holderName ?? "",
            actionId: SdkSidecarSessionActionOpen, files: []
        )
    }

    @Test func theCurrentSessionDoesNotAlsoSayThatItIsInUseHere() {
        let facts = BotSessionWords.facts(session(isCurrent: true, isInUseHere: true, isHere: true), now: now)
        #expect(facts?.hasPrefix(sidecarText("bot_sessions_current")) == true)
        #expect(facts?.contains(sidecarText("bot_sessions_in_use_here")) == false)
        #expect(facts?.contains(sidecarText("bot_run_this_device")) == true)
    }

    @Test func theCurrentSessionLeavesOutItsTimeAndNeverItsDevice() {
        let current = session(isCurrent: true, isNearFull: true, deviceName: "Office Mac")
        let time = BotSessionWords.when(now.addingTimeInterval(-60), periodId: "", now: now)
        let whole = BotSessionWords.facts(current, now: now)
        let short = BotSessionWords.facts(current, now: now, hasTime: false)
        #expect(whole?.contains("Office Mac") == true && whole?.hasSuffix(time) == true)
        #expect(short?.contains("Office Mac") == true && short?.contains(time) == false)
        #expect(short?.contains(BotRunWords.share(percent: 93)) == true)
    }

    @Test func theContextShowsOnceItIsNearlyFull() {
        let share = BotRunWords.share(percent: 93)
        #expect(BotSessionWords.facts(session(isCurrent: true), now: now)?.contains(share) == false)
        #expect(BotSessionWords.facts(session(isCurrent: true, isNearFull: true), now: now)?.contains(share) == true)
    }

    @Test func aSessionInUseElsewhereNamesThatDevice() {
        #expect(BotSessionWords.facts(session(holderName: "Office Mac"), now: now)?.contains("Office Mac") == true)
        #expect(
            BotSessionWords.facts(session(holderName: ""), now: now)?
                .contains(sidecarText("bot_sessions_another_device")) == true
        )
    }

    @Test func aSessionWithoutANameHasTheStartOfItsId() {
        #expect(BotSessionWords.name("", key: "0123456789") == sidecarText("bot_sessions_run_id", "01234567"))
        #expect(BotSessionWords.name("Login", key: "0123456789") == "Login")
    }

    @Test func underYesterdayASessionSaysTheHourAlone() {
        let now = Date()
        let at = now.addingTimeInterval(-20 * 60 * 60)
        #expect(BotSessionWords.when(at, periodId: SdkSidecarSessionPeriodYesterday, now: now)
            == at.formatted(date: .omitted, time: .shortened))
        #expect(BotSessionWords.when(at, periodId: SdkSidecarSessionPeriodToday, now: now) == sidecarWhen(at, now: now))
    }

    @Test func aJoinedSessionSaysWhereItsPlanIs() {
        func joined(_ deviceName: String) -> BotSessionsScreen.Joined {
            .init(
                key: "0123456789", label: "", deviceName: deviceName, stateId: SdkSidecarSessionJoinLive, isSending: false,
                sentCount: 0
            )
        }
        #expect(BotSessionWords.plan(of: joined("Office Mac")).contains("Office Mac"))
        #expect(BotSessionWords.plan(of: joined("")) == sidecarText("bot_work_on_other_device"))
    }

    @Test func aPromptThatArrivedEmptiesTheFieldOfItAlone() {
        var draft = BotSentDraft()
        draft.text = "Run the tests"
        #expect(draft.send() == "Run the tests")
        #expect(draft.text == "Run the tests")
        draft.arrived()
        #expect(draft.text.isEmpty)
    }

    @Test func whatWasTypedWhileAPromptWasSentStays() {
        var draft = BotSentDraft()
        draft.text = "Run the tests"
        _ = draft.send()
        draft.text = "Run the tests, and then the linter"
        draft.arrived()
        #expect(draft.text == "Run the tests, and then the linter")
        // and a prompt that this field did not send empties nothing
        draft.arrived()
        #expect(draft.text == "Run the tests, and then the linter")
    }

    @Test func aFileIsNamedByItsLastPart() {
        #expect(BotSessionWords.fileName("src/app/main.go") == "main.go")
        #expect(BotSessionWords.fileName("main.go") == "main.go")
    }

    private func switching(
        isOldModelHere: Bool = true, isTainted: Bool = false, isCut: Bool = false
    ) -> BotSessionsScreen.Switching {
        .init(
            key: "key", label: "", stateId: SdkSidecarSessionSwitchPlanned, errorId: "", plan: 1, canSwitch: true,
            deviceName: "", isHere: false, model: "", oldModel: "old-model", isOldModelHere: isOldModelHere,
            isTainted: isTainted, isPrivate: false, isLimitedUse: false, isCut: isCut
        )
    }

    @Test func aSwitchSaysEverythingThatComesOverWithIt() {
        #expect(BotSwitchWords.lines(switching()) == [sidecarText("bot_sessions_switch_line")])
        let lines = BotSwitchWords.lines(switching(isOldModelHere: false, isTainted: true, isCut: true))
        #expect(lines.count == 4)
        #expect(lines[1].contains("old-model"))
        #expect(lines.last == sidecarText("bot_sessions_switch_cut"))
    }
}
