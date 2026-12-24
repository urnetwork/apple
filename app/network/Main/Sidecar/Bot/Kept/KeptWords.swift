//
//  KeptWords.swift
//  URnetwork
//
//  What the ids of unsaved work say (DESIGN-UI T85).
//

import Foundation
import URnetworkSdk

enum KeptWords {
    static func name(_ folder: KeptScreen.Folder) -> String {
        folder.name.isEmpty ? sidecarText("kept_unnamed") : sidecarName(folder.name)
    }

    static func name(_ repository: KeptScreen.Repository) -> String {
        repository.name.isEmpty ? sidecarText("kept_made_here") : sidecarAddress(repository.name)
    }

    /// How much of a repository's work is saved nowhere else.
    static func work(_ repository: KeptScreen.Repository) -> String? {
        KitRules.facts([
            repository.commitCount == 0 ? nil : sidecarText("kept_commits", Int(repository.commitCount)),
            repository.fileCount == 0 ? nil : sidecarText("kept_files", Int(repository.fileCount)),
        ])
    }

    /// What becomes of it. A way that this version doesn't know promises
    /// nothing.
    static func way(_ id: String) -> String {
        switch id {
        case SdkSidecarKeptSaves: return sidecarText("kept_saves")
        case SdkSidecarKeptPushes: return sidecarText("kept_pushes")
        default: return sidecarText("kept_stays")
        }
    }

    /// What a folder's own row says beside when it was left.
    static func state(_ folder: KeptScreen.Folder) -> String? {
        KitRules.facts([
            folder.isFormer ? sidecarText("kept_former") : nil,
            folder.isUnread ? sidecarText("kept_unread") : nil,
            folder.isBusy ? sidecarText("kept_busy") : nil,
        ])
    }

    /// A folder's own reasons, else a git host's.
    static func refusal(_ id: String) -> String {
        switch id {
        case SdkSidecarKeptRefusedBusy: return sidecarText("kept_refused_busy")
        case SdkSidecarKeptRefusedNotListed: return sidecarText("kept_refused_not_listed")
        case SdkSidecarKeptRefusedNothing: return sidecarText("kept_refused_nothing")
        case SdkSidecarKeptRefusedChanged: return sidecarText("kept_refused_changed")
        case SdkSidecarKeptRefusedHost: return sidecarText("kept_refused_refused")
        case SdkSidecarKeptRefusedUncertain: return sidecarText("kept_refused_uncertain")
        default: return GitWords.refusal(id)
        }
    }

    /// What the last act came to, nil for nothing to say.
    static func notice(_ notice: KeptScreen.Notice) -> String? {
        let said: String
        switch notice.id {
        case SdkSidecarKeptNoticeDeleted:
            return sidecarText(
                "kept_deleted", notice.name.isEmpty ? sidecarText("kept_unnamed") : sidecarName(notice.name)
            )
        case SdkSidecarKeptNoticePushed: said = sidecarText("kept_pushed", sidecarAddress(notice.name))
        case SdkSidecarKeptNoticeIsThere: said = sidecarText("kept_is_there", sidecarAddress(notice.name))
        case SdkSidecarKeptNoticeRefused: said = refusal(notice.refusalId)
        case SdkSidecarKeptNoticeCheck: said = sidecarText("git_check")
        default: return nil
        }
        return notice.isFolderGone ? said + "\n" + sidecarText("kept_gone") : said
    }

    /// All that goes with a folder, a line each, which the person agrees to.
    static func lost(_ folder: KeptScreen.Folder) -> [String] {
        var lines = [name(folder)]
        for repository in folder.repositories {
            lines.append(KitRules.facts([name(repository), work(repository)]) ?? "")
        }
        if folder.isUnread {
            lines.append(sidecarText("kept_unread"))
        }
        return lines
    }
}
