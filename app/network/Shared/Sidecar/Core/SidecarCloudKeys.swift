//
//  SidecarCloudKeys.swift
//  URnetwork
//
//  The keys of the person's own cloud machines (sdk, sidecar_cloud_key.go): a
//  P-256 key each, made in the Secure Enclave, which signs and never gives it
//  out. The kept sign-in to the cloud uses it in the background, so it asks
//  for no face or finger.
//

#if os(iOS)
import Foundation
import Security
import URnetworkSdk

final class SidecarCloudKeys: NSObject, SdkSidecarCloudKeyHostProtocol {
    private let lock = NSLock()

    /// Empty where there is none and `create` isn't set.
    func cloudPublicKey(_ stackId: String?, create: Bool) throws -> Data {
        try lock.withLock {
            let tag = try Self.tag(of: stackId)
            if let key = try Self.key(tag) {
                return try Self.publicKey(of: key)
            }
            return create ? try Self.publicKey(of: Self.make(tag)) : Data()
        }
    }

    func cloudSign(_ stackId: String?, digest: Data?) throws -> Data {
        guard let digest, digest.count == 32, let key = try Self.key(Self.tag(of: stackId)) else {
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
            let status = SecItemDelete(Self.query(try Self.tag(of: stackId)) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain(status) }
        }
    }

    enum Failure: Error, Equatable {
        case notAMachine
        case noKey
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

    private static func query(_ tag: Data) -> [CFString: Any] {
        [
            kSecClass: kSecClassKey,
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrApplicationTag: tag,
        ]
    }

    private static func key(_ tag: Data) throws -> SecKey? {
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query(tag).merging([kSecReturnRef: true]) { $1 } as CFDictionary, &found)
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

    private static func make(_ tag: Data) throws -> SecKey {
        var error: Unmanaged<CFError>?
        // readable once the phone was unlocked, and never in a backup or on
        // another device
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, .privateKeyUsage, &error
        ) else { throw failure(error) }
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits: 256,
            kSecAttrTokenID: kSecAttrTokenIDSecureEnclave,
            kSecPrivateKeyAttrs: [
                kSecAttrIsPermanent: true,
                kSecAttrApplicationTag: tag,
                kSecAttrAccessControl: access,
            ] as [CFString: Any],
        ]
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else { throw failure(error) }
        return key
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
#endif
