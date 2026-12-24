//
//  FileEditorTyping.swift
//  URnetwork
//
//  What the person types in a file, as the sdk takes it: the one range that
//  changed since it was last told, in UTF-16 as the system's text counts, and
//  never the whole text (DESIGN-UI T44).
//

import Foundation

/// `text` in place of what is from `start` to `end`.
struct FileEditorEdit: Equatable {
    let start: Int
    let end: Int
    let text: String
}

/// The part of a text that the sdk has not heard of: from `start` on, `had`
/// units of what the sdk has are `has` units of what the field has.
struct FileEditorChange: Equatable {
    private(set) var start: Int
    private(set) var had: Int
    private(set) var has: Int

    init(at start: Int, had: Int, has: Int) {
        self.start = start
        self.had = had
        self.has = has
    }

    /// Takes in one more change, which is in the field's units.
    mutating func add(at start: Int, had: Int, has: Int) {
        let end = max(self.start + self.has, start + had)
        // what the change took beyond this one is what the sdk has too
        let beyond = end - (self.start + self.has)
        let before = max(self.start - start, 0)
        self.had += beyond + before
        self.start -= before
        self.has = end - self.start + has - had
    }
}

/// Where each line starts, in UTF-16, the empty last one's too. A change moves
/// those after it and reads only what is new.
struct FileEditorLines: Equatable {
    private(set) var starts: [Int] = [0]

    init(_ text: NSString = "") {
        starts += Self.starts(in: text, from: 0)
    }

    mutating func replace(at start: Int, had: Int, with new: NSString) {
        // a line that starts at `start` follows a break before the change
        let first = index(after: start)
        let last = index(after: start + had)
        let moved = new.length - had
        if moved != 0 {
            for index in last..<starts.count {
                starts[index] += moved
            }
        }
        starts.replaceSubrange(first..<last, with: Self.starts(in: new, from: start))
    }

    /// The number of the line that starts at `offset`, nil within a line.
    func number(at offset: Int) -> Int? {
        let next = index(after: offset)
        return 0 < next && starts[next - 1] == offset ? next : nil
    }

    /// The first line that starts after `offset`.
    private func index(after offset: Int) -> Int {
        var low = 0
        var high = starts.count
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= offset {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }

    /// Only a line feed ends a line, as in the comparison of two texts.
    private static func starts(in text: NSString, from offset: Int) -> [Int] {
        var starts: [Int] = []
        var rest = NSRange(location: 0, length: text.length)
        while true {
            let found = text.range(of: "\n", options: .literal, range: rest)
            guard found.location != NSNotFound else { return starts }
            rest = NSRange(location: NSMaxRange(found), length: text.length - NSMaxRange(found))
            starts.append(offset + rest.location)
        }
    }
}

/// The text as the person has it, ahead of the sdk's. What they type goes as
/// the range that changed; the sdk's own text comes back only when it is
/// another one: an undo, a merge, a file that opened.
@MainActor
final class FileEditorTyping {
    /// sends an edit of the text of `revision`
    var send: (_ edit: FileEditorEdit, _ revision: Int64, _ cursor: Int) -> Void = { _, _, _ in }
    /// the field's text and cursor as they are now
    var held: () -> (text: NSString, cursor: Int) = { ("", 0) }

    private(set) var revision: Int64 = -1
    private(set) var lines = FileEditorLines()
    private var change: FileEditorChange?

    /// Whether the field is to take the sdk's text. What was typed and not
    /// sent was of another text.
    func take(revision: Int64, text: String) -> Bool {
        guard revision != self.revision else { return false }
        self.revision = revision
        change = nil
        lines = FileEditorLines(text as NSString)
        return true
    }

    /// The field changed, by the person.
    func changed(at start: Int, had: Int, with new: NSString) {
        lines.replace(at: start, had: had, with: new)
        if change == nil {
            change = FileEditorChange(at: start, had: had, has: new.length)
        } else {
            change?.add(at: start, had: had, has: new.length)
        }
    }

    /// Sends what was typed: at each change, but for a word that the keyboard
    /// still composes, and that too before Save, Undo and Back.
    func flush() {
        guard let change else { return }
        self.change = nil
        let (text, cursor) = held()
        let range = NSRange(location: change.start, length: change.has)
        guard NSMaxRange(range) <= text.length else { return }
        send(
            FileEditorEdit(start: change.start, end: change.start + change.had, text: text.substring(with: range)),
            revision, cursor
        )
    }
}
