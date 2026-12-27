// The tunnel's store of its forwarding keys (TunnelForwardKeyStore) over a
// keychain in memory. Nothing here reaches securityd or a real keychain.

import Foundation
import Security
import URnetworkExtensionSdk

final class MemoryKeychain: TunnelForwardKeychain {
    var items: [String: Data] = [:]
    /// the next answers' status, nil for the real one
    var status: OSStatus?
    var queries: [[String: Any]] = []

    private func name(_ query: [String: Any]) -> String {
        queries.append(query)
        return query[kSecAttrAccount as String] as? String ?? ""
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        let name = name(attributes)
        if let status { return status }
        guard items[name] == nil else { return errSecDuplicateItem }
        items[name] = attributes[kSecValueData as String] as? Data
        return errSecSuccess
    }

    func update(_ query: [String: Any], _ attributes: [String: Any]) -> OSStatus {
        let name = name(query)
        if let status { return status }
        guard items[name] != nil else { return errSecItemNotFound }
        items[name] = attributes[kSecValueData as String] as? Data
        return errSecSuccess
    }

    func copyMatching(_ query: [String: Any], result: inout CFTypeRef?) -> OSStatus {
        let name = name(query)
        if let status { return status }
        guard let data = items[name] else { return errSecItemNotFound }
        result = data as CFData
        return errSecSuccess
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        let name = name(query)
        if let status { return status }
        return items.removeValue(forKey: name) == nil ? errSecItemNotFound : errSecSuccess
    }
}

var checks = 0
func check(_ passes: Bool, _ words: String) {
    guard passes else {
        print("failed: \(words)")
        exit(1)
    }
    checks += 1
}

let group = "TEAM.network.ur.extension"
let place = TunnelForwardKeyStore.Place(
    find: [kSecAttrAccessGroup as String: group],
    add: [
        kSecAttrAccessGroup as String: group,
        kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
)
let keychain = MemoryKeychain()
let store = TunnelForwardKeyStore(keychain: keychain, place: { place })

check(store.getSecret("a")?.status == SdkSidecarForwardSecretAbsent, "nothing is there at first")
check(store.putSecret("a", valueBase64: "b25l") == SdkSidecarForwardKeyStoreOk, "a value is kept")
check(store.getSecret("a")?.valueBase64 == "b25l", "it is read back")
check(store.putSecret("a", valueBase64: "dHdv") == SdkSidecarForwardKeyStoreOk, "another replaces it")
check(store.getSecret("a")?.valueBase64 == "dHdv" && keychain.items.count == 1, "one item a name")
check(keychain.queries.allSatisfy { $0[kSecAttrAccessGroup as String] as? String == group }, "in the extension's group alone")

// never Absent where the keychain can't say: the sdk would make new keys
keychain.status = errSecInteractionNotAllowed
check(store.getSecret("a")?.status == SdkSidecarForwardSecretLocked, "a locked keychain is Locked")
check(store.putSecret("a", valueBase64: "b25l") == SdkSidecarForwardKeyStoreLocked, "and keeps nothing")
check(store.deleteSecret("a") == SdkSidecarForwardKeyStoreLocked, "and deletes nothing")
keychain.status = errSecNotAvailable
check(store.getSecret("a")?.status == SdkSidecarForwardSecretFailed, "any other answer is Failed")
keychain.status = nil
check(store.getSecret("a")?.valueBase64 == "dHdv", "the item stood all along")

let count = keychain.queries.count
let nowhere = TunnelForwardKeyStore(keychain: keychain, place: { nil })
check(nowhere.getSecret("a")?.status == SdkSidecarForwardSecretFailed, "without a keychain of its own it fails")
check(nowhere.putSecret("b", valueBase64: "b25l") == SdkSidecarForwardKeyStoreFailed, "and writes nowhere")
check(store.putSecret("", valueBase64: "b25l") == SdkSidecarForwardKeyStoreFailed, "a value needs a name")
check(keychain.queries.count == count, "none of these asked the keychain")

check(store.deleteSecret("a") == SdkSidecarForwardKeyStoreOk, "it is deleted")
check(store.deleteSecret("a") == SdkSidecarForwardKeyStoreOk, "and deleting it again is no failure")

let support = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
defer { try? FileManager.default.removeItem(at: support) }
let folder = TunnelForwardKeyStore.stateFolder(in: support)
check(folder == support.appendingPathComponent("forwarding").path, "the folder is in the container")
let mode = try? FileManager.default.attributesOfItem(atPath: folder)[.posixPermissions] as? Int
check(mode == 0o700, "nobody else reads it")
let values = try? URL(fileURLWithPath: folder).resourceValues(forKeys: [.isExcludedFromBackupKey])
check(values?.isExcludedFromBackup == true, "and no backup has it")
check(TunnelForwardKeyStore.stateFolder(in: nil).isEmpty, "without a container there is no folder")

print("tunnel forward keys: \(checks) checks passed")
