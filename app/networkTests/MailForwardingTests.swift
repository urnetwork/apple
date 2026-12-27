//
//  MailForwardingTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Where mail goes on to outside the network, and what stands in an answer's
/// place (DESIGN-UI B12, B18).
struct MailForwardingTests {

    private func screen(_ stateId: String, pausedReasonId: String = "") -> ForwardingScreen {
        var screen = ForwardingScreen()
        screen.stateId = stateId
        screen.to = "me@example.com"
        screen.pausedReasonId = pausedReasonId
        return screen
    }

    @Test func itsRowSaysHowItStands() {
        #expect(ForwardingWords.row(SdkSidecarMailForwardingPaused) == sidecarText("burner_paused"))
        #expect(ForwardingWords.row(SdkSidecarMailForwardingOn) != ForwardingWords.row(SdkSidecarMailForwardingOff))
        // not read is not off
        #expect(ForwardingWords.row("") == nil)
    }

    /// A pause never reads as if mail still went on.
    @Test func aPauseSaysWhy() {
        let address = burnerAddress("me@example.com")
        #expect(ForwardingWords.state(screen(SdkSidecarMailForwardingOff)) == nil)
        #expect(ForwardingWords.state(screen(SdkSidecarMailForwardingOn))
            == sidecarText("burner_forwarding_to", address))
        #expect(ForwardingWords.state(
            screen(SdkSidecarMailForwardingPaused, pausedReasonId: SdkSidecarMailForwardingRefused)
        ) == sidecarText("burner_forwarding_paused_refused", address))
        #expect(ForwardingWords.state(
            screen(SdkSidecarMailForwardingPaused, pausedReasonId: SdkSidecarMailForwardingStopped)
        ) == sidecarText("burner_forwarding_paused_stopped", address))
    }

    @Test func eachRefusalHasItsWords() {
        let said = [
            SdkSidecarMailErrorForwardAddress, SdkSidecarMailErrorForwardCode, SdkSidecarMailErrorForwardNoCode,
            SdkSidecarMailErrorForwardSource, SdkSidecarMailErrorForwardNotSent, "newer",
        ].map { errorId -> String? in
            var task = BurnerTask()
            task.state = SdkSidecarMailTaskRefused
            task.errorId = errorId
            return ForwardingWords.task(task)
        }
        #expect(!said.contains(nil))
        #expect(Set(said).count == said.count)
        #expect(ForwardingWords.task(BurnerTask()) == nil)
    }

    @Test func neitherTheAddressNorTheMailIsPrinted() {
        let source = ForwardingScreen.Source(id: "a", version: 1, name: "Name", address: "me@example.org", isOn: true)
        #expect(!"\(screen(SdkSidecarMailForwardingOn))".contains("example"))
        #expect(!"\(source)".contains("example"))
    }

    @Test func aCategoryThatTakesNoMailSaysWhyThereIsNoAnswer() {
        #expect(MailWords.cannotReply(SdkSidecarMailReplyOpen) == nil)
        #expect(MailWords.cannotReply(SdkSidecarMailReplyNoAddress) == sidecarText("burner_no_reply"))
        #expect(MailWords.cannotReply(SdkSidecarMailReplyCategoryPaused)
            == sidecarText("burner_reply_category_paused"))
        #expect(MailWords.cannotReply(SdkSidecarMailReplyCategoryEnded)
            == sidecarText("burner_reply_category_ended"))
    }
}
