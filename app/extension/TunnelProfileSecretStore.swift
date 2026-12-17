// SPDX-License-Identifier: MPL-2.0
//
//  TunnelProfileSecretStore.swift
//  URnetwork
//
//  The extension's half of the store of the secrets the tunnel profile no
//  longer carries (TunnelProfileSecrets.swift), which gives a start the
//  configuration it reads: the profile's, with the secrets.
//
//  The app extension (iOS, the App Store Mac app) reads the item the app
//  saves before it saves the profile: one per instance in the data protection
//  keychain, in the access group only the app and its extension have
//  (URSharedKeychainAccessGroup).
//
//  The system extension (direct download) runs as root and never reads the
//  user's keychain. It keeps what the app hands over (the start options, an
//  in-place session restart or rpc session, a profile of an earlier build) in
//  the System keychain: only root can write it, and an item it adds trusts
//  only the system extension that made it. The System keychain is opened by
//  its path (SecKeychainOpen, deprecated but the only way to name it), so the
//  items never land in another keychain. The tokens the system extension
//  rotates itself are kept there too (keepByJwt), so a start the system makes
//  without the app reads the newest it had.
//
//  Calls block on securityd, so they run on the provider's own start and
//  message paths, never on a packet path.
//

import Foundation
import Security

enum TunnelProfileSecretStore {
    /// `configuration` (the profile's, or an in-place session restart's) with
    /// the secrets a start reads: its own when it carries them (a profile of
    /// an earlier build, a restart), else the ones the app handed over in
    /// `options` (direct download), else the ones kept for its instance.
    /// Unchanged when none are found: the start then fails on the missing
    /// sign-in token, as it did on a profile without one.
    static func startConfiguration(
        _ configuration: [String: Any]?,
        options: [String: NSObject]?
    ) -> [String: Any]? {
        guard let configuration,
              let instanceId = configuration["instance_id"] as? String,
              !instanceId.isEmpty else {
            return configuration
        }
        if let carried = TunnelProfileSecrets.from(configuration: configuration) {
            #if DIRECT_DOWNLOAD
            // kept for the starts the system makes without the app, once the
            // app has taken the secrets out of the profile
            save(carried)
            #endif
            return configuration
        }
        #if DIRECT_DOWNLOAD
        if let handed = TunnelProfileSecrets.from(startOptions: options, instanceId: instanceId) {
            save(handed)
            return handed.startConfiguration(configuration)
        }
        #endif
        guard let kept = load(instanceId: instanceId) else {
            return configuration
        }
        if let profileDigest = configuration[TunnelProfileSecrets.rpcServerPemSha256Key] as? String,
           profileDigest != kept.rpcServerPemSha256 {
            // the app keeps the secrets before it saves the profile: a profile
            // save that failed after it leaves the newer secrets, which match
            // the app's current session
            print("[TunnelProfileSecretStore]kept rpc session differs from the profile's")
        }
        return kept.startConfiguration(configuration)
    }

    /// A new rpc session the app served in place (TunnelRpcSessionRequest):
    /// the system extension keeps it for its next start. The app extension's
    /// app keeps it itself.
    static func keepRpcServerPem(_ rpcServerPem: String, instanceId: String) {
        #if DIRECT_DOWNLOAD
        guard var secrets = load(instanceId: instanceId), secrets.rpcServerPem != rpcServerPem else {
            return
        }
        secrets.rpcServerPem = rpcServerPem
        save(secrets)
        #endif
    }

    /// A sign-in token the system extension rotated itself, kept for its next
    /// start. The app extension's tokens go to the shared history
    /// (SharedTunnelJwtStore).
    @discardableResult
    static func keepByJwt(_ byJwt: String, instanceId: String) -> Bool {
        #if DIRECT_DOWNLOAD
        guard var secrets = load(instanceId: instanceId) else {
            return false
        }
        guard secrets.byJwt != byJwt else {
            return true
        }
        secrets.byJwt = byJwt
        return save(secrets)
        #else
        return true
        #endif
    }

    /// Every instance's secrets, at a sign-out.
    static func clear() {
        guard let query = identityQuery(account: nil, adding: false) else { return }
        // a file based keychain deletes one match a call
        for _ in 0..<64 {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess else { return }
        }
    }

    @discardableResult
    private static func save(_ secrets: TunnelProfileSecrets) -> Bool {
        let account = TunnelProfileSecrets.keychainAccount(instanceId: secrets.instanceId)
        guard let data = secrets.encode(),
              let query = identityQuery(account: account, adding: false),
              var add = identityQuery(account: account, adding: true) else {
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
        add[kSecValueData as String] = data
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            print("[TunnelProfileSecretStore]keychain add failed: \(addStatus)")
            return false
        }
        return true
    }

    private static func load(instanceId: String) -> TunnelProfileSecrets? {
        guard var query = identityQuery(
            account: TunnelProfileSecrets.keychainAccount(instanceId: instanceId),
            adding: false
        ) else {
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

    /// The items' query: `adding` names the keychain an add goes to, else the
    /// keychains a search, update or delete looks in.
    private static func identityQuery(account: String?, adding: Bool) -> [String: Any]? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: TunnelProfileSecrets.keychainService,
        ]
        #if DIRECT_DOWNLOAD && os(macOS)
        var systemKeychain: SecKeychain?
        guard SecKeychainOpen("/Library/Keychains/System.keychain", &systemKeychain) == errSecSuccess,
              let systemKeychain else {
            return nil
        }
        if adding {
            query[kSecUseKeychain as String] = systemKeychain
        } else {
            query[kSecMatchSearchList as String] = [systemKeychain]
        }
        #else
        guard let accessGroup = Bundle.main.object(
            forInfoDictionaryKey: "URSharedKeychainAccessGroup"
        ) as? String, !accessGroup.isEmpty else {
            return nil
        }
        query[kSecAttrAccessGroup as String] = accessGroup
        query[kSecUseDataProtectionKeychain as String] = true
        if adding {
            // this device only, readable after the first unlock, as the app
            // saves it
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        }
        #endif
        if let account {
            query[kSecAttrAccount as String] = account
        }
        return query
    }
}
