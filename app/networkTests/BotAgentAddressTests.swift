//
//  BotAgentAddressTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The email address of an agent, on its page (DESIGN-UI T8).
struct BotAgentAddressTests {

    private func screen(_ stateId: String, _ body: KitBody = .content) -> BotAgentAddressScreen {
        var screen = BotAgentAddressScreen()
        screen.stateId = stateId
        screen.address = "limiter-fix@example.com"
        screen.shown = KitShown(body: body)
        return screen
    }

    /// A network without mail has no such part, and one that isn't known to
    /// have mail isn't said to have any.
    @Test func itStandsWhereThereIsMail() {
        #expect(!BotAgentAddressWords.isDrawn(BotAgentAddressScreen(), isEnded: false))
        #expect(!BotAgentAddressWords.isDrawn(screen(SdkSidecarAgentMailAddressNoMail), isEnded: false))
        #expect(!BotAgentAddressWords.isDrawn(screen("", .failed), isEnded: false))
        // a person who left the network has no address in it
        #expect(!BotAgentAddressWords.isDrawn(screen(SdkSidecarAgentMailAddressOwn, .notAllowed), isEnded: false))
        for stateId in [
            SdkSidecarAgentMailAddressNone, SdkSidecarAgentMailAddressOwn, SdkSidecarAgentMailAddressTaken,
            SdkSidecarAgentMailAddressRefused,
        ] {
            #expect(BotAgentAddressWords.isDrawn(screen(stateId), isEnded: false))
        }
    }

    /// The address of an agent that has ended can be deleted, and none is made
    /// for it.
    @Test func anEndedAgentOnlyKeepsWhatItHas() {
        #expect(BotAgentAddressWords.isDrawn(screen(SdkSidecarAgentMailAddressOwn), isEnded: true))
        for stateId in [
            SdkSidecarAgentMailAddressNone, SdkSidecarAgentMailAddressTaken, SdkSidecarAgentMailAddressRefused,
        ] {
            #expect(!BotAgentAddressWords.isDrawn(screen(stateId), isEnded: true))
        }
    }

    @Test func oneWithoutAnAddressSaysWhy() {
        let address = burnerAddress("limiter-fix@example.com")
        #expect(BotAgentAddressWords.none(screen(SdkSidecarAgentMailAddressOwn)) == nil)
        #expect(BotAgentAddressWords.none(screen(SdkSidecarAgentMailAddressNone))
            == sidecarText("burner_agent_address_none"))
        #expect(BotAgentAddressWords.none(screen(SdkSidecarAgentMailAddressTaken))
            == sidecarText("burner_agent_address_taken", address))
        #expect(BotAgentAddressWords.none(screen(SdkSidecarAgentMailAddressRefused))
            == sidecarText("burner_agent_address_refused"))
    }

    /// Only the button that was pressed is busy.
    @Test func theActThatRunsIsTheOneAsked() {
        var screen = screen(SdkSidecarAgentMailAddressNone)
        screen.task.state = SdkSidecarMailTaskRunning
        screen.taskKind = SdkSidecarAgentMailAddressTaskCreate
        #expect(screen.isRunning(SdkSidecarAgentMailAddressTaskCreate))
        #expect(!screen.isRunning(SdkSidecarAgentMailAddressTaskDelete))
    }

    /// An answer that never came is not said to have failed.
    @Test func whatBecameOfItIsSaid() {
        let said = [SdkSidecarMailTaskWaiting, SdkSidecarMailTaskRefused, SdkSidecarMailTaskUnknown].map { state -> String? in
            var task = BurnerTask()
            task.state = state
            return BotAgentAddressWords.task(task)
        }
        #expect(!said.contains(nil))
        #expect(Set(said).count == said.count)
        #expect(BotAgentAddressWords.task(BurnerTask()) == nil)
    }

    @Test func theAddressIsNotPrinted() {
        #expect(!"\(screen(SdkSidecarAgentMailAddressOwn))".contains("example"))
    }
}
