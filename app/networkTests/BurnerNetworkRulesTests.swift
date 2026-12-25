//
//  BurnerNetworkRulesTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/// What Burner's home says in a network that is older than mail's rules (owner
/// decision 1241).
struct BurnerNetworkRulesTests {

    @Test func eachStateHasItsOwnSentence() {
        let ids = [
            SdkSidecarMailRulesTurnOn, SdkSidecarMailRulesAskAdmin, SdkSidecarMailRulesWait, SdkSidecarMailRulesPolicy,
        ]
        let lines = ids.map { BurnerHomeWords.rules(.init(stateId: $0)) }
        #expect(Set(lines).count == ids.count)
        #expect(!lines.contains(sidecarText("burner_unavailable")))
        // one that this app doesn't know promises nothing
        #expect(BurnerHomeWords.rules(.init(stateId: "new_state")) == sidecarText("burner_unavailable"))
    }

    @Test func aTurnOnThatFailedSaysWhy() {
        #expect(BurnerHomeWords.rulesError(SdkSidecarMailRulesErrorNone) == nil)
        #expect(BurnerHomeWords.rulesError(SdkSidecarMailRulesErrorOffline) == sidecarText("compute_pay_offline"))
        #expect(BurnerHomeWords.rulesError(SdkSidecarMailRulesErrorFailed) == sidecarText("burner_rules_failed"))
        #expect(BurnerHomeWords.rulesError("new_error") == sidecarText("burner_rules_failed"))
    }
}
