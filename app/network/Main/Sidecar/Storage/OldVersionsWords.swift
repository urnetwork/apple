//
//  OldVersionsWords.swift
//  URnetwork
//
//  What the pages of old versions say. Names and paths are the words of whoever
//  made the files: text, never a link, and in no log.
//

import Foundation
import URnetworkSdk

enum OldVersionsWords {
    static func title(_ place: OldVersionsScreen.Place) -> String {
        place.name.isEmpty ? sidecarText("old_versions_unnamed", sidecarAddress(place.shortId)) : sidecarName(place.name)
    }

    /// The folder's own name, and at the top the place's.
    static func title(_ folder: OldVersionsScreen.Folder) -> String {
        guard let name = folder.path.split(separator: "/").last else { return title(folder.place) }
        return sidecarName(String(name))
    }

    /// A 0 is a thing that wasn't counted, or isn't there: nothing is said of it.
    static func row(_ row: OldVersionsScreen.Row) -> String? {
        KitRules.facts([
            versions(row.versionCount),
            row.isFolder ? files(row.fileCount) : nil,
            total(row.byteCount),
            row.isRemoved ? sidecarText("old_versions_removed") : nil,
            row.isDropping ? sidecarText("old_versions_dropping") : nil,
        ])
    }

    static func file(_ file: OldVersionsScreen.CheckedFile) -> String? {
        KitRules.facts([versions(file.versionCount), file.isRemoved ? sidecarText("old_versions_removed") : nil])
    }

    static func versions(_ count: Int64) -> String? {
        0 < count ? sidecarText("old_versions_count", count) : nil
    }

    static func files(_ count: Int64) -> String? {
        0 < count ? sidecarText("old_versions_files", count) : nil
    }

    static func total(_ byteCount: Int64) -> String? {
        0 < byteCount ? sidecarText("old_versions_total", sidecarSize(byteCount)) : nil
    }

    /// Over the rows: that nothing can be deleted there, or why they aren't as
    /// elsewhere.
    static func notes(_ folder: OldVersionsScreen.Folder) -> [String] {
        [
            folder.place.isLocked ? sidecarText("old_versions_locked") : nil,
            folder.shown.body == .skeleton ? sidecarText("old_versions_counting") : nil,
            folder.shown.body == .content && !folder.isCounted ? sidecarText("old_versions_uncounted") : nil,
            folder.shown.body == .content ? total(folder.byteCount) : nil,
        ].compactMap { $0 }
    }

    // MARK: the check

    /// Under the path: how much goes, with what no other device has, from when,
    /// and how much room it makes.
    static func goes(_ choice: OldVersionsScreen.Choice) -> [String] {
        var lines: [String?] = [
            KitRules.facts([versions(choice.versionCount), choice.isFolder ? files(choice.fileCount) : nil]),
            0 < choice.unsentCount ? sidecarText("old_versions_unsent", choice.unsentCount) : nil,
        ]
        if let oldestAt = choice.oldestAt, let newestAt = choice.newestAt {
            lines.append(sidecarText("old_versions_check_dates", day(oldestAt), day(newestAt)))
        }
        lines.append(
            0 < choice.freedByteCount
                ? sidecarText("old_versions_frees", sidecarSize(choice.freedByteCount))
                : sidecarText("old_versions_frees_none")
        )
        return lines.compactMap { $0 }
    }

    /// What stays, in the order it came. One without words here is missing, and
    /// then nothing is deleted from this page (isTold).
    static func stays(_ choice: OldVersionsScreen.Choice) -> [String] {
        choice.stayIds.compactMap { stayWordsIds[$0] }.map { sidecarText($0) } + [
            0 < choice.sharedByteCount
                ? sidecarText("old_versions_shared", sidecarSize(choice.sharedByteCount)) : nil,
            0 < choice.keptByteCount
                ? sidecarText("old_versions_kept", sidecarSize(choice.keptByteCount)) : nil,
        ].compactMap { $0 }
    }

    /// The page says all that stays.
    static func isTold(_ choice: OldVersionsScreen.Choice) -> Bool {
        choice.stayIds.allSatisfy { stayWordsIds[$0] != nil }
    }

