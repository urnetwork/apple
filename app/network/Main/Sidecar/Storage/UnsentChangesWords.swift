//
//  UnsentChangesWords.swift
//  URnetwork
//
//  What the page of changes that aren't in the storage says, and what it asks
//  before a version is lost. Names, paths and what the versions say are the
//  words of whoever wrote them: text, never a link, and in no log.
//

import Foundation
import URnetworkSdk

/// One thing that the person may do about a change.
struct UnsentChoice: Equatable, Identifiable {
    struct Question: Equatable {
        let title: String
        /// what goes and what stays
        let message: String
    }

    /// an SdkSidecarStorageConflictTake*
    let id: String
    let label: String
    /// beside it, nil for nothing
    var note: String?
    /// a version is lost by it
    var isDanger = false
    /// asked before it, nil where nothing is lost
    var question: Question?

    var isAgain: Bool { id == SdkSidecarStorageConflictTakeAgain }
}

enum UnsentChangesWords {
    typealias Change = UnsentChangesScreen.Change
    typealias Version = UnsentChangesScreen.Version

    static func title(_ change: Change) -> String {
        switch change.kindId {
        case SdkSidecarStorageConflictKindFile: return sidecarName(change.name)
        case SdkSidecarStorageConflictKindDeposit: return sidecarText("unsent_deposit")
        default: return sidecarText("unsent_mail")
        }
    }

    private static let reasonWordsIds = [
        SdkSidecarStorageConflictReasonChanged: "unsent_reason_changed",
        SdkSidecarStorageConflictReasonNotAllowed: "unsent_reason_not_allowed",
        SdkSidecarStorageConflictReasonRepositoryGone: "unsent_reason_repository_gone",
        SdkSidecarStorageConflictReasonNoRoom: "unsent_reason_no_room",
        SdkSidecarStorageConflictReasonNotStorable: "unsent_reason_not_storable",
        SdkSidecarStorageConflictReasonFailed: "unsent_reason_failed",
        SdkSidecarStorageConflictReasonUncertain: "unsent_reason_uncertain",
        SdkSidecarStorageConflictReasonContentLost: "unsent_reason_content_lost",
        SdkSidecarStorageConflictReasonRefused: "unsent_reason_refused",
    ]

    static func reason(_ change: Change) -> String {
        sidecarText(reasonWordsIds[change.reasonId] ?? "unsent_reason_refused")
    }

    /// Who wrote a version, when, and how long this device's is.
    static func version(_ version: Version) -> String {
        guard version.isHere else { return theirs(version) }
        let when = version.at.map { sidecarWhen($0) } ?? ""
        if version.isRemoved {
            return sidecarText(version.isByAgent ? "unsent_here_deleted_agent" : "unsent_here_deleted", when)
        }
        return sidecarText(version.isByAgent ? "unsent_here_agent" : "unsent_here", when, sidecarSize(version.byteCount))
    }

    private static func theirs(_ version: Version) -> String {
        let isNamed = !version.deviceName.isEmpty
        let device = isNamed ? sidecarName(version.deviceName) : sidecarText("bot_sessions_another_device")
        guard let at = version.at else {
            return version.isRemoved
                ? KitRules.facts([device, sidecarText("old_versions_removed")]) ?? device
                : device
        }
        let when = sidecarWhen(at)
        guard version.isRemoved else { return sidecarText("unsent_there", device, when) }
        return isNamed
            ? sidecarText("unsent_there_deleted", device, when)
            : sidecarText("unsent_there_deleted_unnamed", when)
    }

    /// Why the other version isn't there to look at, nil where it is or where
    /// there is none.
    static func missing(_ change: Change) -> String? {
        guard change.theirs == nil, change.reasonId == SdkSidecarStorageConflictReasonChanged else { return nil }
        return sidecarText(change.isTheirsOffline ? "unsent_there_offline" : "unsent_there_unread")
    }

    /// What stands under a version's line when it can't be shown, nil else.
    static func unshown(_ version: Version) -> String? {
        switch version.textStateId {
        case SdkSidecarStorageConflictTextOther: return sidecarText("unsent_text_other")
        case SdkSidecarStorageConflictTextFailed: return sidecarText("unsent_text_failed")
        default: return nil
        }
    }

    // MARK: the choices

