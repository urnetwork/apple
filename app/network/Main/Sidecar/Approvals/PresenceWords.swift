//
//  PresenceWords.swift
//  URnetwork
//
//  What a check of the person's presence says: the system prompt's reason, why
//  a check did not pass, and why this device can give none. The sdk names each
//  by an id
//  (SdkSidecarPresenceAct*, SdkSidecarPresenceKey*); the words are the app's.
//

import Foundation
import URnetworkSdk

enum PresenceWords {
    /// What the system's prompt asks for: the act in the words its button and
    /// its page have. Nothing that someone else wrote is in it, since the ids
    /// are the app's own list.
    static func reason(actId: String, subjectId: String) -> String {
        switch actId {
        case SdkSidecarPresenceActApprove:
            return decision(sidecarText("bot_run_approve"), subjectId)
        case SdkSidecarPresenceActDeny:
            return decision(sidecarText("bot_run_deny"), subjectId)
        case SdkSidecarPresenceActPrivateInput: return sidecarText("approval_key_reason_input")
        case SdkSidecarPresenceActRevokeDevice: return sidecarText("approval_key_reason_revoke")
        case SdkSidecarPresenceActPairDevice: return sidecarText("storage_pair_start")
        case SdkSidecarPresenceActUnpairDevice: return sidecarText("storage_pair_unpair")
        case SdkSidecarPresenceActAuthKey: return sidecarText("team_key_lets_in")
        case SdkSidecarPresenceActAddKey: return sidecarText("private_add_key")
        case SdkSidecarPresenceActRemoveKey: return sidecarText("approval_key_remove")
        default: return sidecarText("approval_key_reason_change")
        }
    }

    /// "Approve: Send mail". The subject is a request's action, or the kind of
    /// an item that is no request.
    private static func decision(_ decision: String, _ subjectId: String) -> String {
        let subject = PendingApprovalWords.act(subjectId)
            ?? PendingApprovalWords.title(kindId: subjectId, actionId: "")
        return "\(decision): \(subject)"
    }

    /// Why a check did not pass, or this device can give none, with what the
    /// person can do about it; nil for an id that has nothing to say.
    static func text(_ presenceId: String) -> String? {
        switch presenceId {
        case SdkSidecarPresenceKeyRefused: return sidecarText("approval_key_refused")
        #if os(macOS)
        case SdkSidecarPresenceKeyNoPasscode: return sidecarText("unlock_not_set_up")
        case SdkSidecarPresenceKeyLockedOut: return sidecarText("approval_key_locked_out_computer")
        #else
        case SdkSidecarPresenceKeyNoPasscode: return sidecarText("approval_key_no_passcode")
        case SdkSidecarPresenceKeyLockedOut: return sidecarText("approval_key_locked_out")
        #endif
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
