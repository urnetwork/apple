//
//  SidecarKeychainStoreTests.swift
//  networkTests
//

import Foundation
import Security
import Testing
import URnetworkSdk
@testable import URnetwork

/// A Keychain of one kind of item. Each call answers `refusal` where one
/// is set.
final class FakeSidecarKeychain: SidecarKeychain {
    var items: [String: [String: Any]] = [:]
    var refusal: OSStatus?
    /// what an add alone answers
    var addRefusal: OSStatus?
    /// how often an item was asked for
    private(set) var readCount = 0

    private func key(_ query: [String: Any]) -> String {
        [kSecAttrAccessGroup, kSecAttrService, kSecAttrAccount]
            .map { query[$0 as String] as? String ?? "" }
            .joined(separator: "|")
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        if let refusal = refusal ?? addRefusal { return refusal }
        guard items[key(attributes)] == nil else { return errSecDuplicateItem }
        items[key(attributes)] = attributes
        return errSecSuccess
    }

    func update(_ query: [String: Any], _ attributes: [String: Any]) -> OSStatus {
        if let refusal { return refusal }
        guard let item = items[key(query)] else { return errSecItemNotFound }
        items[key(query)] = item.merging(attributes) { $1 }
        return errSecSuccess
    }

    func copyMatching(_ query: [String: Any], result: inout CFTypeRef?) -> OSStatus {
        readCount += 1
        if let refusal { return refusal }
        guard let item = items[key(query)] else { return errSecItemNotFound }
        result = item[kSecValueData as String] as? NSData
        return errSecSuccess
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        if let refusal { return refusal }
        return items.removeValue(forKey: key(query)) == nil ? errSecItemNotFound : errSecSuccess
    }
}

/**
 * The sidecar's secrets over a stand-in Keychain: what each Keychain answer
 * is to the core, which may make a new root key on Absent and on nothing
 * else.
 */
struct SidecarKeychainStoreTests {

    private static let group = "TEAM.network.ur"

    private let keychain = FakeSidecarKeychain()

    private func store(group: String? = Self.group) -> SidecarKeychainStore {
        SidecarKeychainStore(keychain: keychain, accessGroup: group)
    }

    @Test func aSecretIsKeptReplacedReadAndDeleted() throws {
        let store = store()
        #expect(store.getSecret("a")?.status == SdkSidecarSecretAbsent)
        #expect(store.putSecret("a", valueBase64: "b25l") == SdkSidecarKeyStoreOk)
        #expect(store.putSecret("a", valueBase64: "dHdv") == SdkSidecarKeyStoreOk)
        #expect(store.getSecret("a")?.status == SdkSidecarSecretPresent)
        #expect(store.getSecret("a")?.valueBase64 == "dHdv")
        #expect(store.getSecret("b")?.status == SdkSidecarSecretAbsent)
        #expect(store.deleteSecret("a") == SdkSidecarKeyStoreOk)
        #expect(store.deleteSecret("a") == SdkSidecarKeyStoreOk)
        #expect(store.getSecret("a")?.status == SdkSidecarSecretAbsent)
    }

    @Test func anItemStaysOnThisDeviceInTheAppsOwnGroup() throws {
        #expect(store().putSecret("a", valueBase64: "b25l") == SdkSidecarKeyStoreOk)
        let item = try #require(keychain.items.values.first)
        #expect(item[kSecAttrAccessGroup as String] as? String == Self.group)
        #expect(item[kSecAttrAccessible as String] as? String
            == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        #expect(item[kSecAttrSynchronizable as String] as? Bool == false)
        #expect(item[kSecUseDataProtectionKeychain as String] as? Bool == true)
    }

    @Test func aLockedKeychainIsLockedAndAnyOtherFaultFailed() {
        let store = store()
        #expect(store.putSecret("a", valueBase64: "b25l") == SdkSidecarKeyStoreOk)
        keychain.refusal = errSecInteractionNotAllowed
        #expect(store.getSecret("a")?.status == SdkSidecarSecretLocked)
        #expect(store.putSecret("a", valueBase64: "dHdv") == SdkSidecarKeyStoreLocked)
        #expect(store.deleteSecret("a") == SdkSidecarKeyStoreLocked)
        for fault in [errSecMissingEntitlement, errSecNotAvailable, errSecAuthFailed, errSecDecode] {
            keychain.refusal = fault
            #expect(store.getSecret("a")?.status == SdkSidecarSecretFailed)
            #expect(store.putSecret("a", valueBase64: "dHdv") == SdkSidecarKeyStoreFailed)
            #expect(store.deleteSecret("a") == SdkSidecarKeyStoreFailed)
        }
        keychain.refusal = nil
        #expect(store.getSecret("a")?.valueBase64 == "b25l")
    }

    @Test func aBuildThatNamesNoGroupStoresNothing() {
        for group in [nil, ""] as [String?] {
            let store = store(group: group)
            #expect(store.putSecret("a", valueBase64: "b25l") == SdkSidecarKeyStoreFailed)
            #expect(store.getSecret("a")?.status == SdkSidecarSecretFailed)
            #expect(store.deleteSecret("a") == SdkSidecarKeyStoreFailed)
        }
        #expect(keychain.items.isEmpty)
    }

    @Test func aValuePastTheBoundIsRefusedAndNeverReadBack() {
        let bounded = SidecarKeychainStore(
            keychain: keychain, accessGroup: Self.group, settings: .init(valueMaxByteCount: 4))
        #expect(bounded.putSecret("a", valueBase64: "b25lIG1vcmU=") == SdkSidecarKeyStoreFailed)
        #expect(keychain.items.isEmpty)
        #expect(store().putSecret("a", valueBase64: "b25lIG1vcmU=") == SdkSidecarKeyStoreOk)
        #expect(bounded.getSecret("a")?.status == SdkSidecarSecretFailed)
        #expect(bounded.getSecret("a")?.valueBase64 == "")
    }

    @Test func aNamelessItemIsRefused() {
        let store = store()
        #expect(store.putSecret("", valueBase64: "b25l") == SdkSidecarKeyStoreFailed)
        #expect(store.putSecret(nil, valueBase64: "b25l") == SdkSidecarKeyStoreFailed)
        #expect(store.getSecret(nil)?.status == SdkSidecarSecretFailed)
        #expect(store.deleteSecret("") == SdkSidecarKeyStoreFailed)
    }
}
