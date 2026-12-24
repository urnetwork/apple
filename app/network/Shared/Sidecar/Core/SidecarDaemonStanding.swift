//
//  SidecarDaemonStanding.swift
//  URnetwork
//
//  Where a Mac stands with ur, the program that runs its sidecar in the
//  background (`ur daemon`), as the sdk's SidecarDaemon says: ids, and what a
//  person reads and presses for each. The sdk decides all of it. The Linux and
//  Windows apps say the same words for the same ids.
//

import Foundation

/// The sdk's ids (SdkSidecarDaemonState…, …Reason…, …Action… and …Error…).
/// This file names no type of the sdk, so its tests run without it.
enum SidecarDaemonName {
    static let stateStarting = "starting"
    static let stateReady = "ready"
    static let stateReconnecting = "reconnecting"
    static let stateUnavailable = "unavailable"

    static let reasonSignedOut = "signed_out"
    static let reasonNoDevice = "no_device"
    static let reasonUnsupported = "unsupported"
    static let reasonNotInstalled = "not_installed"
    static let reasonNoDaemon = "no_daemon"
    static let reasonStartFailed = "start_failed"
    static let reasonOtherVersion = "other_version"
    static let reasonRefused = "refused"
    static let reasonNoSidecar = "no_sidecar"
    static let reasonLocked = "locked"
    static let reasonNotPaired = "not_paired"
    static let reasonOtherSignIn = "other_sign_in"
    static let reasonKeystoreLost = "keystore_lost"
    static let reasonRevoked = "revoked"
    static let reasonFailed = "failed"

    static let actionRetry = "retry"
    static let actionRestart = "restart"
    static let actionPair = "pair"
    static let actionUpdateUr = "update_ur"
    static let actionUpdateApp = "update_app"
    /// busy alone: the app starts it without being asked
    static let busyStart = "start"

    static let errorPairRefused = "pair_refused"
    static let errorPairLimit = "pair_limit"
    static let errorPairUnready = "pair_unready"
    static let errorRestartFailed = "restart_failed"
    static let errorDaemonLost = "daemon_lost"

    static let backgroundOff = "off"
    static let backgroundOn = "on"
    static let backgroundOwnUr = "own_ur"
    static let backgroundErrorIndexer = "indexer"
    static let backgroundErrorFailed = "failed"
    /// busy alone, while ur changes the switch
    static let busyBackground = "background"
}

/// Settings' "Keep running in the background", as ur has it: whether ur stays
/// when the app closes, and starts with the Mac.
struct SidecarBackground: Equatable {
    /// "" for no such switch: the App Store's app has no ur of its own
    var stateId = ""
    /// why the last change did nothing, "" for none
    var errorId = ""
    /// ur answers, and nothing is under way with it
    var isReady = false
    /// the person's press is on its way
    var isChanging = false

    init() {}

    init(stateId: String, errorId: String, standing: SidecarDaemonStanding) {
        self.stateId = stateId
        self.errorId = errorId
        isReady = standing.state == SidecarDaemonName.stateReady && standing.busy.isEmpty
        isChanging = standing.busy == SidecarDaemonName.busyBackground
    }

    var isShown: Bool { !stateId.isEmpty }

    /// The person's own ur keeps it running, which the app never changes.
    var isOwnUr: Bool { stateId == SidecarDaemonName.backgroundOwnUr }

    /// As the person left it: ur's answer moves `stateId` later.
    var isOn: Bool { isOwnUr || (stateId == SidecarDaemonName.backgroundOn) != isChanging }

    var canChange: Bool { isReady && isShown && !isOwnUr }
}

struct SidecarDaemonStanding: Equatable {
    var state: String
    /// why there is no connection, "" for none
    var reason = ""
    /// the one thing that helps, "" for none
    var action = ""
    /// the action under way, "" for none
    var busy = ""
    /// why the last action failed, "" for none
    var errorId = ""
    /// "" while no ur answered
    var daemonVersion = ""

    /// ur holds this sign-in's sidecar. One that stopped answering keeps it,
    /// and the screens' own controllers say what they show is old.
    var isAttached: Bool {
        state == SidecarDaemonName.stateReady || state == SidecarDaemonName.stateReconnecting
    }

    /// Nothing for the person to read or do yet.
    var isWorking: Bool {
        state == SidecarDaemonName.stateStarting && busy.isEmpty
    }

    /// What the app has a button for. Every other action is in the words.
    var button: SidecarHostAction? {
        guard busy.isEmpty else { return nil }
        switch action {
        case SidecarDaemonName.actionRetry:
            return .retry
        case SidecarDaemonName.actionRestart:
            return .restart
        case SidecarDaemonName.actionPair:
            return .pair
        default:
            return nil
        }
    }

    var wordsId: String {
        switch busy {
        case "":
            return reasonWordsId
        case SidecarDaemonName.busyStart:
            return "ur_starting"
        case SidecarDaemonName.actionRestart:
            return "ur_restarting"
        case SidecarDaemonName.actionPair:
            return "sidecar_state_setting_up"
        default:
            return "sidecar_state_starting"
        }
    }

    private var reasonWordsId: String {
        if state == SidecarDaemonName.stateStarting {
            return "sidecar_state_starting"
        }
        switch reason {
        case SidecarDaemonName.reasonSignedOut:
            return "sidecar_state_not_signed_in"
        case SidecarDaemonName.reasonNoDevice:
            return "sidecar_state_setting_up"
        case SidecarDaemonName.reasonUnsupported:
            return "ur_unsupported"
        case SidecarDaemonName.reasonNotInstalled:
            return "ur_not_installed"
        case SidecarDaemonName.reasonNoDaemon:
            return "ur_not_running"
        case SidecarDaemonName.reasonStartFailed:
            return "ur_start_failed"
        case SidecarDaemonName.reasonOtherVersion:
            switch action {
            case SidecarDaemonName.actionRestart:
                return "ur_restart_needed"
            case SidecarDaemonName.actionUpdateUr:
                return "ur_older_than_app"
            case SidecarDaemonName.actionUpdateApp:
                return "ur_newer_than_app"
            default:
                return "sidecar_state_unavailable"
            }
        case SidecarDaemonName.reasonRefused:
            return "ur_refused"
        case SidecarDaemonName.reasonNoSidecar:
            return "ur_not_ready"
        case SidecarDaemonName.reasonLocked:
            return "ur_locked"
        case SidecarDaemonName.reasonNotPaired:
            return "ur_not_set_up"
        case SidecarDaemonName.reasonOtherSignIn:
            return "ur_other_sign_in"
        case SidecarDaemonName.reasonKeystoreLost:
            return "sidecar_state_keystore_lost"
        case SidecarDaemonName.reasonRevoked:
            return "sidecar_state_revoked"
        case SidecarDaemonName.reasonFailed:
            return "ur_no_answer"
        default:
            return "sidecar_state_unavailable"
        }
    }

    /// The line under it while the last action's failure stands, "" for none.
    var errorWordsId: String {
        switch errorId {
        case "":
            return ""
        case SidecarDaemonName.errorPairRefused:
            return "sidecar_state_enroll_refused"
        case SidecarDaemonName.errorPairLimit:
            return "ur_set_up_limit"
        case SidecarDaemonName.errorPairUnready:
            return "ur_set_up_unready"
        case SidecarDaemonName.errorRestartFailed:
            return "ur_restart_failed"
        case SidecarDaemonName.errorDaemonLost:
            return "ur_ended"
        default:
            return action == SidecarDaemonName.actionRestart ? "ur_restart_failed" : "sidecar_state_enroll_refused"
        }
    }
}
