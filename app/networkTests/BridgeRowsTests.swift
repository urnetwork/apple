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

    private func harness(
        _ id: String, name: String = "", text: String = "", statusId: String = SdkSidecarHarnessWorking, sessionCount: Int,
        sessions: [BridgeScreen.Harness] = []
    ) -> BridgeScreen.Harness {
        .init(
            id: id, name: name, text: text, statusId: statusId, sessionCount: sessionCount, tierId: "",
            openId: sessions.isEmpty ? SdkSidecarBridgeOpenRun : SdkSidecarBridgeOpenSessions, harnessKey: "", agentId: "",
            runId: "", attachedRunId: "", sessions: sessions
        )
    }

    @Test func aHarnessSaysHowManySessionsItHas() {
        #expect(BridgeWords.line(of: harness("own", sessionCount: 3)) == sidecarText("bot_harnesses_sessions", 3))
        #expect(BridgeWords.line(of: harness("own", statusId: SdkSidecarHarnessReady, sessionCount: 0))
            == sidecarText("bot_harnesses_no_sessions"))
        // of one that doesn't answer nobody knows it
        for statusId in [SdkSidecarHarnessNotAnswering, SdkSidecarHarnessStopped, SdkSidecarHarnessDenied, ""] {
            #expect(BridgeWords.line(of: harness("own", statusId: statusId, sessionCount: 0)) == nil)
        }
        // a connected one with a single session is that session
        #expect(BridgeWords.line(of: harness("a", name: "Codex", text: "site", sessionCount: 1)) == sidecarName("site"))
        #expect(BridgeWords.line(of: harness("a", name: "Codex", sessionCount: 2)) == sidecarText("bot_harnesses_sessions", 2))
    }

    /// The sheet of one harness's sessions closes once there is nothing to choose.
    @Test func theSessionsShownFollowTheirHarness() {
        let one = harness("1", name: "Codex", text: "site", sessionCount: 1)
        let two = harness("2", name: "Codex", text: "app", sessionCount: 1)
        let row = harness("a", name: "Codex", sessionCount: 2, sessions: [one, two])
        #expect(BridgeWords.withSessions("a", of: [row])?.sessions.map(\.id) == ["1", "2"])
        #expect(BridgeWords.withSessions("", of: [row]) == nil)
        #expect(BridgeWords.withSessions("a", of: [one]) == nil)
        #expect(BridgeWords.withSessions("a", of: [harness("a", name: "Codex", sessionCount: 1, sessions: [one])]) == nil)
    }

    @Test func aHarnessThatAsksThePersonWaits() {
        #expect(BridgeWords.harness(SdkSidecarBridgeHarnessWaiting)?.dot == .waiting)
        #expect(BridgeWords.harness(SdkSidecarHarnessWorking)?.dot == .working)
        #expect(BridgeWords.harness("new_state") == nil)
    }

    // MARK: asking for access

    @Test func whoDecidesIsNamedWithWhyAndHowManyMore() {
        var access = BridgeScreen.Access(shown: KitShown(body: .content))
        access.deciders = [.init(id: "m1", name: "ana@example.com", isMe: false, forId: SdkSidecarBridgeAccessForOwner)]
        access.deciderCount = 3
        access.roleIds = [SdkSidecarTeamRoleAdmin]
        let rows = BridgeAccessWords.deciders(access)
        #expect(rows.count == 3)
        #expect(rows.first?.supporting == sidecarText("bridge_access_owner"))
        #expect(rows.last?.title == sidecarText("bridge_access_more", Int64(2)))
        #expect(BridgeAccessWords.notes(access).isEmpty)
    }

    @Test func eachStateOfARequestHasItsWords() {
        var access = BridgeScreen.Access(shown: KitShown(body: .content))
        #expect(BridgeAccessWords.state(access) == nil)
        access.stateId = SdkSidecarBridgeAccessRefused
        #expect(BridgeAccessWords.state(access) == sidecarText("bridge_access_refused_plain"))
        access.stateId = SdkSidecarBridgeAccessNoRule
        #expect(BridgeAccessWords.state(access) == sidecarText("bridge_access_no_rule"))
        access.stepId = SdkSidecarBridgeAccessChanged
        #expect(BridgeAccessWords.step(access) == sidecarText("bridge_access_changed"))
    }
}
