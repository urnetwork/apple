//
//  SidecarKeychainStore.swift
//  URnetwork
//
//  The secrets of this device's own sidecar in the Keychain (the sdk's
//  SidecarKeyStore, D-SDK-15): the wrap of its unlock key and a few keys
//  beside it, each a generic password under the name the core gives it. On a
//  Mac they are in the data protection keychain, as on an iPhone, so a ur the
//  person installed neither sees them nor shares its own.
//
//  - The items are in the app's own group, its application identifier, so the
//    tunnel extension and the widgets can't read them.
//  - They stay on this device: not synced, not in a backup, as the sealed
//    state beside them (SidecarAppConnection) is not.
//  - Absent is only ever the Keychain saying it has no such item, since the
//    core may make a new root key on it. A locked Keychain is Locked, and
//    everything else is Failed.
//
//  A Mac's own sign-in is sealed under a key in the same group, kept by the
//  same code under a service of its own (LocalStateKeychainSealer).
//
//  A Keychain call is an xpc round trip to securityd, which can block for
//  seconds. The sdk makes every one of these on its own goroutines, and
//  nothing else may call the store (test-main-actor-keychain_test.go). It
//  never logs.
//

import Foundation
import Security
import URnetworkSdk

/// The Keychain calls the store makes, so a test can stand in where the real
/// one isn't available (an unsigned build has no keychain entitlement).
protocol SidecarKeychain {
    func add(_ attributes: [String: Any]) -> OSStatus
    func update(_ query: [String: Any], _ attributes: [String: Any]) -> OSStatus
    func copyMatching(_ query: [String: Any], result: inout CFTypeRef?) -> OSStatus
    func delete(_ query: [String: Any]) -> OSStatus
}

struct SystemSidecarKeychain: SidecarKeychain {

    func add(_ attributes: [String: Any]) -> OSStatus {
        SecItemAdd(attributes as CFDictionary, nil)
    }

    func update(_ query: [String: Any], _ attributes: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    }

    func copyMatching(_ query: [String: Any], result: inout CFTypeRef?) -> OSStatus {
        SecItemCopyMatching(query as CFDictionary, &result)
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        SecItemDelete(query as CFDictionary)
    }
}

final class SidecarKeychainStore: NSObject, SdkSidecarKeyStoreProtocol {

    /// What the store is held to.
    struct Settings {
        /// the longest value it keeps or reads back, in bytes of its base64
        /// text. The core's are each well under a kilobyte, so this refuses
        /// only a damaged item
        var valueMaxByteCount: Int

        static func `default`() -> Settings {
            Settings(valueMaxByteCount: 64 * 1024)
        }
    }

    static let service = "network.ur.sidecar"
    /// the Info.plist key of the app's own group (URnetwork-Info.plist)
    static let accessGroupInfoKey = "URSidecarKeychainAccessGroup"

    private let keychain: SidecarKeychain
    private let accessGroup: String?
    private let service: String
    private let settings: Settings

    init(
        keychain: SidecarKeychain = SystemSidecarKeychain(),
        accessGroup: String? = SidecarKeychainStore.bundleAccessGroup(),
        service: String = SidecarKeychainStore.service,
        settings: Settings = .default()
    ) {
        self.keychain = keychain
        self.accessGroup = accessGroup
        self.service = service
        self.settings = settings
    }

    /// The group as this build names it, or nil for none. With no group an add
    /// would land in the entitlements' first one, which the tunnel extension
    /// shares, so the store then answers Failed instead.
    static func bundleAccessGroup(_ bundle: Bundle = .main) -> String? {
        guard let accessGroup = bundle.object(forInfoDictionaryKey: accessGroupInfoKey) as? String,
              !accessGroup.isEmpty,
              !accessGroup.contains("$(") else {
            return nil
        }
        return accessGroup
    }

    /// What finds the item of a name, and only that.
    private func identity(_ name: String?) -> [String: Any]? {
        guard let accessGroup, !accessGroup.isEmpty, let name, !name.isEmpty else {
            return nil
        }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: name,
            kSecAttrAccessGroup as String: accessGroup,
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrSynchronizable as String: false,
        ]
    }

    // MARK: SdkSidecarKeyStoreProtocol

    func putSecret(_ name: String?, valueBase64: String?) -> Int32 {
        guard let query = identity(name), let valueBase64,
              valueBase64.utf8.count <= settings.valueMaxByteCount else {
            return SdkSidecarKeyStoreFailed
        }
        let value: [String: Any] = [
            kSecValueData as String: Data(valueBase64.utf8),
            // the app may run before the person has the phone in hand again,
            // never before its first unlock
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = keychain.update(query, value)
        guard status == errSecItemNotFound else {
            return Self.writeStatus(status)
        }
        return Self.writeStatus(keychain.add(query.merging(value) { $1 }))
    }

    func getSecret(_ name: String?) -> SdkSidecarSecret? {
        let secret = SdkSidecarSecret()
        // "Failed" until the item says otherwise
        secret.status = SdkSidecarSecretFailed
        guard var query = identity(name) else {
            return secret
        }
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        switch keychain.copyMatching(query, result: &result) {
        case errSecSuccess:
            guard let data = result as? Data, data.count <= settings.valueMaxByteCount,
                  let valueBase64 = String(data: data, encoding: .utf8) else {
                return secret
            }
            secret.valueBase64 = valueBase64
            secret.status = SdkSidecarSecretPresent
        case errSecItemNotFound:
            secret.status = SdkSidecarSecretAbsent
        case errSecInteractionNotAllowed:
            secret.status = SdkSidecarSecretLocked
        default:
            break
        }
        return secret
    }

    func deleteSecret(_ name: String?) -> Int32 {
        guard let query = identity(name) else {
            return SdkSidecarKeyStoreFailed
        }
        let status = keychain.delete(query)
        return status == errSecItemNotFound ? SdkSidecarKeyStoreOk : Self.writeStatus(status)
    }

    private static func writeStatus(_ status: OSStatus) -> Int32 {
        switch status {
        case errSecSuccess:
            return SdkSidecarKeyStoreOk
        case errSecInteractionNotAllowed:
            return SdkSidecarKeyStoreLocked
        default:
            return SdkSidecarKeyStoreFailed
        }
    }
}
