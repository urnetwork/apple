//
//  SidecarHostState.swift
//  URnetwork
//
//  Where the sidecar stands on this device before a screen's own view
//  controller can say anything: the core's five states (DESIGN.md 18.5) and
//  the host's before and around them.
//

import Foundation

/// What a person can press where the host can't go on by itself.
enum SidecarHostAction {
    case retry
    /// a Mac's ur. It ends what ur has open, so the app asks first
    case restart
    /// joins a Mac's ur to this sign-in's network
    case pair
    /// a guest, who could not come back after a sign-out, gives the account a
    /// way to sign in
    case addSignIn
    /// signs out on this device, once the person agreed, and in again
    case signInAgain
    /// opens the page that sets up Burner, Bot and Storage on the account's
    /// first device
    case setUp
    /// opens the page of a device that waits to be let into its network
    case showWaiting
    /// opens the ways back for a device that lost its keys
    case showLostKeys
}

/// What Support has in the place of a Sidecar, as the sdk's host says it.
struct SidecarHelp: Equatable {
    /// why there is none to write with, an id that goes with the message; ""
    /// while there is one or may soon be
    var reasonId = ""
    /// this device has no network at all
    var isOffline = false
}

enum SidecarHostState: Equatable {
    /// the gate is closed, or this build has no host
    case off
    /// the gate is open and no network is signed in
    case notSignedIn
    /// the app is in the background, where a phone's sidecar does nothing
    case paused
    /// the host is opening the Sidecar and has no state from the core yet
    case starting
    /// the keychain is closed until the person unlocks the device, or uses
    /// the app. `canRetry` where asking for it once more may help
    case locked(canRetry: Bool = false)
    /// not a member of the network yet, or no longer, and why. `signIn` where
    /// only a new sign-in helps, and the server said which way there is
    case unenrolled(reason: String, signIn: SidecarHostAction? = nil)
    /// no device started the person's network yet: the set-up page does, and
    /// nothing else runs before it. `isAsked` while this device is starting it
    case setUp(isAsked: Bool)
    /// the network runs and this device isn't in it: who lets it in, an id of
    /// SidecarEntryName, "" while that isn't known. `signIn` for one that was
    /// removed, which only a new sign-in helps
    case waiting(by: String, signIn: SidecarHostAction? = nil)
    case offline(reason: String)
    case online
    /// this sidecar was removed from the network
    case revoked
    /// it can't run here: why, an id of SidecarPhoneName, and the sdk's own
    /// message for a person where it wrote one. `canRetry` where asking once
    /// more may help, `signIn` as for unenrolled
    case unavailable(code: String, message: String = "", canRetry: Bool = false, signIn: SidecarHostAction? = nil)
    /// a Mac, whose core is ur daemon's: everything it says of itself
    case daemon(SidecarDaemonStanding)
}
