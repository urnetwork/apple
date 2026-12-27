//
//  FillShared.swift
//  URnetwork
//
//  What the app and its AutoFill extension share, and nothing else of either:
//  the folder with the sealed copy of the logins, the key it is sealed to, and
//  the app's word that something was saved. This file is compiled into both,
//  and neither of the sdk's frameworks is known here.
//
//  - The app group holds sealed files alone (sidecar's fill package). Anything
//    signed for the group can read them, and none of it opens them.
//  - The key is in this device's Secure Enclave, in a Keychain group of the two.
//    It never leaves the chip, and each use asks the person: their face, their
//    finger, or the passcode or password.
//  - Neither ever logs.
//

import Foundation
import LocalAuthentication
import Security

struct FillShared {
    /// the Info.plist key of the Keychain group that the app and the extension
    /// have together
    static let accessGroupInfoKey = "URFillKeychainAccessGroup"
    private static let folderName = "Fill"

    let accessGroup: String
    /// in the app group's container
    let folder: URL

    /// Nil where this build has no such Keychain group, or no app group.
    init?(
        accessGroup: String? = Bundle.main.object(forInfoDictionaryKey: FillShared.accessGroupInfoKey) as? String,
        container: URL? = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: DiagnosticsLogContract.appGroupIdentifier
        )
    ) {
        guard let accessGroup, !accessGroup.isEmpty, !accessGroup.contains("$("), let container else { return nil }
        self.accessGroup = accessGroup
        folder = container.appendingPathComponent(Self.folderName, isDirectory: true)
    }

    var keys: FillKeys { FillKeys(accessGroup: accessGroup) }

    /// Made by the app alone. Nothing in it is backed up.
    func makeFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    // MARK: the extension's word to the app

    /// The two Mac builds have an app group each, so neither hears the other's.
    private static var savedName: CFNotificationName {
        CFNotificationName("\(DiagnosticsLogContract.appGroupIdentifier).fill.saved" as CFString)
    }

    /// Something waits in the folder for the app. It carries nothing else, and
    /// anybody may post it: the app then looks, and finds what is there.
    static func tellSaved() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), savedName, nil, nil, true
        )
    }

    /// For the app's life. `heard` runs on the main thread.
    static func onSaved(_ heard: @escaping () -> Void) {
        let hearer = FillSavedHearer(heard)
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            // never let go of, as it is heard for as long as the app runs
            Unmanaged.passRetained(hearer).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                Unmanaged<FillSavedHearer>.fromOpaque(observer).takeUnretainedValue().heard()
            },
            savedName.rawValue, nil, .deliverImmediately
        )
    }
}

private final class FillSavedHearer {
    let heard: () -> Void

    init(_ heard: @escaping () -> Void) {
        self.heard = heard
    }
}

/// The two keys that the app and the extension share: the one that the copy of
/// the logins is sealed to, in the Secure Enclave, and a small one that says a
/// file in the folder is of one of the two. Each call may wait for securityd,
/// and a shared secret waits for the person: never on the main thread.
struct FillKeys {
    let accessGroup: String

    /// the items there are named as the app's other ones (SidecarKeychainStore)
    private static let service = "network.ur.sidecar"
    private static let stampName = "fill_shared"
    private static let tag = Data("network.ur.fill.unlock".utf8)

    #if os(macOS)
    /// a Mac says nothing of a login password that was taken away, and each use
    /// asks for one
    private static let accessible = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    #else
    /// it goes with the passcode
    private static let accessible = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
    #endif

    /// What finds the key, and only that.
    private var identity: [String: Any] {
        [
            kSecClass as String: kSecClassKey,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
            kSecAttrApplicationTag as String: Self.tag,
            kSecAttrAccessGroup as String: accessGroup,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    private func find(_ context: LAContext? = nil) throws -> SecKey? {
        var query = identity
        query[kSecReturnRef as String] = true
        if let context {
            query[kSecUseAuthenticationContext as String] = context
        }
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let item, CFGetTypeID(item) == SecKeyGetTypeID() else { throw Self.failure(errSecInvalidKeyRef) }
            return (item as! SecKey)
        case errSecItemNotFound:
            return nil
        default:
            throw Self.failure(status)
        }
    }

    /// The unlock key's public point, uncompressed, nil where there is no key. It
    /// asks nobody.
    func unlockPoint() throws -> Data? {
        try find().map(Self.point)
    }

    /// Makes the unlock key and answers its public point. For the app, where
    /// there is none.
    func createUnlockKey() throws -> Data {
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil, Self.accessible, [.privateKeyUsage, .userPresence], &error
        ) else { throw Self.taken(error) }
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
            kSecUseDataProtectionKeychain as String: true,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: Self.tag,
                kSecAttrAccessGroup as String: accessGroup,
                kSecAttrAccessControl as String: access,
            ] as [String: Any],
        ]
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else { throw Self.taken(error) }
        return try Self.point(key)
    }

    /// True once there is none.
    func removeUnlockKey() -> Bool {
        let status = SecItemDelete(identity as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    /// The small key, which the app made and keeps as its other secrets. For the
    /// extension. Nil where there is none, or none can be read now.
    func stampKey() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.stampName,
            kSecAttrAccessGroup as String: accessGroup,
            kSecUseDataProtectionKeychain as String: true,
            kSecAttrSynchronizable as String: false,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let text = item as? Data else {
            return nil
        }
        return Data(base64Encoded: text)
    }

    /// Asks the person with `context`'s words and answers X9.63's shared secret
    /// with `peer`, an uncompressed point; nil where there is no key. A context
    /// that the person said yes to isn't asked again.
    func sharedSecret(with peer: Data, in context: LAContext) throws -> Data? {
        guard let key = try find(context) else { return nil }
        var error: Unmanaged<CFError>?
        guard let peerKey = SecKeyCreateWithData(peer as CFData, [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits as String: 256,
        ] as CFDictionary, &error) else { throw Self.taken(error) }
        guard let secret = SecKeyCopyKeyExchangeResult(
            key, .ecdhKeyExchangeStandard, peerKey, [:] as CFDictionary, &error
        ) else { throw Self.taken(error) }
        return secret as Data
    }

    private static func point(_ key: SecKey) throws -> Data {
        guard let publicKey = SecKeyCopyPublicKey(key) else { throw failure(errSecInvalidKeyRef) }
        var error: Unmanaged<CFError>?
        guard let point = SecKeyCopyExternalRepresentation(publicKey, &error) else { throw taken(error) }
        return point as Data
    }

    private static func taken(_ error: Unmanaged<CFError>?) -> Error {
        error?.takeRetainedValue() ?? failure(errSecInternalError)
    }

    private static func failure(_ status: OSStatus) -> Error {
        NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
}
