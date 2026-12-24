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
    /// one that nothing would be lost or left with leaves without a question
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

    /// So long a sign-out that may need no question goes on unseen: a sheet
    /// that came and went at once would look like a fault.
    static let unseenNanoseconds: UInt64 = 1_000_000_000

    private let open: () -> SignOutAsking?
    private var controller: SignOutAsking?
    private var stopListening: (() -> Void)?
    private var signedOut: (() -> Void)?
    /// nothing was asked yet, and perhaps nothing will be
    private var isUnseen = false
    private var unseenEnds: Task<Void, Never>?

    /// `open` gives nil where this app has no sidecar to ask.
    init(open: @escaping () -> SignOutAsking?) {
        self.open = open
    }

    /// Asks the person, unless a question is up; with `onlyIfLost` only where
    /// something would be lost or left (decision 1250). `signedOut` signs the
    /// app itself out: at once where this device is in no network.
    func begin(onlyIfLost: Bool = false, signedOut: @escaping () -> Void) {
        guard controller == nil else { return }
        guard let controller = open() else {
            signedOut()
            return
        }
        self.controller = controller
        self.signedOut = signedOut
        stopListening = controller.listen { [weak self, weak controller] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let controller, self.controller === controller else { return }
                    self.read()
                }
            }
        }
        isUnseen = onlyIfLost
        if onlyIfLost {
            unseenEnds = Task { [weak self] in
                guard (try? await Task.sleep(nanoseconds: Self.unseenNanoseconds)) != nil else { return }
                self?.show()
            }
        }
        // it goes on behind the app too
        controller.start()
        controller.ask(onlyIfLost: onlyIfLost)
        read()
    }

    private func show() {
        isUnseen = false
        read()
    }

    /// Whoever was asked is signed in no more.
    func forget() {
        stopListening?()
        stopListening = nil
        controller?.close()
        controller = nil
        signedOut = nil
        unseenEnds?.cancel()
        unseenEnds = nil
        isUnseen = false
        if screen != nil {
            screen = nil
        }
    }

    /// Everything stays as it is. Nothing once the sign-out is on its way.
    func cancel() {
        guard screen?.isSigningOut != true else { return }
        forget()
    }

    /// `shown` is what the person answered.
    func answer(_ act: SignOutScreen.Act, to shown: SignOutScreen) {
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
        case .createCode, .showDevices:
            // pages, which the window opens
            cancel()
        }
    }

    private func read() {
        guard let next = controller?.read(after: screen) else { return }
        if next.stepId == SignOutStep.done {
            let signedOut = self.signedOut
            forget()
            signedOut?()
        } else {
            // a question ends the wait
            isUnseen = isUnseen && next.asked == nil
            screen = next.isAsking && !isUnseen ? next : nil
        }
    }
}

final class SignOutController: SignOutAsking {
    private let signOut: SdkSidecarSignOutViewController
    private var isOnlyIfLost = false

    init(_ signOut: SdkSidecarSignOutViewController) {
        self.signOut = signOut
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = signOut.add(SignOutChanges(changed))
        return { sub?.close() }
    }

    func start() { signOut.start() }
    func close() { signOut.close() }

    func read(after held: SignOutScreen?) -> SignOutScreen? {
        guard let snapshot = signOut.getSnapshot() else { return nil }
        let screen = SignOutScreen(
            version: snapshot.version,
            stepId: snapshot.stepId,
            unsavedId: snapshot.unsavedId,
            unsavedSessionCount: snapshot.unsavedSessionCount,
            unreadSessionCount: snapshot.unreadSessionCount,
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
            errorId: snapshot.errorId
        )
        if isOnlyIfLost, screen.losesNothing {
            // a storage here still brings up its own question
            signOut.signOut(screen.version)
            return held ?? SignOutScreen(stepId: SignOutStep.reading)
        }
        return screen
    }

    func ask(onlyIfLost: Bool) {
        isOnlyIfLost = onlyIfLost
        signOut.ask()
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
