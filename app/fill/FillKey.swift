//
//  FillKey.swift
//  URnetworkFill
//
//  The device's key as the library asks for it (sdk, fillkit's DeviceKey): one
//  request asks the person once, and no earlier yes counts for it.
//

import Foundation
import LocalAuthentication
import Security
import URnetworkFillSdk

/// Unchecked: the library calls it on its own threads, one call at a time.
final class FillKey: NSObject, FillkitDeviceKeyProtocol, @unchecked Sendable {
    private let keys: FillKeys?
    private let reason: String
    private let lock = NSLock()
    /// the person's yes for this request, once there is one
    private var context: LAContext?
    private var isEnded = false

    /// `reason` is what the system's prompt says.
    init(_ keys: FillKeys?, reason: String) {
        self.keys = keys
        self.reason = reason
    }

    func publicKey() -> Data? {
        (try? keys?.unlockPoint()) ?? nil
    }

    func sharedSecret(_ peer: Data?) -> FillkitUnlocked? {
        guard let keys, let peer, let context = begin() else {
            return FillkitNewUnlocked(FillkitUnlockFailed, nil)
        }
        do {
            guard let secret = try keys.sharedSecret(with: peer, in: context) else {
                return FillkitNewUnlocked(FillkitUnlockNoKey, nil)
            }
            return FillkitNewUnlocked(FillkitUnlockOk, secret)
        } catch {
            // a no counts for this one question
            forget(context)
            return FillkitNewUnlocked(Self.statusId(error), nil)
        }
    }

    /// The request is over: a prompt that still stands goes.
    func end() {
        lock.withLock {
            isEnded = true
            context?.invalidate()
            context = nil
        }
    }

    private func begin() -> LAContext? {
        lock.withLock {
            guard !isEnded else { return nil }
            if let context { return context }
            let next = LAContext()
            next.touchIDAuthenticationAllowableReuseDuration = 0
            next.localizedReason = reason
            context = next
            return next
        }
    }

    private func forget(_ used: LAContext) {
        lock.withLock {
            used.invalidate()
            if context === used {
                context = nil
            }
        }
    }

    /// One not known here is a failure, never a no.
    static func statusId(_ error: Error) -> String {
        let error = error as NSError
        switch error.domain {
        case LAError.errorDomain:
            switch LAError.Code(rawValue: error.code) {
            case .userCancel, .userFallback, .systemCancel, .appCancel, .authenticationFailed:
                return FillkitUnlockCanceled
            case .biometryLockout:
                return FillkitUnlockLockedOut
            case .passcodeNotSet:
                return FillkitUnlockNoKey
            default:
                break
            }
        case NSOSStatusErrorDomain:
            switch OSStatus(truncatingIfNeeded: error.code) {
            case errSecUserCanceled, errSecAuthFailed:
                return FillkitUnlockCanceled
            case errSecItemNotFound:
                return FillkitUnlockNoKey
            default:
                break
            }
        default:
            break
        }
        // a key's error may only wrap the one that says why
        if let cause = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return statusId(cause)
        }
        return FillkitUnlockFailed
    }
}
