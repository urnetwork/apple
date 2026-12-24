//
//  UnlockWords.swift
//  URnetwork
//
//  What a Mac says of approving with its own unlock: the code to compare
//  before the person presses Approve, and why no unlock came. The sdk names
//  each reason by an id (SdkSidecarUnlock*); the words are the app's.
//

import Foundation
import URnetworkSdk

enum UnlockWords {
    /// The system's prompt shows the same code.
    static func code(_ code: String) -> String {
        sidecarText("approval_unlock_code", sidecarAddress(code))
    }

    /// Why nothing was approved, nil where the person closed the prompt
    /// themselves or it went with its page: they know.
    static func outcome(_ unlockId: String) -> String? {
        guard SdkSidecarUnlockKindOf(unlockId) != SdkSidecarUnlockKindQuiet else { return nil }
        switch unlockId {
        case SdkSidecarUnlockOtherAsked: return sidecarText("approval_unlock_other_asked")
        case SdkSidecarUnlockStillOpen: return sidecarText("unlock_still_open")
        case SdkSidecarUnlockTooMany: return sidecarText("unlock_too_many")
        case SdkSidecarUnlockKeysLost, SdkSidecarUnlockKeysLostOther: return sidecarText("approval_unlock_keys_lost")
        case SdkSidecarUnlockNoDisplay: return sidecarText("unlock_no_display")
        case SdkSidecarUnlockNotSetUp: return sidecarText("unlock_not_set_up")
        case SdkSidecarUnlockNeverAsks: return sidecarText("approval_unlock_never_asks")
        case SdkSidecarUnlockNoAgent, SdkSidecarUnlockNotInstalled, SdkSidecarUnlockUnsupported:
            return sidecarText("approval_unlock_unsupported")
        default: return sidecarText("approval_unlock_failed")
        }
    }
}
