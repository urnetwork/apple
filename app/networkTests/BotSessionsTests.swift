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
        deviceName: String = "", isHere: Bool = false, isCutOff: Bool = false
    ) -> BotSessionsScreen.Session {
        .init(
            id: "0123456789", version: 1, label: "", lastAt: now.addingTimeInterval(-60), periodId: "",
            deviceName: deviceName, isHere: isHere, isInUseHere: isInUseHere, isCurrent: isCurrent, contextPercent: 93,
            isContextNearFull: isNearFull, isHeld: holderName != nil, holderName: holderName ?? "",
            isCutOff: isCutOff, actionId: SdkSidecarSessionActionOpen, files: []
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

    /// On a line of its own, also where the row leaves out its time.
    @Test func aSessionThatTheAppsCloseCutOffSaysSo() {
        let line = sidecarText("bot_session_cut_off")
        for hasTime in [true, false] {
            let cut = BotSessionWords.facts(session(isCurrent: true, isCutOff: true), now: now, hasTime: hasTime)
            #expect(cut?.hasSuffix("\n" + line) == true)
        }
        #expect(BotSessionWords.facts(session(isCurrent: true), now: now)?.contains(line) == false)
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

    // MARK: what a removed device left unchecked

    @Test func aRowThatNobodyCheckedSaysSoAmongItsFacts() {
        var row = session()
        let line = sidecarText("sessions_not_checked")
        #expect(BotSessionWords.facts(row, now: now)?.contains(line) == false)
        row.isNotChecked = true
        #expect(BotSessionWords.facts(row, now: now)?.contains(line) == true)
    }

    private func refused(lastCheckedAt: Date?) -> BotSessionsScreen.Switching {
        .init(
            key: "0123456789", label: "", stateId: SdkSidecarSessionSwitchRefused,
            errorId: SdkSidecarSessionErrorNotChecked, plan: 0, canSwitch: false, deviceName: "", isHere: false,
            model: "", oldModel: "", isOldModelHere: true, isTainted: false, isPrivate: false, isLimitedUse: false,
            isCut: false, notCheckedDeviceName: "Old laptop", lastCheckedAt: lastCheckedAt
        )
    }

    @Test func aRefusedSwitchOffersTheLastCheckedPartOnlyWhereThereIsOne() {
        let at = Date(timeIntervalSince1970: 900_000)
        let with = BotSwitchSheet(switching: refused(lastCheckedAt: at), controller: nil)
        #expect(with.continueFromLastChecked?.label
            == sidecarText("sessions_not_checked_start", BotSwitchWords.time(at)))
        #expect(BotSwitchWords.notChecked(with.switching).last
            == sidecarText("sessions_not_checked_last", BotSwitchWords.time(at)))
        let without = BotSwitchSheet(switching: refused(lastCheckedAt: nil), controller: nil)
        #expect(without.continueFromLastChecked == nil)
        #expect(BotSwitchWords.notChecked(without.switching).last == sidecarText("sessions_not_checked_none"))
        #expect(BotSwitchWords.fromLastChecked(without.switching) == nil)
    }

    @Test func aThreadNamesTheRemovedDevice() {
        #expect(BotRunWords.notChecked(deviceName: "Old laptop").contains("Old laptop"))
        #expect(BotRunWords.hidden(by: "Old laptop").contains("Old laptop"))
    }

    // MARK: one that another harness has open

    @Test func aRemoteSessionIsNamedByItsRunOrItsAgent() {
        var remote = BotRemoteSession(harnessId: "device:a", agentId: "abcdefghijk", runId: "0123456789")
        #expect(remote.name == sidecarText("bot_sessions_run_id", "01234567"))
        #expect(remote.holder == sidecarText("bot_sessions_another_device"))
        remote.runId = ""
        #expect(remote.name == sidecarText("bot_sessions_run_id", "abcdefgh"))
        remote.label = "Login"
        remote.holderName = "Office Mac"
        #expect(remote.name == "Login")
        #expect(remote.holder.contains("Office Mac"))
    }

    private func thread(
        told: BotThreadScreen.Told = .init(), isRunning: Bool = true, linkErrorId: String = "", isEnded: Bool = false,
        body: KitBody = .content
    ) -> BotThreadScreen {
        var screen = BotThreadScreen()
        screen.shown = KitShown(body: body)
        screen.can = .init(prompt: true, steer: true, stop: true, answer: true)
        screen.told = told
        screen.isRunning = isRunning
        screen.linkErrorId = linkErrorId
        screen.isEnded = isEnded
        return screen
    }

    @Test func aBusyAgentThatTakesMoreThanPromptsReadsATextAfterItsWork() {
        var screen = thread()
        #expect(BotRemoteWords.howId(screen) == SdkSidecarThreadSayFollowUp)
        // a joined one takes prompts alone, and an idle one needs no more
        screen.can.steer = false
        #expect(BotRemoteWords.howId(screen) == SdkSidecarThreadSayPrompt)
        #expect(BotRemoteWords.howId(thread(isRunning: false)) == SdkSidecarThreadSayPrompt)
    }

    @Test func whatMayHaveArrivedIsNeverSaidToBeUnsent() {
        func failed(_ actId: String, _ failedId: String, isRunning: Bool = true) -> String? {
            BotRemoteWords.failed(thread(told: .init(failedActId: actId, failedId: failedId), isRunning: isRunning))
        }
        #expect(failed("", "") == nil)
        #expect(failed(SdkSidecarThreadToldSay, SdkSidecarThreadTellNotSent) == sidecarText("bot_run_send_failed"))
        #expect(failed(SdkSidecarThreadToldSay, SdkSidecarThreadTellUnsure) == sidecarText("bot_agents_send_unsure"))
        #expect(failed(SdkSidecarThreadToldStop, SdkSidecarThreadTellUnsure) == sidecarText("bot_session_stop_unsure"))
        // it stopped all the same
        #expect(failed(SdkSidecarThreadToldStop, SdkSidecarThreadTellUnsure, isRunning: false) == nil)
        // an answer's stands on its card
        #expect(failed(SdkSidecarThreadToldAnswer, SdkSidecarThreadTellUnsure) == nil)
    }

    @Test func aLostLinkIsSaidOnceAndClaimsNothingItDoesNotKnow() {
        #expect(BotRemoteWords.followed(thread(), holder: "Desk") == nil)
        let gone = BotRemoteWords.followed(thread(linkErrorId: SdkSidecarThreadLinkNotAnswering), holder: "Desk")
        #expect(gone?.contains("Desk") == true)
        #expect(
            BotRemoteWords.followed(thread(linkErrorId: "a later one"), holder: "Desk")
                == sidecarText("bot_agents_live_unavailable")
        )
        #expect(BotRemoteWords.followed(thread(isEnded: true), holder: "Desk") == sidecarText("bot_agents_live_unavailable"))
        // where there are no rows the page says it in their place
        #expect(
            BotRemoteWords.followed(
                thread(linkErrorId: SdkSidecarThreadLinkNotAnswering, body: .unavailable), holder: "Desk"
            ) == nil
        )
    }

    @Test func onlyWhatHelpsIsOffered() {
        #expect(BotRemoteWords.help(SdkSidecarThreadLinkNotAnswering) == .retry)
        #expect(BotRemoteWords.help(SdkSidecarThreadLinkStoppedCredit) == .credit)
        #expect(BotRemoteWords.help(SdkSidecarThreadLinkSessionEnded) == nil)
        #expect(BotRemoteWords.help(SdkSidecarThreadLinkDenied) == nil)
        #expect(BotRemoteWords.help(SdkSidecarHarnessDeniedByPolicy) == nil)
        #expect(BotRemoteWords.help("") == .retry)
    }

    private let row = BotThreadRow(
        id: "row", version: 3, kindId: SdkSidecarThreadRequest, continues: false, isWriting: false, isPerson: false,
        isUntrusted: true, goneId: "", part: nil
    )

    private func asked(_ kindId: String, isDeliveryReview: Bool = false) -> BotThreadRequest {
        .init(
            title: "Which one?", message: "", isClosed: false, requestId: "ask", kindId: kindId, options: ["a", "b"],
            isDeliveryReview: isDeliveryReview
        )
    }

    @Test func aDialogIsAnsweredHereAndANoticeOnItsOwnDevice() {
        let choice = BotRemoteWords.request(row, asked(SdkSidecarRunRequestSelect), in: thread(), text: "")
        #expect(choice.id == "ask" && choice.kindId == SdkSidecarRunRequestSelect && choice.isUntrusted)
        #expect(choice.canAnswer && choice.canCancel && choice.options.map(\.option) == ["a", "b"])
        for elsewhere in [
            asked(SdkSidecarRunRequestDisclosure), asked(SdkSidecarRunRequestConnect), asked("a later one"),
            asked(SdkSidecarRunRequestSelect, isDeliveryReview: true),
        ] {
            let request = BotRemoteWords.request(row, elsewhere, in: thread(), text: "")
            #expect(request.kindId.isEmpty && !request.canAnswer && !request.canCancel)
        }
        // it says there too that trying again may cost a second time
        var charged = asked(SdkSidecarRunRequestSelect)
        #expect(!choice.maybeCharged)
        charged.maybeCharged = true
        #expect(BotRemoteWords.request(row, charged, in: thread(), text: "").maybeCharged)
        // its answers are the app's words where the sdk says what each does
        charged.purposeId = SdkSidecarRunPurposeModelFailure
        charged.choiceIds = [SdkSidecarRunChoiceRetry, SdkSidecarRunChoiceAnotherModel]
        let failure = BotRemoteWords.request(row, charged, in: thread(), text: "")
        #expect(failure.options.map(\.option) == ["a", "b"])
        #expect(failure.options.map(\.choiceId) == charged.choiceIds)
        #expect(failure.purposeId == SdkSidecarRunPurposeModelFailure)
        // one for each, or none
        charged.choiceIds = [SdkSidecarRunChoiceRetry]
        #expect(BotRemoteWords.request(row, charged, in: thread(), text: "").options.map(\.choiceId) == ["", ""])
        // a plan's limit needs the plan's name, which isn't there
        charged.purposeId = SdkSidecarRunPurposePlanLimit
        #expect(BotRemoteWords.request(row, charged, in: thread(), text: "").purposeId.isEmpty)
        // and a word needs one
        #expect(!BotRemoteWords.request(row, asked(SdkSidecarRunRequestInput), in: thread(), text: " ").canAnswer)
        #expect(BotRemoteWords.request(row, asked(SdkSidecarRunRequestInput), in: thread(), text: "x").canAnswer)
    }

    @Test func anAnswerGoesOnce() {
        func request(_ failedId: String) -> BotRequestsScreen.Request {
            let told = BotThreadScreen.Told(
                failedActId: SdkSidecarThreadToldAnswer, failedId: failedId, requestId: "ask"
            )
            return BotRemoteWords.request(row, asked(SdkSidecarRunRequestConfirm), in: thread(told: told), text: "")
        }
        // nothing of it arrived, so it can go again
        #expect(request(SdkSidecarThreadTellNotSent).canAnswer)
        #expect(!request(SdkSidecarThreadTellNotSent).failedReasonId.isEmpty)
        let unsure = request(SdkSidecarThreadTellUnsure)
        #expect(!unsure.canAnswer && !unsure.canCancel && unsure.kindId.isEmpty && unsure.failedReasonId.isEmpty)
    }

    @Test func anAnswerIsWrittenAsTheSdkReadsIt() {
        #expect(BotThreadAnswer.value("a \"b\"").json == #"{"value":"a \"b\""}"#)
        #expect(BotThreadAnswer.confirmed(false).json == #"{"confirmed":false}"#)
        #expect(BotThreadAnswer.cancelled.json == #"{"cancelled":true}"#)
    }

    @Test func aPromptThatArrivedEmptiesTheFieldOfItAlone() {
        var draft = BotSentDraft()
        draft.text = "Run the tests"
        #expect(draft.send() == "Run the tests")
        #expect(draft.text == "Run the tests")
        draft.arrived(count: 1)
        #expect(draft.text.isEmpty)
    }

    @Test func whatWasTypedWhileAPromptWasSentStays() {
        var draft = BotSentDraft()
        draft.text = "Run the tests"
        _ = draft.send()
        draft.text = "Run the tests, and then the linter"
        draft.arrived(count: 1)
        #expect(draft.text == "Run the tests, and then the linter")
        // and a prompt that this field did not send empties nothing
        draft.arrived(count: 2)
        #expect(draft.text == "Run the tests, and then the linter")
    }

    @Test func aConversationThatOpenedAgainSaysNothingOfWhatWasSent() {
        var draft = BotSentDraft()
        draft.arrived(count: 3)
        draft.text = "Run the tests"
        _ = draft.send()
        draft.arrived(count: 0)
        #expect(draft.text == "Run the tests")
        draft.arrived(count: 1)
        #expect(draft.text.isEmpty)
    }

    @Test func anAnswerThatIsEmptiedAgainIsToldToo() {
        // of a field whose holder starts with nothing
        var answer = BotAnswerText("")
        answer.text = "Keep the plan"
        #expect(answer.typed() == "Keep the plan")
        #expect(answer.typed() == nil)
        answer.text = ""
        #expect(answer.typed() == "")
        #expect(answer.typed() == nil)
    }

    @Test func onlyAClearedOrARestoredTextTakesThePlaceOfWhatIsTyped() {
        var answer = BotAnswerText("")
        answer.text = "Keep the plan"
        _ = answer.typed()
        // the holder is a letter behind
        answer.follow("Keep the pla")
        #expect(answer.text == "Keep the plan")
        answer.follow("")
        #expect(answer.text.isEmpty)
        answer.follow("Keep the plan")
        #expect(answer.text == "Keep the plan")
        // which is the holder's own, and nothing to tell it
        #expect(answer.typed() == nil)
    }

    @Test func aTaskThatWentWithItsControllerIsNotDone() {
        var given = BotAttachedGiven()
        func ended(_ hasSend: Bool?) -> Bool { given.hasEnded(hasSend) }
        // the controller opens, has no task yet, and is given one
        #expect([nil, false, true].map(ended) == [false, false, false])
        // its sidecar closes: another one has none, and is given the task again
        #expect([nil, false, true].map(ended) == [false, false, false])
        // which it is done with, once
        #expect([false, false].map(ended) == [true, false])
    }

    @Test func aFileIsNamedByItsLastPart() {
        #expect(BotSessionWords.fileName("src/app/main.go") == "main.go")
        #expect(BotSessionWords.fileName("main.go") == "main.go")
    }

    private func switching(
        isOldModelHere: Bool = true, isTainted: Bool = false, isCut: Bool = false,
        stateId: String = SdkSidecarSessionSwitchPlanned, plan: Int64 = 1, model: String = ""
    ) -> BotSessionsScreen.Switching {
        .init(
            key: "key", label: "", stateId: stateId, errorId: "", plan: plan, canSwitch: true,
            deviceName: "", isHere: false, model: model, oldModel: "old-model", isOldModelHere: isOldModelHere,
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

    @Test func aSwitchWaitsForTheEndOfWhatComesOver() {
        #expect(BotSwitchSheet(switching: switching(), controller: nil).agree.needsAll)
        let asked = BotSwitchWords.asked(switching())
        #expect(asked != nil)
        // another model starts nothing again, not while its plan is on its way
        // either; more that comes over does
        #expect(BotSwitchWords.asked(switching(plan: 2, model: "new-model")) == asked)
        #expect(BotSwitchWords.asked(switching(stateId: SdkSidecarSessionSwitchPlanning)) == asked)
        #expect(BotSwitchWords.asked(switching(isTainted: true)) != asked)
        // what is loading asks for nothing yet, and a refusal for nothing at all
        #expect(BotSwitchWords.asked(switching(stateId: SdkSidecarSessionSwitchFinding, plan: 0)) == nil)
        #expect(BotSwitchWords.asked(switching(stateId: SdkSidecarSessionSwitchPlanning, plan: 0)) == nil)
        #expect(BotSwitchWords.asked(switching(stateId: SdkSidecarSessionSwitchRefused)) == nil)
    }
}
