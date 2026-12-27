//
//  BridgeProviderKeysTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The switch that lets an enclave's agents use the person's provider keys (BR2).
struct BridgeProviderKeysTests {

    @Test func theQuestionSaysWhoElseCouldReadTheKeys() {
        let asked = BridgeScreen.ProviderKeys(isOn: false, canChange: true, stepId: SdkSidecarBridgeStepConfirm)
        #expect(BridgeProviderKeysWords.question(asked) == sidecarText("bridge_enclave_keys_body"))
        var warned = asked
        warned.warningId = SdkSidecarBridgeProviderKeysCathedral
        #expect(BridgeProviderKeysWords.question(warned)
            == sidecarText("bridge_enclave_keys_body") + "\n\n" + sidecarText("bridge_enclave_keys_cathedral"))
    }

    @Test func aFailureStandsInTheNotesPlace() {
        var keys = BridgeScreen.ProviderKeys(isOn: false, canChange: true)
        #expect(BridgeProviderKeysWords.line(keys) == sidecarText("bridge_enclave_keys_note"))
        keys.stepId = SdkSidecarBridgeStepFailed
        #expect(BridgeProviderKeysWords.line(keys) == sidecarText("something_went_wrong"))
    }

    @Test func eachAnswerIsOneCallForTheEnclaveAsShown() {
        let calls = KeysCalls()
        let change = BridgeProviderKeysChange(calls: calls)
        let enclave = BridgeScreen.Enclave(
            id: "enclave", version: 7, stateId: SdkSidecarBridgeEnclaveRunning, machine: "", sellerName: "", tierId: "",
            isTierOff: false, holderId: "", hourNanoUsd: 0, canStop: true, stopStepId: ""
        )
        change.set(true, for: enclave)
        change.cancel(enclave)
        change.confirm(enclave)
        #expect(calls.made == ["set enclave 7 true", "cancel enclave", "confirm enclave"])
    }
}

private final class KeysCalls: BridgeProviderKeysChanging {
    var made: [String] = []

    func setEnclaveProviderKeys(_ id: String?, version: Int64, on: Bool) { made.append("set \(id ?? "") \(version) \(on)") }
    func confirmEnclaveProviderKeys(_ id: String?) { made.append("confirm \(id ?? "")") }
    func cancelEnclaveProviderKeys(_ id: String?) { made.append("cancel \(id ?? "")") }
}
