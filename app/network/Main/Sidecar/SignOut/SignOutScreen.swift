//
//  SignOutScreen.swift
//  URnetwork
//
//  What signing this device out of its network takes, as its question says it
//  (D-UI-151): the device's place in the network and its keys, work that is
//  saved nowhere else, and in a question of its own the network's storage. The
//  same as on Android (SignOutQuestion.kt); the sdk's controller decides
//  (sidecar_sign_out_view_controller.go).
//

import Foundation

/// The sdk's ids (SdkSidecarSignOutStep…), which
/// test-sidecar-foundation_test.go holds to the sdk's own. "" is its "nothing
/// asked".
enum SignOutStep {
    static let reading = "reading"
    static let ask = "ask"
    /// after the yes to `ask`: the storage that only this device uses
    static let storage = "storage"
    /// others use the storage on this device, so it stays in the network
    static let shared = "shared"
    static let moving = "moving"
    static let unreadable = "unreadable"
    static let signingOut = "signing_out"
    static let failed = "failed"
    /// the app signs the person out of itself now
    static let done = "done"
}

/// The same for SdkSidecarSignOutUnsaved….
enum SignOutUnsaved {
    static let known = "known"
    /// the sessions here couldn't be checked
    static let unknown = "unknown"
}

/// Why it didn't go through (SdkSidecarSignOut…), held to the sdk's too.
enum SignOutCode {
    static let offline = "sign_out_offline"
    static let locked = "sign_out_locked"
    static let notOpen = "sign_out_not_open"
    /// this device started new and isn't let in again yet
    static let startOver = "sign_out_start_over"
}

struct SignOutScreen: Equatable {
    /// what a yes names: it counts for what the person saw alone
    var version: Int64 = 0
    /// a SignOutStep, "" while nothing is asked
    var stepId = ""
    /// a SignOutUnsaved
    var unsavedId = ""
    var unsavedSessionCount = 0
    var unreadSessionCount = 0
    /// changes made on this device that the storage doesn't have
    var unsavedChangeCount = 0
    /// there may be more of them
    var isChangesUnread = false
    /// the shared inboxes and what else everyone may lose with this device, each
    /// by its name and with what becomes of it
    var losses: [String] = []
    /// this device can't tell what it takes along
    var isLossesUnread = false
    /// where the network's storage stays: a device by its name, or with
    /// URnetwork. Neither while that isn't known
    var storageDevice = ""
    var isStorageHosted = false
    /// nothing could let the person in again
    var isLastDevice = false
    var folderCount = 0
    var mailboxCount = 0
    var vaultCount = 0
    var byteCount: Int64 = 0
    var otherNames: [String] = []
    var moreDeviceCount = 0
    var morePersonCount = 0
    /// a SignOutCode where it didn't go through
    var errorId = ""
    /// this device is out of its network and still keeps the storage; only our
    /// servers say so where `isRemovedByServers`
    var isRemoved = false
    var isRemovedByServers = false

    /// The storage's question of a removed device has Export above its answers,
    /// which opens the Storage page.
    var offersExport: Bool { stepId == SignOutStep.storage && isRemoved }

    /// A question, or the wait after its yes.
    var isAsking: Bool { !stepId.isEmpty && stepId != SignOutStep.done }
    /// Nothing can be taken back any more.
    var isSigningOut: Bool { stepId == SignOutStep.signingOut }

    /// What its yes decides, all of which has to have been on the screen. Nil
    /// where nothing is asked yet.
    var asked: [String]? {
        guard isAsking, stepId != SignOutStep.reading, !isSigningOut else { return nil }
        return [stepId] + lines
    }
}

// MARK: what it says

extension SignOutScreen {
    /// The answers beside Cancel: what a press calls, in the words of `Act`.
    enum Act: Equatable {
        case signOut
        case deleteStorage
        /// of a storage that can't be read
        case leaveStorage
        /// out of the app alone: this device stays in its network
        case leave
        case tryAgain
        case createCode
        case showDevices
        /// where that work can still be pushed
        case showWork
        /// of a removed device's storage, to take what is in it
        case exportStorage
    }

    /// The button of its own weight. Nil while there is nothing to answer.
    var primary: Act? {
        switch stepId {
        case SignOutStep.ask:
            // a way back first, where nothing else is one
            return isLastDevice ? .createCode : .signOut
        case SignOutStep.storage:
            return .deleteStorage
        case SignOutStep.shared, SignOutStep.moving:
            return .leave
        case SignOutStep.unreadable:
            return .leaveStorage
        case SignOutStep.failed:
            return cantLeaveNow ? .leave : .tryAgain
        default:
            return nil
        }
    }

