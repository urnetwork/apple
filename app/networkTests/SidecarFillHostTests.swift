//
//  SidecarFillHostTests.swift
//  networkTests
//

import Foundation
import Security
import Testing
import URnetworkSdk
@testable import URnetwork

/**
 * What the app gives the sdk for filling in other apps, over stand-ins of the
 * system's: which Keychain group a secret goes into, what the switch says, and
 * what the page says of it. The Secure Enclave's key and the system's own list
 * need a real iPhone or Mac (HANDOFF-apple.md).
 */
struct SidecarFillHostTests {

    private final class FakeSystem: FillSystem {
        var isTurnedOn: Bool?
        var takes = true
        private(set) var suggested: [String]?
        private(set) var asked = 0

        func isOn() -> Bool? { isTurnedOn }

        func suggest(_ identities: [SdkSidecarFillIdentity]) -> Bool {
            suggested = identities.map(\.loginId)
            return takes
        }

        func turnOn() { asked += 1 }
    }

    private static let group = "TEAM.network.ur.fill"

    private let keychain = FakeSidecarKeychain()
    private let system = FakeSystem()

    private func host(hasChip: Bool = true) throws -> SidecarFillHost {
        let container = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let shared = try #require(FillShared(accessGroup: Self.group, container: container))
        return SidecarFillHost(shared: shared, system: system, keychain: keychain, hasChip: hasChip)
    }

    @Test func theAppsOwnSecretStaysOutOfTheExtensionsReach() throws {
        let host = try host()
        #expect(host.putSecret(SdkSidecarFillSecretShared, valueBase64: "b25l") == SdkSidecarKeyStoreOk)
        #expect(host.putSecret(SdkSidecarFillSecretApp, valueBase64: "dHdv") == SdkSidecarKeyStoreOk)
        #expect(host.getSecret(SdkSidecarFillSecretApp)?.valueBase64 == "dHdv")
        let shared = keychain.items.keys.filter { $0.hasPrefix(Self.group + "|") }
        #expect(shared.count == 1)
        #expect(shared.allSatisfy { $0.hasSuffix("|" + SdkSidecarFillSecretShared) })

        // a name that isn't known here goes nowhere
        #expect(host.putSecret("another", valueBase64: "dHdv") == SdkSidecarKeyStoreFailed)
        #expect(host.getSecret("another") == nil)
        #expect(keychain.items.count == 2)

        #expect(host.deleteSecret(SdkSidecarFillSecretShared) == SdkSidecarKeyStoreOk)
        #expect(host.getSecret(SdkSidecarFillSecretShared)?.status == SdkSidecarSecretAbsent)
    }

    @Test func theFolderIsMadeAndNotBackedUp() throws {
        let folder = try host().folder()
        #expect(!folder.isEmpty)
        let values = try URL(fileURLWithPath: folder, isDirectory: true).resourceValues(forKeys: [.isExcludedFromBackupKey, .isDirectoryKey])
        #expect(values.isDirectory == true && values.isExcludedFromBackup == true)
    }

    @Test func aBuildWithoutTheSharedGroupHasNothingToFillWith() {
        #expect(FillShared(accessGroup: nil, container: URL(fileURLWithPath: "/tmp")) == nil)
        #expect(FillShared(accessGroup: "$(UR_FILL_KEYCHAIN_ACCESS_GROUP)", container: URL(fileURLWithPath: "/tmp")) == nil)
        #expect(FillShared(accessGroup: Self.group, container: nil) == nil)
    }

    @Test func aSilentSystemIsNotAnOff() throws {
        #expect(try host(hasChip: false).systemStatus() == SdkSidecarFillSystemUnavailable)
        let host = try host()
        // a simulator or a Mac may have no passcode, which comes before the switch
        guard host.systemStatus() != SdkSidecarFillSystemNoPasscode else { return }
        // the sdk erases the copy at an off, and leaves it where it doesn't know
        #expect(host.systemStatus() == "")
        system.isTurnedOn = false
        #expect(host.systemStatus() == SdkSidecarFillSystemOff)
        system.isTurnedOn = true
        #expect(host.systemStatus() == SdkSidecarFillSystemOn)
    }

    @Test func theSystemGetsTheWholeListAndAnEmptyOneTakesItBack() throws {
        let host = try host()
        let identity = SdkSidecarFillIdentity()
        identity.kindId = SdkSidecarFillIdentityPassword
        identity.loginId = "one"
        identity.origin = "https://shop.example"
        let list = try #require(SdkNewSidecarFillIdentityList())
        list.add(identity)
        #expect(host.setIdentities(list))
        #expect(system.suggested == ["one"])
        #expect(host.setIdentities(SdkNewSidecarFillIdentityList()))
        #expect(system.suggested == [])
        system.takes = false
        #expect(!host.setIdentities(list))
        host.turnOn()
        #expect(system.asked == 1)
    }

    @Test func theRowSaysWhetherBurnerFillsAndWhyNot() {
        let screen = { (stateId: String, problemId: String) in
            FillSettingsScreen(stateId: stateId, problemId: problemId)
        }
        #expect(!screen("", "").isThere && !screen(SdkSidecarFillUnavailable, "").isThere)
        #expect(screen(SdkSidecarFillOff, "").isThere)
        let on = FillSettingsWords.state(screen(SdkSidecarFillOn, ""))
        let off = FillSettingsWords.state(screen(SdkSidecarFillOff, ""))
        #expect(on != off)
        #expect(FillSettingsWords.state(screen(SdkSidecarFillNoPasscode, "")) == off)
        #expect(FillSettingsWords.state(screen(SdkSidecarFillNotReady, SdkSidecarFillProblemNoBurner)) == on)

        // what is copied fills on, so the row says nothing of a problem then
        #expect(FillSettingsWords.line(screen(SdkSidecarFillOn, SdkSidecarFillProblemReceiverAway)) == nil)
        let problems = [
            SdkSidecarFillProblemReceiverAway, SdkSidecarFillProblemNotPaired, SdkSidecarFillProblemNoBurner,
            SdkSidecarFillProblemNotAllowed, SdkSidecarFillProblemFailed,
        ]
        let lines = problems.compactMap { FillSettingsWords.line(screen(SdkSidecarFillNotReady, $0)) }
        #expect(Set(lines).count == problems.count)
    }
}
