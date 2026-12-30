//
//  BotWorkCountsTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/** What a run without a plan says it did so far (DESIGN-UI "What a run did", T1, T8, T13, T14, D4). */
struct BotWorkCountsTests {
    private static let all = BotWorkCounts(
        hasFiles: true, filesRead: 12, filesWritten: 3, filesOpen: 1, toolCalls: 41, approvalsWaiting: 1,
        approvalsGiven: 2, approvalsRefused: 4
    )

    private func parts(_ counts: BotWorkCounts, isPage: Bool = false, isNarrow: Bool = false) -> [String] {
        counts.parts(isPage: isPage, isNarrow: isNarrow).map { "\($0.part) \($0.count)" }
    }

    private func changed(_ change: (inout BotWorkCounts) -> Void) -> BotWorkCounts {
        var counts = Self.all
        change(&counts)
        return counts
    }

    // MARK: which parts, in which order

    @Test func theFirstCountOfFilesSaysThatItCountsFiles() {
        #expect(parts(Self.all) == ["filesRead 12", "written 3", "open 1", "toolCalls 41", "approvalsWaiting 1"])
        #expect(parts(changed { $0.filesRead = 0 }) == ["filesWritten 3", "open 1", "toolCalls 41", "approvalsWaiting 1"])
        #expect(parts(BotWorkCounts(hasFiles: true, filesOpen: 2)) == ["filesOpen 2"])
        #expect(parts(BotWorkCounts(hasFiles: true, filesRead: 1, filesWritten: 1, filesOpen: 1))
            == ["filesRead 1", "written 1", "open 1"])
    }

    @Test func aZeroIsLeftOut() {
        #expect(parts(BotWorkCounts()).isEmpty)
        #expect(parts(BotWorkCounts(hasFiles: true)).isEmpty)
        #expect(parts(BotWorkCounts(hasFiles: true, toolCalls: 1)) == ["toolCalls 1"])
    }

    @Test func filesThatNobodyCouldCountAreLeftOut() {
        #expect(parts(changed { $0.hasFiles = false }) == ["toolCalls 41", "approvalsWaiting 1"])
    }

    @Test func theRunsOwnPageAddsTheApprovalsGivenAndRefused() {
        #expect(parts(Self.all, isPage: true).suffix(3) == ["approvalsWaiting 1", "approvalsGiven 2", "approvalsRefused 4"])
        #expect(parts(BotWorkCounts(approvalsRefused: 1)).isEmpty)
    }

    @Test func aNarrowLineBeginsWithWhatWaitsAndWhatWasWritten() {
        #expect(parts(Self.all, isNarrow: true) == ["approvalsWaiting 1", "filesWritten 3", "filesRead 12", "open 1", "toolCalls 41"])
    }

    // MARK: its words

    private func status(_ change: (SdkSidecarWorkStatus) -> Void = { _ in }) -> BotWorkStatus {
        let counts = SdkSidecarWorkCounts()
        counts.hasFiles = true
        counts.filesRead = 12
        counts.filesWritten = 3
        counts.toolCalls = 41
        counts.approvalsWaiting = 1
        counts.approvalsGiven = 2
        let status = SdkSidecarWorkStatus()
        status.state = SdkSidecarWorkRun
        status.kind = SdkSidecarWorkKindNoGoal
        status.activity = SdkSidecarWorkActivityWorking
        status.counts = counts
        change(status)
        return BotWorkStatus(status)
    }

    private let read = sidecarText("run_counts_files_read", 12)
    private let written = sidecarText("run_counts_written", 3)
    private let calls = sidecarText("run_counts_tool_calls", 41)
    private let waiting = sidecarText("run_counts_approvals_waiting", 1)

    @Test func theLineSaysWhatTheRunDidThenItsAgents() {
        #expect(BotWorkWords.progress(status()) == KitRules.facts([read, written, calls, waiting]))
        let agents = status {
            $0.hasAgentsRunning = true
            $0.agentsRunning = 2
        }
        #expect(BotWorkWords.progress(agents)
            == KitRules.facts([read, written, calls, waiting, sidecarText("program_status_agents_running", 2)]))
        #expect(BotWorkWords.progress(status(), isPage: true)
            == KitRules.facts([read, written, calls, waiting, sidecarText("run_counts_approvals_given", 2)]))
    }

    @Test func onceItIsOverItsOutcomeComesFirst() {
        let done = status {
            $0.outcome = SdkSidecarWorkOutcomeDone
            // none runs any more, whatever was said last
            $0.hasAgentsRunning = true
            $0.agentsRunning = 1
        }
        let words = [sidecarText("program_status_completed"), read, written, calls, waiting]
        #expect(BotWorkWords.progress(done) == KitRules.facts(words))
        #expect(BotWorkWords.noPlanLine(done, hasState: true).whole == words)
    }

    @Test func aRunThatNobodyCountedSaysNothingInTheirPlace() {
        #expect(BotWorkWords.progress(status { $0.counts = nil }).isEmpty)
        #expect(BotWorkWords.progress(status { $0.counts = SdkSidecarWorkCounts() }).isEmpty)
    }

    @Test func theLineOverTheRunIsCutBetweenItsFacts() {
        let line = BotWorkWords.noPlanLine(status(), hasState: true)
        let working = sidecarText("program_status_working")
        #expect(line.whole == [working, read, written, calls, waiting])
        #expect(line.narrow == [working, waiting, sidecarText("run_counts_files_written", 3), read, calls])
        #expect(line.lines.map(\.count) == [5, 5, 4, 3, 2, 1])
        #expect(line.lines.last == [working])
    }

    @Test func theLineOverTheRunShowsWhereItSaysSomething() {
        #expect(status().isShownOverRun)
        #expect(status { $0.counts = nil }.isShownOverRun)
        #expect(status { $0.activity = SdkSidecarWorkActivityIdle }.isShownOverRun)
        #expect(!status {
            $0.activity = SdkSidecarWorkActivityIdle
            $0.counts = nil
        }.isShownOverRun)
        #expect(!status { $0.state = SdkSidecarWorkNoRuns }.isShownOverRun)
        // one with a plan always does
        #expect(status {
            $0.kind = SdkSidecarWorkKindSteps
            $0.activity = SdkSidecarWorkActivityIdle
            $0.counts = nil
        }.isShownOverRun)
    }
}