    /// Why it wasn't deleted, or can't be here; nil for nothing.
    static func reason(_ choice: OldVersionsScreen.Choice) -> String? {
        let lines = [
            choice.errorId.isEmpty ? nil : error(choice.errorId),
            choice.isPartly ? sidecarText("old_versions_partly") : nil,
            isTold(choice) ? nil : sidecarText("old_versions_stays_unknown"),
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// The two times, neither of them chosen for the person.
    static let whens: [(id: String, wordsId: String)] = [
        (SdkSidecarOldVersionsWhenWeek, "old_versions_when_week"),
        (SdkSidecarOldVersionsWhenNow, "old_versions_when_now"),
    ]

    // MARK: what was deleted

    static func done(_ done: OldVersionsScreen.Done) -> String {
        [
            done.isNow ? sidecarText("old_versions_done_now") : sidecarText("old_versions_done_week", time(done.runsAt)),
            done.doSmallFilesStay ? sidecarText("old_versions_done_small") : nil,
        ].compactMap { $0 }.joined(separator: "\n")
    }

    static func state(_ deletion: OldVersionsScreen.Deletion) -> String {
        switch deletion.stateId {
        case SdkSidecarOldVersionsStatePending: return sidecarText("old_versions_state_pending", time(deletion.runsAt))
        case SdkSidecarOldVersionsStateRunning: return sidecarText("old_versions_state_running")
        case SdkSidecarOldVersionsStateDone: return sidecarText("old_versions_state_done")
        case SdkSidecarOldVersionsStateStopped: return sidecarText("old_versions_state_stopped")
        case SdkSidecarOldVersionsStateRefused: return sidecarText("old_versions_state_refused")
        default: return sidecarText("old_versions_state_unsure")
        }
    }

    /// Over a deletion: how it stands, or what it is where this device can't
    /// name its files.
    static func title(_ deletion: OldVersionsScreen.Deletion) -> String {
        deletion.paths.isEmpty ? sidecarText("old_versions_title") : state(deletion)
    }

    /// Under it.
    static func supporting(_ deletion: OldVersionsScreen.Deletion) -> String? {
        guard deletion.paths.isEmpty else { return facts(deletion) }
        return [state(deletion), facts(deletion)].compactMap { $0 }.joined(separator: "\n")
    }

    /// Its first files, how many more, and what came of it.
    static func facts(_ deletion: OldVersionsScreen.Deletion) -> String? {
        let more = deletion.morePathCount
        let lines = deletion.paths.map(sidecarAddress) + [
            more <= 0 ? nil : deletion.paths.isEmpty ? files(more) : sidecarText("old_versions_more", more),
            0 < deletion.freedByteCount
                ? sidecarText("old_versions_freed", sidecarSize(deletion.freedByteCount)) : nil,
            deletion.errorId.isEmpty ? nil : error(deletion.errorId),
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// Why something wasn't read or done. One that this app doesn't know failed.
    static func error(_ id: String) -> String {
        sidecarOlderUr(id) ?? sidecarText(errorWordsIds[id] ?? "old_versions_error_failed")
    }

    /// Of a read that says no more, it can't be reached now: nothing was tried.
    static func unread(_ shown: KitShown) -> String {
        error(shown.errorId.isEmpty ? SdkSidecarOldVersionsErrorUnavailable : shown.errorId)
    }

    private static func day(_ at: Date) -> String { at.formatted(date: .abbreviated, time: .omitted) }
    private static func time(_ at: Date) -> String { at.formatted(date: .abbreviated, time: .shortened) }

    private static let stayWordsIds: [String: String] = [
        SdkSidecarOldVersionsStaySmallFiles: "old_versions_stays_small_files",
        SdkSidecarOldVersionsStayFullCopies: "old_versions_stays_full_copies",
        SdkSidecarOldVersionsStayMayFullCopies: "old_versions_stays_may_full_copies",
        SdkSidecarOldVersionsStayOffline: "old_versions_stays_offline_devices",
        SdkSidecarOldVersionsStayUndoCopies: "old_versions_stays_undo_copies",
    ]

    private static let errorWordsIds: [String: String] = [
        SdkSidecarOldVersionsErrorChanged: "old_versions_error_changed",
        SdkSidecarOldVersionsErrorGone: "old_versions_error_gone",
        SdkSidecarOldVersionsErrorHolderOffline: "old_versions_error_holder_offline",
        SdkSidecarOldVersionsErrorLimit: "old_versions_error_limit",
        SdkSidecarOldVersionsErrorLocked: "old_versions_error_locked",
        SdkSidecarOldVersionsErrorNotAllowed: "old_versions_error_not_allowed",
        SdkSidecarOldVersionsErrorNothing: "old_versions_error_nothing",
        SdkSidecarOldVersionsErrorStorageFull: "old_versions_error_storage_full",
        SdkSidecarOldVersionsErrorTooLarge: "old_versions_error_too_large",
        SdkSidecarOldVersionsErrorTooLate: "old_versions_error_too_late",
        SdkSidecarOldVersionsErrorTyped: "old_versions_error_typed",
        SdkSidecarOldVersionsErrorUnavailable: "old_versions_error_unavailable",
        SdkSidecarOldVersionsErrorUnfollowed: "old_versions_error_unfollowed",
        SdkSidecarOldVersionsErrorUnlock: "old_versions_error_unlock",
        SdkSidecarOldVersionsErrorUnsure: "old_versions_error_unsure",
        SdkSidecarOldVersionsErrorFailed: "old_versions_error_failed",
    ]
}
