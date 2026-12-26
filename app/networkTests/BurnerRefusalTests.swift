//
//  BurnerRefusalTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

struct BurnerRefusalTests {
    private func task(_ errorId: String, state: String = SdkSidecarMailTaskRefused) -> BurnerTask {
        var task = BurnerTask()
        task.state = state
        task.errorId = errorId
        return task
    }

    private func said(_ task: BurnerTask) -> String? {
        task.words(unknown: "unknown", refused: burnerRefusal)
    }

    /// A change that was refused isn't mail that can't be reached.
    @Test func aRefusedChangeSaysThatItDidNotGoThrough() {
        let refused = sidecarText("storage_act_refused"), away = sidecarText("burner_unavailable")
        #expect(refused != away)
        #expect(said(task("MAIL_REFUSED")) == refused)
        #expect(said(task("MAIL_UNAVAILABLE")) == away)
        #expect(said(task("")) == away)
    }

    /// Only where the task was refused: an answer that never came may have
    /// been a yes.
    @Test func anAnswerThatNeverCameIsNotARefusal() {
        #expect(said(task("MAIL_REFUSED", state: SdkSidecarMailTaskUnknown)) == "unknown")
        #expect(said(task("MAIL_REFUSED", state: SdkSidecarMailTaskNone)) == nil)
    }

    @Test func theOtherPagesSayTheSame() {
        let refused = sidecarText("storage_act_refused")
        #expect(CategoryWords.loginRefusal("MAIL_REFUSED") == refused)
        #expect(CategoryWords.loginRefusal(SdkSidecarMailErrorNotConsented) != refused)
        #expect(SenderWords.task(task("MAIL_REFUSED")) == refused)
        #expect(SenderWords.task(task("MAIL_UNAVAILABLE")) == sidecarText("burner_unavailable"))
    }
}
