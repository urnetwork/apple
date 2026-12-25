// SPDX-License-Identifier: MPL-2.0
//
//  TunnelProfileSecretStore.swift
//  URnetwork
//
//  The app's half of the store of the secrets the tunnel profile no longer
//  carries (TunnelProfileSecrets.swift): one item per instance in the data
//  protection keychain, in the access group the app shares only with its
//  packet tunnel extension (URSharedKeychainAccessGroup), on this device
//  only, readable after the first unlock. The data protection keychain is
//  asked for on macOS too, where an item of the file based login keychain
//  would go by an access list instead of the group. The direct-download
//  build does not use it: its system extension keeps its own copy of what
//  the app hands over. The keychain calls run on the keychain queue only
//  (TunnelKeychain, test-main-actor-keychain_test.go).
//

import Foundation
import Security

enum TunnelProfileSecretStore {
    private static let accessGroupInfoKey = "URSharedKeychainAccessGroup"

    /// Keeps `secrets` as the instance's, over any it had.
    @discardableResult
    static func save(_ secrets: TunnelProfileSecrets) -> Bool {
        guard let data = secrets.encode(),
              let query = identityQuery(account: TunnelProfileSecrets.keychainAccount(instanceId: secrets.instanceId)) else {
            return false
        }
        let updateStatus = SecItemUpdate(
            query as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        if updateStatus == errSecSuccess {
            return true
        }
        guard updateStatus == errSecItemNotFound else {
            print("[TunnelProfileSecretStore]keychain update failed: \(updateStatus)")
            return false
        }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            print("[TunnelProfileSecretStore]keychain add failed: \(addStatus)")
            return false
        }
        return true
    }

    /// Keeps the secrets a profile of an earlier build carried, unless the
    /// instance has some already: those were kept by this build, for the
    /// app's current session.
    @discardableResult
    static func saveIfMissing(_ secrets: TunnelProfileSecrets) -> Bool {
        if load(instanceId: secrets.instanceId) != nil {
            return true
        }
        return save(secrets)
    }

    static func load(instanceId: String) -> TunnelProfileSecrets? {
        guard var query = identityQuery(account: TunnelProfileSecrets.keychainAccount(instanceId: instanceId)) else {
            return nil
        }
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let secrets = TunnelProfileSecrets.decode(data),
              secrets.instanceId == instanceId else {
            return nil
        }
        return secrets
    }

    /// Points the instance's secrets at a fresher sign-in token, as the
    /// profile's was kept fresh before: true when they have it now.
    @discardableResult
    static func saveByJwt(_ byJwt: String, instanceId: String) -> Bool {
        guard var secrets = load(instanceId: instanceId) else {
            return false
        }
        guard secrets.byJwt != byJwt else {
            return true
        }
        secrets.byJwt = byJwt
        return save(secrets)
    }

    static func clear() {
        guard let query = identityQuery() else { return }
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            print("[TunnelProfileSecretStore]keychain delete failed: \(status)")
        }
    }

    private static func identityQuery(account: String? = nil) -> [String: Any]? {
        guard let accessGroup = Bundle.main.object(
            forInfoDictionaryKey: accessGroupInfoKey
        ) as? String, !accessGroup.isEmpty else {
            return nil
        }
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: TunnelProfileSecrets.keychainService,
            kSecAttrAccessGroup as String: accessGroup,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let account {
            query[kSecAttrAccount as String] = account
        }
        return query
    }
}