    /// Those that the sdk allows, in the paper's order, with none of them
    /// recommended.
    static func choices(_ change: Change) -> [UnsentChoice] {
        [
            change.canTakeAgain ? again(change) : nil,
            change.canTakeMine ? keepMine(change) : nil,
            change.canTakeTheirs ? takeTheirs(change) : nil,
            change.canTakeBoth
                ? UnsentChoice(id: SdkSidecarStorageConflictTakeBoth, label: sidecarText("bot_file_copy")) : nil,
            change.canDelete ? delete(change) : nil,
        ].compactMap { $0 }
    }

    private static func again(_ change: Change) -> UnsentChoice {
        UnsentChoice(
            id: SdkSidecarStorageConflictTakeAgain,
            label: sidecarText("unsent_again"),
            note: change.reasonId == SdkSidecarStorageConflictReasonUncertain ? sidecarText("unsent_again_twice") : nil
        )
    }

    private static func keepMine(_ change: Change) -> UnsentChoice {
        let id = SdkSidecarStorageConflictTakeMine
        let isRemoved = change.mine?.isRemoved == true
        if !isRemoved, change.theirs?.isRemoved == true {
            return UnsentChoice(id: id, label: sidecarText("unsent_keep_back"))
        }
        return UnsentChoice(
            id: id,
            label: sidecarText(isRemoved ? "unsent_keep_deleted" : "bot_file_keep"),
            isDanger: isRemoved,
            question: .init(
                title: sidecarText(isRemoved ? "unsent_keep_deleted_title" : "unsent_keep_title"),
                message: sidecarText(change.keepsNoOldVersions ? "unsent_keep_line_none" : "unsent_keep_line")
            )
        )
    }

    private static func takeTheirs(_ change: Change) -> UnsentChoice {
        let id = SdkSidecarStorageConflictTakeTheirs
        // nothing that was written is lost
        if change.mine?.isRemoved == true {
            return UnsentChoice(id: id, label: sidecarText("unsent_take_kept"))
        }
        return UnsentChoice(
            id: id,
            label: sidecarText("bot_file_take"),
            isDanger: true,
            question: .init(
                title: sidecarText("unsent_take_title"),
                message: [
                    sidecarText("unsent_take_line"),
                    change.theirs == nil ? sidecarText("unsent_take_unseen") : nil,
                ].compactMap { $0 }.joined(separator: "\n\n")
            )
        )
    }

    private static func delete(_ change: Change) -> UnsentChoice {
        let id = SdkSidecarStorageConflictTakeDelete
        if change.mine?.isRemoved == true {
            return UnsentChoice(id: id, label: sidecarText("unsent_forget"))
        }
        return UnsentChoice(
            id: id,
            label: String(localized: "Delete"),
            isDanger: true,
            question: .init(title: sidecarText("unsent_delete_title"), message: sidecarText("unsent_delete_line"))
        )
    }

    /// A version that is a deletion makes no file.
    static func save(_ change: Change) -> String {
        let files = [change.mine, change.theirs].compactMap { $0 }.filter { !$0.isRemoved }
        return sidecarText(1 < files.count ? "unsent_save_both" : "unsent_save_one")
    }

    // MARK: what came of it

    private static let errorWordsIds = [
        SdkSidecarStorageConflictErrorMoved: "unsent_error_moved",
        SdkSidecarStorageConflictErrorWaits: "unsent_error_waits",
        SdkSidecarStorageConflictErrorHolderOffline: "unsent_error_holder_offline",
        SdkSidecarStorageConflictErrorFolder: "unsent_error_folder",
        SdkSidecarStorageConflictErrorUnsure: "unsent_error_unsure",
    ]

    static func error(_ change: Change) -> String? {
        change.errorId.isEmpty ? nil : sidecarText(errorWordsIds[change.errorId] ?? "unsent_error_failed")
    }

    /// The folder alone: its whole path is the person's own business.
    static func saved(_ change: Change) -> String? {
        guard let path = change.savedPaths.first else { return nil }
        let folder = URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent
        return sidecarText("unsent_saved", sidecarName(folder))
    }

    /// nil where the change just left the list.
    static func done(_ done: UnsentChangesScreen.Done?) -> String? {
        guard let done else { return nil }
        let lines = [
            done.copyName.isEmpty ? nil : sidecarText("unsent_done_copy", sidecarName(done.copyName)),
            done.isWaiting ? sidecarText("unsent_done_waits") : nil,
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
