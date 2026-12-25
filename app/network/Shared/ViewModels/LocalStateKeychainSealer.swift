//
//  LocalStateKeychainSealer.swift
//  URnetwork
//
//  A Mac's own sign-in, sealed (the sdk's LocalStateSealer, D-SDK-11). The app
//  keeps the sign-in in a file of its folder, .auth_state, which another
//  program of the same person could read, an agent's too. The sdk seals that
//  file under a key that is only in the app's own Keychain group, on this
//  device, never synced. A file from before is sealed at its first read, so
//  nobody signs in again.
//
//  - The app is the one process that opens this folder. The tunnel extension
//    has a folder of its own, and gets its credential over the tunnel's
//    settings.
//  - A locked or failing Keychain signs nobody out: the read fails, and the
//    app offers to try again (DeviceManager.storedAuthenticationStartupState).
//  - On an iPhone the app's folder is closed to every other app, and the file
//    stays as it is.
//
//  The sdk calls this under the local state's auth lock, on whichever thread
//  read or wrote the sign-in, and some of those are the main actor's. A
//  Keychain call can block for seconds, so a key is asked for once and then
//  kept in memory, beside the sign-in that it opens. The startup's read, off
//  the main actor, is the first.
//

#if os(macOS)

import Foundation
import URnetworkSdk

final class LocalStateKeychainSealer: NSObject, SdkLocalStateSealerProtocol, @unchecked Sendable {

    static let service = "network.ur.local-state"
    private static let probeName = "probe"

    private let store: SidecarKeychainStore
    private let stateLock = NSLock()
    private var keys: [String: String] = [:]

    init(store: SidecarKeychainStore) {
        self.store = store
    }

    /// The app's, or nil for a build that names no Keychain group, such as an
    /// unsigned one, which could keep no key. Both released apps name theirs
    /// (test-mac-permissions_test.go).
    static func app() -> LocalStateKeychainSealer? {
        SidecarKeychainStore.bundleAccessGroup().map {
            LocalStateKeychainSealer(store: SidecarKeychainStore(accessGroup: $0, service: service))
        }
    }

    private func setKey(_ name: String?, _ keyBase64: String?) {
        guard let name else { return }
        stateLock.withLock { keys[name] = keyBase64 }
    }

    // MARK: SdkLocalStateSealerProtocol

    func putSealKey(_ name: String?, keyBase64: String?) -> Int32 {
        let status = Self.writeStatus(store.putSecret(name, valueBase64: keyBase64))
        if status == SdkLocalStateSealerOk {
            setKey(name, keyBase64)
        }
        return status
    }

    func getSealKey(_ name: String?) -> SdkLocalStateSealKey? {
        let key = SdkLocalStateSealKey()
        if let name, let keyBase64 = stateLock.withLock({ keys[name] }) {
            key.status = SdkLocalStateSealKeyPresent
            key.keyBase64 = keyBase64
            return key
        }
        let secret = store.getSecret(name)
        switch secret?.status {
        case SdkSidecarSecretPresent:
            key.status = SdkLocalStateSealKeyPresent
            key.keyBase64 = secret?.valueBase64 ?? ""
            setKey(name, key.keyBase64)
        case SdkSidecarSecretAbsent:
            key.status = absentStatus()
        case SdkSidecarSecretLocked:
            key.status = SdkLocalStateSealKeyLocked
        default:
            key.status = SdkLocalStateSealKeyFailed
        }
        return key
    }

    /// Whether a key that wasn't found is really gone. The sdk takes Absent for
    /// nobody signed in, and in a build signed without the app's own group a
    /// search may only find nothing, while an add is refused. So an item is
    /// kept and deleted first, in the one rare case that asks.
    private func absentStatus() -> Int32 {
        switch store.putSecret(Self.probeName, valueBase64: "") {
        case SdkSidecarKeyStoreOk:
            _ = store.deleteSecret(Self.probeName)
            return SdkLocalStateSealKeyAbsent
        case SdkSidecarKeyStoreLocked:
            return SdkLocalStateSealKeyLocked
        default:
            return SdkLocalStateSealKeyFailed
        }
    }

    func deleteSealKey(_ name: String?) -> Int32 {
        setKey(name, nil)
        return Self.writeStatus(store.deleteSecret(name))
    }

    private static func writeStatus(_ status: Int32) -> Int32 {
        switch status {
        case SdkSidecarKeyStoreOk:
            return SdkLocalStateSealerOk
        case SdkSidecarKeyStoreLocked:
            return SdkLocalStateSealerLocked
        default:
            return SdkLocalStateSealerFailed
        }
    }
}

#endif
