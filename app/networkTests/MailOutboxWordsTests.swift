//
//  MailOutboxWordsTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/// What a message in the Outbox says of itself, as every app says it.
struct MailOutboxWordsTests {

    private func outcome(_ outcome: String, size: MailSize? = nil) -> (words: String, tone: KitTone) {
        ComposeWords.outcome(.init(
            domain: "example.com", recipients: [], outcome: outcome, size: size, cap: nil, retryAt: nil, replyCode: 0, isReadable: false
        ))
    }

    @Test func mailThatMayHaveArrivedIsNeverSaidToHaveFailed() {
        let said = outcome(SdkSidecarMailOutcomeUnconfirmed)
        #expect(said.words == sidecarText("burner_outcome_unconfirmed", burnerAddress("example.com")))
        #expect(said.tone == .caution)
        #expect(OutboxWords.state(SdkSidecarMailOutboxUnconfirmed) == sidecarText("burner_state_unconfirmed"))
        #expect(OutboxWords.tone(SdkSidecarMailOutboxUnconfirmed) == .caution)
    }

    @Test func mailThatWaitsSaysWhatSendsIt() {
        #expect(outcome(SdkSidecarMailOutcomeQueuedNeedsComputer).words == sidecarText("burner_outcome_queued_needs_computer"))
        #expect(outcome(SdkSidecarMailOutcomeQueuedUnknown).words == sidecarText("burner_outcome_queued_unknown"))
        #expect(outcome(SdkSidecarMailOutcomeQueuedHere).words == sidecarText("burner_outcome_queued_here"))
    }

    @Test func mailThatWasTakenBackIsCanceled() {
        #expect(outcome(SdkSidecarMailOutcomeCancelled).words == sidecarText("burner_outcome_cancelled"))
        #expect(OutboxWords.state(SdkSidecarMailOutboxCancelled) == sidecarText("burner_state_cancelled"))
        #expect(OutboxWords.tone(SdkSidecarMailOutboxCancelled) == .neutral)
    }

    @Test func aComputerThatHadItFirstIsSaid() {
        #expect(ComposeWords.cancelRefusal("MAIL_NOT_WAITING") == sidecarText("burner_cancel_send_late"))
        #expect(ComposeWords.cancelRefusal("offline") == sidecarText("burner_group_write_unknown"))
    }
}
