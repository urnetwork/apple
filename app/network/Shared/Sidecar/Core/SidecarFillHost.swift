//
//  SidecarFillHost.swift
//  URnetwork
//
//  What only the app can do for its AutoFill extension (the sdk's
//  SidecarFillHost, sidecar_app_host_fill.go): the folder and the key that the
//  two share, the two small keys beside it, what the system may suggest before
//  an unlock, and the way to the system's switch. The sdk decides when each is
//  made, written and erased.
//
//  The sdk calls this on its own threads, one call at a time, and each may wait
//  for the system. Neither an account nor a site is ever logged.
//

import AuthenticationServices
import CryptoKit
import Foundation
import LocalAuthentication
import URnetworkSdk
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The system's list of what it may suggest, and its switch, so a test can
/// stand in for them.
protocol FillSystem {
    /// nil where it doesn't answer
    func isOn() -> Bool?
    /// Replaces everything it had. True once it has them.
    func suggest(_ identities: [SdkSidecarFillIdentity]) -> Bool
    /// Shows the way to the switch, and returns when the person is back or gone
    /// there.
    func turnOn()
}

final class SidecarFillHost: NSObject, SdkSidecarFillHostProtocol {
    private let shared: FillShared
    private let system: FillSystem
    /// the extension reads what is under this one too
    private let sharedStore: SidecarKeychainStore
    /// the app's own group, which the extension has not
    private let appStore: SidecarKeychainStore
    private let hasChip: Bool

    init(
        shared: FillShared,
        system: FillSystem = AutoFillSystem(),
        keychain: SidecarKeychain = SystemSidecarKeychain(),
        hasChip: Bool = SecureEnclave.isAvailable
    ) {
        self.shared = shared
        self.system = system
        self.hasChip = hasChip
        sharedStore = SidecarKeychainStore(keychain: keychain, accessGroup: shared.accessGroup)
        appStore = SidecarKeychainStore(keychain: keychain)
    }

    /// Something of an earlier run is there, which may be somebody's who has
    /// signed out since.
    static var hasLeft: Bool {
        guard let folder = FillShared()?.folder else { return false }
        return (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == false
    }

    // MARK: SdkSidecarFillHostProtocol

    func folder() -> String {
        do {
            try shared.makeFolder()
            return shared.folder.path
        } catch {
            return ""
        }
    }

    func systemStatus() -> String {
        guard hasChip else { return SdkSidecarFillSystemUnavailable }
        var error: NSError?
        if !LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error),
           error?.domain == LAErrorDomain, error?.code == LAError.passcodeNotSet.rawValue {
            return SdkSidecarFillSystemNoPasscode
        }
        switch system.isOn() {
        case true?: return SdkSidecarFillSystemOn
        case false?: return SdkSidecarFillSystemOff
        case nil: return ""
        }
    }

    func unlockKey(_ create: Bool) -> Data? {
        do {
            if let point = try shared.keys.unlockPoint() {
                return point
            }
            // only the Keychain's own "there is none" makes another
            return create ? try shared.keys.createUnlockKey() : nil
        } catch {
            return nil
        }
    }

    func removeUnlockKey() -> Bool { shared.keys.removeUnlockKey() }

    func putSecret(_ name: String?, valueBase64: String?) -> Int32 {
        store(name)?.putSecret(name, valueBase64: valueBase64) ?? SdkSidecarKeyStoreFailed
    }

    func getSecret(_ name: String?) -> SdkSidecarSecret? { store(name)?.getSecret(name) }

    func deleteSecret(_ name: String?) -> Int32 { store(name)?.deleteSecret(name) ?? SdkSidecarKeyStoreFailed }

    func setIdentities(_ identities: SdkSidecarFillIdentityList?) -> Bool {
        system.suggest((0..<(identities?.len() ?? 0)).compactMap { identities?.get($0) })
    }

    func turnOn() { system.turnOn() }

    /// A name that isn't known here is kept nowhere, least of all where the
    /// extension can read it.
    private func store(_ name: String?) -> SidecarKeychainStore? {
        switch name {
        case SdkSidecarFillSecretShared: return sharedStore
        case SdkSidecarFillSecretApp: return appStore
        default: return nil
        }
    }
}

/// The real one. Its calls answer on threads of the system's, and are waited
/// for here, on the sdk's.
struct AutoFillSystem: FillSystem {
    private static let answerSeconds: TimeInterval = 30
    /// The system answers a request to be turned on without asking the person
    /// where they said no a moment ago. Nobody reads and answers it as fast.
    private static let askedSeconds: TimeInterval = 1

