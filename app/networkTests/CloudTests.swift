//
//  CloudTests.swift
//  networkTests
//
//  What the pages of the person's own cloud machines say, and the keys that
//  the phone keeps for them (DESIGN-UI CL1 to CL10).
//

import CryptoKit
import Foundation
import Security
import Testing
import URnetworkSdk
@testable import URnetwork

struct CloudTests {
    private func priced(accountName: String = "") -> CloudSetupScreen {
        var screen = CloudSetupScreen()
        screen.choice.cloudId = SdkSidecarCloudGoogle
        screen.accountName = accountName
        screen.price = .init(version: 1, monthlyMicros: 25_400_000, confidentialId: "")
        return screen
    }

    @Test func theButtonStandsUnderTheWholePriceAndWhoBillsIt() {
        let month = CloudWords.money(micros: 25_400_000)
        #expect(CloudWords.price(priced()) == sidecarText("cloud_price_about", month, sidecarText("cloud_google")))
        let billed = CloudWords.price(priced(accountName: "Work"))
        #expect(billed.contains(month))
        #expect(billed.contains("Work"))
    }

    @Test func whereThereIsNoPriceItIsSaidWhy() {
        var screen = CloudSetupScreen()
        #expect(CloudWords.price(screen) == sidecarText("cloud_price_needs_region"))
        screen.choice.regionId = "us-east1"
        #expect(CloudWords.price(screen) == sidecarText("cloud_price_reading"))
        screen.priceShown = KitShown(body: .failed, canRetry: true)
        #expect(CloudWords.price(screen) == sidecarText("cloud_price_unread"))
    }

    @Test func aRegionNobodyComparedHasNoPrice() {
        #expect(CloudWords.facts(CloudSetupScreen.Region(id: "a", hourNanoUsd: 0, roundTripMicros: 0)) == nil)
        #expect(CloudWords.facts(CloudSetupScreen.Region(id: "a", hourNanoUsd: 120_000_000, roundTripMicros: 23_000))?
            .contains(sidecarText("cloud_region_hour", KitMoney.text(nanoUsd: 120_000_000, form: .price))) == true)
    }

    @Test func aDiskOnlyGrows() {
        #expect(CloudWords.disks(set: 60, least: 60).first == 60)
        #expect(CloudWords.disks(set: 60, least: 60).allSatisfy { 60 <= $0 })
        #expect(CloudWords.disks(set: SdkSidecarCloudDiskMinGib).allSatisfy {
            SdkSidecarCloudDiskMinGib <= $0 && $0 <= SdkSidecarCloudDiskMaxGib
        })
    }

    @Test func aSizeOfAnotherFormIsAsTheCloudNamesIt() {
        #expect(CloudWords.size("cpu-2") == sidecarText("cloud_size_cpus", 2))
        #expect(CloudWords.size("n2d-standard-2") == "n2d-standard-2")
        #expect(CloudWords.size("cpu-") == "cpu-")
    }

    @Test func aPriceTooLargeToCountDoesNotStopTheApp() {
        #expect(!CloudWords.money(micros: .max).isEmpty)
    }

    @Test func whoVouchesForAnEnclaveIsSaidAndAPlainMachineHasNoLabel() {
        #expect(CloudWords.label(SdkSidecarCloudKindIndexer, cloudId: SdkSidecarCloudGoogle, confidentialId: "tdx")
            == nil)
        #expect(CloudWords.label(SdkSidecarCloudKindAgentsEnclave, cloudId: SdkSidecarCloudGoogle, confidentialId: "tdx")
            == sidecarText("cloud_label_tdx"))
        // where Google didn't say which, nothing is claimed
        #expect(CloudWords.label(SdkSidecarCloudKindAgentsEnclave, cloudId: SdkSidecarCloudGoogle, confidentialId: "")
            == nil)
    }

    @Test func theCloudsOwnWordsAreShownWhereTheAppHasNone() {
        #expect(CloudWords.error("new", text: "Quota exceeded", cloudId: "") == "Quota exceeded")
        #expect(CloudWords.error("new", text: "", cloudId: "") == sidecarText("storage_act_refused"))
    }

    #if os(iOS)
    @Test func aKeyIsNamedByItsMachineAlone() throws {
        let id = "0b1e0d6e-3b0f-4f3a-9d0c-5b0a7f1c2d3e"
        #expect(try SidecarCloudKeys.tag(of: id) == Data("network.ur.sidecar.cloud.\(id)".utf8))
        for other in [nil, "", "../other", id.uppercased(), id + "0"] {
            #expect(throws: SidecarCloudKeys.Failure.notAMachine) { try SidecarCloudKeys.tag(of: other) }
        }
    }

    /// A Keychain without items, which keeps what it was asked.
    private final class EmptyKeychain: SidecarKeychain {
        var queries: [[String: Any]] = []

        func add(_ attributes: [String: Any]) -> OSStatus { errSecParam }
        func update(_ query: [String: Any], _ attributes: [String: Any]) -> OSStatus { errSecParam }
        func copyMatching(_ query: [String: Any], result: inout CFTypeRef?) -> OSStatus {
            queries.append(query)
            return errSecItemNotFound
        }
        func delete(_ query: [String: Any]) -> OSStatus {
            queries.append(query)
            return errSecItemNotFound
        }
    }

    /// The entitlements' first group, where an item without one goes, is the
    /// tunnel extension's too.
    @Test func aKeyIsInTheAppsOwnGroupOrNowhere() throws {
        let id = "0b1e0d6e-3b0f-4f3a-9d0c-5b0a7f1c2d3e"
        let keychain = EmptyKeychain()
        let keys = SidecarCloudKeys(keychain: keychain, accessGroup: "TEAM.network.ur")
        #expect(try keys.cloudPublicKey(id, create: false).isEmpty)
        #expect(throws: SidecarCloudKeys.Failure.noKey) { try keys.cloudSign(id, digest: Data(count: 32)) }
        try keys.cloudDeleteKey(id)
        #expect(keychain.queries.count == 3)
        #expect(keychain.queries.allSatisfy { $0[kSecAttrAccessGroup as String] as? String == "TEAM.network.ur" })

        let access = try #require(SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, .privateKeyUsage, nil
        ))
        let made = SidecarCloudKeys.attributes(try keys.query(of: id), access: access)
        let kept = try #require(made[kSecPrivateKeyAttrs as String] as? [String: Any])
        #expect(kept[kSecAttrAccessGroup as String] as? String == "TEAM.network.ur")
        #expect(kept[kSecAttrApplicationTag as String] as? Data == (try SidecarCloudKeys.tag(of: id)))

        for group in [nil, ""] {
            let none = SidecarCloudKeys(keychain: keychain, accessGroup: group)
            #expect(throws: SidecarCloudKeys.Failure.noGroup) { try none.cloudPublicKey(id, create: true) }
        }
        #expect(keychain.queries.count == 3)
    }

    @Test func aPublicKeyIsInTheFormThatTheSdkReads() throws {
        let key = P256.Signing.PrivateKey().publicKey
        #expect(SidecarCloudKeys.pkix(point: key.x963Representation) == key.derRepresentation)
    }
    #endif
}
