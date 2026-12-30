//
//  SidecarAppReading.swift
//  URnetwork
//
//  What the sdk's SidecarAppHost says of the app's sidecar, as the app's one
//  host state.
//

import Foundation

/// The sdk's ids (SdkSidecarAppHost…), which test-sidecar-foundation_test.go
/// holds to the sdk's own.
enum SidecarAppName {
    static let stateOff = "off"
    static let stateNotSignedIn = "not_signed_in"
    static let statePaused = "paused"
    static let stateStarting = "starting"
    static let stateLocked = "locked"
    static let stateUnenrolled = "unenrolled"
    static let stateOffline = "offline"
    static let stateOnline = "online"
    static let stateRevoked = "revoked"
    static let stateSetUp = "set_up"
    static let stateWaiting = "waiting"
    static let stateUnavailable = "unavailable"

    static let unavailableNotPreview = "not_preview"
    static let unavailablePersonUnknown = "person_unknown"
    static let unavailableOtherSignIn = "other_sign_in"
    static let unavailableEnrollRefused = "enroll_refused"
    /// this would be the first device of a Team that nobody has paid for yet
    static let unavailableTeamUnpaid = "team_unpaid"
    /// it isn't set up and the device has no network: it goes on by itself once
    /// there is one
    static let unavailableNoConnection = "no_connection"
    /// the server didn't answer the set-up: the sdk asks again by itself
    static let unavailableNoAnswer = "no_answer"
    static let unavailableKeyStoreFailed = "keystore_failed"
    static let unavailableOpenFailed = "open_failed"
    static let unavailableUnknownState = "unknown_state"

    static let unenrolledExpired = "expired"
    static let unenrolledRefused = "refused"
    static let unenrolledParentLost = "parent_lost"
    static let unenrolledSessionEnded = "session_ended"
    static let unenrolledKeyStoreLost = "keystore_lost"

    static let actAddSignIn = "add_sign_in"
    static let actSignInAgain = "sign_in_again"
}

/// The reasons of the two states of a device that isn't in its network yet,
/// held to the sdk's in the same way.
enum SidecarEntryName {
    /// this device is starting the network now
    static let startAsked = "asked"

    // who lets a waiting device in
    static let byDevice = "device"
    static let byAdmin = "admin"
    static let byCode = "code"
    static let byNobody = "nobody"
    /// it was let in, and another device removed it since
    static let removed = "removed"
    /// a restore from an export runs, or its days do
    static let restore = "restore"
    /// a restore needs the person: it stopped, or the 12 words are missing
    static let restoreWords = "restore_words"
}

struct SidecarAppReading: Equatable {
    var state: String
    var reason = ""
    /// the sdk's own words for a person, "" for none
    var message = ""
    var canRetry = false
    /// what the person does where only a new sign-in helps, "" while the
    /// server hasn't said who may have one
    var signInActId = ""
    /// a screen may call the Sidecar, or show what it holds of it
    var runs = false
    var shows = false
    /// the person whose Sidecar the screens held has left. With `shows` the
    /// next person's is on its way
    var forgets = false
    /// names the open Sidecar, 0 for none
    var sessionId: Int64 = 0
    /// this device is out of its network and still keeps the network's storage
    var signedOutStorage = false

    /// There is a Sidecar of this person, whether or not it is in its network
    /// yet: what the pages that bring it in open on.
    var isOpen: Bool { !forgets && sessionId != 0 }

    /// The screens have the Sidecar: one that runs, or the one they held
    /// before (`heldId`), whose content they keep through a pause. Never one
    /// whose person has left.
    func isShown(heldId: Int64?) -> Bool {
        isOpen && (runs || shows && heldId == sessionId)
    }

    /// An id the app doesn't know is unavailable, never online: a newer state
    /// must not be taken for one that lets the screens act.
    var hostState: SidecarHostState {
        switch state {
        case SidecarAppName.stateOff:
            return .off
        case SidecarAppName.stateNotSignedIn:
            return .notSignedIn
        case SidecarAppName.statePaused:
            return .paused
        case SidecarAppName.stateStarting:
            return .starting
        case SidecarAppName.stateLocked:
            return .locked(canRetry: canRetry)
        case SidecarAppName.stateUnenrolled:
            return .unenrolled(reason: reason, signIn: signIn)
        case SidecarAppName.stateOffline:
            return .offline(reason: reason)
        case SidecarAppName.stateOnline:
            return .online
        case SidecarAppName.stateRevoked:
            return .revoked
        case SidecarAppName.stateSetUp:
            return .setUp(isAsked: reason == SidecarEntryName.startAsked)
        case SidecarAppName.stateWaiting:
            return .waiting(by: reason, signIn: signIn)
        case SidecarAppName.stateUnavailable:
            return .unavailable(code: reason, message: message, canRetry: canRetry, signIn: signIn)
        default:
            return .unavailable(code: SidecarAppName.unavailableUnknownState)
        }
    }

    private var signIn: SidecarHostAction? {
        switch signInActId {
        case SidecarAppName.actAddSignIn:
            return .addSignIn
        case SidecarAppName.actSignInAgain:
            return .signInAgain
        default:
            return nil
        }
    }
}
