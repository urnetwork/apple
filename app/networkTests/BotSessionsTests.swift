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
