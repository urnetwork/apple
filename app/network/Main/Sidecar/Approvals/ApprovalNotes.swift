//
//  ApprovalNotes.swift
//  URnetwork
//
//  What a request's page says beside its title: what approving does, what this
//  device warns of, why it takes no approval, and what the request holds, a
//  line each. The sdk names each sentence, line and choice by an id
//  (sidecar_approval_notes.go), and the words are the app's. One without words
//  here shows the core's own English: nothing of a request is ever left out.
//

import Foundation
import URnetworkSdk

/// A value of a line or of a sentence.
struct ApprovalValue {
    let id: String
    /// an SdkSidecarApprovalValue*, which says how it is written
    let kindId: String
    let text: String
    let number: Int64

    /// Exactly what the request holds, or what came from outside: never in a
    /// sentence, where it could pass for the page's own words.
    var isContent: Bool { kindId == SdkSidecarApprovalValueContent }

    var asked: [String] { [id, kindId, text, number.description] }
}

/// One sentence of ours about a request.
struct ApprovalNote {
    /// an SdkSidecarApprovalNote*, "" for one that is its text alone
    let id: String
    /// the line it is about, an SdkSidecarApprovalField*
    let fieldId: String
    let values: [ApprovalValue]
    /// the whole sentence in English
    let text: String

    var asked: [String] { [id, fieldId, text] + values.flatMap(\.asked) }
}

/// One line of what a request holds.
struct ApprovalLine {
    /// an SdkSidecarApprovalField*, and what the line is called in English
    let id: String
    let name: String
    /// empty for a line that is its text alone
    let values: [ApprovalValue]
    let text: String
    /// an agent or somebody else wrote it
    let isOutside: Bool
    /// which entry of several it belongs to, 0 for the only one
    let entryNumber: Int64
    /// what a change replaces
    let before: String
    let isChange: Bool

    var asked: [String] { [id, name, text, before, entryNumber.description] + values.flatMap(\.asked) }
}

extension ApprovalNote {
    init(_ note: SdkSidecarApprovalNote) {
        self.init(id: note.id_, fieldId: note.fieldId, values: ApprovalValue.list(note.values), text: note.text)
    }

    static func list(_ notes: SdkSidecarApprovalNoteList?) -> [ApprovalNote] {
        sidecarValues(notes?.len(), { notes?.get($0) }) { ApprovalNote($0) }
    }
}

extension ApprovalLine {
    static func list(_ lines: SdkSidecarApprovalFieldList?) -> [ApprovalLine] {
        sidecarValues(lines?.len(), { lines?.get($0) }) {
            ApprovalLine(
                id: $0.labelId,
                name: $0.name,
                values: ApprovalValue.list($0.values),
                text: $0.text,
                isOutside: $0.outside,
                entryNumber: $0.entryNumber,
                before: $0.before,
                isChange: $0.changes
            )
        }
    }
}

private extension ApprovalValue {
    static func list(_ values: SdkSidecarApprovalNoteValueList?) -> [ApprovalValue] {
        sidecarValues(values?.len(), { values?.get($0) }) {
            ApprovalValue(id: $0.id_, kindId: $0.kindId, text: $0.text, number: $0.number)
        }
    }
}

enum ApprovalNoteWords {
    /// A sentence in the person's language, else the core's English. What it is
    /// about stands beside it (`quoted`).
    static func sentence(_ note: ApprovalNote) -> String {
        switch note.id {
        case SdkSidecarApprovalNoteSignsOutBrowsers:
            return counted(note) { sidecarText("approval_note_signs_out_browsers", $0, $1) }
        case SdkSidecarApprovalNoteSignsOutTheirBrowsers:
            return counted(note) { sidecarText("approval_note_signs_out_their_browsers", $0, $1) }
        default:
            break
        }
        guard !note.id.isEmpty, let sentence = words("approval_note_" + note.id) else { return note.text }
        let wanted = placeholders(sentence)
        if wanted.isEmpty {
            return sentence
        }
        if wanted == ["%@"], !note.fieldId.isEmpty {
            return String(format: sentence, locale: .current, PendingApprovalWords.label(note.fieldId))
        }
        // our own values, such as a device and a time, in the order that the
        // sentence numbers them. What came from outside stands beside it
        let values = note.values.filter { !$0.isContent }.map { value($0) ?? "" }
        guard Set(wanted).count == values.count, wanted.allSatisfy({ $0.hasSuffix("@") }), !values.contains("") else {
            // it wants more than this build knows to give it
            return note.text
        }
        return String(format: sentence, locale: .current, arguments: values)
    }

    /// A sentence of how many there are and for how many days, whose form goes
    /// by the first; else the core's English.
    private static func counted(_ note: ApprovalNote, _ sentence: (Int64, Int64) -> String) -> String {
        guard note.values.count == 2, note.values.allSatisfy({ $0.kindId == SdkSidecarApprovalValueCount }) else {
            return note.text
        }
        return sentence(note.values[0].number, note.values[1].number)
    }

    /// What of the request the sentence is about, each on a line of its own.
    static func quoted(_ note: ApprovalNote) -> [KitFact] {
        note.values.filter(\.isContent).map {
            KitFact(label: PendingApprovalWords.label($0.id), value: isolated($0.text))
        }
    }

    /// A value as its kind is written, else its text. Nil for one of a kind
    /// this build doesn't know that is no text: a line with it shows whole, as
    /// the core wrote it.
    static func value(_ value: ApprovalValue) -> String? {
        switch value.kindId {
        case SdkSidecarApprovalValueCount:
            return value.number.formatted()
        case SdkSidecarApprovalValueTime:
            // the very time that is approved, not how far away it is
            return sidecarDate(millis: value.number)?.formatted(date: .abbreviated, time: .shortened) ?? value.text
        case SdkSidecarApprovalValueDay:
            return sidecarDate(millis: value.number)?.formatted(date: .abbreviated, time: .omitted) ?? value.text
        case SdkSidecarApprovalValueAmount:
            return amount(value.number, currency: value.text)
        case SdkSidecarApprovalValueWord:
            return words("approval_word_" + value.id) ?? value.text
        case SdkSidecarApprovalValueCode, SdkSidecarApprovalValueMember:
            return sidecarAddress(value.text)
        case SdkSidecarApprovalValueContent, SdkSidecarApprovalValueDevice:
            return isolated(value.text)
        default:
            return value.text.isEmpty ? nil : isolated(value.text)
        }
    }

    /// The words of an id, nil where this build has none.
    static func words(_ wordsId: String) -> String? {
        let words = sidecarText(wordsId)
        return words == wordsId ? nil : words
    }

    /// Billionths of a currency, to the last digit.
    private static func amount(_ billionths: Int64, currency: String) -> String {
        if currency == "USD" {
            return KitMoney.text(nanoUsd: billionths, form: .exact)
        }
        return "\((Decimal(billionths) / 1_000_000_000).formatted()) \(currency)"
    }

    /// Someone's own words on a page that reads right to left: they keep their
    /// direction. Elsewhere a copy of them is the words alone.
    private static func isolated(_ text: String) -> String {
        KitRules.isRightToLeft ? sidecarName(text) : text
    }

    private static func placeholders(_ format: String) -> [String] {
        guard let pattern = try? NSRegularExpression(pattern: "%[0-9$#]*(@|l*[dufs])") else { return [] }
        let whole = NSRange(format.startIndex..., in: format)
        return pattern.matches(in: format, range: whole).compactMap { match in
            Range(match.range, in: format).map { String(format[$0]) }
        }
    }
}
