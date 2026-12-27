//
//  DeletedNetworkScreen.swift
//  URnetwork
//
//  An account or a Team that was deleted, and what this device still has of it
//  (owner decisions 1170, 1172, 1181). The same as on Android
//  (DeletedNetworkScreen.kt); the sdk's controller decides
//  (sidecar_deleted_network_view_controller.go).
//

import Foundation

/// The sdk's ids of a state and of what was deleted, which
/// test-sidecar-foundation_test.go holds to the sdk's own. "" is its "nothing
/// to say".
enum DeletedNetworkName {
    static let offer = "offer"
    static let erasing = "erasing"
    /// something is left, which nothing opens any more
    static let failed = "failed"
    /// the same, and it goes by itself at the next start
    static let waits = "waits"
    static let erased = "erased"

    static let account = "account"
    static let team = "team"
    /// this device can't tell which
    static let either = "either"
}

/// What is known of the work that is saved nowhere else, held to the sdk's too.
enum DeletedNetworkUnsaved {
    static let reading = "reading"
    static let known = "known"
    static let unknown = "unknown"
}

struct DeletedNetworkScreen: Equatable {
    var version: Int64 = 0
    var stateId = ""
    var kindId = DeletedNetworkName.either
    /// names the network for each act, so that a press never means another than
    /// the one the person read about
    var key = ""
    /// by which this app finds what it keeps of the network itself; never shown
    var networkId = ""
    /// as its sign-in named it, "" where this device doesn't know
    var networkName = ""
    var unsavedId = ""
    var unsavedSessionCount = 0
    var unreadSessionCount = 0
    /// changes made on this device that the network's storage never had
    var unsavedChangeCount = 0
    /// there may be more of them
    var isChangesUnread = false
    var canErase = false

    /// It stands in place of the sign-in screen.
    var isShown: Bool { !stateId.isEmpty }
}

// MARK: what it says

extension DeletedNetworkScreen {
    /// What its foot offers, the way on last.
    enum Act: Equatable {
        case erase
        case tryAgain
        /// the page goes, and comes again with the app's next start
        case notNow
        case done
    }

    var acts: [Act] {
        switch stateId {
        case DeletedNetworkName.offer:
            return [.notNow, .erase]
        case DeletedNetworkName.failed:
            return [.notNow, .tryAgain]
        case DeletedNetworkName.erased:
            return [.done]
        case "", DeletedNetworkName.erasing:
            return []
        default:
            // what a newer sdk says never keeps a person from the sign-in
            return [.notNow]
        }
    }

    var title: String {
        switch kindId {
        case DeletedNetworkName.account:
            return sidecarText("deleted_network_account")
        case DeletedNetworkName.team:
            return sidecarText("deleted_network_team")
        default:
            return sidecarText("deleted_network_either")
        }
    }

    /// One paragraph each.
    var lines: [String] {
        switch stateId {
        case DeletedNetworkName.offer:
            return [sidecarText("deleted_network_body")] + unsavedLines
        case DeletedNetworkName.erasing:
            return [sidecarText("deleted_network_erasing")]
        case DeletedNetworkName.failed:
            return [sidecarText("deleted_network_failed")]
        case DeletedNetworkName.waits:
            return [sidecarText("deleted_network_waits")]
        case DeletedNetworkName.erased:
            return [sidecarText("deleted_network_erased")]
        default:
            return []
        }
    }

    /// Where nobody could tell, it says that, never that there is nothing.
    private var unsavedLines: [String] {
        switch unsavedId {
        case DeletedNetworkUnsaved.reading:
            return [sidecarText("deleted_network_checking")]
        case DeletedNetworkUnsaved.known:
            return (0 < unsavedSessionCount ? [sidecarText("deleted_network_unsaved", unsavedSessionCount)] : [])
                + (0 < unreadSessionCount ? [sidecarText("deleted_network_unread", unreadSessionCount)] : [])
                + unsavedChangeLines
        default:
            return [sidecarText("deleted_network_unchecked")] + unsavedChangeLines
        }
    }

    private var unsavedChangeLines: [String] {
        (0 < unsavedChangeCount ? [sidecarText("deleted_network_unsaved_changes", unsavedChangeCount)] : [])
            + (isChangesUnread ? [sidecarText("deleted_network_unsaved_changes_unknown")] : [])
    }
}
