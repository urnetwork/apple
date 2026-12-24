//
//  SidecarCloudKeys.swift
//  URnetwork
//
//  The keys of the person's own cloud machines (sdk, sidecar_cloud_key.go): a
//  P-256 key each, made in the Secure Enclave, which signs and never gives it
//  out. A Mac without one keeps it in the Keychain, which doesn't give it out
//  either. The kept sign-in to the cloud uses it in the background, so it asks
//  for no face or finger. They are in the app's own Keychain group, as the
//  sidecar's secrets are (SidecarKeychainStore), and the sdk calls this on
//  goroutines of its own, never on the main actor.
//

import CryptoKit
import Foundation
import Security
import URnetworkSdk

final class SidecarCloudKeys: NSObject, SdkSidecarCloudKeyHostProtocol {
    private let lock = NSLock()
    private let keychain: SidecarKeychain
    private let accessGroup: String?

    init(
        keychain: SidecarKeychain = SystemSidecarKeychain(),
        accessGroup: String? = SidecarKeychainStore.bundleAccessGroup()
    ) {
        self.keychain = keychain
        self.accessGroup = accessGroup
    }

    /// Empty where there is none and `create` isn't set.
    func cloudPublicKey(_ stackId: String?, create: Bool) throws -> Data {
        try lock.withLock {
            let query = try self.query(of: stackId)
            if let key = try key(query) {
                return try Self.publicKey(of: key)
            }
            return create ? try Self.publicKey(of: make(query)) : Data()
        }
    }

    func cloudSign(_ stackId: String?, digest: Data?) throws -> Data {
        guard let digest, digest.count == 32, let key = try key(self.query(of: stackId)) else {
            throw Failure.noKey
        }
        var error: Unmanaged<CFError>?
        // the digest comes made, so the key signs it as it is
        guard let signature = SecKeyCreateSignature(
            key, .ecdsaSignatureDigestX962SHA256, digest as CFData, &error
        ) else { throw Self.failure(error) }
        return signature as Data
    }

    func cloudDeleteKey(_ stackId: String?) throws {
        try lock.withLock {
            let status = keychain.delete(try self.query(of: stackId))
            guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain(status) }
        }
    }

    enum Failure: Error, Equatable {
        case notAMachine
        case noKey
        /// this build names no Keychain group of the app's own
        case noGroup
        case keychain(OSStatus)
    }

    /// The keychain's name for a machine's key, by the machine's id alone.
    static func tag(of stackId: String?) throws -> Data {
        guard let stackId, stackId.count == 36,
              stackId.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) || $0 == 45 })
        else { throw Failure.notAMachine }
        return Data("network.ur.sidecar.cloud.\(stackId)".utf8)
    }

    /// A P-256 point as the public key's PKIX form, which the sdk reads.
    static func pkix(point: Data) -> Data {
        Data([
            0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, 0x06, 0x08, 0x2a, 0x86, 0x48,
            0xce, 0x3d, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00,
        ]) + point
    }

    /// What finds the key of a machine, and only that. With no group a key
    /// would land in the entitlements' first one, which the tunnel extension
    /// shares, so there is none then.
    func query(of stackId: String?) throws -> [String: Any] {
        let tag = try Self.tag(of: stackId)
        guard let accessGroup, !accessGroup.isEmpty else { throw Failure.noGroup }
        return [
            kSecClass as String: kSecClassKey,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrApplicationTag as String: tag,
            kSecAttrAccessGroup as String: accessGroup,
            // a Mac's other keychain knows no groups
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    private func key(_ query: [String: Any]) throws -> SecKey? {
        var found: CFTypeRef?
        let status = keychain.copyMatching(query.merging([kSecReturnRef as String: true]) { $1 }, result: &found)
        switch status {
        case errSecSuccess:
            guard let found, CFGetTypeID(found) == SecKeyGetTypeID() else { throw Failure.noKey }
            return (found as! SecKey)
        case errSecItemNotFound:
            return nil
        default:
            throw Failure.keychain(status)
        }
    }

    private func make(_ query: [String: Any]) throws -> SecKey {
        var error: Unmanaged<CFError>?
        let isInEnclave = Self.hasEnclave
        // readable once the device was unlocked, and never in a backup or on
        // another device
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, isInEnclave ? .privateKeyUsage : [], &error
        ) else { throw Self.failure(error) }
        guard let key = SecKeyCreateRandomKey(
            Self.attributes(query, access: access, isInEnclave: isInEnclave) as CFDictionary, &error
        ) else { throw Self.failure(error) }
        return key
    }

    /// Every iPhone that runs this app has one, and so has a Mac but for some
    /// with an Intel processor.
    private static var hasEnclave: Bool {
        #if os(iOS)
        return true
        #else
        return SecureEnclave.isAvailable
        #endif
    }

    /// What makes the key that `query` finds.
    static func attributes(
        _ query: [String: Any], access: SecAccessControl, isInEnclave: Bool = true
    ) -> [String: Any] {
        var attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecUseDataProtectionKeychain as String: true,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrIsExtractable as String: false,
                kSecAttrApplicationTag as String: query[kSecAttrApplicationTag as String] ?? Data(),
                kSecAttrAccessGroup as String: query[kSecAttrAccessGroup as String] ?? "",
                kSecAttrAccessControl as String: access,
            ] as [String: Any],
        ]
        if isInEnclave {
            attributes[kSecAttrTokenID as String] = kSecAttrTokenIDSecureEnclave
        }
        return attributes
    }

    private static func publicKey(of key: SecKey) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let publicKey = SecKeyCopyPublicKey(key),
              let point = SecKeyCopyExternalRepresentation(publicKey, &error)
        else { throw failure(error) }
        return pkix(point: point as Data)
    }

    private static func failure(_ error: Unmanaged<CFError>?) -> Error {
        error?.takeRetainedValue() ?? Failure.noKey
    }
}