    func isOn() -> Bool? {
        Self.wait { answer in
            ASCredentialIdentityStore.shared.getState { answer($0.isEnabled) }
        }
    }

    func suggest(_ identities: [SdkSidecarFillIdentity]) -> Bool {
        let isEmpty = identities.isEmpty
        return Self.wait { answer in
            let taken: (Bool, Error?) -> Void = { isTaken, error in
                // one that is turned off has nothing, so there is nothing to
                // take back
                let isOff = (error as? ASCredentialIdentityStoreError)?.code == .storeDisabled
                answer(isTaken || isEmpty && isOff)
            }
            let store = ASCredentialIdentityStore.shared
            if isEmpty {
                store.removeAllCredentialIdentities(taken)
            } else if #available(iOS 17.0, macOS 14.0, *) {
                store.replaceCredentialIdentities(identities.compactMap(Self.entry), completion: taken)
            } else {
                store.replaceCredentialIdentities(with: identities.compactMap(Self.password), completion: taken)
            }
        } ?? false
    }

    func turnOn() {
        guard #available(iOS 17.0, macOS 14.0, *) else {
            // the page says where the switch is
            DispatchQueue.main.async {
                #if os(iOS)
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
                #else
                if let url = URL(string: "x-apple.systempreferences:com.apple.Passwords-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
                #endif
            }
            return
        }
        if #available(iOS 18.0, macOS 15.0, *) {
            let asked = Date()
            let isOn: Bool? = Self.wait(seconds: .infinity) { answer in
                DispatchQueue.main.async {
                    ASSettingsHelper.requestToTurnOnCredentialProviderExtension(completionHandler: answer)
                }
            }
            if isOn == true || Self.askedSeconds < Date().timeIntervalSince(asked) {
                return
            }
        }
        DispatchQueue.main.async {
            ASSettingsHelper.openCredentialProviderAppSettings(completionHandler: nil)
        }
    }

    /// Nil where the system doesn't answer in time.
    private static func wait<Answer>(
        seconds: TimeInterval = answerSeconds, _ call: (@escaping (Answer) -> Void) -> Void
    ) -> Answer? {
        let taken = FillAnswer<Answer>()
        call(taken.take)
        return taken.wait(seconds: seconds)
    }

    // MARK: a suggestion. It names no account

    private static func name(_ identity: SdkSidecarFillIdentity) -> String {
        identity.label.isEmpty
            ? sidecarText("fill_suggestion") : sidecarText("fill_suggestion_label", identity.label)
    }

    private static func service(_ identity: SdkSidecarFillIdentity) -> ASCredentialServiceIdentifier {
        ASCredentialServiceIdentifier(identifier: identity.origin, type: .URL)
    }

    private static func password(_ identity: SdkSidecarFillIdentity) -> ASPasswordCredentialIdentity? {
        guard identity.kindId == SdkSidecarFillIdentityPassword else { return nil }
        return ASPasswordCredentialIdentity(
            serviceIdentifier: service(identity), user: name(identity), recordIdentifier: identity.loginId
        )
    }

    /// Nil for a kind that this system doesn't suggest.
    @available(iOS 17.0, macOS 14.0, *)
    private static func entry(_ identity: SdkSidecarFillIdentity) -> (any ASCredentialIdentity)? {
        switch identity.kindId {
        case SdkSidecarFillIdentityPasskey:
            guard let passkeyId = identity.passkeyId, let userHandle = identity.userHandle else { return nil }
            return ASPasskeyCredentialIdentity(
                relyingPartyIdentifier: identity.rpId, userName: name(identity),
                credentialID: passkeyId, userHandle: userHandle, recordIdentifier: identity.loginId
            )
        case SdkSidecarFillIdentityCode:
            guard #available(iOS 18.0, macOS 15.0, *) else { return nil }
            return ASOneTimeCodeCredentialIdentity(
                serviceIdentifier: service(identity), label: name(identity), recordIdentifier: identity.loginId
            )
        default:
            return password(identity)
        }
    }
}

/// One answer, waited for on another thread. Only the first counts.
private final class FillAnswer<Answer>: @unchecked Sendable {
    private let lock = NSLock()
    private let isThere = DispatchSemaphore(value: 0)
    private var answer: Answer?

    func take(_ answer: Answer) {
        let isFirst = lock.withLock {
            guard self.answer == nil else { return false }
            self.answer = answer
            return true
        }
        if isFirst {
            isThere.signal()
        }
    }

    func wait(seconds: TimeInterval) -> Answer? {
        _ = isThere.wait(timeout: seconds.isFinite ? .now() + seconds : .distantFuture)
        return lock.withLock { answer }
    }
}
