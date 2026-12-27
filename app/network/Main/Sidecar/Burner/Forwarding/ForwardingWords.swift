//
//  ForwardingWords.swift
//  URnetwork
//

import Foundation
import URnetworkSdk

enum ForwardingWords {
    /// Beside its row in Mail tools, nil while it isn't known.
    static func row(_ stateId: String) -> String? {
        switch stateId {
        case SdkSidecarMailForwardingOn: return String(localized: "On")
        case SdkSidecarMailForwardingOff: return String(localized: "Off")
        case SdkSidecarMailForwardingPaused: return sidecarText("burner_paused")
        default: return nil
        }
    }

    /// How it stands, nil where nothing is forwarded.
    static func state(_ screen: ForwardingScreen) -> String? {
        switch screen.stateId {
        case SdkSidecarMailForwardingOn:
            return sidecarText("burner_forwarding_to", burnerAddress(screen.to))
        case SdkSidecarMailForwardingPaused:
            return sidecarText(
                screen.pausedReasonId == SdkSidecarMailForwardingStopped
                    ? "burner_forwarding_paused_stopped" : "burner_forwarding_paused_refused",
                burnerAddress(screen.to)
            )
        default:
            return nil
        }
    }

    /// What the last act came to, nil for nothing to say. An answer that never
    /// came isn't a failure: the page says what stands.
    static func task(_ task: BurnerTask) -> String? {
        task.words(unknown: sidecarText("burner_group_write_unknown")) { errorId in
            switch errorId {
            case SdkSidecarMailErrorForwardAddress: return sidecarText("burner_forwarding_error_address")
            case SdkSidecarMailErrorForwardCode: return sidecarText("burner_forwarding_error_code")
            case SdkSidecarMailErrorForwardNoCode: return sidecarText("burner_forwarding_error_no_code")
            case SdkSidecarMailErrorForwardSource: return sidecarText("burner_forwarding_error_source")
            case SdkSidecarMailErrorForwardNotSent: return sidecarText("burner_forwarding_error_not_sent")
            default: return burnerRefusal(errorId)
            }
        }
    }
}
