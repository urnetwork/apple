//
//  SidecarPresenceKeys.swift
//  URnetwork
//
//  This device's presence keys in its Secure Enclave (the sdk's
//  SidecarPresenceKeyHost, DESIGN.md 16.6's ecdsa-p256-sha256): what lets an
//  iPhone, an iPad or a Mac approve what the network records. The sdk decides
//  which key signs what and when one is made or removed. This makes, finds,
//  uses and drops the key of a name, and says plainly how each went.
//
//  - A key is made inside the chip and never leaves it: no copy, no backup, no
//    sync. On a phone it is there only while the phone has a passcode.
//  - Each signature asks the person anew, with their face, their finger, or
//    the passcode or password. A yes counts for that one act, since each has a
//    context of its own.
//
//  A Mac without a Secure Enclave makes none, and another device approves. The
//  sdk calls this on its own threads, and a signature waits for the person. It
//  never logs.
//

import CryptoKit
import CryptoTokenKit
import Foundation
import LocalAuthentication
import Security
import URnetworkSdk

/// The calls over the device's security chip, so a test can stand a software
/// key in for it.
protocol SidecarPresenceChip {
    /// the device has a chip that keeps keys
    var isThere: Bool { get }
    /// why the device can't check who holds it, nil when it can
    func personCheckRefusal() -> Error?
    /// Makes a key and answers its public point.
    func create(_ name: String) throws -> Data
    func has(_ name: String) throws -> Bool
    /// Asks the person, for `reason`, and signs the SHA-256 of `message`.
    /// `context` is this act's own, and its end takes the prompt away.
    func sign(_ name: String, _ message: Data, reason: String, in context: LAContext) throws -> Data
    /// `has` says whether it went.
    func remove(_ name: String)
}

struct SecureEnclavePresenceChip: SidecarPresenceChip {
    /// the app's own group, as SidecarKeychainStore's items
    let accessGroup: String

    #if os(macOS)
    /// as ur keeps its own on a Mac: there is no word that a login password
    /// was taken away, and each use asks for one
    private static let accessible = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    #else
    private static let accessible = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
    #endif

    var isThere: Bool { SecureEnclave.isAvailable }

    func personCheckRefusal() -> Error? {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) ? nil : error ?? LAError(.passcodeNotSet)
    }

    /// What finds the key of a name, and only that.
    private func identity(_ name: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassKey,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecAttrTokenID as String: kSecAttrTokenIDSecureEnclave,
            kSecAttrApplicationTag as String: Data(name.utf8),
            kSecAttrAccessGroup as String: accessGroup,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    func create(_ name: String) throws -> Data {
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
                kSecAttrApplicationTag as String: Data(name.utf8),
                kSecAttrAccessGroup as String: accessGroup,
                kSecAttrAccessControl as String: access,
            ] as [String: Any],
        ]
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else { throw Self.taken(error) }
        guard let publicKey = SecKeyCopyPublicKey(key) else { throw Self.failure(errSecInvalidKeyRef) }
        guard let point = SecKeyCopyExternalRepresentation(publicKey, &error) else { throw Self.taken(error) }
        return point as Data
    }

    func has(_ name: String) throws -> Bool {
        // it asks for nothing of the key, so nobody is asked for anything
        let status = SecItemCopyMatching(identity(name) as CFDictionary, nil)
        switch status {
        case errSecSuccess: return true
        case errSecItemNotFound: return false
        default: throw Self.failure(status)
        }
    }

    func sign(_ name: String, _ message: Data, reason: String, in context: LAContext) throws -> Data {
        context.touchIDAuthenticationAllowableReuseDuration = 0
        context.localizedReason = reason
        defer { context.invalidate() }
        var query = identity(name)
        query[kSecReturnRef as String] = true
        query[kSecUseAuthenticationContext as String] = context
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let item, CFGetTypeID(item) == SecKeyGetTypeID() else {
            throw Self.failure(status == errSecSuccess ? errSecInvalidKeyRef : status)
        }
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(
            item as! SecKey, .ecdsaSignatureMessageX962SHA256, message as CFData, &error
        ) else { throw Self.taken(error) }
        return signature as Data
    }

    func remove(_ name: String) {
        SecItemDelete(identity(name) as CFDictionary)
    }

    private static func taken(_ error: Unmanaged<CFError>?) -> Error {
        error?.takeRetainedValue() ?? failure(errSecInternalError)
    }

    private static func failure(_ status: OSStatus) -> Error {
        NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
}

