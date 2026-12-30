//
//  BotRunTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/** What T1 draws of the sdk's values, and what it keeps (DESIGN-UI T1, T22, T23, T32, T33, T70). */
struct BotRunTests {

    // MARK: a long text folded

    @Test func aTextFoldsToItsFirstOrItsLastLines() {
        let text = "one\ntwo\nthree\nfour"
        #expect(BotFold.lines(text, 2, fromEnd: false) == "one\ntwo")
        #expect(BotFold.lines(text, 2, fromEnd: true) == "three\nfour")
    }

    @Test func aTextThatFitsHasNothingToOpen() {
        #expect(BotFold.lines("one\ntwo", 2, fromEnd: false) == nil)
        #expect(BotFold.lines("one\ntwo", 2, fromEnd: true) == nil)
        #expect(BotFold.lines("", 2, fromEnd: true) == nil)
        // blank lines at its end are no more to read
        #expect(BotFold.lines("one\ntwo\n\n\n", 2, fromEnd: true) == nil)
    }

    @Test func aWindowsLineEndIsOneLine() {
        #expect(BotFold.lines("one\r\ntwo\r\nthree", 2, fromEnd: true) == "two\r\nthree")
    }

    // MARK: events that no calendar took

    @Test func theFirstEventsAreNamedAndTheRestCounted() {
        let few = BotThreadTool.NotAdded(count: 2, titles: ["Dentist", "Lunch"])
        #expect(BotRunWords.notAdded(few) == [sidecarName("Dentist"), sidecarName("Lunch")])
        let many = BotThreadTool.NotAdded(count: 6, titles: ["a", "b", "c", "d"])
        #expect(BotRunWords.notAdded(many)
            == ["a", "b", "c"].map { sidecarName($0) } + [sidecarText("bridge_holds_more", Int64(3))])
        // one whose fields made no sense has no name: nothing is made up for it
        #expect(BotRunWords.notAdded(.init(count: 1, titles: [])).isEmpty)
    }

    // MARK: rows of the transcript

    private func row(
        _ id: String, version: Int64 = 1, continues: Bool = false, part: BotThreadPart? = nil
    ) -> BotThreadRow {
        BotThreadRow(
            id: id, version: version, kindId: SdkSidecarThreadAnswer, continues: continues, isWriting: false,
            isPerson: false, isUntrusted: false, goneId: "", part: part
        )
    }

    @MainActor
    @Test func aWordThatComesTouchesItsOwnRowAlone() {
        func view(_ row: BotThreadRow, _ text: String) -> BotThreadRowView {
            BotThreadRowView(row: row, text: text, disclosure: nil, links: BotThreadLinks())
        }
        #expect(view(row("a"), "Hello") == view(row("a"), "Hello"))
        #expect(view(row("a"), "Hello") != view(row("a"), "Hello you"))
        #expect(view(row("a"), "Hello") != view(row("a", version: 2), "Hello"))
        // and a wait's line, when the card it goes to comes or is gone
        var wait = view(row("a"), "")
        wait.callRowId = "tool"
        #expect(wait != view(row("a"), ""))
    }

    // MARK: one job, one message (T25)

    private func job(_ stateId: String, id: String = "job") -> BotThreadRow {
        row("tool", part: .tool(BotThreadTool(
            callId: "call", name: "shell", summary: "", stateId: stateId, durationMillis: -1, omittedLineCount: 0,
            canReadOutput: false, jobId: id, diff: nil, search: nil, parkedOutcomeId: ""
        )))
    }

    @MainActor
    @Test func onlyAJobThatWaitsOrRunsBehindCanBeStopped() {
        let acts = BotRunActs()
        #expect(BotJobStop(job(SdkSidecarThreadToolBackground), acts) == .offered)
        #expect(BotJobStop(job(SdkSidecarThreadToolQueued), acts) == .offered)
        #expect(BotJobStop(job(SdkSidecarThreadToolRunning), acts) == nil)
        #expect(BotJobStop(job(SdkSidecarThreadToolBackground, id: ""), acts) == nil)
        // a session elsewhere that doesn't take it
        #expect(BotJobStop(job(SdkSidecarThreadToolBackground), nil) == nil)
        #expect(BotJobStop(job(SdkSidecarThreadToolBackground), BotRunActs(stoppingJobIds: ["job"])) == .running)
        // the row is drawn again for it, without another version of its own
        var view = BotThreadRowView(row: job(SdkSidecarThreadToolBackground), text: "", disclosure: nil, links: .init())
        let offered = view
        view.jobStop = .running
        #expect(view != offered)
    }

    @Test func anActThatDidNothingSaysWhy() {
        #expect(BotRunActWords.failed(.init()) == nil)
        func words(_ actId: String, _ failedId: String) -> String? {
            BotRunActWords.failed(.init(failedActId: actId, failedId: failedId))
        }
        #expect(words(SdkSidecarRunActStopJob, SdkSidecarRunActRefused) == sidecarText("run_act_failed_refused_job"))
        #expect(words(SdkSidecarRunActTakeBack, SdkSidecarRunActRefused)
            == sidecarText("run_act_failed_refused_message"))
        // it may have been done: never that it wasn't
        #expect(words(SdkSidecarRunActTakeBack, "newer") == sidecarText("run_act_failed_unsure"))
    }

    @MainActor
    @Test func textThatGoesOnStandsAtTheRowItGoesOnFrom() {
        #expect(BotThreadRowView.gap(over: row("a", continues: true)) == 0)
        let line = BotThreadLine(whatId: SdkSidecarThreadLineAborted, text: "", detail: "", first: 0, second: 0)
        #expect(BotThreadRowView.gap(over: row("a", part: .line(line))) < BotThreadRowView.gap(over: row("a")))
    }

    /// The core's own words for it are English, and may be someone else's.
    @Test func aWaitSaysItsTimeAndNothingOfTheCores() {
        let line = BotThreadLine(
            whatId: SdkSidecarThreadLineWaited, text: "the core's words", detail: "call-7", first: 240_000, second: 0
        )
        let time = BotRunWords.wait(millis: 240_000)
        #expect(BotRunWords.line(line) == BotRunWords.waited(causeId: "", time: time))
        #expect(BotRunWords.line(line)?.contains("core") == false)
        #expect(BotRunWords.line(line)?.contains(time) == true)
    }

    /// A reason that isn't known promises nothing about the next time.
    @Test func notesThatWereNotSavedSayWhy() {
        func words(_ detail: String) -> String? {
            BotRunWords.line(.init(
                whatId: SdkSidecarThreadLineNotesNotStored, text: "", detail: detail, first: 3, second: 0
            ))
        }
        #expect(words(SdkSidecarThreadNotesNotRead) == sidecarText("bot_run_notes_not_read"))
        #expect(words(SdkSidecarThreadNotesUnavailable) == sidecarText("bot_run_notes_unavailable"))
        #expect(words("of a newer core") == sidecarText("bot_run_notes_unavailable"))
    }

    @Test func anAgentStartedElsewhereSaysWhere() {
        func words(_ place: String) -> String? {
            BotRunWords.line(.init(whatId: SdkSidecarThreadLineSpawned, text: "helper", detail: place, first: 0, second: 0))
        }
        #expect(words("") == sidecarText("bot_run_spawned", sidecarName("helper")))
        #expect(words("laptop") == sidecarText("bot_run_spawned_on", sidecarName("helper"), sidecarName("laptop")))
    }

    @Test func eachCauseOfAWaitHasItsOwnSentence() {
        let causes = [
            "person", "approval", "job", "agent", "provider", "store", "session", "device", "key", "host", "a later one",
        ]
        #expect(Set(causes.map { BotRunWords.waited(causeId: $0, time: "4 min") }).count == causes.count)
        #expect(
            BotRunWords.waited(causeId: "a later one", time: "4 min") == BotRunWords.waited(causeId: "", time: "4 min")
        )
    }

    @Test func aFailureSaysItsCauseAndNothingOfTheCores() {
        let core = "the harness config cannot be read now"
        func notice(_ failedId: String) -> String {
            BotRunWords.notice(.init(id: SdkSidecarBotNoticeSendFailed, text: core, failedId: failedId))
        }
        let failed = sidecarText("bot_run_send_failed")
        #expect(notice(SdkSidecarBotFailedNotReady) == failed + "\n" + sidecarText("storage_being_set_up"))
        #expect(notice(SdkSidecarBotFailedNoVault) == notice(SdkSidecarBotFailedNotReady))
        // none, and one that this version has no word for
        #expect(notice("") == failed)
        #expect(notice("a later one") == failed)
    }

    @Test func aNoticeKeepsWhyAMessageWasNotTaken() {
        let notice = SdkSidecarBotRunNotice()
        notice.id_ = SdkSidecarBotNoticeSendFailed
        notice.text = "the core's own words"
        notice.failedId = SdkSidecarBotFailedNotReady
        #expect(BotRunScreen.Notice(notice) == .init(
            id: SdkSidecarBotNoticeSendFailed, text: "the core's own words", failedId: SdkSidecarBotFailedNotReady
        ))
    }

    @Test func nothingToCompactIsTheWholeOfIt() {
        #expect(
            BotRunWords.notCompacted(SdkSidecarBotFailedNothingToCompact) == sidecarText("bot_run_compact_nothing")
        )
        #expect(BotRunWords.notCompacted("a later one") == sidecarText("bot_run_compact_failed"))
    }

    @Test func eachCauseOfAFailedRunHasASentence() {
        let causes = [
            SdkSidecarThreadFailedPlanNotAllowed, SdkSidecarThreadFailedPlanLimit,
            SdkSidecarThreadFailedInsufficientQuota, SdkSidecarThreadFailedCapacity, SdkSidecarThreadFailedPaused,
            SdkSidecarThreadFailedContextLength, SdkSidecarThreadFailedModelRefused,
            SdkSidecarThreadFailedEngineFailed, SdkSidecarThreadFailedEgressUnavailable,
            SdkSidecarThreadFailedDisclosureRequired, SdkSidecarThreadFailedTeeUnverified,
            SdkSidecarThreadFailedServiceModel,
        ]
        let words = causes.compactMap(BotRunWords.failed)
        #expect(words.count == causes.count)
        // a model that isn't allowed and one that isn't there read the same, as
        // do a model's side that failed and no way out to it
        #expect(Set(words).count == causes.count - 2)
        #expect(BotRunWords.failed("") == nil)
        #expect(BotRunWords.failed("a later one") == nil)
    }

    // MARK: what waits on the person

    private func approval(_ id: String) -> BotThreadApproval {
        BotThreadApproval(
            approvalId: id, request: .asked(text: "rm -r build"), isShortened: false, isTainted: false, stateId: "",
            isAutomatic: false, note: "", isParked: false, isChanged: false
        )
    }

    private func approvals(of agentId: String, _ ids: [String]) -> BotApprovalsScreen {
        var screen = BotApprovalsScreen()
        screen.agentId = agentId
        screen.approvals = ids.map {
            .init(
                id: $0, version: 1, agentId: agentId, runId: "run", request: .asked(text: "rm -r build"),
                isTainted: false, isDeciding: false, outcomeId: "", outcomeText: ""
            )
        }
        return screen
    }

    private func waiting(
        agentId: String = "agent", thread: [BotThreadRow] = [], approvals: BotApprovalsScreen? = nil,
        questions: BotQuestionsScreen? = nil
    ) -> BotRunWaiting {
        BotRunWaiting(
            agentId: agentId, runId: "run", thread: thread, approvals: approvals, deliveries: nil, requests: nil,
            questions: questions
        )
    }

    @Test func anApprovalOfThisDeviceIsNotAlsoOneOfElsewhere() {
        let thread = [row("a", part: .approval(approval("one"))), row("b", part: .approval(approval("two")))]
        let shown = waiting(thread: thread, approvals: approvals(of: "agent", ["one"]))
        #expect(shown.approvals.map(\.id) == ["one"])
        #expect(shown.elsewhere.map(\.approvalId) == ["two"])
        #expect(shown.count == 2)
    }

    @Test func whatIsOfTheSessionBeforeDoesNotShow() {
        #expect(waiting(approvals: approvals(of: "before", ["one"])).count == 0)
        #expect(waiting(agentId: "", approvals: approvals(of: "", ["one"])).count == 0)
    }

    private func question(_ stateId: String) -> BotQuestionsScreen.Question {
        .init(
            id: stateId, version: 1, stateId: stateId, isTainted: false, isWorking: false, deadlineAt: nil, parts: [],
            isOneTap: false, canSend: false, canSendRecommended: false, failedReasonId: "", answers: [], why: ""
        )
    }

    @Test func onlyAQuestionThatWaitsStandsOverTheComposer() {
        var screen = BotQuestionsScreen()
        screen.agentId = "agent"
        screen.questions = [SdkSidecarRunQuestionWaiting, SdkSidecarRunQuestionDecided, SdkSidecarRunQuestionSending]
            .map(question)
        #expect(
            waiting(questions: screen).questions.map(\.stateId)
                == [SdkSidecarRunQuestionWaiting, SdkSidecarRunQuestionSending]
        )
    }

    // MARK: a request's answers

    @Test func aHeldDeliverysAnswersStandInTheirOrder() {
        let options = [
            SdkSidecarRunChoiceStop, SdkSidecarRunChoiceSendAnyway, "", SdkSidecarRunChoiceRetry,
        ].map { BotRequestsScreen.Option(option: "option \($0)", label: "", choiceId: $0, price: nil) }
        #expect(
            BotRequestCard.reviewOrder(options).map(\.choiceId)
                == ["", SdkSidecarRunChoiceSendAnyway, SdkSidecarRunChoiceRetry, SdkSidecarRunChoiceStop]
        )
    }

    /// What decides for the person waits until the end of what is asked was on
    /// the screen; what only stops or tries again doesn't.
    @Test func anAnswerThatDecidesWaitsForTheEnd() {
        func decides(_ choiceId: String, _ purposeId: String) -> Bool {
            BotRequestCard.decides(.init(option: "an answer", label: "an answer", choiceId: choiceId, price: nil), purposeId: purposeId)
        }
        #expect(decides(SdkSidecarRunChoiceSendAnyway, SdkSidecarRunPurposeDeliveryReview))
        #expect(decides("", SdkSidecarRunPurposeDeliveryReview))
        #expect(!decides(SdkSidecarRunChoiceRetry, SdkSidecarRunPurposeDeliveryReview))
        #expect(!decides(SdkSidecarRunChoiceStop, SdkSidecarRunPurposeDeliveryReview))
        #expect(decides("", ""))
        #expect(!decides(SdkSidecarRunChoicePaidModel, SdkSidecarRunPurposePlanLimit))
    }

    @Test func whatIsLeftOpenHasItsPartsByNameAndOneCount() throws {
        var counts = BotLeftOpenCounts()
        #expect(BotRunWords.leftOpen(counts) == nil)
        counts.shown = KitShown(body: .content)
        counts.openCount = 5
        counts.questionCount = 1
        counts.workCount = 3
        counts.problemCount = 1
        let words = try #require(BotRunWords.leftOpen(counts))
        #expect(words.short == sidecarText("bot_thr_open", 5))
        #expect(words.parts.contains(sidecarText("bot_thr_questions", 1)))
        #expect(words.parts.contains(sidecarText("bot_thr_unmerged", 3)))
        #expect(words.parts.contains(sidecarText("bot_thr_problems", 1)))
    }

    /// The person may wipe the device on "Nothing left behind", so a count of
    /// none is no leave to say it (owner decision 1273).
    @Test func nothingIsLeftBehindOnlyWhereTheSdkSaysSo() {
        var counts = BotLeftOpenCounts()
        for body in [KitBody.skeleton, .content, .empty, .failed] {
            counts.shown = KitShown(body: body)
            for keptId in [
                SdkSidecarLeftOpenKeptUnknown, SdkSidecarLeftOpenKeptNone, SdkSidecarLeftOpenKeptWork,
                SdkSidecarLeftOpenKeptUnread, "one of a later sdk",
            ] {
                counts.keptId = keptId
                #expect(BotRunWords.leftOpen(counts) == nil, "\(body) \(keptId)")
            }
        }
        counts.keptId = SdkSidecarLeftOpenKeptNone
        counts.isNothingLeft = true
        #expect(BotRunWords.leftOpen(counts)?.parts == sidecarText("bot_thr_zero"))
        #expect(BotRunWords.leftOpen(counts)?.short == sidecarText("bot_thr_zero"))
    }

    @Test func unsavedWorkIsSaidAndSoIsThatItCouldNotBeRead() {
        #expect(BotRunWords.kept(SdkSidecarLeftOpenKeptWork) == sidecarText("kept_title"))
        #expect(BotRunWords.kept(SdkSidecarLeftOpenKeptUnread) == sidecarText("bot_thr_kept_unread"))
        for id in [SdkSidecarLeftOpenKeptUnknown, SdkSidecarLeftOpenKeptNone, "one of a later sdk"] {
            #expect(BotRunWords.kept(id) == nil, "\(id)")
        }
    }

    @Test func leftOpensEmptyPageSaysNoMoreThanIsKnown() {
        var screen = BotLeftOpenScreen()
        screen.shown = KitShown(body: .empty)
        #expect(BotLeftOpenWords.empty(screen) == nil)
        screen.keptId = SdkSidecarLeftOpenKeptWork
        #expect(BotLeftOpenWords.empty(screen) == nil)
        screen.keptId = SdkSidecarLeftOpenKeptUnread
        #expect(BotLeftOpenWords.empty(screen) == sidecarText("bot_thr_kept_unread"))
        screen.keptId = SdkSidecarLeftOpenKeptNone
        #expect(BotLeftOpenWords.empty(screen) == nil)
        screen.isNothingLeft = true
        #expect(BotLeftOpenWords.empty(screen) == sidecarText("bot_thr_zero"))
    }

    @Test func aPaidModelSaysBothOfItsPrices() {
        let words = BotRequestCard.words(.init(
            option: "3", label: "3", choiceId: SdkSidecarRunChoicePaidModel,
            price: .init(model: "a-model", inputNanoUsd: 3_000_000_000, outputNanoUsd: 15_000_000_000)
        ))
        #expect(words.contains("a-model"))
        #expect(words.contains(BotRunWords.price(3_000_000_000)))
        #expect(words.contains(BotRunWords.price(15_000_000_000)))
    }

    /// They are shown as the sdk wrote them out, so that nothing hides in them.
    @Test func anAnswerThisBuildDoesNotKnowKeepsItsOwnWords() {
        for choiceId in ["", "one of a later sdk"] {
            #expect(
                BotRequestCard.words(.init(
                    option: "Keep\u{202E} it", label: "Keep\\u{202e} it", choiceId: choiceId, price: nil
                )) == "Keep\\u{202e} it"
            )
        }
    }

    private func failure(
        _ purposeId: String, model: String = "a-model", provider: String = "", codeId: String = ""
    ) -> BotRequestsScreen.Request {
        .init(
            id: "request", version: 1, kindId: SdkSidecarRunRequestSelect, purposeId: purposeId, isUntrusted: false,
            title: "in English", message: "in English", options: [], placeholder: "", text: "", plan: "", resetAt: nil,
            review: nil, canAlwaysWait: false, isAlwaysWait: false, hasAlwaysWaitFailed: false, disclosure: nil,
            disclosureShown: .loading, canAnswer: true, canCancel: true, isSending: false, failedReasonId: "",
            model: model, provider: provider, codeId: codeId
        )
    }

    @Test func aModelThatFailedIsAskedAboutInTheAppsWords() {
        #expect(BotRequestCard.title(failure(SdkSidecarRunPurposeModelFailure))?.contains("a-model") == true)
        #expect(BotRequestCard.title(failure(SdkSidecarRunPurposeModel)) == sidecarText("bot_run_another_model"))
        #expect(BotRequestCard.title(failure(SdkSidecarRunPurposeProvider)) == sidecarText("bot_run_another_provider"))
        #expect(BotRequestCard.title(failure(SdkSidecarRunPurposePaidModel)) == sidecarText("bot_run_choose_paid"))
        let scope = BotRequestCard.title(failure(SdkSidecarRunPurposeProviderScope, provider: "Example"))
        #expect(scope?.contains("a-model") == true && scope?.contains("Example") == true)
        // a run on another device names no model
        #expect(
            BotRequestCard.title(failure(SdkSidecarRunPurposeModelFailure, model: ""))
                == sidecarText("bot_run_model_stopped_unnamed")
        )
        // without the names its own title says more, and so does a tool's
        #expect(BotRequestCard.title(failure(SdkSidecarRunPurposeProviderScope)) == nil)
        #expect(BotRequestCard.title(failure("")) == nil)
    }

    @Test func whyAModelFailedIsSaidWhereTheAppHasWordsForIt() {
        #expect(
            BotRequestCard.cause(failure(SdkSidecarRunPurposeModelFailure, codeId: SdkSidecarThreadFailedCapacity))
                == sidecarText("bot_run_failed_busy")
        )
        #expect(BotRequestCard.cause(failure(SdkSidecarRunPurposeModelFailure, codeId: "a later one")) == nil)
        // a cause is no other question's
        #expect(BotRequestCard.cause(failure("", codeId: SdkSidecarThreadFailedCapacity)) == nil)
    }

    @Test func theAnswersOfAFailedModelAreTheAppsWords() {
        let words = [
            SdkSidecarRunChoiceAnotherModel, SdkSidecarRunChoiceAnotherProvider, SdkSidecarRunChoiceAddCredit,
            SdkSidecarRunChoiceRaiseBudget, SdkSidecarRunChoiceOnce, SdkSidecarRunChoiceAlways,
        ].map { BotRequestCard.words(.init(option: "in English", label: "in English", choiceId: $0, price: nil)) }
        #expect(!words.contains("in English"))
        #expect(Set(words).count == words.count)
    }

    /// The balance opens, and the question stands: only Retry answers it.
    @Test func addingCreditOpensTheBalanceAndAnswersNothing() {
        var opened = 0
        var chosen: [String] = []
        func press(_ choiceId: String) {
            BotRequestCard.press(
                .init(option: "option " + choiceId, label: "", choiceId: choiceId, price: nil),
                onCredit: { opened += 1 }, onChoose: { chosen.append($0) }
            )
        }
        press(SdkSidecarRunChoiceAddCredit)
        #expect(opened == 1)
        #expect(chosen.isEmpty)
        press(SdkSidecarRunChoiceRetry)
        #expect(opened == 1)
        #expect(chosen == ["option " + SdkSidecarRunChoiceRetry])
    }

    @Test func aFailureNeverShowsTheCoresOwnText() {
        for id in [
            SdkSidecarBotNoticeSendFailed, SdkSidecarBotNoticeSendOffline, SdkSidecarBotNoticeSendUnsure,
            SdkSidecarBotNoticeStopFailed, "a_later_one",
        ] {
            let words = BotRunWords.notice(.init(id: id, text: "dial tcp: no route to host"))
            #expect(!words.isEmpty)
            #expect(!words.contains("dial tcp"), "\(id)")
        }
        #expect(BotRunWords.notice(.init(id: SdkSidecarBotNoticeUnknownCommand, text: "push")).contains("push"))
    }

    // MARK: the deadline

    private func card(
        phaseId: String = "", dueAt: Date? = nil, readyAt: Date? = nil, overdueMinutes: Int = 0,
        remainingMinutes: Int = 0, laterCount: Int = 0, laterKeptCount: Int = 0, intent: BotDeadlineScreen.Intent? = nil
    ) -> BotDeadlineScreen.Card {
        .init(
            runId: "run", revision: 1, phaseId: phaseId, dueAt: dueAt, dueFromId: "", readyAt: readyAt,
            overdueMinutes: overdueMinutes, remainingMinutes: remainingMinutes, firstCount: 4, firstCheckedCount: 1,
            laterCount: laterCount, laterKeptCount: laterKeptCount, isSkeletonWorking: false, canChangeDue: true,
            canExtend: true, canStop: true, canReview: false, intent: intent, movable: [], cuts: [], passes: [],
            hosts: [], cpuPercent: -1
        )
    }

    @Test func aStoppedRunSaysThatBeforeItsTime() {
        #expect(
            BotDeadlineWords.title(card(phaseId: SdkSidecarRunStopped, overdueMinutes: 5))
                == sidecarText("bot_run_stopped")
        )
        #expect(BotDeadlineWords.title(card(readyAt: Date())) == sidecarText("bot_deadline_ready"))
    }

    @Test func aReadyRunWithNoDeadlineDoesNotSayThatItHasNone() {
        let none = sidecarText("bot_deadline_none")
        #expect(BotDeadlineWords.facts(card())?.contains(none) == true)
        #expect(BotDeadlineWords.facts(card(readyAt: Date()))?.contains(none) == false)
    }

    private var intent: BotDeadlineScreen.Intent {
        .init(
            goal: "Ship it", ask: "Ship it", done: "", asks: [], firstPass: [], firstPassMinutes: 0, later: [],
            offers: [], unclear: []
        )
    }

    private func time(_ card: BotDeadlineScreen.Card, of agentId: String, isRunning: Bool) -> BotRunTime? {
        var screen = BotDeadlineScreen()
        screen.agentId = agentId
        screen.card = card
        return BotRunTime(screen, agentId: "agent", isRunning: isRunning)
    }

    @Test func aRunWithoutADeadlineShowsWhatItUnderstoodWhileItWorks() {
        if case .intent = time(card(intent: intent), of: "agent", isRunning: true) {} else { Issue.record("no intent") }
        #expect(time(card(intent: intent), of: "agent", isRunning: false) == nil)
        if case .card = time(card(dueAt: Date(), intent: intent), of: "agent", isRunning: true) {} else {
            Issue.record("no card")
        }
    }

    @Test func theDeadlineOfTheSessionBeforeDoesNotShow() {
        #expect(time(card(dueAt: Date()), of: "before", isRunning: true) == nil)
    }

    // MARK: what the tab keeps

    @MainActor
    @Test func nothingTypedStaysForTheNextPerson() {
        let kept = BotRunKept()
        kept.belong(networkId: "network", deviceClientId: "device")
        kept.type("Fix the login")
        kept.show(agentId: "agent")
        kept.belong(networkId: "network", deviceClientId: "device")
        #expect(kept.draft == "Fix the login")
        #expect(kept.agentId == "agent")
        // another member of the same network
        kept.belong(networkId: "network", deviceClientId: "other")
        #expect(kept.draft.isEmpty)
        #expect(kept.agentId.isEmpty)
    }

    // MARK: where agents have their files

    @Test func anAgentsFilesStayOnThisDeviceAndOutOfItsBackup() throws {
        let base = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: base) }
        let folder = BotWorkspace.folder(in: base)
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        // what is there stays when it is opened again
        let file = folder.appending(path: "unsaved.txt", directoryHint: .notDirectory)
        try Data("text".utf8).write(to: file)
        #expect(BotWorkspace.folder(in: base) == folder)
        #expect(try Data(contentsOf: file) == Data("text".utf8))
        #if os(iOS)
        #expect(!BotWorkspace.path.contains("/Caches/"))
        #endif
    }

    // MARK: a command's page

    @MainActor
    @Test func openLooksForItsWords() {
        #expect(
            BotRunRoutes.route(.init(id: SdkSidecarBotCommandOpen, text: "login")) == .sessions(query: "login")
        )
        // with words after it, it is a file
        #expect(
            BotRunRoutes.route(.init(id: SdkSidecarBotOpenFile, text: "notes.md"), agentId: "a")
                == .file(FileEditorTarget(words: "notes.md", agentId: "a", isExact: false))
        )
        #expect(BotRunRoutes.route(.init(id: SdkSidecarBotCommandModel, text: "")) == .models)
        #expect(BotRunRoutes.route(.init(id: "a newer one", text: "")) == nil)
    }
}
