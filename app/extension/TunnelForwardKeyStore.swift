//
//  TunnelForwardKeyStore.swift
//  URnetworkVPN
//
//  The secrets of the tunnel's own forwarding (the sdk's
//  SidecarForwardKeyStore, sidecar 18.6): the keys that make this device
//  reachable for the network's other devices, kept by the process that owns
//  the tunnel and by nobody else.
//
//  - The app extension (iPhone, iPad, the App Store's Mac app) keeps them in
//    the data protection keychain, in the extension's own group, its
//    application identifier: not in the group that it shares with the app
//    (URSharedKeychainAccessGroup). They stay on this device and are readable
//    after its first unlock.
//  - The system extension (direct download) runs as root, where that keychain
//    isn't. It keeps them in the System keychain, as TunnelProfileSecretStore
//    keeps the tunnel's: only root can write it, and an item trusts only the
//    system extension that made it.
//  - Absent is only ever the keychain saying that it has no such item: where
//    the sdk reads it, it may make new keys. A locked keychain is Locked, and
//    everything else is Failed, on which the forwarding waits and nothing is
//    changed.
//
//  The sdk calls it on its own goroutines, never on a packet's path. It never
//  logs.
//

import Foundation
import Security
import URnetworkExtensionSdk

/// The Keychain calls the store makes, so that a test can stand in.
protocol TunnelForwardKeychain {
    func add(_ attributes: [String: Any]) -> OSStatus
    func update(_ query: [String: Any], _ attributes: [String: Any]) -> OSStatus
    func copyMatching(_ query: [String: Any], result: inout CFTypeRef?) -> OSStatus
    func delete(_ query: [String: Any]) -> OSStatus
}

struct SystemTunnelForwardKeychain: TunnelForwardKeychain {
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

final class TunnelForwardKeyStore: NSObject, SdkSidecarForwardKeyStoreProtocol {
    static let service = "network.ur.forwarding"
    /// the extension's own group in its Info.plist. The system extension has
    /// none
    static let accessGroupInfoKey = "URForwardKeychainAccessGroup"
    /// the longest value it keeps or reads back, in bytes of its base64 text.
    /// The sdk's are each well under a kilobyte, so this refuses only a
    /// damaged item
    static let valueMaxByteCount = 64 * 1024

    private let keychain: TunnelForwardKeychain
    private let place: () -> Place?

    /// Which keychain, as the queries name it.
    struct Place {
        /// of a search, an update and a delete
        let find: [String: Any]
        /// of an add
        let add: [String: Any]
    }

    init(
        keychain: TunnelForwardKeychain = SystemTunnelForwardKeychain(),
        place: @escaping () -> Place? = { TunnelForwardKeyStore.ownPlace() }
    ) {
        self.keychain = keychain
        self.place = place
    }

    /// Nil where this build has no keychain of its own. An add without a group
    /// would land in the one that the app shares, so the store then fails.
    static func ownPlace(_ bundle: Bundle = .main) -> Place? {
        #if DIRECT_DOWNLOAD && os(macOS)
        // opened by its path (deprecated, but the only way to name it), so that
        // the items never land in another keychain
        var systemKeychain: SecKeychain?
        guard SecKeychainOpen("/Library/Keychains/System.keychain", &systemKeychain) == errSecSuccess,
              let systemKeychain else {
            return nil
        }
        return Place(
            find: [kSecMatchSearchList as String: [systemKeychain]], add: [kSecUseKeychain as String: systemKeychain]
        )
        #else
        guard let group = bundle.object(forInfoDictionaryKey: accessGroupInfoKey) as? String,
              !group.isEmpty, !group.contains("$(") else {
            return nil
        }
        let own: [String: Any] = [
            kSecAttrAccessGroup as String: group,
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrSynchronizable as String: false,
        ]
        let accessible = [kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as Any]
        return Place(find: own, add: own.merging(accessible) { $1 })
        #endif
    }

    private static func identity(_ name: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: name,
        ]
    }

    // MARK: SdkSidecarForwardKeyStoreProtocol

    func putSecret(_ name: String?, valueBase64: String?) -> Int32 {
        guard let name, !name.isEmpty, let valueBase64, !valueBase64.isEmpty,
              valueBase64.utf8.count <= Self.valueMaxByteCount, let place = place() else {
            return SdkSidecarForwardKeyStoreFailed
        }
        let value: [String: Any] = [kSecValueData as String: Data(valueBase64.utf8)]
        let identity = Self.identity(name)
        let status = keychain.update(identity.merging(place.find) { $1 }, value)
        guard status == errSecItemNotFound else {
            return Self.writeStatus(status)
        }
        return Self.writeStatus(keychain.add(identity.merging(place.add) { $1 }.merging(value) { $1 }))
    }

    func getSecret(_ name: String?) -> SdkSidecarForwardSecret? {
        let secret = SdkSidecarForwardSecret()
        // Failed until the item says otherwise
        secret.status = SdkSidecarForwardSecretFailed
        guard let name, !name.isEmpty, let place = place() else {
            return secret
        }
        var query = Self.identity(name).merging(place.find) { $1 }
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        switch keychain.copyMatching(query, result: &result) {
        case errSecSuccess:
            guard let data = result as? Data, !data.isEmpty, data.count <= Self.valueMaxByteCount,
                  let valueBase64 = String(data: data, encoding: .utf8) else {
                return secret
            }
            secret.valueBase64 = valueBase64
            secret.status = SdkSidecarForwardSecretPresent
        case errSecItemNotFound:
            secret.status = SdkSidecarForwardSecretAbsent
        case errSecInteractionNotAllowed:
            secret.status = SdkSidecarForwardSecretLocked
        default:
            break
        }
        return secret
    }

    func deleteSecret(_ name: String?) -> Int32 {
        guard let name, !name.isEmpty, let place = place() else {
            return SdkSidecarForwardKeyStoreFailed
        }
        let status = keychain.delete(Self.identity(name).merging(place.find) { $1 })
        return status == errSecItemNotFound ? SdkSidecarForwardKeyStoreOk : Self.writeStatus(status)
    }

    private static func writeStatus(_ status: OSStatus) -> Int32 {
        switch status {
        case errSecSuccess:
            return SdkSidecarForwardKeyStoreOk
        case errSecInteractionNotAllowed:
            return SdkSidecarForwardKeyStoreLocked
        default:
            return SdkSidecarForwardKeyStoreFailed
        }
    }

    // MARK: the folder

    /// Where the forwarding keeps its sealed files: in the extension's own
    /// container, not in the group that it shares with the app, on this device
    /// alone. "" where it can't be made: then the device sets no forwarding up.
    static func stateFolder(
        in support: URL? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    ) -> String {
        guard var folder = support?.appendingPathComponent("forwarding", isDirectory: true) else { return "" }
        do {
            var attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
            #if os(iOS)
            attributes[.protectionKey] = FileProtectionType.completeUntilFirstUserAuthentication
            #endif
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: attributes)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
        } catch {
            return ""
        }
        return folder.path
    }
}
