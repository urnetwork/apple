//
//  BridgeInternet.swift
//  URnetwork
//
//  How an enclave reaches the internet (BR2, D1468): what it says it has now, what was
//  chosen where that differs, and the choices. The sdk does all of it, and the
//  person approves each change by its card, as every other.
//

import SwiftUI
import URnetworkSdk

extension BridgeScreen {
    struct Internet {
        struct Choice: Identifiable {
            /// what the tap names
            let id: String
            let modeId: String
            let name: String
            let isChosen: Bool
            let isAvailable: Bool
            /// an SdkSidecarBridgeInternet* reason, "" where it can be chosen
            let whyNotId: String
        }

        /// an SdkSidecarBridgeInternet* state
        let stateId: String
        /// what the enclave itself says, "" for not known, with an exit's name
        var modeId = ""
        var modeName = ""
        /// what was chosen: never shown as what the enclave has
        var chosenId = ""
        var chosenName = ""
        /// why the two differ, "" where they don't
        var reasonId = ""
        var canChange = false
        var choices: [Choice] = []
        /// an SdkSidecarBridgeStep*, or that the enclave is being asked
        var stepId = ""
        /// the choice that the step is about, and what is said with its question
        var askedId = ""
        var askedName = ""
        var warningId = ""
    }
}

/// Changing it, for the sdk's controller to do.
protocol BridgeInternetChanging: AnyObject {
    func chooseEnclaveInternet(_ id: String?, version: Int64, key: String?)
    func confirmEnclaveInternet(_ id: String?)
    func cancelEnclaveInternet(_ id: String?)
}

extension SdkSidecarBridgeViewController: BridgeInternetChanging {}

/// What the page asks of it, for the enclave as it is shown.
struct BridgeInternetChange {
    let calls: BridgeInternetChanging

    func choose(_ key: String, for enclave: BridgeScreen.Enclave) {
        calls.chooseEnclaveInternet(enclave.id, version: enclave.version, key: key)
    }
    func confirm(_ enclave: BridgeScreen.Enclave) { calls.confirmEnclaveInternet(enclave.id) }
    /// Leaves the question, or puts away that it failed.
    func cancel(_ enclave: BridgeScreen.Enclave) { calls.cancelEnclaveInternet(enclave.id) }
}

enum BridgeInternetWords {
    /// Nil where it isn't known.
    static func way(_ modeId: String, name: String) -> String? {
        switch modeId {
        case SdkSidecarBridgeInternetAuto: return sidecarText("approval_word_internet_exits")
        case SdkSidecarBridgeInternetExit: return sidecarText("models_exits_exit", sidecarName(name))
        case SdkSidecarBridgeInternetNone: return sidecarText("approval_word_internet_none")
        case SdkSidecarBridgeInternetDirect: return sidecarText("approval_word_internet_straight")
        default: return nil
        }
    }

    /// What the enclave has, nil while nobody knows it. The choice is no answer.
    static func value(_ internet: BridgeScreen.Internet) -> String? {
        way(internet.modeId, name: internet.modeName)
    }

