//
//  BridgeInternetTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/// An enclave's internet access: what it says it has is never what was only
/// chosen, and each answer asks one thing of the sdk.
struct BridgeInternetTests {

    private func internet(
        _ stateId: String = SdkSidecarBridgeInternetReady, _ change: (inout BridgeScreen.Internet) -> Void = { _ in }
    ) -> BridgeScreen.Internet {
        var internet = BridgeScreen.Internet(stateId: stateId)
        internet.modeId = SdkSidecarBridgeInternetNone
        internet.chosenId = SdkSidecarBridgeInternetExit
        internet.chosenName = "Lisbon"
        internet.canChange = true
        internet.choices = [
            .init(
                id: "auto", modeId: SdkSidecarBridgeInternetAuto, name: "", isChosen: false, isAvailable: true,
                whyNotId: ""
            ),
        ]
        change(&internet)
        return internet
    }

    private var lisbon: String { sidecarText("models_exits_exit", sidecarName("Lisbon")) }

    @Test func whatWasChosenIsNeverShownAsWhatItHas() {
        #expect(BridgeInternetWords.value(internet()) == sidecarText("approval_word_internet_none"))
        for stateId in [
            SdkSidecarBridgeInternetReading, SdkSidecarBridgeInternetUnasked, SdkSidecarBridgeInternetUnavailable,
        ] {
            #expect(BridgeInternetWords.value(internet(stateId) { $0.modeId = "" }) == nil)
        }
        #expect(BridgeInternetWords.value(internet { $0.modeId = "a newer way" }) == nil)
    }

    @Test func eachWayHasItsWords() {
        let words = [
            SdkSidecarBridgeInternetAuto: sidecarText("approval_word_internet_exits"),
            SdkSidecarBridgeInternetExit: lisbon,
            SdkSidecarBridgeInternetNone: sidecarText("approval_word_internet_none"),
            SdkSidecarBridgeInternetDirect: sidecarText("approval_word_internet_straight"),
        ]
        for (modeId, way) in words {
            #expect(BridgeInternetWords.way(modeId, name: "Lisbon") == way)
        }
        #expect(Set(words.values).count == 4)
    }

    @Test func eachStateSaysWhy() {
        #expect(BridgeInternetWords.line(internet()) == nil)
        #expect(BridgeInternetWords.line(internet(SdkSidecarBridgeInternetReading)) == nil)
        #expect(BridgeInternetWords.line(internet(SdkSidecarBridgeInternetUnasked))
            == sidecarText("bridge_internet_unasked", lisbon))
        #expect(BridgeInternetWords.line(internet(SdkSidecarBridgeInternetUnavailable))
            == sidecarText("sidecar_state_unavailable"))
        #expect(BridgeInternetWords.line(internet { $0.reasonId = SdkSidecarBridgeInternetChanging })
            == sidecarText("bridge_internet_changing", lisbon))
        #expect(BridgeInternetWords.line(internet { $0.reasonId = SdkSidecarBridgeInternetUnread })
            == sidecarText("bridge_internet_unread"))
        #expect(BridgeInternetWords.line(internet { $0.reasonId = SdkSidecarBridgeInternetNotApplied })
            == sidecarText("bridge_internet_not_applied"))
    }

    @Test func aStepIsSaidWithoutHidingThatThereIsNoInternet() {
        #expect(BridgeInternetWords.line(internet { $0.stepId = SdkSidecarBridgeStepWorking })
            == sidecarText("bridge_internet_waits"))
        let failed = BridgeInternetWords.line(internet {
            $0.stepId = SdkSidecarBridgeStepFailed
            $0.reasonId = SdkSidecarBridgeInternetNotApplied
        })
        #expect(failed?.contains(sidecarText("compute_launch_failed")) == true)
        #expect(failed?.contains(sidecarText("bridge_internet_not_applied")) == true)
        #expect(BridgeInternetWords.line(internet { $0.stepId = SdkSidecarBridgeStepConfirm }) == nil)
    }

    @Test func theChoicesOpenOnlyWhereTheSdkSaysSo() {
        #expect(BridgeInternetWords.opens(internet()))
        #expect(!BridgeInternetWords.opens(internet { $0.canChange = false }))
        #expect(!BridgeInternetWords.opens(internet { $0.choices = [] }))
        let asking = internet { $0.stepId = SdkSidecarBridgeInternetChecking }
        #expect(BridgeInternetWords.isAsking(asking))
        #expect(!BridgeInternetWords.opens(asking))
        // one that failed can be chosen again at once
        #expect(BridgeInternetWords.opens(internet { $0.stepId = SdkSidecarBridgeStepFailed }))
    }

    @Test func aChoiceThatCannotBeMadeSaysWhy() {
        let reasons = [
            SdkSidecarBridgeInternetPolicy: "models_exits_refused_policy",
            SdkSidecarBridgeInternetAfterInput: "bridge_internet_after_input",
            SdkSidecarBridgeInternetUnasked: "bridge_internet_ask_later",
            "a newer reason": "sidecar_state_unavailable",
        ]
        for (whyNotId, key) in reasons {
            let option = BridgeInternetWords.options(internet {
                $0.choices = [.init(
                    id: "direct", modeId: SdkSidecarBridgeInternetDirect, name: "", isChosen: false, isAvailable: false,
                    whyNotId: whyNotId
                )]
            })[0]
            #expect(!option.isEnabled)
            #expect(option.detail == sidecarText(key))
        }
        let open = BridgeInternetWords.options(internet())[0]
        #expect(open.isEnabled)
        #expect(open.detail == nil)
    }

    @Test func theQuestionNamesTheWayAndWhatComesWithIt() {
        func question(_ warningId: String) -> String {
            BridgeInternetWords.question(internet {
                $0.askedId = SdkSidecarBridgeInternetDirect
                $0.warningId = warningId
            })
        }
        let way = sidecarText("approval_word_internet_straight")
        #expect(question("") == way)
        #expect(question(SdkSidecarBridgeInternetProviderSees)
            == way + "\n\n" + sidecarText("approval_note_does_straight"))
        #expect(question(SdkSidecarBridgeInternetTookInput)
            == way + "\n\n" + sidecarText("approval_note_does_internet_after"))
    }

    @Test func eachAnswerIsOneCall() {
        let calls = InternetCalls()
        let change = BridgeInternetChange(calls: calls)
        let enclave = BridgeScreen.Enclave(
            id: "enclave", version: 7, stateId: SdkSidecarBridgeEnclaveRunning, machine: "", sellerName: "", tierId: "",
            isTierOff: false, holderId: "", hourNanoUsd: 0, canStop: true, stopStepId: ""
        )
        change.choose("direct", for: enclave)
        #expect(calls.made == ["choose enclave 7 direct"])
        change.cancel(enclave)
        #expect(calls.made == ["choose enclave 7 direct", "cancel enclave"])
        change.confirm(enclave)
        #expect(calls.made.last == "confirm enclave")
    }
}

private final class InternetCalls: BridgeInternetChanging {
    var made: [String] = []

    func chooseEnclaveInternet(_ id: String?, version: Int64, key: String?) {
        made.append("choose \(id ?? "") \(version) \(key ?? "")")
    }
    func confirmEnclaveInternet(_ id: String?) { made.append("confirm \(id ?? "")") }
    func cancelEnclaveInternet(_ id: String?) { made.append("cancel \(id ?? "")") }
}
