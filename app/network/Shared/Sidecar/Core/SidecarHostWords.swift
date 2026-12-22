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
        sidecarText(wordsId)
    }

    /// What the sdk wrote for a person beside it, "" for nothing.
    var message: String {
        switch self {
        case .unavailable(_, let message):
            return message
        case .daemon(let standing) where !standing.errorWordsId.isEmpty:
            return sidecarText(standing.errorWordsId)
        default:
            return ""
        }
    }

    /// The button beside the words, nil where nothing the person presses
    /// helps.
    var action: SidecarHostAction? {
        switch self {
        case .unavailable(SidecarUnavailableCode.notPreview, _), .unavailable(SidecarUnavailableCode.unknownState, _):
            return nil
        case .unavailable:
            return .retry
        case .daemon(let standing):
            return standing.button
        default:
            return nil
        }
    }

    /// Something is on its way, so the screen shows its outline and not a
    /// sentence.
    var isWorking: Bool {
        switch self {
        case .starting, .paused:
            return true
        case .unenrolled(let reason):
            return reason.isEmpty
        case .daemon(let standing):
            return standing.isWorking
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
        case .unenrolled(let reason):
            return Self.unenrolledWordsId(reason)
        case .offline(let reason):
            return reason == SidecarCoreName.reasonSubprotocolStoreFailed
                ? "sidecar_state_store_failed"
                : "sidecar_state_offline"
        case .online:
            return "sidecar_state_online"
        case .revoked:
            return "sidecar_state_revoked"
        case .unavailable(let code, _):
            return Self.unavailableWordsId(code)
        case .daemon(let standing):
            return standing.wordsId
        }
    }

    private static func unenrolledWordsId(_ reason: String) -> String {
        switch reason {
        case "":
            // before the first enrollment, which the host runs now
            return "sidecar_state_setting_up"
        case SidecarCoreName.reasonExpired, SidecarCoreName.reasonRefused, SidecarCoreName.reasonParentLost:
            // the host enrolls again now
            return "sidecar_state_signing_in_again"
        case SidecarCoreName.reasonSessionEnded:
            // only a new sign-in enrolls it again
            return "sidecar_state_session_ended"
        case SidecarCoreName.reasonKeystoreLost:
            return "sidecar_state_keystore_lost"
        default:
            return "sidecar_state_unenrolled"
        }
    }

    private static func unavailableWordsId(_ code: String) -> String {
        switch code {
        case SidecarUnavailableCode.notPreview:
            return "sidecar_state_not_preview"
        case SidecarUnavailableCode.enrollRefused:
            return "sidecar_state_enroll_refused"
        case SidecarUnavailableCode.keystoreFailed:
            return "sidecar_state_keystore_failed"
        case SidecarUnavailableCode.openFailed:
            return "sidecar_state_open_failed"
        default:
            return "sidecar_state_unavailable"
        }
    }
}
