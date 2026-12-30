//
//  ComposeWordsTests.swift
//  URnetworkTests
//
//  What a message uploads, said before it is sent and while it is (M15).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct ComposeWordsTests {
    private func size() -> MailSize {
        let size = SdkSidecarMailSize()
        size.tenths = 120
        size.unit = SdkSidecarMailSizeMegabyte
        return MailSize(size)
    }

    @Test func aDomainThatTakesNoPiecesSaysHowMuchIsUploaded() {
        let said = ComposeWords.line(.init(
            id: 0, domain: "example.com", kind: SdkSidecarMailSendLineUpload, size: size(), cap: nil,
            delayHourCount: 0, delayMinuteCount: 0
        ))
        // never a time, which it has none of
        #expect(
            said.words == sidecarText("burner_check_upload", burnerAddress("example.com"), ComposeWords.size(size()))
        )
        #expect(said.tone == .neutral)
    }

    @Test func aMessageThatIsBeingSentSaysItsUploadOnlyWhereItIsKnown() {
        func outcome(_ size: MailSize?) -> String {
            ComposeWords.outcome(.init(
                domain: "example.com", recipients: [], outcome: SdkSidecarMailOutcomeQueuedHere, size: size, cap: nil,
                retryAt: nil, replyCode: 0, isReadable: false
            )).words
        }
        #expect(outcome(size()) == sidecarText("burner_outcome_queued_here_size", ComposeWords.size(size())))
        #expect(outcome(nil) == sidecarText("burner_outcome_queued_here"))
    }

    @Test func aMessageThatWasSentBeforeSaysWhen() {
        #expect(ComposeWords.sentBefore(nil) == nil)
        let at = Date(timeIntervalSince1970: 1_000_000)
        #expect(ComposeWords.sentBefore(at)
            == sidecarText("mail_sent_before", at.formatted(date: .abbreviated, time: .shortened)))
    }
}
