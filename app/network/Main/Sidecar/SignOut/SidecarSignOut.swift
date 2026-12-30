//
//  SidecarSignOut.swift
//  URnetwork
//
//  The sign-out of this device from its question to its end (owner decision
//  1187). The app holds it, not a screen: once the person said yes, the app
//  signs out of itself as soon as the device is out of its network, whatever
//  shows by then.
//

import Foundation
import URnetworkSdk

/// What asks, and hears the answers. Each call returns at once.
protocol SignOutAsking: AnyObject {
    func listen(_ changed: @escaping () -> Void) -> () -> Void
    func start()
    func close()
    func read(after held: SignOutScreen?) -> SignOutScreen?

    /// a device that is in no network is done at once, and with `onlyIfLost`
    /// one that nothing would be lost or left with leaves without a question,
    /// seen only if that takes long
    func ask(onlyIfLost: Bool)
    /// each yes names the version it was given to
    func signOut(_ version: Int64)
    func deleteStorageAndSignOut(_ version: Int64)
    func leaveStorageAndSignOut(_ version: Int64)
    func signOutAndLeave(_ version: Int64)
    func tryAgain()
}

@MainActor
final class SidecarSignOut: ObservableObject {
    /// What is asked, nil while nothing is.
    @Published private(set) var screen: SignOutScreen?

    private let open: () -> SignOutAsking?
    private let left: () -> Void
    private var controller: SignOutAsking?
    private var stopListening: (() -> Void)?
    private var signedOut: (() -> Void)?
    private var stays: (() -> Void)?
    /// the person signs out of the app alone, and all of it stays here
    private var isLeftHere = false

    /// `open` gives nil where this app has no sidecar to ask. `left` is called
    /// once this device is out of its network, before the app signs out.
    init(open: @escaping () -> SignOutAsking?, left: @escaping () -> Void = {}) {
        self.open = open
        self.left = left
    }

    /// Asks the person, unless a question is up; with `onlyIfLost` only where
    /// something would be lost or left (decision 1250). `signedOut` signs the
    /// app itself out: at once where this device is in no network. `stays`
    /// runs instead when the person stays, and at once while another question
    /// is up: whoever waits for this one isn't left waiting.
    func begin(onlyIfLost: Bool = false, signedOut: @escaping () -> Void, stays: (() -> Void)? = nil) {
        guard controller == nil else {
            stays?()
            return
        }
        guard let controller = open() else {
            signedOut()
            return
        }
        self.controller = controller
        self.signedOut = signedOut
        self.stays = stays
        stopListening = controller.listen { [weak self, weak controller] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let controller, self.controller === controller else { return }
                    self.read()
                }
            }
        }
        // it goes on behind the app too
        controller.start()
        controller.ask(onlyIfLost: onlyIfLost)
        read()
    }

    /// Whoever was asked is signed in no more.
    func forget() {
        stopListening?()
        stopListening = nil
        controller?.close()
        controller = nil
        signedOut = nil
        stays = nil
        isLeftHere = false
        if screen != nil {
            screen = nil
        }
    }

    /// Everything stays as it is. Nothing once the sign-out is on its way.
    func cancel() {
        guard screen?.isSigningOut != true else { return }
        let stays = self.stays
        forget()
        stays?()
    }

    /// `shown` is what the person answered.
    func answer(_ act: SignOutScreen.Act, to shown: SignOutScreen) {
        isLeftHere = act == .leave
        switch act {
        case .signOut:
            controller?.signOut(shown.version)
        case .deleteStorage:
            controller?.deleteStorageAndSignOut(shown.version)
        case .leaveStorage:
            controller?.leaveStorageAndSignOut(shown.version)
        case .leave:
            controller?.signOutAndLeave(shown.version)
        case .tryAgain:
            controller?.tryAgain()
        case .createCode, .showDevices, .showWork, .exportStorage:
            // pages, which the window opens
            cancel()
        }
    }

    private func read() {
        guard let next = controller?.read(after: screen) else { return }
        if next.stepId == SignOutStep.done {
            let signedOut = self.signedOut
            let isLeftHere = self.isLeftHere
            forget()
            if !isLeftHere {
                left()
            }
            signedOut?()
        } else {
            screen = next.isAsking ? next : nil
        }
    }
}

final class SignOutController: SignOutAsking {
    private let signOut: SdkSidecarSignOutViewController

    init(_ signOut: SdkSidecarSignOutViewController) {
        self.signOut = signOut
        // the question of a removed device's storage has words of its own
        signOut.setShowsRemoved(true)
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = signOut.add(SignOutChanges(changed))
        return { sub?.close() }
    }

    func start() { signOut.start() }
    func close() { signOut.close() }

    func read(after held: SignOutScreen?) -> SignOutScreen? {
        guard let snapshot = signOut.getSnapshot() else { return nil }
        return SignOutScreen(
            version: snapshot.version,
            stepId: snapshot.stepId,
            unsavedId: snapshot.unsavedId,
            unsavedSessionCount: snapshot.unsavedSessionCount,
            unreadSessionCount: snapshot.unreadSessionCount,
            unsavedChangeCount: snapshot.unsavedChangeCount,
            isChangesUnread: snapshot.changesUnread,
            losses: InboxKeysWords.lines(InboxKeysLoss.all(snapshot.lostInboxes)),
            isLossesUnread: snapshot.lossesUnread,
            storageDevice: snapshot.where?.holderName ?? "",
            isStorageHosted: snapshot.where?.id_ == SdkSidecarStorageWhereHosted,
            isLastDevice: snapshot.lastDevice,
            folderCount: snapshot.folderCount,
            mailboxCount: snapshot.mailboxCount,
            vaultCount: snapshot.vaultCount,
            byteCount: snapshot.byteCount,
            otherNames: snapshot.otherNames.map(sidecarStrings) ?? [],
            moreDeviceCount: snapshot.moreDeviceCount,
            morePersonCount: snapshot.morePersonCount,
            errorId: snapshot.errorId,
            isRemoved: snapshot.removed,
            isRemovedByServers: snapshot.removedByServers
        )
    }

    func ask(onlyIfLost: Bool) {
        if onlyIfLost {
            signOut.askIfAnythingIsLost()
        } else {
            signOut.ask()
        }
    }
    func signOut(_ version: Int64) { signOut.signOut(version) }
    func deleteStorageAndSignOut(_ version: Int64) { signOut.deleteStorageAndSignOut(version) }
    func leaveStorageAndSignOut(_ version: Int64) { signOut.leaveStorageAndSignOut(version) }
    func signOutAndLeave(_ version: Int64) { signOut.signOutAndLeave(version) }
    func tryAgain() { signOut.tryAgain() }
}

/// The controller's listener, on an sdk thread.
private final class SignOutChanges: NSObject, SdkSidecarSignOutListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func signOutChanged() {
        changed()
    }
}
