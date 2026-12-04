//
//  CantReachPromptStateTests.swift
//  networkTests
//

import Testing
@testable import URnetwork

/// When the "Can't reach URnetwork" prompt ends.
struct CantReachPromptStateTests {

    /// The prompt that the window's diagnosis raised.
    private func raisedByDiagnosis() -> CantReachPromptState {
        var prompt = CantReachPromptState()
        prompt.noteDiagnosis(turnedUnreachable: true, unreachable: true)
        return prompt
    }

    @Test func aDiagnosisPromptGoesOnceTheDiagnosisTurnsAway() {
        var prompt = raisedByDiagnosis()
        #expect(prompt.visible)
        // still so
        prompt.noteDiagnosis(turnedUnreachable: false, unreachable: true)
        #expect(prompt.visible)
        prompt.noteDiagnosis(turnedUnreachable: false, unreachable: false)
        #expect(!prompt.visible)
        // the next turn raises it again
        prompt.noteDiagnosis(turnedUnreachable: true, unreachable: true)
        #expect(prompt.visible)
    }

    @Test func aFailedCallsPromptOutlastsTheDiagnosis() {
        // before the diagnosis turned
        var failed = CantReachPromptState()
        failed.callFailed()
        failed.noteDiagnosis(turnedUnreachable: true, unreachable: true)
        failed.noteDiagnosis(turnedUnreachable: false, unreachable: false)
        #expect(failed.visible)

        // and after it
        var both = raisedByDiagnosis()
        both.callFailed()
        both.noteDiagnosis(turnedUnreachable: false, unreachable: false)
        #expect(both.visible)
    }

    @Test func aConnectionThatTurnsConnectedEndsAnyPrompt() {
        var prompt = CantReachPromptState()
        prompt.callFailed()
        prompt.noteConnection(connected: false, unreachable: false)
        #expect(prompt.visible)
        prompt.noteConnection(connected: true, unreachable: true)
        #expect(prompt.visible)
        prompt.noteConnection(connected: true, unreachable: false)
        #expect(!prompt.visible)
    }

    // the call failed while connected: only the next connection tells more
    @Test func aConnectionThatWasAlreadyThereEndsNone() {
        var prompt = CantReachPromptState()
        prompt.noteConnection(connected: true, unreachable: false)
        prompt.callFailed()
        prompt.noteConnection(connected: true, unreachable: false)
        #expect(prompt.visible)
        prompt.noteConnection(connected: false, unreachable: false)
        #expect(prompt.visible)
        prompt.noteConnection(connected: true, unreachable: false)
        #expect(!prompt.visible)
    }

    @Test func aClosedPromptStaysClosed() {
        var prompt = raisedByDiagnosis()
        prompt.dismiss()
        prompt.noteDiagnosis(turnedUnreachable: false, unreachable: true)
        #expect(!prompt.visible)
        // and its diagnosis does not take down a failed call's after it
        prompt.callFailed()
        prompt.noteDiagnosis(turnedUnreachable: false, unreachable: false)
        #expect(prompt.visible)
    }
}
