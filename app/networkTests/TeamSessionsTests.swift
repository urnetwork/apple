//
//  TeamSessionsTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The sessions that a Team's people let each other use: asking, answering,
/// using, and what goes out to whoever asked.
struct TeamSessionsTests {

    private let at = Date(timeIntervalSince1970: 1_800_000_000)

    private func session(_ stateId: String, _ change: (inout TeamSessionsScreen.Session) -> Void = { _ in }) -> TeamSessionsScreen.Session {
        var session = TeamSessionsScreen.Session(id: "0190a1", name: "otter", stateId: stateId)
        change(&session)
        return session
    }

    // MARK: the list

    @Test func eachStateHasItsWords() {
        #expect(TeamSessionsWords.state(session(SdkSidecarTeamAgentNone)) == nil)
        #expect(TeamSessionsWords.state(session(SdkSidecarTeamAgentNone) { $0.isClosed = true })
            == sidecarText("repo_access_closed"))
        #expect(TeamSessionsWords.state(session(SdkSidecarTeamAgentWaiting) { $0.answerUntil = at })
            == sidecarText("repo_access_waiting", TeamProjectsWords.date(at)))
        #expect(TeamSessionsWords.state(session(SdkSidecarTeamAgentApproved)) == sidecarText("repo_access_approved"))
        #expect(TeamSessionsWords.state(session(SdkSidecarTeamAgentDenied)) == sidecarText("repo_access_denied"))
        #expect(TeamSessionsWords.state(session(SdkSidecarTeamAgentExpired)) == sidecarText("repo_access_expired"))
        #expect(TeamSessionsWords.state(session(SdkSidecarTeamAgentEnded)) == sidecarText("repo_access_ended"))
        #expect(TeamSessionsWords.state(session(SdkSidecarTeamAgentOwn)) == sidecarText("bot_file_yours"))
        #expect(TeamSessionsWords.state(session("a newer state")) == nil)
    }

    /// Whoever asks for more keeps what they have until the answer.
    @Test func whatIsGivenStandsWhileMoreIsAskedFor() {
        let waits = session(SdkSidecarTeamAgentWaiting) {
            $0.answerUntil = at
            $0.levelId = SdkSidecarAgentLevelLook
            $0.canOpen = true
        }
        #expect(TeamSessionsWords.state(waits)
            == sidecarText("agent_access_look") + "\n" + sidecarText("repo_access_waiting", TeamProjectsWords.date(at)))
    }

    @Test func theLimitStandsOnlyWhereTasksMayBeGiven() {
        let looks = session(SdkSidecarTeamAgentAllowed) {
            $0.levelId = SdkSidecarAgentLevelLook
            $0.limitText = "$5"
        }
        #expect(TeamSessionsWords.given(looks) == sidecarText("agent_access_look"))
        let prompts = session(SdkSidecarTeamAgentAllowed) {
            $0.levelId = SdkSidecarAgentLevelPrompt
            $0.limitText = "$5"
            $0.until = at
        }
        let given = TeamSessionsWords.given(prompts)
        #expect(given?.contains(sidecarText("agent_access_prompt")) == true)
        #expect(given?.contains(sidecarText("agent_access_up_to", "$5")) == true)
        #expect(given?.contains(TeamProjectsWords.date(at)) == true)
        #expect(TeamSessionsWords.level("a newer level") == nil)
    }

    /// A harness on a device is one heading, however its sessions are called.
    @Test func sessionsStandUnderTheirHarness() {
        var screen = TeamSessionsScreen()
        screen.sessions = [("a", "one"), ("b", "one"), ("c", "two")].map { id, groupId in
            TeamSessionsScreen.Session(id: id, groupId: groupId)
        }
        #expect(screen.groups.map(\.id) == ["one", "two"])
        #expect(screen.groups.map { $0.sessions.map(\.id) } == [["a", "b"], ["c"]])
        #expect(TeamSessionsWords.place(harnessName: "Sidecar", deviceName: "Laptop")
            == sidecarText("agent_access_on_device", sidecarName("Sidecar"), sidecarName("Laptop")))
        #expect(TeamSessionsWords.place(harnessName: "", deviceName: "Laptop") == sidecarName("Laptop"))
        #expect(TeamSessionsWords.place(harnessName: "", deviceName: "") == nil)
    }

    // MARK: the sheet that asks

    @Test func whatAYesReplacesIsAlwaysSaid() {
        var ask = TeamSessionsScreen.Ask(id: 1, session: session(SdkSidecarTeamAgentAllowed))
        #expect(TeamSessionsWords.replaces(ask) == nil)
        ask.replaces = true
        #expect(TeamSessionsWords.replaces(ask) != nil)
        ask.replacesUntil = at
        #expect(TeamSessionsWords.replaces(ask) == sidecarText("agent_access_replaces_yours", TeamProjectsWords.date(at)))
    }

    @Test func onlyALevelWithTasksHasThePromise() {
        #expect(!TeamSessionsScreen.Ask(id: 1, levelId: SdkSidecarAgentLevelLook).isPrompt)
        #expect(TeamSessionsScreen.Ask(id: 1, levelId: SdkSidecarAgentLevelPrompt).isPrompt)
    }

    // MARK: using it

    private func use(_ stateId: String) -> TeamSessionsScreen.Use {
        TeamSessionsScreen.Use(id: 1, session: session(SdkSidecarTeamAgentAllowed), stateId: stateId)
    }

    @Test func aTaskCanBeWrittenOnlyWhileTheSessionIsReached() {
        #expect(use(SdkSidecarAgentUseWorks).takesTasks)
        #expect(use(SdkSidecarAgentUseWaits).takesTasks)
        #expect(!use(SdkSidecarAgentUseLoading).takesTasks)
        #expect(!use(SdkSidecarAgentUseAway).takesTasks)
        #expect(!use(SdkSidecarAgentUseEnded).takesTasks)
        #expect(!use("a newer state").takesTasks)
    }

    /// Whoever asked is told that it stopped, also for a reason that this build
    /// doesn't know.
    @Test func whyItDidNothingMoreIsAlwaysSaid() {
        #expect(TeamSessionsWords.held("") == nil)
        #expect(TeamSessionsWords.held(SdkSidecarAgentHeldLimit) == sidecarText("agent_access_held_limit"))
        #expect(TeamSessionsWords.held(SdkSidecarAgentHeldEnded) == sidecarText("agent_access_held_ended"))
        #expect(TeamSessionsWords.held(SdkSidecarAgentHeldModel) == sidecarText("agent_access_held_model"))
        #expect(TeamSessionsWords.held(SdkSidecarAgentHeldTool) == sidecarText("agent_access_held_tool"))
        #expect(TeamSessionsWords.held("a newer reason") == sidecarText("agent_access_held"))
    }

    @Test func anAnswerThatWasNotSentSaysSo() {
        let person = sidecarAddress("ben@example.com")
        #expect(TeamSessionsWords.answer(.init(stateId: SdkSidecarAgentAnswerWorking), personName: "ben@example.com") == nil)
        #expect(TeamSessionsWords.answer(.init(stateId: SdkSidecarAgentAnswerWaiting), personName: "ben@example.com")
            == sidecarText("agent_access_answer_waiting", person))
        #expect(TeamSessionsWords.answer(.init(stateId: SdkSidecarAgentAnswerNotSent), personName: "ben@example.com")
            == sidecarText("agent_access_answer_not_sent", person))
        #expect(TeamSessionsWords.answer(.init(stateId: SdkSidecarAgentAnswerNone), personName: "ben@example.com")
            == sidecarText("agent_access_answer_none"))
    }

    // MARK: the person's own

    @Test func givingUpIsAnotherQuestionThanEnding() {
        let ends = TeamSessionsScreen.End(id: 1, personName: "ana@example.com")
        let givesUp = TeamSessionsScreen.End(id: 2, isOwnAccess: true)
        #expect(TeamSessionsWords.question(ends).confirm == sidecarText("repo_access_end"))
        #expect(TeamSessionsWords.question(ends).title
            == sidecarText("agent_access_end_title", sidecarAddress("ana@example.com")))
        #expect(TeamSessionsWords.question(givesUp).title == sidecarText("agent_access_give_up_title"))
        #expect(TeamSessionsWords.question(givesUp).message == sidecarText("agent_access_give_up_line"))
    }

    @Test func whyItCannotBeShownIsSaidWhereThereIsAReason() {
        #expect(TeamSessionsWords.unshown(.init()) == nil)
        #expect(TeamSessionsWords.unshown(.init(showReasonId: SdkSidecarAgentShowClosed))
            == sidecarText("agent_access_rules_closed"))
    }

    @Test func whyAnAnswerCannotGoIsSaid() {
        #expect(TeamSessionsWords.blocked(.init(id: "a")) == nil)
        #expect(TeamSessionsWords.blocked(.init(id: "a", blockedId: SdkSidecarAgentBlockedLong))
            == sidecarText("agent_access_answer_long"))
        #expect(TeamSessionsWords.blocked(.init(id: "a", blockedId: SdkSidecarAgentBlockedEnded))
            == sidecarText("agent_access_answer_ended"))
    }

    // MARK: what came of it

    @Test func anActThatNobodyIsSureOfIsNeitherDoneNorFailed() {
        let unsure = sidecarText("repo_access_error_unsure")
        #expect(TeamSessionsWords.notice(.init(
            actId: SdkSidecarTeamAgentActAnswerSend, errorId: SdkSidecarTeamProjectErrorUnsure
        )) == unsure)
        // the page shows both, so nothing more is said
        #expect(TeamSessionsWords.notice(.init(actId: SdkSidecarTeamAgentActTask)) == nil)
        #expect(TeamSessionsWords.notice(.init(actId: SdkSidecarTeamAgentActStop)) == nil)
        #expect(TeamSessionsWords.notice(.init(
            actId: SdkSidecarTeamAgentActTask, errorId: SdkSidecarTeamProjectErrorUnsure
        )) == unsure)
        #expect(TeamSessionsWords.notice(.init(actId: SdkSidecarTeamAgentActAnswerKeep))
            == sidecarText("agent_access_answer_kept"))
    }

    @Test func theErrorsOfItsOwnHaveWordsAndTheRestAreTheRepositories() {
        #expect(TeamSessionsWords.error(SdkSidecarTeamAgentErrorRules, answeredOnName: "")
            == sidecarText("agent_access_rules_closed"))
        #expect(TeamSessionsWords.error(SdkSidecarTeamAgentErrorBusy, answeredOnName: "")
            == sidecarText("agent_access_error_busy"))
        #expect(TeamSessionsWords.error(SdkSidecarTeamAgentErrorLevel, answeredOnName: "")
            == sidecarText("agent_access_error_level"))
        #expect(TeamSessionsWords.error(SdkSidecarTeamProjectErrorClosed, answeredOnName: "")
            == sidecarText("repo_access_error_gone"))
        #expect(TeamSessionsWords.error(SdkSidecarTeamProjectErrorGone, answeredOnName: "")
            == sidecarText("repo_access_error_gone"))
    }

    // MARK: the request that the person answers

    @Test func aSessionThatIsNotHereIsWarnedOf() {
        var asked = ApprovalSession(personName: "ana@example.com", sessionName: "otter", levelId: SdkSidecarAgentLevelLook)
        #expect(ApprovalSessionWords.wants(asked) != nil)
        #expect(ApprovalSessionWords.facts(asked).first?.tone == nil)
        asked.sessionName = ""
        #expect(ApprovalSessionWords.wants(asked) == nil)
        #expect(ApprovalSessionWords.facts(asked).first?.value == sidecarText("agent_access_agent_unknown"))
        #expect(ApprovalSessionWords.facts(asked).first?.tone == .caution)
    }

    /// The device's name says nothing of who it is for.
    @Test func whoItIsForStaysWhereThePersonHasNoName() {
        let lines = [
            SdkSidecarApprovalFieldTarget, SdkSidecarApprovalFieldAccess, SdkSidecarApprovalFieldFor,
            SdkSidecarApprovalFieldUntil, "a newer line",
        ].map {
            ApprovalLine(
                id: $0, name: "", values: [], text: "x", isOutside: false, entryNumber: 0, before: "", isChange: false
            )
        }
        var asked = ApprovalSession(
            personName: "ana@example.com", deviceName: "Tablet", sessionName: "otter", levelId: SdkSidecarAgentLevelLook
        )
        #expect(ApprovalSessionWords.lines(asked, lines).map(\.id) == ["a newer line"])
        asked.personName = ""
        #expect(ApprovalSessionWords.lines(asked, lines).map(\.id) == [SdkSidecarApprovalFieldFor, "a newer line"])
    }

    /// An answer is sent or kept on the session's own device alone, also where
    /// that one has no name.
    @Test func anotherDeviceIsNamedOrCalledAnother() {
        var page = TeamSessionsScreen.Page(canManage: true)
        #expect(TeamSessionsWords.answeredOn(page) == nil)
        page.canManage = false
        #expect(TeamSessionsWords.answeredOn(page) == sidecarText("bot_run_request_elsewhere"))
        page.answeredOnName = "Tablet"
        #expect(TeamSessionsWords.answeredOn(page) == sidecarText("repo_access_error_elsewhere", sidecarName("Tablet")))
    }

    @Test func theLimitIsAFactOnlyWhereTasksMayBeGiven() {
        let limit = sidecarText("agent_access_limit")
        var asked = ApprovalSession(sessionName: "otter", levelId: SdkSidecarAgentLevelLook, limitText: "$5")
        #expect(!ApprovalSessionWords.facts(asked).contains { $0.label == limit })
        asked.levelId = SdkSidecarAgentLevelPrompt
        #expect(ApprovalSessionWords.facts(asked).contains { $0.label == limit && $0.value == "$5" })
    }

    @Test func whatAnApprovalEndsIsSaidAndAnythingElseIsAnotherRequest() {
        var asked = ApprovalSession(sessionName: "otter", levelId: SdkSidecarAgentLevelPrompt, limitText: "$5")
        #expect(ApprovalSessionWords.replaces(asked) == nil)
        let before = asked.asked
        asked.replaces = true
        asked.replacesUntil = at
        #expect(ApprovalSessionWords.replaces(asked)
            == sidecarText("agent_access_replaces_theirs", TeamProjectsWords.date(at)))
        #expect(asked.asked != before)
    }

    // MARK: the conversation

    @Test func aTeammatesWordsAreNamedAsTheirs() {
        #expect(BotRunWords.from(guest: "ana@example.com")
            == sidecarText("agent_access_from", sidecarAddress("ana@example.com")))
        #expect(BotRunWords.from(guest: "") == sidecarText("agent_access_from_teammate"))
    }

    // MARK: a session of another maker's harness

    private func way(_ id: String, _ boundId: String, taskCount: Int64 = 0) -> TeamSessionsScreen.Way {
        .init(id: id, boundId: boundId, taskCount: taskCount, taskMinutes: 20, harnessName: "Codex")
    }

    /// Each way says what it means, and the one with the person's own sign-in says
    /// what they agree to.
    @Test func aWaySaysWhatIsAgreedTo() {
        let program = TeamSessionsWords.note(way(SdkSidecarAgentWayProgram, SdkSidecarAgentBoundTime, taskCount: 5))
        #expect(program.contains(sidecarText("agent_access_way_program_terms", sidecarName("Codex"))))
        #expect(TeamSessionsWords.note(way(SdkSidecarAgentWayCopy, SdkSidecarAgentBoundSpend)) != program)
    }

    @Test func eachBoundHasItsWords() {
        let bounds = [SdkSidecarAgentBoundSpend, SdkSidecarAgentBoundProgram, SdkSidecarAgentBoundTime]
        #expect(Set(bounds.compactMap { TeamSessionsWords.bound(way("copy", $0, taskCount: 5)) }).count == bounds.count)
        #expect(TeamSessionsWords.bound(way("copy", "a newer bound")) == nil)
    }

    /// How many tasks are left is the owner's to see. A teammate reads how many
    /// there are.
    @Test func aTeammateReadsHowManyTasksThereAre() {
        #expect(TeamSessionsWords.tasks(nil) == nil)
        #expect(TeamSessionsWords.tasks(way(SdkSidecarAgentWayCopy, SdkSidecarAgentBoundSpend)) == nil)
        #expect(TeamSessionsWords.tasks(way(SdkSidecarAgentWayProgram, SdkSidecarAgentBoundTime, taskCount: 5)) != nil)
    }

    /// What bounds the tasks stands over Approve: a limit in dollars that isn't
    /// measured is never named there.
    @Test func anApprovalSaysWhatBoundsIt() {
        var asked = ApprovalSession(levelId: SdkSidecarAgentLevelPrompt, limitText: "$5")
        #expect(ApprovalSessionWords.bounds(asked) == [sidecarText("agent_access_limit_note_yours")])
        asked.way = way(SdkSidecarAgentWayCopy, SdkSidecarAgentBoundSpend)
        #expect(ApprovalSessionWords.bounds(asked).count == 2)
        asked.limitText = ""
        asked.way = way(SdkSidecarAgentWayProgram, SdkSidecarAgentBoundTime, taskCount: 5)
        let bounds = ApprovalSessionWords.bounds(asked)
        #expect(!bounds.contains(sidecarText("agent_access_limit_note_yours")))
        #expect(bounds.contains(sidecarText("agent_access_way_program_terms", sidecarName("Codex"))))
        #expect(!ApprovalSessionWords.facts(asked).contains { $0.label == sidecarText("agent_access_limit") })
        // another bound is another request
        var other = asked
        other.way = way(SdkSidecarAgentWayProgram, SdkSidecarAgentBoundTime, taskCount: 9)
        #expect(asked.asked != other.asked)
        #expect(ApprovalSessionWords.bounds(ApprovalSession(levelId: SdkSidecarAgentLevelLook)).isEmpty)
    }
}
