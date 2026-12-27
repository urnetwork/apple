//
//  TakeoutWords.swift
//  URnetwork
//

import Foundation
import URnetworkSdk

enum TakeoutWords {
    /// Nil for a part that this build has no words for.
    static func part(_ partId: String) -> String? {
        switch partId {
        case "files": return sidecarText("takeout_part_files")
        case "repositories": return sidecarText("takeout_part_repositories")
        case "mail": return sidecarText("takeout_part_mail")
        case "logins": return sidecarText("takeout_part_logins")
        case "sessions": return sidecarText("takeout_part_sessions")
        case "programs": return sidecarText("takeout_part_programs")
        case "settings": return sidecarText("takeout_part_settings")
        default: return nil
        }
    }

    static func size(_ byteCount: Int64, isAbout: Bool) -> String {
        isAbout ? sidecarText("takeout_size_about", sidecarSize(byteCount)) : sidecarSize(byteCount)
    }

    /// Nil for something that this build has no words for.
    static func left(_ left: TakeoutScreen.Left) -> String? {
        switch left.id {
        case "old_versions": return sidecarText("takeout_left_old_versions", left.count)
        case "elsewhere": return sidecarText("takeout_left_elsewhere", left.count)
        case "mail_elsewhere": return sidecarText("takeout_left_mail_elsewhere")
        case "calendars": return sidecarText("takeout_left_calendars")
        case "passkeys": return sidecarText("takeout_left_passkeys")
        case "logins": return sidecarText("takeout_left_logins")
        case "logins_here": return sidecarText("takeout_left_logins_here")
        case "team": return sidecarText("takeout_left_team", left.count)
        case "team_closed": return sidecarText("takeout_left_team_closed", left.count)
        case "groups": return sidecarText("takeout_left_groups", left.count)
        case "members": return sidecarText("takeout_left_members", left.count)
        case "drafts": return sidecarText("takeout_left_drafts", left.count)
        case "unread": return sidecarText("takeout_left_unread", left.count)
        default: return nil
        }
    }

    /// One line of what the copy goes without: the part, or the one of its things
    /// that is missing. One of a part that this build has no words for goes by its
    /// name, and nil is one without either.
    static func missing(_ missing: TakeoutScreen.Missing) -> String? {
        guard let part = part(missing.partId) else {
            return missing.name.isEmpty ? nil : sidecarName(missing.name)
        }
        return missing.name.isEmpty ? part : sidecarText("takeout_missing_named", part, sidecarName(missing.name))
    }

    /// How the copy ended, over the rows of what it went without.
    static func done(_ screen: TakeoutScreen) -> String {
        sidecarText(screen.isWhole ? "takeout_done" : "takeout_missing_done")
    }

    /// The same in one short line, where no rows follow.
    static func ended(_ screen: TakeoutScreen) -> String {
        sidecarText(screen.isWhole ? "takeout_done" : "takeout_incomplete")
    }

    /// Those that the list doesn't name, nil for none.
    static func more(_ screen: TakeoutScreen) -> String? {
        let count = screen.missingCount - Int64(screen.missing.filter { missing($0) != nil }.count)
        return 0 < count ? sidecarText("takeout_missing_more", count) : nil
    }

    /// What the row in Storage says under its title.
    static func row(_ screen: TakeoutScreen) -> String {
        switch screen.stage {
        case .running: return progress(screen)
        case .stopped: return sidecarText("takeout_stopped")
        case .done: return ended(screen)
        case .ready: return sidecarText(screen.isPlanEnded ? "takeout_plan_ended" : "takeout_row_line")
        }
    }

    static func progress(_ screen: TakeoutScreen) -> String {
        sidecarText("takeout_progress", sidecarSize(screen.doneByteCount), sidecarSize(screen.totalByteCount))
    }

    /// What it does now, nil for a part without words.
    static func activity(_ screen: TakeoutScreen) -> String? {
        screen.stateId == SdkSidecarTakeoutStateWaiting
            ? sidecarText("takeout_waiting")
            : part(screen.runningPartId).map { sidecarText("takeout_running", $0) }
    }

    /// Of the folder that was picked; nil while nothing is known of its room.
    static func room(_ screen: TakeoutScreen) -> String? {
        guard !screen.place.isEmpty, !screen.isReadingPlace, 0 <= screen.freeByteCount else { return nil }
        return sidecarText(
            screen.hasRoom ? "takeout_needs" : "takeout_no_room",
            sidecarSize(screen.needByteCount), sidecarSize(screen.freeByteCount)
        )
    }

    /// What to type where nothing asks for the device's unlock.
    static func typed(_ word: String) -> String {
        #if os(macOS)
        return sidecarText("takeout_type_word", sidecarName(word))
        #else
        return sidecarText("takeout_type_word_phone", sidecarName(word))
        #endif
    }

    /// Why nothing was done; nil for nothing to say, as where the person closed
    /// the computer's own prompt.
    static func error(_ errorId: String) -> String? {
        switch errorId {
        case "": return nil
        case "folder": return sidecarText("takeout_error_folder")
        case "folder_gone": return sidecarText("takeout_error_folder_gone")
        case "folder_other": return sidecarText("takeout_error_folder_other")
        case "no_room": return sidecarText("takeout_error_no_room")
        case "network": return sidecarText("takeout_error_network")
        case "locked": return sidecarText("takeout_error_locked")
        case "busy": return sidecarText("takeout_error_busy")
        case "typed": return sidecarText("takeout_error_typed")
        case "unlock": return sidecarText("takeout_error_unlock")
        case "person_only": return sidecarText("takeout_error_person_only")
        case "unavailable": return sidecarText("takeout_error_unavailable")
        case _ where errorId.hasPrefix("UNLOCK_"): return UnlockWords.refusal(errorId)
        default: return sidecarOlderUr(errorId) ?? sidecarText("takeout_error_failed")
        }
    }
}
