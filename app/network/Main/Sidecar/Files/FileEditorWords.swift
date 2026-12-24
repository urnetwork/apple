//
//  FileEditorWords.swift
//  URnetwork
//
//  The words of a file's card and its pages (DESIGN-UI T43 to T46).
//

import Foundation
import URnetworkSdk

enum FileEditorWords {
    private static var loadFailed: String { String(localized: "Couldn't load. Check your connection and try again.") }

    /// The one quiet line under the file's name: what stands between the
    /// person and this file, or where it is. The first of them that is true.
    static func stands(_ screen: FileEditorScreen, _ file: FileEditorScreen.File) -> String {
        if !screen.waiter.isEmpty {
            return KitRules.facts([sidecarText("bot_file_wants"), sidecarName(screen.waiter)]) ?? ""
        }
        if !file.readOnly.isEmpty {
            return KitRules.facts([sidecarText("calendar_links_read_only"), file.readOnly]) ?? ""
        }
        if file.stateId == "waiting" { return sidecarText("bot_file_waiting") }
        if screen.isDirty { return sidecarText("bot_file_draft") }
        let changed = changed(by: file.writer, at: file.changedAtMillis)
        if file.stateId == "merged" {
            return KitRules.facts([sidecarText("bot_file_merged"), changed]) ?? ""
        }
        return KitRules.facts([file.folder.isEmpty ? nil : sidecarAddress(file.folder), changed]) ?? ""
    }

    /// What was not done, nil for nothing. Saving and leaving keep what was
    /// typed, and say so.
    static func problem(_ screen: FileEditorScreen) -> String? {
        switch screen.failedId {
        case "": return nil
        case SdkFileEditorActSave, SdkFileEditorActDraft, SdkFileEditorActLeave:
            return screen.isOffline ? sidecarText("bot_file_save_offline") : sidecarText("bot_file_save_failed")
        case SdkFileEditorActExport: return sidecarText("bot_file_export_failed")
        case SdkFileEditorActFind where screen.isOffline: return sidecarText("bot_file_find_offline")
        default: return loadFailed
        }
    }

    /// "Changed 14:02 by build-helper", with what is known of it; nil for
    /// nothing.
    static func changed(by writer: String, at millis: Int64, now: Date = Date()) -> String? {
        guard let at = sidecarDate(millis: millis) else { return writer.isEmpty ? nil : sidecarName(writer) }
        let time = at.formatted(
            date: Calendar.current.isDate(at, inSameDayAs: now) ? .omitted : .abbreviated, time: .shortened
        )
        return writer.isEmpty
            ? sidecarText("bot_file_changed", time) : sidecarText("bot_file_changed_by", time, sidecarName(writer))
    }

    /// Which lines are whose, by the sign that each has.
    static var sides: String { "− \(sidecarText("bot_file_yours"))   + \(sidecarText("bot_file_theirs"))" }

    /// The file that is asked for, and what was typed where none was found.
    static func none(_ screen: FileEditorScreen) -> String {
        sidecarText(
            "search_none_found",
            (screen.words.isEmpty ? screen.path : screen.words).trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    /// The names by the places they are in, in the order that they came.
    static func places(_ cards: [FileEditorCard]) -> [(place: String, cards: [FileEditorCard])] {
        var places: [(place: String, cards: [FileEditorCard])] = []
        for card in cards {
            if let index = places.firstIndex(where: { $0.place == card.location }) {
                places[index].cards.append(card)
            } else {
                places.append((card.location, [card]))
            }
        }
        return places
    }
}
