//
//  LeftTeam.swift
//  URnetwork
//
//  What a Team that the person left takes with it from this device: its
//  sign-in, and nothing that the device keeps.
//

import URnetworkSdk

extension DeviceManager {
    /// The person left the Team `id`, as the server answered. The sign-in they
    /// confirmed it in ends here, but never another one made since. What this
    /// device keeps of the Team, its payout key and its spot's key stay. False
    /// where that sign-in is over already.
    func endSignIn(ofLeftTeam id: String, _ signIn: DeletingSignIn) -> Bool {
        guard signIn.isOf(id), let device = signIn.device, self.device === device else { return false }
        return logout()
    }
}
