//
//  StorageEnclaveController.swift
//  URnetwork
//
//  The network's storage in an enclave in the person's own cloud (owner
//  decision 1620): its cloud restarts such a computer by itself, and its disk
//  then stays locked until a device of the Owner's opens it. The sdk decides
//  what is said and what can be pressed, asks for the person at this device
//  before it opens anything, and reads again while the page is open
//  (sidecar_storage_enclave_view_controller.go).
//

import Foundation
import URnetworkSdk

/// The one line about it and its button.
struct StorageEnclaveLine: SidecarScreenValue, Hashable {
    enum Act {
        case unlock
        /// the same press, where it brings the computer to its newest version
        case update
        case signIn
        case cancelSignIn
        /// nothing can renew it: the storage has to go to another computer
        case move
    }

    var version: Int64 = 0
    /// an SdkSidecarStorageEnclave* state, "" draws nothing
    var stateId = SdkSidecarStorageEnclaveNone
    /// "" where this device doesn't know it
    var cloudId = ""
    /// its page among the person's cloud machines, "" for none here
    var machineKey = ""
    var canUnlock = false
    /// the press is on its way, or waits for the person at this device
    var isUnlocking = false
    var needsSignIn = false
    /// an SdkSidecarSignInPage*: whether the person's own browser has the page
    var signInPageId = SdkSidecarSignInPageNone
    var endsAt: Date?
    /// beside any other state: the storage has to be out by `endsAt`, or it is
    /// lost for good
    var alsoMovesOut = false
    /// why the last try didn't open it
    var errorId = ""
    /// a device that the person is asked about after Unlock, nil for none
    var otherHolder: StorageOtherHolder?

    var isOpening: Bool { stateId == SdkSidecarStorageEnclaveOpening }
    var isSigningIn: Bool { signInPageId != SdkSidecarSignInPageNone }

    /// The one button, nil where there is nothing to press.
    var act: Act? {
        if stateId == SdkSidecarStorageEnclaveNone { return nil }
        if isSigningIn { return .cancelSignIn }
        if needsSignIn { return .signIn }
        if canUnlock || isUnlocking { return stateId == SdkSidecarStorageEnclaveEnding ? .update : .unlock }
        return stateId == SdkSidecarStorageEnclaveMoveOut ? .move : nil
    }
}

final class StorageEnclaveController: SidecarScreenController {
    private let enclave: SdkSidecarStorageEnclaveViewController

    init?(_ source: SidecarSource) {
        guard let enclave = source.sidecar.openStorageEnclaveViewController(source.api) else { return nil }
        self.enclave = enclave
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = enclave.add(StorageEnclaveChanges(changed))
        return { sub?.close() }
    }

    func start() { enclave.start() }
    func stop() { enclave.stop() }
    func close() { enclave.close() }

    func read(after held: StorageEnclaveLine?) -> StorageEnclaveLine? {
        enclave.getSnapshot().map {
            StorageEnclaveLine(
                version: $0.version,
                stateId: $0.stateId,
                cloudId: $0.cloudId,
                machineKey: $0.machineKey,
                canUnlock: $0.canUnlock,
                isUnlocking: $0.isUnlocking,
                needsSignIn: $0.needsSignIn,
                signInPageId: $0.signInPageId,
                endsAt: sidecarDate(millis: $0.endsAtMillis),
                alsoMovesOut: $0.alsoMoveOut,
                errorId: $0.errorId,
                otherHolder: StorageOtherHolder($0.otherHolder)
            )
        }
    }

    /// Reads it again now, which the sdk does by itself once a minute.
    func refresh() { enclave.refresh() }
    /// The person's yes, from their press alone.
    func unlock() { enclave.unlock() }
    func signIn() { enclave.signIn() }
    func cancelSignIn() { enclave.cancelSignIn() }
    /// The person still has the device that was asked about: nothing changes.
    func keepOtherHolder() { enclave.cancelHolderLost() }
    /// Their word that the device of `key` is lost too.
    func confirmHolderLost(_ key: String) { enclave.confirmHolderLost(key) }
}

/// The controller's listener, on an sdk thread.
private final class StorageEnclaveChanges: NSObject, SdkSidecarStorageEnclaveViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func storageEnclaveViewChanged() {
        changed()
    }
}
