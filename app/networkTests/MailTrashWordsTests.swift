//
//  MailTrashWordsTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/// What Trash says of messages that stay past their 30 days: the table of every
/// app (MailTrashWordsTest.kt in the android repository).
struct MailTrashWordsTests {

    private func words(_ state: String, isElsewhere: Bool = false, _ deviceName: String = "") -> String? {
        MailTrash(state: state, isElsewhere: isElsewhere, deviceName: deviceName).words
    }

    @Test func aClockAndAConnectionAreADevicesOwn() {
        #expect(words(SdkSidecarMailTrashClock) == sidecarText("burner_trash_clock"))
        #expect(words(SdkSidecarMailTrashClock, isElsewhere: true) == sidecarText("burner_trash_clock_other"))
        #expect(words(SdkSidecarMailTrashClock, isElsewhere: true, "Desk")?.contains("Desk") == true)
        #expect(words(SdkSidecarMailTrashOffline) == sidecarText("burner_trash_offline"))
        #expect(words(SdkSidecarMailTrashOffline, isElsewhere: true) == sidecarText("burner_trash_offline_other"))
        #expect(words(SdkSidecarMailTrashOffline, isElsewhere: true, "Desk")?.contains("Desk") == true)
    }

    @Test func aStateThisAppDoesNotKnowReadsAsFailed() {
        #expect(words("new_state") == sidecarText("burner_trash_failed"))
        #expect(words(SdkSidecarMailTrashFailed) == sidecarText("burner_trash_failed"))
    }

    @Test func anEmptiedTrashNamesOnlyWhatIsLeft() {
        #expect(words(SdkSidecarMailTrashEmptied) == nil)
        #expect(MailTrash().unerasedWords == nil)
        #expect(MailTrash(unerasedCount: 3).unerasedWords?.contains("3") == true)
    }
}
