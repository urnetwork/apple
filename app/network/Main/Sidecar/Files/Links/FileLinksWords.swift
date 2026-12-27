//
//  FileLinksWords.swift
//  URnetwork
//
//  What the sheets of file links and their rows say. None says a link itself.
//

import Foundation
import URnetworkSdk

enum FileLinksWords {
    // MARK: a link

    static func title(_ link: FileLinksScreen.Link) -> String {
        link.name.isEmpty ? sidecarText("filelink_title") : sidecarName(link.name)
    }

    static func row(_ link: FileLinksScreen.Link) -> String? {
        guard !link.isUnread else { return sidecarText("filelink_unread") }
        return KitRules.facts([
            link.usesLeft.map { sidecarText("filelink_left", $0) } ?? sidecarText("filelink_uses_any"),
            link.endsAt.map(until),
            link.isServing ? nil : sidecarText("filelink_waiting"),
        ])
    }

    /// Of the link that was just made.
    static func made(_ screen: FileLinksScreen) -> String? {
        KitRules.facts([uses(Int64(screen.madeUseCount)), screen.madeEndsAt.map(until)])
    }

    private static func until(_ date: Date) -> String {
        sidecarText("bot_thr_until", date.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
    }

    // MARK: making one

    static let useCounts = [SdkSidecarFileLinkUsesOnce, SdkSidecarFileLinkUsesTen, SdkSidecarFileLinkUsesAny]
        .map { Int64($0) }
    static let lasts = [
        SdkSidecarFileLinkHour, SdkSidecarFileLinkDay, SdkSidecarFileLinkWeek, SdkSidecarFileLinkThirtyDay,
    ].map { Int64($0) }

    static func uses(_ count: Int64) -> String {
        switch count {
        case Int64(SdkSidecarFileLinkUsesOnce): return sidecarText("filelink_uses_once")
        case Int64(SdkSidecarFileLinkUsesTen): return sidecarText("filelink_uses_ten")
        case Int64(SdkSidecarFileLinkUsesAny): return sidecarText("filelink_uses_any")
        default: return count.formatted()
        }
    }

    static func lasts(_ millis: Int64) -> String {
        switch millis {
        case Int64(SdkSidecarFileLinkHour): return sidecarText("filelink_hour")
        case Int64(SdkSidecarFileLinkDay): return sidecarText("filelink_day")
        case Int64(SdkSidecarFileLinkWeek): return sidecarText("filelink_week")
        default: return sidecarText("filelink_month")
        }
    }

    /// What keeps it working, said before it is made.
    static func lives(_ whileId: String) -> String {
        guard whileId != SdkSidecarFileLinkWhileComputerOn else { return sidecarText("filelink_while_computer") }
        #if os(macOS)
        // with a window or without
        return sidecarText("filelink_while_app_runs")
        #else
        return sidecarText("filelink_while_app")
        #endif
    }

    // MARK: what went wrong

    private static let errorWordsIds: [String: String] = [
        SdkSidecarFileLinkErrorOffline: "filelink_error_offline",
        SdkSidecarFileLinkErrorFileChanged: "filelink_error_file_changed",
        SdkSidecarFileLinkErrorNoFile: "filelink_error_no_file",
        SdkSidecarFileLinkErrorNoSpace: "filelink_error_no_space",
        SdkSidecarFileLinkErrorNoLink: "filelink_error_no_link",
        SdkSidecarFileLinkErrorOtherNetwork: "filelink_error_other_network",
        SdkSidecarFileLinkErrorNotAllowed: "filelink_error_not_allowed",
        SdkSidecarFileLinkErrorNotServed: "filelink_error_not_served",
        SdkSidecarFileLinkErrorEnded: "filelink_error_ended",
        SdkSidecarFileLinkErrorSpent: "filelink_error_spent",
        SdkSidecarFileLinkErrorChanged: "filelink_error_changed",
        SdkSidecarFileLinkErrorCutOff: "filelink_error_cut_off",
        SdkSidecarFileLinkErrorExists: "filelink_error_exists",
    ]

    static func error(_ id: String) -> String {
        sidecarText(errorWordsIds[id] ?? "filelink_error_failed")
    }

    /// The same again may do.
    static func canTryAgain(_ id: String) -> Bool {
        switch id {
        case SdkSidecarFileLinkErrorOffline, SdkSidecarFileLinkErrorCutOff, SdkSidecarFileLinkErrorNotServed,
             SdkSidecarFileLinkErrorFileChanged:
            return true
        default:
            // failed, and one that a newer sdk names
            return errorWordsIds[id] == nil
        }
    }

    // MARK: a file that comes

    static func progress(_ screen: FileLinksScreen) -> KitProgress {
        guard 0 < screen.openTotalByteCount else { return .indefinite }
        return .filled(KitPart(filled: Double(screen.openByteCount) / Double(screen.openTotalByteCount)).clean)
    }

    static func came(_ screen: FileLinksScreen) -> String {
        guard 0 < screen.openTotalByteCount else { return sidecarSize(screen.openByteCount) }
        return sidecarText("takeout_progress", sidecarSize(screen.openByteCount), sidecarSize(screen.openTotalByteCount))
    }
}
