//
//  BridgeProviderKeys.swift
//  URnetwork
//
//  Whether the agents of an enclave may use the person's own provider keys (BR2):
//  a switch, off at first, that asks before it goes on. The sdk does all of it.
//

import SwiftUI
import URnetworkSdk

extension BridgeScreen {
    struct ProviderKeys {
        let isOn: Bool
        let canChange: Bool
        /// an SdkSidecarBridgeStep*, "" for none
        var stepId = ""
        /// who else could read the keys, said with the question
        var warningId = ""
    }
}

/// Changing it, for the sdk's controller to do.
protocol BridgeProviderKeysChanging: AnyObject {
    func setEnclaveProviderKeys(_ id: String?, version: Int64, on: Bool)
    func confirmEnclaveProviderKeys(_ id: String?)
    func cancelEnclaveProviderKeys(_ id: String?)
}

extension SdkSidecarBridgeViewController: BridgeProviderKeysChanging {}

/// What the page asks of it, for the enclave as it is shown.
struct BridgeProviderKeysChange {
    let calls: BridgeProviderKeysChanging

    /// On asks first. Off is done at once.
    func set(_ isOn: Bool, for enclave: BridgeScreen.Enclave) {
        calls.setEnclaveProviderKeys(enclave.id, version: enclave.version, on: isOn)
    }
    func confirm(_ enclave: BridgeScreen.Enclave) { calls.confirmEnclaveProviderKeys(enclave.id) }
    func cancel(_ enclave: BridgeScreen.Enclave) { calls.cancelEnclaveProviderKeys(enclave.id) }
}

enum BridgeProviderKeysWords {
    static func line(_ keys: BridgeScreen.ProviderKeys) -> String {
        keys.stepId == SdkSidecarBridgeStepFailed
            ? sidecarText("something_went_wrong") : sidecarText("bridge_enclave_keys_note")
    }

    /// Whoever could read the keys besides comes last, on a line of its own.
    static func question(_ keys: BridgeScreen.ProviderKeys) -> String {
        [
            sidecarText("bridge_enclave_keys_body"),
            keys.warningId == SdkSidecarBridgeProviderKeysCathedral
                ? sidecarText("bridge_enclave_keys_cathedral") : nil,
        ].compactMap { $0 }.joined(separator: "\n\n")
    }
}

/// The row in the enclave's section.
struct BridgeProviderKeysRow: View {
    let keys: BridgeScreen.ProviderKeys
    /// nil where nothing can be done
    let change: BridgeProviderKeysChange?
    let enclave: BridgeScreen.Enclave

    var body: some View {
        KitRow(
            title: sidecarText("provider_keys_title"),
            supporting: BridgeProviderKeysWords.line(keys),
            end: keys.stepId == SdkSidecarBridgeStepWorking
                ? .busy : .toggle(isOn: keys.isOn) { change?.set($0, for: enclave) },
            isEnabled: change != nil && keys.canChange,
            isWhole: true
        )
        .kitOnChange(of: keys.stepId) { stepId in
            if stepId == SdkSidecarBridgeStepFailed {
                KitAnnouncement.say(BridgeProviderKeysWords.line(keys))
            }
        }
    }
}
