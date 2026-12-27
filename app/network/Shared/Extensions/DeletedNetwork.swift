//
//  DeletedNetwork.swift
//  URnetwork
//
//  What goes from this device with a network that was deleted on it.
//

import Foundation
import URnetworkSdk

/// The sign-in a deletion was confirmed in. By the server's answer it may have
/// ended, and another one begun.
struct DeletingSignIn {
    weak var device: SdkDeviceRemote?
    let networkId: String?

    /// The network that is gone is the one signed in to. Whoever deletes their
    /// account while they are signed in to a Team deletes another one, and the
    /// Team stays. "" is a network the server didn't name, which proves nothing.
    func isOf(_ deletedId: String) -> Bool {
        !deletedId.isEmpty && deletedId == networkId
    }
}

/// What the app keeps beside the sdk of the sign-ins before, for when all that
/// they left on this device was erased. A payout key isn't of it: its network
/// may still be there, and the key is what its earnings go to.
@MainActor
enum LeftBehind {
    static func forget() {
        TakeoutFolder.shared.forget()
        #if os(macOS)
        PickedFolders.shared.forgetAll()
        #else
        SidecarLookTime().forget()
        #endif
        BotProgramNotice.withdraw()
        BotLeftOpenNotice.withdraw()
        ModelProviderNotice.withdraw()
    }
}

extension DeviceManager {
    var deletingSignIn: DeletingSignIn {
        DeletingSignIn(device: device, networkId: parsedJwt?.networkId?.idStr)
    }

    /// The network `id` is gone, as the server answered. Its payout key goes
    /// from this device, on the store's queue, off the main actor, and the
    /// reminders about it; what the sidecar keeps of it; and then the sign-in,
    /// but never another one made since.
    func leaveDeletedNetwork(id: String, _ signIn: DeletingSignIn, on host: SidecarHost) {
        if signIn.isOf(id) {
            BittensorLocalKeyStore.queue.async {
                _ = BittensorLocalKeyStore.shared.forgetNetwork(networkId: id)
                // and its Top 200 spot's key
                _ = SnFleetSpotKeyStore.shared.forgetNetwork(networkId: id)
            }
        }
        guard let device = signIn.device, self.device === device else { return }
        if signIn.isOf(id) {
            BittensorKeyReminderNotice.withdraw()
            TakeoutFolder.shared.forget()
            #if os(macOS)
            // the folders of its agents, which only this app keeps
            PickedFolders.shared.forget()
            #endif
        }
        // and its subscription, which no longer charges at a trial's end
        TrialReminderNotice.withdraw()
        host.eraseDeletedNetwork(id) { [weak self, weak device] in
            // the server may have ended the sign-in meanwhile
            guard let self, let device, self.device === device else { return }
            self.logout()
        }
    }
}
