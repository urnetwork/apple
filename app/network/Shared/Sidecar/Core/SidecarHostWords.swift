//
//  SidecarHostWords.swift
//  URnetwork
//
//  The words of the host's states, the same as on Android
//  (SidecarStatePresentation.kt).
//

import Foundation

extension SidecarHostState {

    /// One line a person reads in the place of a screen.
    var words: String {
        wordsId.isEmpty
            // not known yet who lets the device in, which the shipped app
            // has a sentence for, by its English
            ? Bundle.main.localizedString(forKey: "Waiting for approval", value: nil, table: nil)
            : sidecarText(wordsId)
    }

    /// What the sdk wrote for a person beside it, "" for nothing.
    var message: String {
        switch self {
        case .unavailable(SidecarAppName.unavailableTeamUnpaid, _, _, _):
            // the words say all of it
            return ""
        case .unavailable(_, let message, _, _):
            return message
        default:
            return ""
        }
    }

    /// The button beside the words, nil where nothing the person presses
    /// helps.
    var action: SidecarHostAction? {
        switch self {
        case .unavailable(_, _, let canRetry, let signIn):
            return canRetry ? .retry : signIn
        case .unenrolled(let reason, let signIn):
            return reason == SidecarAppName.unenrolledKeyStoreLost ? .showLostKeys : signIn
        case .setUp(let isAsked):
            return isAsked ? nil : .setUp
        case .waiting(let by, let signIn):
            switch by {
            case SidecarEntryName.removed:
                return signIn
            case SidecarEntryName.restore, SidecarEntryName.restoreWords:
                return .showRestore
            default:
                return .showWaiting
            }
        case .locked(let canRetry):
            return canRetry ? .retry : nil
        default:
            return nil
        }
    }

    /// The Team plan comes before this device can be set up. Whoever may buy
    /// it is led there, and anybody else asks again.
    var isTeamUnpaid: Bool {
        if case .unavailable(SidecarAppName.unavailableTeamUnpaid, _, _, _) = self {
            return true
        }
        return false
    }

    /// Something is on its way, so the screen shows its outline and not a
    /// sentence.
    var isWorking: Bool {
        switch self {
        case .starting, .paused:
            return true
        case .unenrolled(let reason, _):
            return reason.isEmpty
        default:
            return false
        }
    }

    var wordsId: String {
        switch self {
        case .off:
            return "sidecar_state_off"
        case .notSignedIn:
            return "sidecar_state_not_signed_in"
        case .paused:
            return "sidecar_state_paused"
        case .starting:
            return "sidecar_state_starting"
        case .locked:
            return "sidecar_state_locked"
        case .unenrolled(let reason, _):
            return Self.unenrolledWordsId(reason)
        case .setUp(let isAsked):
            return isAsked ? "sidecar_state_setting_up" : "set_up_title"
        case .waiting(let by, _):
            return Self.waitingWordsId(by)
        case .offline(let reason):
            return reason == Self.reasonStoreFailed
                ? "sidecar_state_store_failed"
                : "sidecar_state_offline"
        case .online:
            return "sidecar_state_online"
        case .revoked:
            return "sidecar_state_revoked"
        case .unavailable(let code, _, _, _):
            return Self.unavailableWordsId(code)
        }
    }

    /// the core's own reason, which the sdk doesn't export
    private static let reasonStoreFailed = "subprotocol_store_failed"

    private static func unenrolledWordsId(_ reason: String) -> String {
        switch reason {
        case "":
            // before the first enrollment, which the host runs now
            return "sidecar_state_setting_up"
        case SidecarAppName.unenrolledExpired, SidecarAppName.unenrolledRefused, SidecarAppName.unenrolledParentLost:
            // the host enrolls again now
            return "sidecar_state_signing_in_again"
        case SidecarAppName.unenrolledSessionEnded:
            // only a new sign-in enrolls it again
            return "sidecar_state_session_ended"
        case SidecarAppName.unenrolledKeyStoreLost:
            return "sidecar_state_keystore_lost"
        default:
            return "sidecar_state_unenrolled"
        }
    }

    private static func waitingWordsId(_ by: String) -> String {
        switch by {
        case SidecarEntryName.byDevice:
            return "waiting_line_device"
        case SidecarEntryName.byAdmin:
            return "waiting_line_admin"
        case SidecarEntryName.byCode:
            return "waiting_code_now"
        case SidecarEntryName.byNobody:
            return "waiting_nobody"
        case SidecarEntryName.removed:
            return "waiting_code_removed"
        case SidecarEntryName.restore:
            return "storage_restore_under_way"
        case SidecarEntryName.restoreWords:
            return "storage_restore_needs_you"
        default:
            return ""
        }
    }

    private static func unavailableWordsId(_ code: String) -> String {
        switch code {
        case SidecarAppName.unavailableNotPreview:
            return "sidecar_state_not_preview"
        case SidecarAppName.unavailablePersonUnknown:
            // the sign-in names nobody, which only a new one mends
            return "sidecar_state_not_signed_in"
        case SidecarAppName.unavailableOtherSignIn:
            // it is another member's of the network, and asking again won't help
            return "sidecar_state_other_sign_in"
        case SidecarAppName.unavailableEnrollRefused:
            return "sidecar_state_enroll_refused"
        case SidecarAppName.unavailableTeamUnpaid:
            return "sidecar_state_team_unpaid"
        case SidecarAppName.unavailableNoConnection:
            return "sidecar_state_no_connection"
        case SidecarAppName.unavailableNoAnswer:
            return "sidecar_state_no_answer"
        case SidecarAppName.unavailableKeyStoreFailed:
            return "sidecar_state_keystore_failed"
        case SidecarAppName.unavailableOpenFailed:
            return "sidecar_state_open_failed"
        default:
            return "sidecar_state_unavailable"
        }
    }
}
