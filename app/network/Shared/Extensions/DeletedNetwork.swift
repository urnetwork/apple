//
//  DeletedNetwork.swift
//  URnetwork
//
//  What goes from this device with a network that was deleted.
//

import Foundation

extension DeviceManager {
    /// Its payout key, removed on the store's queue, off the main actor, before
    /// the sign out; the reminders about it; and the sign-in.
    func leaveDeletedNetwork(id: String?) {
        BittensorLocalKeyStore.queue.async {
            _ = BittensorLocalKeyStore.shared.forgetNetwork(networkId: id)
        }
        BittensorKeyReminderNotice.withdraw()
        // and its subscription, which no longer charges at a trial's end
        TrialReminderNotice.withdraw()
        logout()
    }
}