final class SidecarPresenceKeys: NSObject, SdkSidecarPresenceKeyHostProtocol {
    private let chip: SidecarPresenceChip
    /// what the system's prompt says of an act and what it is about
    private let reason: (_ actId: String, _ subjectId: String) -> String

    init(chip: SidecarPresenceChip, reason: @escaping (_ actId: String, _ subjectId: String) -> String) {
        self.chip = chip
        self.reason = reason
    }

    /// This device can keep an approval key at all, whether or not it has one.
    static let isSupported = SecureEnclave.isAvailable && SidecarKeychainStore.bundleAccessGroup() != nil

    /// The signers this build gives its sidecar, nil where the build names no
    /// keychain group of its own: another device approves then.
    static func signers() -> SdkSidecarPresenceSignerSourceProtocol? {
        guard let accessGroup = SidecarKeychainStore.bundleAccessGroup() else { return nil }
        return SdkNewSidecarPresenceKeySigners(SidecarPresenceKeys(
            chip: SecureEnclavePresenceChip(accessGroup: accessGroup),
            reason: PresenceWords.reason
        ))
    }

    // MARK: SdkSidecarPresenceKeyHostProtocol

    func presenceKeyReady() -> String {
        guard chip.isThere else { return SdkSidecarPresenceKeyUnsupported }
        return chip.personCheckRefusal().map(Self.statusId) ?? SdkSidecarPresenceKeyOk
    }

    func createPresenceKey(_ name: String?) -> SdkSidecarPresenceKeyAnswer? {
        answer(name) { try chip.create($0) }
    }

    func findPresenceKey(_ name: String?) -> String {
        guard let name, !name.isEmpty else { return SdkSidecarPresenceKeyFailed }
        do {
            return try chip.has(name) ? SdkSidecarPresenceKeyOk : SdkSidecarPresenceKeyLost
        } catch {
            return SdkSidecarPresenceKeyFailed
        }
    }

    func sign(withPresenceKey name: String?, actId: String?, subjectId: String?, message: Data?) -> SdkSidecarPresenceKeyAnswer? {
        guard let message, !message.isEmpty else {
            return SdkNewSidecarPresenceKeyAnswer(SdkSidecarPresenceKeyFailed, nil)
        }
        let reason = reason(actId ?? "", subjectId ?? "")
        // a context of this act's own: no earlier yes counts for it
        return answer(name) { try chip.sign($0, message, reason: reason, in: LAContext()) }
    }

    /// Whether it went is findPresenceKey's to say: the sdk calls a key removed
    /// here only once that no longer finds it.
    func removePresenceKey(_ name: String?) {
        guard let name, !name.isEmpty else { return }
        chip.remove(name)
    }

    private func answer(_ name: String?, _ value: (String) throws -> Data) -> SdkSidecarPresenceKeyAnswer? {
        guard let name, !name.isEmpty else {
            return SdkNewSidecarPresenceKeyAnswer(SdkSidecarPresenceKeyFailed, nil)
        }
        do {
            return SdkNewSidecarPresenceKeyAnswer(SdkSidecarPresenceKeyOk, try value(name))
        } catch {
            return SdkNewSidecarPresenceKeyAnswer(Self.statusId(error), nil)
        }
    }

    /// What an error of the system's is to the person. One not known here is a
    /// failure, never a refusal and never a lost key.
    static func statusId(_ error: Error) -> String {
        let error = error as NSError
        switch error.domain {
        case LAError.errorDomain:
            switch LAError.Code(rawValue: error.code) {
            case .userCancel, .userFallback, .systemCancel, .appCancel, .authenticationFailed:
                return SdkSidecarPresenceKeyRefused
            case .passcodeNotSet:
                return SdkSidecarPresenceKeyNoPasscode
            case .biometryLockout:
                return SdkSidecarPresenceKeyLockedOut
            default:
                break
            }
        case NSOSStatusErrorDomain:
            switch OSStatus(truncatingIfNeeded: error.code) {
            case errSecUserCanceled, errSecAuthFailed:
                return SdkSidecarPresenceKeyRefused
            case errSecItemNotFound:
                return SdkSidecarPresenceKeyLost
            default:
                break
            }
        case TKError.errorDomain:
            switch TKError.Code(rawValue: error.code) {
            case .canceledByUser, .authenticationFailed:
                return SdkSidecarPresenceKeyRefused
            case .objectNotFound:
                return SdkSidecarPresenceKeyLost
            default:
                break
            }
        default:
            break
        }
        // a signature's error may only wrap the one that says why
        if let cause = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return statusId(cause)
        }
        return SdkSidecarPresenceKeyFailed
    }
}
