//
//  PresenceWords.swift
//  URnetwork
//
//  What a check of the person's presence says: why it did not pass, or why
//  this device can give none. The sdk names each by an id
//  (SdkSidecarPresenceKey*); the words are the app's.
//

import Foundation
import URnetworkSdk

enum PresenceWords {
    /// Why a check did not pass, or this device can give none, with what the
    /// person can do about it; nil for an id that has nothing to say.
    static func text(_ presenceId: String) -> String? {
        switch presenceId {
        case SdkSidecarPresenceKeyRefused: return sidecarText("approval_key_refused")
        case SdkSidecarPresenceKeyNoPasscode: return sidecarText("approval_key_no_passcode")
        case SdkSidecarPresenceKeyLockedOut: return sidecarText("approval_key_locked_out")
        case SdkSidecarPresenceKeyLost: return sidecarText("approval_key_lost")
        case SdkSidecarPresenceKeyFailed: return sidecarText("approval_key_failed")
        case SdkSidecarPresenceKeyNone, SdkSidecarPresenceKeyUnsupported:
            return sidecarText("other_device_no_key_here")
        default: return nil
        }
    }

    /// Why another of the person's devices decides what this one can't sign
    /// for, nil where this one decides. A reason that this build doesn't know
    /// says that it can't, too.
    static func elsewhere(_ elsewhereId: String) -> String? {
        elsewhereId.isEmpty ? nil : text(elsewhereId) ?? sidecarText("other_device_no_key_here")
    }
}
