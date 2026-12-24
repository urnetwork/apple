//
//  SidecarPhoneReading.swift
//  URnetwork
//
//  What the sdk's SidecarAppHost says of a phone's sidecar, as the app's one
//  host state.
//

import Foundation

/// The sdk's ids (SdkSidecarAppHost…), which test-sidecar-foundation_test.go
/// holds to the sdk's own.
enum SidecarPhoneName {
    static let stateOff = "off"
    static let stateNotSignedIn = "not_signed_in"
    static let statePaused = "paused"
    static let stateStarting = "starting"
    static let stateLocked = "locked"
    static let stateUnenrolled = "unenrolled"
    static let stateOffline = "offline"
    static let stateOnline = "online"
    static let stateRevoked = "revoked"
    static let stateUnavailable = "unavailable"

    static let unavailableNotPreview = "not_preview"
    static let unavailablePersonUnknown = "person_unknown"
    static let unavailableOtherSignIn = "other_sign_in"
    static let unavailableEnrollRefused = "enroll_refused"
    /// it isn't set up and the phone has no network: it goes on by itself once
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

struct SidecarPhoneReading: Equatable {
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

    /// The screens have the Sidecar: one that runs, or the one they held
    /// before (`heldId`), whose content they keep through a pause. Never one
    /// whose person has left.
    func isShown(heldId: Int64?) -> Bool {
        !forgets && sessionId != 0 && (runs || shows && heldId == sessionId)
    }

    /// An id the app doesn't know is unavailable, never online: a newer state
    /// must not be taken for one that lets the screens act.
    var hostState: SidecarHostState {
        switch state {
        case SidecarPhoneName.stateOff:
            return .off
        case SidecarPhoneName.stateNotSignedIn:
            return .notSignedIn
        case SidecarPhoneName.statePaused:
            return .paused
        case SidecarPhoneName.stateStarting:
            return .starting
        case SidecarPhoneName.stateLocked:
            return .locked(canRetry: canRetry)
        case SidecarPhoneName.stateUnenrolled:
            return .unenrolled(reason: reason, signIn: signIn)
        case SidecarPhoneName.stateOffline:
            return .offline(reason: reason)
        case SidecarPhoneName.stateOnline:
            return .online
        case SidecarPhoneName.stateRevoked:
            return .revoked
        case SidecarPhoneName.stateUnavailable:
            return .unavailable(code: reason, message: message, canRetry: canRetry, signIn: signIn)
        default:
            return .unavailable(code: SidecarPhoneName.unavailableUnknownState)
        }
    }

    private var signIn: SidecarHostAction? {
        switch signInActId {
        case SidecarPhoneName.actAddSignIn:
            return .addSignIn
        case SidecarPhoneName.actSignInAgain:
            return .signInAgain
        default:
            return nil
        }
    }
}
