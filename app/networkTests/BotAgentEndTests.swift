//
//  BotAgentEndTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The end of an agent, and one that was stopped (DESIGN-UI T5, T8).
struct BotAgentEndTests {

    private func agent(
        _ stateId: String, isRetired: Bool = false, isStopped: Bool = false
    ) -> BotFeedScreen.Agent {
        .init(
            id: "limiter-fix", version: 1, hostName: "Office Mac", stateId: stateId, task: "", isRetired: isRetired,
            isStopped: isStopped
        )
    }

    private func facts(_ stateId: String, isStopped: Bool) -> BotAgentScreen.Facts {
        .init(
            hostName: "", harness: "", model: "", strength: "", openAgentId: "", stateId: stateId, activity: "", task: "",
            parentName: "", isRetired: false, isStopped: isStopped, isTrusted: true, startedAt: nil
        )
    }

    @Test func anIdleAgentThatWasStoppedSaysSo() {
        let idle = agent(SdkSidecarAgentStateIdle)
        let stopped = agent(SdkSidecarAgentStateIdle, isStopped: true)
        #expect(BotAgentWords.state(of: idle) == sidecarText("bot_agent_status_idle"))
        #expect(BotAgentWords.state(of: stopped) == sidecarText("bot_run_stopped"))
        #expect(BotAgentWords.dot(of: stopped) == BotAgentWords.dot(of: idle))
        #expect(BotAgentWords.facts(facts(SdkSidecarAgentStateIdle, isStopped: false)).first?.value
            == sidecarText("bot_agent_status_idle"))
        #expect(BotAgentWords.facts(facts(SdkSidecarAgentStateIdle, isStopped: true)).first?.value
            == sidecarText("bot_run_stopped"))
    }

    @Test func whatItsRunDidStandsBesideItsState() {
        var working = facts(SdkSidecarAgentStateWorking, isStopped: false)
        working.counts = BotWorkCounts(hasFiles: true, filesRead: 12, toolCalls: 41, approvalsGiven: 2)
        #expect(BotAgentWords.facts(working).first?.value == KitRules.facts([
            sidecarText("bot_agent_status_working"), sidecarText("run_counts_files_read", 12),
            sidecarText("run_counts_tool_calls", 41),
        ]))
    }

    @Test func oneThatHasEndedIsNotStopped() {
        let ended = agent(SdkSidecarAgentStateIdle, isRetired: true, isStopped: true)
        #expect(BotAgentWords.state(of: ended) == sidecarText("bot_agent_retired"))
    }

    @Test func onlyADoneEndSaysThatItHasEnded() {
        #expect(BotAgentWords.ended(SdkSidecarAgentEndNone, name: "a") == nil)
        #expect(BotAgentWords.ended(SdkSidecarAgentEndDone, name: "a") == sidecarText("bot_agent_end_done", sidecarName("a")))
        #expect(BotAgentWords.ended(SdkSidecarAgentEndNotHere, name: "a")
            == sidecarText("bot_agent_end_not_here", sidecarName("a")))
        #expect(BotAgentWords.ended(SdkSidecarAgentEndFailed, name: "a")
            == sidecarText("bot_agent_end_failed", sidecarName("a")))
        // a lost answer, and an outcome that a later sdk has
        for outcome in [SdkSidecarAgentEndUnsure, "later"] {
            #expect(BotAgentWords.ended(outcome, name: "a") == sidecarText("bot_agent_end_unsure", sidecarName("a")))
            #expect(!BotAgentScreen.End(outcomeId: outcome).isDone)
        }
        #expect(BotAgentScreen.End(outcomeId: SdkSidecarAgentEndDone).isDone)
    }

    @Test func anOlderSdkOffersNoEnd() {
        #expect(!BotAgentScreen().end.isOffered)
        #expect(!agent(SdkSidecarAgentStateIdle).isStopped)
    }
}