    /// Why that isn't what was chosen, and where a change stands. Nil for neither.
    static func line(_ internet: BridgeScreen.Internet) -> String? {
        let lines = [step(internet), state(internet)].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private static func step(_ internet: BridgeScreen.Internet) -> String? {
        switch internet.stepId {
        case SdkSidecarBridgeStepWorking: return sidecarText("bridge_internet_waits")
        case SdkSidecarBridgeStepFailed: return sidecarText("compute_launch_failed")
        default: return nil
        }
    }

    private static func state(_ internet: BridgeScreen.Internet) -> String? {
        let chosen = way(internet.chosenId, name: internet.chosenName)
        switch internet.stateId {
        case SdkSidecarBridgeInternetReading: return nil
        case SdkSidecarBridgeInternetUnavailable: return sidecarText("sidecar_state_unavailable")
        case SdkSidecarBridgeInternetUnasked: return chosen.map { sidecarText("bridge_internet_unasked", $0) }
        default: break
        }
        switch internet.reasonId {
        case SdkSidecarBridgeInternetChanging: return chosen.map { sidecarText("bridge_internet_changing", $0) }
        case SdkSidecarBridgeInternetUnread: return sidecarText("bridge_internet_unread")
        case SdkSidecarBridgeInternetNotApplied: return sidecarText("bridge_internet_not_applied")
        default: return nil
        }
    }

    /// Whether a tap opens the choices.
    static func opens(_ internet: BridgeScreen.Internet) -> Bool {
        internet.canChange && !internet.choices.isEmpty && !isAsking(internet)
    }

    /// The enclave is asked what the choice would do, which takes a few seconds.
    static func isAsking(_ internet: BridgeScreen.Internet) -> Bool {
        internet.stepId == SdkSidecarBridgeInternetChecking
    }

    static func options(_ internet: BridgeScreen.Internet) -> [KitOption<String>] {
        internet.choices.map {
            KitOption(
                id: $0.id,
                label: way($0.modeId, name: $0.name) ?? sidecarName($0.name),
                detail: $0.isAvailable ? nil : whyNot($0.whyNotId),
                isEnabled: $0.isAvailable
            )
        }
    }

    private static func whyNot(_ id: String) -> String {
        switch id {
        case SdkSidecarBridgeInternetPolicy: return sidecarText("models_exits_refused_policy")
        case SdkSidecarBridgeInternetAfterInput: return sidecarText("bridge_internet_after_input")
        case SdkSidecarBridgeInternetUnasked: return sidecarText("bridge_internet_ask_later")
        // whatever the reason, it can't be chosen
        default: return sidecarText("sidecar_state_unavailable")
        }
    }

    /// The way that is asked about, and what comes with it.
    static func question(_ internet: BridgeScreen.Internet) -> String {
        let warning: String?
        switch internet.warningId {
        case SdkSidecarBridgeInternetTookInput: warning = sidecarText("approval_note_does_internet_after")
        case SdkSidecarBridgeInternetProviderSees: warning = sidecarText("approval_note_does_straight")
        default: warning = nil
        }
        return [way(internet.askedId, name: internet.askedName), warning].compactMap { $0 }.joined(separator: "\n\n")
    }
}

/// The row in the enclave's section, and the choices that it opens.
struct BridgeInternetRow: View {
    let internet: BridgeScreen.Internet
    /// nil where nothing can be done
    let change: BridgeInternetChange?
    let enclave: BridgeScreen.Enclave

    @State private var isChoosing = false

    var body: some View {
        KitRow(
            title: sidecarText("approval_field_internet"),
            supporting: BridgeInternetWords.line(internet),
            end: end,
            isWhole: true,
            action: isOpenable ? { isChoosing = true } : nil
        )
        .kitOnChange(of: BridgeInternetWords.line(internet) ?? "") { KitAnnouncement.say($0) }
        .sidecarSheet(isChoosing ? internet : nil, id: { _ in enclave.id }, onClose: { isChoosing = false }) { internet in
            KitSheet(heading: sidecarText("approval_field_internet")) {
                KitSection {
                    KitChoice(
                        label: sidecarText("approval_field_internet"),
                        options: BridgeInternetWords.options(internet),
                        selected: internet.choices.first { $0.isChosen }?.id ?? ""
                    ) { key in
                        // the question that comes of it takes this sheet's place
                        isChoosing = false
                        change?.choose(key, for: enclave)
                    }
                    KitNote(text: sidecarText("bridge_internet_note"))
                }
            } foot: {}
        }
    }

    private var isOpenable: Bool { change != nil && BridgeInternetWords.opens(internet) }

    private var end: KitEnd {
        if BridgeInternetWords.isAsking(internet) {
            return .busy
        }
        let value = BridgeInternetWords.value(internet)
        return isOpenable ? .go(value) : value.map { .value($0) } ?? .none
    }
}
