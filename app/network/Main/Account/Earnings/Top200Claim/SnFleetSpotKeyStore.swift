//
//  SnFleetSpotKeyStore.swift
//  URnetwork
//
//  The SDK's secret store for a Top 200 spot's key (sdk SnFleetClaimStore): one
//  Keychain generic password per network id, beside the payout key's item, in
//  the same group and with the same protection (BittensorLocalKeyStore). Only
//  the app has that group, so the tunnel extension and the widgets can't read
//  it, and both Mac builds name the same one, so they see the same key. It lives
//  on this device: not in backups, not synced, not migrated. It outlives a
//  logout, and goes with the account.
//
//  A spot is registered to this key and costs TAO, so a second key would cost it
//  again. "" therefore means one thing only: the Keychain answered that there is
//  no item. Anything else that isn't the key says it can't be read now.
//
//  This file holds no decisions and never logs. The sdk calls it on its own
//  goroutines; the app's one call, forgetNetwork, runs on the payout key store's
//  queue, since a Keychain call can block for seconds.
//

import Foundation
import Security
import URnetworkSdk

final class SnFleetSpotKeyStore: NSObject, SdkSnFleetClaimStoreProtocol {

    static let shared = SnFleetSpotKeyStore()

    static let keychainService = "network.ur.sn-fleet-hotkey"

    private let keychain: BittensorKeychain
    private let accessGroup: String?
    /// the network's payout key, which the claim signs with when it is here
    private let payoutKey: BittensorLocalKeyStore

    init(
        keychain: BittensorKeychain = SystemBittensorKeychain(),
        accessGroup: String? = BittensorLocalKeyStore.bundleAccessGroup(),
        payoutKey: BittensorLocalKeyStore = .shared
    ) {
        self.keychain = keychain
        self.accessGroup = accessGroup
        self.payoutKey = payoutKey
    }

    /// What finds the network's item, and only that. Nil without a group: an
    /// add would then land in the group the tunnel extension shares.
    private func identity(_ networkId: String?) -> [String: Any]? {
        guard let accessGroup, !accessGroup.isEmpty, let networkId, !networkId.isEmpty else {
            return nil
        }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.keychainService,
            kSecAttrAccount as String: networkId,
            kSecAttrAccessGroup as String: accessGroup,
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrSynchronizable as String: false,
        ]
    }

    // MARK: SdkSnFleetClaimStoreProtocol

    func loadSnFleetHotkeySeed(_ networkId: String?) -> String {
        guard var query = identity(networkId) else {
            return SdkBittensorLocalKeyStoreUnavailable
        }
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        switch keychain.copyMatching(query, result: &result) {
        case errSecSuccess:
            // an item that holds nothing readable is not "no key"
            guard let data = result as? Data, let seedHex = String(data: data, encoding: .utf8), !seedHex.isEmpty else {
                return SdkBittensorLocalKeyStoreUnavailable
            }
            return seedHex
        case errSecItemNotFound:
            return ""
        default:
            return SdkBittensorLocalKeyStoreUnavailable
        }
    }

    func saveSnFleetHotkeySeed(_ networkId: String?, seedHex: String?) -> Bool {
        guard let seedHex, !seedHex.isEmpty, var attributes = identity(networkId) else {
            return false
        }
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        attributes[kSecValueData as String] = Data(seedHex.utf8)
        // an add never replaces: errSecDuplicateItem is a refusal
        guard keychain.add(attributes) == errSecSuccess else {
            return false
        }
        return loadSnFleetHotkeySeed(networkId) == seedHex
    }

    func loadSnFleetColdkeyPhrase(_ networkId: String?) -> String {
        payoutKey.keyPhrase(networkId)
    }

    // MARK: the account's deletion

    /// Removes the network's spot key after an account deletion. True once it
    /// is gone, or when there was none.
    @discardableResult
    func forgetNetwork(networkId: String?) -> Bool {
        guard let query = identity(networkId) else {
            return false
        }
        switch keychain.delete(query) {
        case errSecSuccess, errSecItemNotFound:
            return true
        default:
            return false
        }
    }
}
