//
//  BridgeEnclaveDeletionTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/// Deleting an enclave on its page: when it is offered, what it says is lost,
/// and what each answer asks of the sdk. The person approves it elsewhere.
struct BridgeEnclaveDeletionTests {

    private func enclave(
        _ stateId: String = SdkSidecarBridgeEnclaveRunning, version: Int64 = 7,
        _ change: (inout BridgeScreen.Enclave) -> Void = { _ in }
    ) -> BridgeScreen.Enclave {
        var enclave = BridgeScreen.Enclave(
            id: "enclave", version: version, stateId: stateId, machine: "", sellerName: "", tierId: "", isTierOff: false,
            holderId: "", hourNanoUsd: 0, canStop: stateId == SdkSidecarBridgeEnclaveRunning, stopStepId: ""
        )
        enclave.canDelete = true
        change(&enclave)
        return enclave
    }

    @Test func itIsOfferedOnlyWhereTheSdkSaysSo() {
        #expect(BridgeWords.deletion(of: enclave()) != nil)
        #expect(BridgeWords.deletion(of: enclave { $0.canDelete = false }) == nil)
        // one that failed has no Stop, and can go
        let failed = enclave(SdkSidecarBridgeEnclaveFailed)
        #expect(!failed.canStop)
        #expect(BridgeWords.deletion(of: failed) != nil)
    }

    @Test func onlyAHoldOffersSupport() {
        #expect(enclave { $0.stopCause = SdkSidecarBridgeStopHold }.isHeld)
        let others = [
            "", SdkSidecarBridgeStopPerson, SdkSidecarBridgeStopRun, SdkSidecarBridgeStopBalance, SdkSidecarBridgeStopLoss,
        ]
        for cause in others {
            #expect(!enclave { $0.stopCause = cause }.isHeld)
        }
        #expect(BotRemoteWords.link(SdkSidecarThreadLinkStoppedHold, holder: "box") == sidecarText("compute_hold"))
        #expect(BotRemoteWords.help(SdkSidecarThreadLinkStoppedHold) == .support)
        #expect(BotRemoteWords.help(SdkSidecarThreadLinkStoppedCredit) == .credit)
    }

    @Test func eachStepSaysWhereItStands() throws {
        let working = try #require(BridgeWords.deletion(of: enclave {
            $0.canDelete = false
            $0.deleteStepId = SdkSidecarBridgeStepWorking
        }))
        #expect(working.isBusy)
        #expect(working.line == sidecarText("bridge_enclave_delete_waits"))

        let failed = try #require(BridgeWords.deletion(of: enclave { $0.deleteStepId = SdkSidecarBridgeStepFailed }))
        #expect(!failed.isBusy)
        #expect(failed.line == sidecarText("something_went_wrong"))

        // asked, and denied or left: the row alone, which says nothing went wrong
        for stepId in [SdkSidecarBridgeStepConfirm, ""] {
            let row = try #require(BridgeWords.deletion(of: enclave { $0.deleteStepId = stepId }))
            #expect(!row.isBusy)
            #expect(row.line == nil)
        }
    }

    @Test func theQuestionSaysWhatIsLost() {
        let work = BridgeWords.deletionEffect(of: enclave { $0.deleteLosesWork = true })
        let settings = BridgeWords.deletionEffect(of: enclave())
        #expect(work == sidecarText("bridge_enclave_delete_body_work"))
        #expect(settings == sidecarText("bridge_enclave_delete_body"))
        #expect(work != settings)
    }

    @Test func eachAnswerIsOneCall() {
        let calls = DeletionCalls()
        let deletion = BridgeEnclaveDeletion(calls: calls)
        deletion.ask(enclave())
        #expect(calls.made == ["ask enclave 7"])
        deletion.cancel(enclave())
        #expect(calls.made == ["ask enclave 7", "cancel enclave"])
        deletion.ask(enclave(version: 9))
        deletion.confirm(enclave())
        #expect(calls.made.suffix(2) == ["ask enclave 9", "confirm enclave"])
    }
}

private final class DeletionCalls: BridgeDeleting {
    var made: [String] = []

    func deleteEnclave(_ id: String?, version: Int64) { made.append("ask \(id ?? "") \(version)") }
    func confirmDeleteEnclave(_ id: String?) { made.append("confirm \(id ?? "")") }
    func cancelDeleteEnclave(_ id: String?) { made.append("cancel \(id ?? "")") }
}
