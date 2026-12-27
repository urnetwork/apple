//
//  BotRunRefusalTests.swift
//  networkTests
//
//  Why a run of a program didn't start (DESIGN-UI T14): each reason has a
//  sentence, and each way its button or its field.
//

import Foundation
import Testing
@testable import URnetwork

struct BotRunRefusalTests {
    private func refusal(_ reasonId: String, way: String = "") -> BotProgramScreen.Refusal {
        .init(
            reasonId: reasonId, agent: "Scout", input: "Start day", model: "big-model", place: "Den", wayId: way,
            disclosureId: "7"
        )
    }

    @Test func everyReasonHasASentence() {
        let ids = [
            "input", "nothing", "profile", "profile_here", "model", "disclosure", "tools", "budget", "import", "due",
            "place", "place_of_skill", "tier", "changed", "unsure", "failed",
        ]
        let words = ids.map { BotRunRefusalWords.text(refusal($0)) }
        #expect(Set(words).count == ids.count)
        #expect(words.allSatisfy { !$0.contains("%") && !$0.contains("programs_run") })
        #expect(words[0].contains("Start day"))
        #expect(words[4].contains("Scout") && words[4].contains("big-model"))
        #expect(words[10].contains("Den") && words[11].contains("Den") && words[12].contains("Den"))
        // a reason of a newer sdk
        #expect(BotRunRefusalWords.text(refusal("new")) == sidecarText("programs_run_refused_failed"))
    }

    /// A field is marked in the form, and everything else opens: never both.
    @Test func aWayIsAButtonOrAField() {
        for id in ["model", "models", "budget", "enclave", "import"] {
            #expect(BotRunRefusalWords.Way(id)?.label.isEmpty == false)
            #expect(BotRunRefusalWords.field(refusal("failed", way: id)) == nil)
        }
        for id in ["inputs", "due", "place"] {
            #expect(BotRunRefusalWords.Way(id) == nil)
            #expect(BotRunRefusalWords.field(refusal("failed", way: id)) != nil)
        }
        #expect(BotRunRefusalWords.field(refusal("input", way: "inputs")) == BotRunRefusalWords.inputId("Start day"))
        for id in ["", BotRunRefusalWords.disclosureWayId, "new"] {
            #expect(BotRunRefusalWords.Way(id) == nil && BotRunRefusalWords.field(refusal("failed", way: id)) == nil)
        }
    }
}
