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
        let changed = changed(file.change)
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

    /// "Changed 14:02 by build-helper on laptop", "Changed just now by you":
    /// with what is known of it; nil for nothing.
    static func changed(_ change: FileEditorLastChange, now: Date = Date()) -> String? {
        let isYou = change.byId == SdkFileEditorByYou
        let writer = change.writer.isEmpty ? nil : sidecarName(change.writer)
        // a device is said with who used it
        let device = change.device.isEmpty || (!isYou && writer == nil) ? nil : sidecarName(change.device)
        if change.isNow {
            switch (isYou, writer, device) {
            case (true, _, let device?): return sidecarText("bot_file_changed_now_you_on", device)
            case (true, _, nil): return sidecarText("bot_file_changed_now_you")
            case (false, let writer?, let device?): return sidecarText("bot_file_changed_now_by_on", writer, device)
            case (false, let writer?, nil): return sidecarText("bot_file_changed_now_by", writer)
            default: return sidecarText("bot_file_changed_now")
            }
        }
        guard let at = sidecarDate(millis: change.atMillis) else { return isYou ? nil : writer }
        let time = at.formatted(
            date: Calendar.current.isDate(at, inSameDayAs: now) ? .omitted : .abbreviated, time: .shortened
        )
        switch (isYou, writer, device) {
        case (true, _, let device?): return sidecarText("bot_file_changed_you_on", time, device)
        case (true, _, nil): return sidecarText("bot_file_changed_you", time)
        case (false, let writer?, let device?): return sidecarText("bot_file_changed_by_on", time, writer, device)
        case (false, let writer?, nil): return sidecarText("bot_file_changed_by", time, writer)
        default: return sidecarText("bot_file_changed", time)
        }
    }

    /// "Dana wrote “the hotel by the river” on Dec 14", with what was looked for
    /// in bold, wherever the language puts the words.
    static func found(by mail: FileEditorMail) -> AttributedString {
        // stands for the words until the line is made: a sender's name can hold
        // the same ones
        let slot = "\u{FFFC}"
        let date = sidecarDate(millis: mail.atMillis)?.formatted(date: .abbreviated, time: .omitted) ?? ""
        let line = mail.isOwn
            ? sidecarText("bot_file_why_mail_you", sidecarName(slot), date)
            : sidecarText(
                "bot_file_why_mail", sidecarName(mail.from.replacingOccurrences(of: slot, with: "")),
                sidecarName(slot), date
            )
        var words = AttributedString(mail.words)
        for mark in mark(mail) {
            words[mark].inlinePresentationIntent = .stronglyEmphasized
        }
        guard let place = line.range(of: slot) else { return AttributedString(line) }
        return AttributedString(line[..<place.lowerBound]) + words + AttributedString(line[place.upperBound...])
    }

    /// What of the mail's words was looked for. One that doesn't fit them is
    /// left out.
    private static func mark(_ mail: FileEditorMail) -> [Range<AttributedString.Index>] {
        let words = AttributedString(mail.words)
        return mail.marks.compactMap { mark in
            guard 0 < mark.length, 0 <= mark.location, let range = Range(mark, in: mail.words) else { return nil }
            return Range(range, in: words)
        }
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