    /// Under it, as words.
    var others: [Act] {
        switch stepId {
        case SignOutStep.ask:
            return (0 < unsavedSessionCount || 0 < unreadSessionCount ? [.showWork] : []) + (isLastDevice ? [.signOut] : [])
        case SignOutStep.shared:
            return [.showDevices]
        case SignOutStep.unreadable:
            return [.tryAgain]
        case SignOutStep.failed:
            return cantLeaveNow ? [] : [.leave]
        default:
            return []
        }
    }

    /// It says why, and another try would say the same.
    private var cantLeaveNow: Bool {
        [SignOutCode.offline, SignOutCode.locked, SignOutCode.notOpen, SignOutCode.startOver].contains(errorId)
    }

    var title: String {
        sidecarText(stepId == SignOutStep.storage ? "sign_out_storage_title" : "sign_out_title")
    }

    /// One paragraph each.
    var lines: [String] {
        switch stepId {
        case SignOutStep.ask:
            return askLines
        case SignOutStep.storage:
            return storageLines
        case SignOutStep.shared:
            return [sidecarText("sign_out_storage_shared", users), sidecarText("sign_out_storage_shared_reach")]
        case SignOutStep.moving:
            return [sidecarText("sign_out_storage_moving"), sidecarText("sign_out_found_again")]
        case SignOutStep.unreadable:
            return [sidecarText("sign_out_storage_unreadable")]
        case SignOutStep.failed:
            switch errorId {
            case SignOutCode.offline:
                return [sidecarText("sign_out_offline")]
            case SignOutCode.locked:
                return [sidecarText("sign_out_unlock_first")] + stays
            case SignOutCode.notOpen, SignOutCode.startOver:
                return stays
            default:
                return [sidecarText("sign_out_failed")]
            }
        default:
            return []
        }
    }

    /// A removed device's storage may hold the only copy of what others saved.
    private var storageLines: [String] {
        guard isRemoved else {
            return [sidecarText("sign_out_storage_own"), holds].filter { !$0.isEmpty }
        }
        let removed = isRemovedByServers ? "sign_out_storage_removed_servers" : "sign_out_storage_removed"
        let others = users.isEmpty ? "" : sidecarText("sign_out_storage_removed_others", users)
        return [sidecarText(removed), holds, others].filter { !$0.isEmpty }
    }

    /// Out of the app alone, with everything left here.
    private var stays: [String] { [sidecarText("sign_out_device_stays"), sidecarText("sign_out_found_again")] }

    private var askLines: [String] {
        var lines = [sidecarText(isLastDevice ? "sign_out_last_device" : "sign_out_device_leaves")]
        if 0 < unsavedSessionCount {
            lines.append(sidecarText("sign_out_unsaved", unsavedSessionCount))
        }
        if unsavedId == SignOutUnsaved.unknown || 0 < unreadSessionCount {
            lines.append(sidecarText("sign_out_unsaved_unknown"))
        }
        if 0 < unsavedChangeCount {
            lines.append(sidecarText("sign_out_unsaved_changes", unsavedChangeCount))
        }
        if isChangesUnread {
            lines.append(sidecarText("sign_out_unsaved_changes_unknown"))
        }
        // the yes stands for each of them
        if !losses.isEmpty {
            lines += [sidecarText("other_device_lose")] + losses
        }
        if isLossesUnread {
            lines.append(sidecarText("sign_out_lost_unread"))
        }
        if isStorageHosted {
            lines.append(sidecarText("sign_out_storage_hosted"))
        } else if !storageDevice.isEmpty {
            lines.append(sidecarText("sign_out_storage_elsewhere", storageDevice))
        }
        return lines
    }

    /// "12 folders, 2 mailboxes, 1 vault of saved logins · 3.4 GB", less what
    /// there is none of.
    private var holds: String {
        let counts = [
            Self.counted("sign_out_storage_folders", folderCount),
            Self.counted("sign_out_storage_mailboxes", mailboxCount),
            Self.counted("sign_out_storage_vaults", vaultCount),
        ].compactMap { $0 }.joined(separator: ", ")
        return KitRules.facts([counts, 0 < byteCount ? sidecarSize(byteCount) : nil]) ?? ""
    }

    /// "nas, sam-phone and 1 more device".
    private var users: String {
        let more = [
            Self.counted("sign_out_storage_more_devices", moreDeviceCount),
            Self.counted("sign_out_storage_more_people", morePersonCount),
        ].compactMap { $0 }
        return (otherNames + more).formatted(.list(type: .and))
    }

    private static func counted(_ id: String, _ count: Int) -> String? {
        0 < count ? sidecarText(id, count) : nil
    }
}
