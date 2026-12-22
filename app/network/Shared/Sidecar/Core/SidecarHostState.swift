//
//  SidecarHostState.swift
//  URnetwork
//
//  Where the sidecar stands on this device before a screen's own view
//  controller can say anything: the core's five states (DESIGN.md 18.5) and
//  the app's own before and around them.
//

import Foundation

/// The core's names for its states and reasons (the sdk's GetState and
/// GetStateReason), which the sdk does not export.
enum SidecarCoreName {
    /// the kind of the event that says one of these changed
    static let eventState = "state"

    static let locked = "locked"
    static let unenrolled = "unenrolled"
    static let offline = "offline"
    static let online = "online"
    static let revoked = "revoked"

    static let reasonExpired = "expired"
    static let reasonRefused = "refused"
    static let reasonParentLost = "parent_lost"
    static let reasonSessionEnded = "session_ended"
    static let reasonKeystoreLost = "keystore_lost"
    static let reasonSubprotocolStoreFailed = "subprotocol_store_failed"
}

/// Why the host can't run the sidecar for this network.
enum SidecarUnavailableCode {
    /// the core named a state this app doesn't know
    static let unknownState = "unknown_state"
    /// api's code for an enrollment outside the preview networks
    static let notPreview = "not_preview"
    /// an enrollment refused with no code the app knows
    static let enrollRefused = "enroll_refused"
    /// the keychain stayed closed after the device was unlocked
    static let keystoreFailed = "keystore_failed"
    /// the sdk refused to open a Sidecar, or the network names no instance
    static let openFailed = "open_failed"
    /// it can't be read whose sidecar this is, so nothing of it is shown
    static let enrollmentUnknown = "enrollment_unknown"
}

/// What a person can press where the host can't go on by itself.
enum SidecarHostAction {
    case retry
    /// a Mac's ur. It ends what ur has open, so the app asks first
    case restart
    /// joins a Mac's ur to this sign-in's network
    case pair
}

enum SidecarHostState: Equatable {
    /// the gate is closed, or this build has no host
    case off
    /// the gate is open and no network is signed in
    case notSignedIn
    /// the app is in the background, where a phone's sidecar doesn't run
    case paused
    /// the host is opening the Sidecar and has no state from the core yet
    case starting
    /// the keychain is closed until the person unlocks the device
    case locked
    /// not a member of the network yet, or no longer, with the core's reason
    case unenrolled(reason: String)
    case offline(reason: String)
    case online
    /// this sidecar was removed from the network
    case revoked
    /// it can't run here: a code of SidecarUnavailableCode, and the sdk's own
    /// message for a person where it wrote one
    case unavailable(code: String, message: String)
    /// a Mac, whose core is ur daemon's: everything it says of itself
    case daemon(SidecarDaemonStanding)

    /// The state the core reports. A name the app doesn't know is
    /// unavailable, never online: a newer core's state must not be taken for
    /// one that lets the screens act.
    static func ofCore(state: String, reason: String) -> SidecarHostState {
        switch state {
        case SidecarCoreName.locked:
            return .locked
        case SidecarCoreName.unenrolled:
            return .unenrolled(reason: reason)
        case SidecarCoreName.offline:
            return .offline(reason: reason)
        case SidecarCoreName.online:
            return .online
        case SidecarCoreName.revoked:
            return .revoked
        default:
            return .unavailable(code: SidecarUnavailableCode.unknownState, message: "")
        }
    }

    /// The sidecar is set up for this sign-in, online or not, so the screens'
    /// view controllers may open on it. Everything after that is theirs.
    var isReady: Bool {
        switch self {
        case .online, .offline:
            return true
        case .daemon(let standing):
            return standing.isAttached
        default:
            return false
        }
    }
}
