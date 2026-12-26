//
//  BridgeRowsTests.swift
//  networkTests
//

import Testing
import URnetworkSdk
@testable import URnetwork

/// What Bridge's rows say of a device, its enclave and its harnesses
/// (DESIGN-UI BR1, BR2).
struct BridgeRowsTests {

    private func device(
        name: String = "home-server", address: String = "fd00::1", whoseId: String = "own", statusId: String = "",
        holds: [BridgeScreen.Hold] = [], holdsMoreCount: Int = 0, goApps: [String] = [], goAppsMoreCount: Int = 0,
        enclaveStateId: String = "", isTierOff: Bool = false
    ) -> BridgeScreen.Device {
        .init(
            id: "device", version: 1, name: name, privateName: "", address: address, whoseId: whoseId,
            statusId: statusId, updatedAt: nil, isTruncated: false, offerCount: 3, holds: holds,
            holdsMoreCount: holdsMoreCount, goApps: goApps, goAppsMoreCount: goAppsMoreCount,
            enclaveStateId: enclaveStateId, tierId: "", isTierOff: isTierOff, publishNameId: ""
        )
    }

    @Test func aRowSaysWhatIsOnTheDevice() throws {
        let row = try #require(BridgeWords.row(of: device(
            holds: [
                .init(kindId: SdkSidecarBridgeHoldHarness, text: "Codex"),
                .init(kindId: SdkSidecarBridgeHoldHarness, text: ""),
                .init(kindId: SdkSidecarBridgeHoldName, text: "myapi.example.ur.network"),
            ],
            holdsMoreCount: 2
        )))
        for words in ["fd00::1", "Codex", sidecarText("bridge_harness"), "myapi.example.ur.network",
                      sidecarText("bridge_holds_more", 2)] {
            #expect(row.contains(words))
        }
        #expect(!row.contains("\n"))
    }

    @Test func goAppsStandOnALineUnderTheirDevice() throws {
        let row = try #require(BridgeWords.row(of: device(goApps: ["Photos"], goAppsMoreCount: 1)))
        let lines = row.split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines.last?.contains("Photos") == true)
        #expect(lines.last?.contains(sidecarText("bridge_holds_more", 1)) == true)
    }

    @Test func aDeviceWithNothingOnItIsAsItWas() {
        #expect(BridgeWords.row(of: device(name: "", address: "", whoseId: "this_device")) == nil)
        guard case .go(let words) = BridgeWords.end(of: device()) else {
            Issue.record("the row opens the device")
            return
        }
        #expect(words == Int64(3).formatted())
    }

    @Test func anEnclavesStateStandsAtTheRowsEnd() {
        guard case .goStatus(let dot, let words) = BridgeWords.end(
            of: device(enclaveStateId: SdkSidecarBridgeEnclaveRunning)
        ) else {
            Issue.record("the row says the enclave's state")
            return
        }
        #expect(dot == .good)
        #expect(words == sidecarText("bridge_enclave_running"))
        // one that couldn't be asked has no dot and no word
        guard case .go(nil) = BridgeWords.end(of: device(enclaveStateId: SdkSidecarBridgeEnclaveUnknown)) else {
            Issue.record("an unknown state is not told")
            return
        }
    }

    @Test func theFormSaysWhyOneTapWasntEnough() {
        #expect(BridgeWords.why(SdkSidecarBridgeFormPrice) == sidecarText("bridge_enclave_price"))
        #expect(BridgeWords.why(SdkSidecarBridgeFormTier) == sidecarText("bridge_enclave_tier"))
        // the first one, and what the form says by itself
        #expect(BridgeWords.why(SdkSidecarBridgeFormFirst) == nil)
        #expect(BridgeWords.why(SdkSidecarBridgeFormUnread) == nil)
    }

    @Test func aHarnessThatAsksThePersonWaits() {
        #expect(BridgeWords.harness(SdkSidecarBridgeHarnessWaiting)?.dot == .waiting)
        #expect(BridgeWords.harness(SdkSidecarHarnessWorking)?.dot == .working)
        #expect(BridgeWords.harness("new_state") == nil)
    }
}
