//
//  KitCodeBreaks.swift
//  URnetwork
//
//  Where an exact text goes on in a next line. Pure, so that it is tested away
//  from a screen; KitCodeText draws it.
//

import Foundation

/// A line that goes on.
struct KitCodeBreak: Equatable {
    /// The next line's first character.
    let at: Int
    /// The break is inside a word, which goes on.
    let isInWord: Bool
}

/// Where a text that a person decides on goes on in a next line. It wraps
/// between words, and inside a word only where the word is longer than a line,
/// there after an inner slash if there is one. No line ends after a slash that
/// begins a path: "rm -rf /a /" above "srv/web" would read as another command.
/// Every app has the same rule and the same cases (KitCodeBreaksTests).
struct KitCodeBreaks {
    private let units: [UInt16]
    /// one for each unit, 0 for one that belongs to the character before it
    private let widths: [Double]
    /// where a script without spaces between its words may wrap
    private let between: Set<Int>
    private let spaces: [Bool]
    /// the text's own lines, without what ends them
    private let lines: [Range<Int>]

    /// With a `tab` each tab goes on to its next multiple, counted from the
    /// beginning of its own line, wherever that line wraps.
    init(_ text: String, widths: [Double], tab: Double = 0, between: Set<Int> = []) {
        units = Array(text.utf16)
        self.widths = 0 < tab ? Self.stopped(units, widths: widths, tab: tab) : widths
        self.between = between
        spaces = units.map { Unicode.Scalar($0)?.properties.isWhitespace ?? false }
        var lines: [Range<Int>] = []
        var start = 0
        for (i, unit) in units.enumerated() where Self.lineEnds.contains(unit) {
            lines.append(start..<i)
            start = i + 1
        }
        self.lines = lines + [start..<units.count]
    }

    /// Each line that goes on.
    func breaks(room: Double) -> [KitCodeBreak] {
        lines.flatMap { line in
            sequence(first: next(from: line.lowerBound, room: room)) {
                $0.flatMap { next(from: $0.at, room: room) }
            }
            .prefix { $0 != nil }
            .compactMap { $0 }
        }
    }

    /// Where the line that begins at `from` goes on, or nil where the rest of
    /// its line fits.
    func next(from: Int, room: Double) -> KitCodeBreak? {
        let end = line(of: from).upperBound
        var at = from
        var width = 0.0
        var word: Int?
        var part: Int?
        var letter: Int?
        var hasBegun = false
        while at < end, spaces[at] || width + widths[at] <= room {
            width += widths[at]
            if !spaces[at] {
                hasBegun = true
            }
            at += 1
            // a line of nothing but its indent says nothing
            if at == end || !hasBegun || widths[at] == 0 || spaces[at] || endsAtFirstSlash(at, from: from) { continue }
            letter = at
            if spaces[at - 1] || between.contains(at) {
                word = at
            } else if units[at - 1] == Self.slash {
                part = at
            }
        }
        // spaces at the end of a line need no room of their own
        if end <= at { return nil }
        let next: Int
        if let found = word ?? part ?? letter {
            next = found
        } else {
            // where not even one character fits, one stands there all the same
            next = (at + 1..<max(end, at + 1)).first {
                0 < widths[$0] && !endsAtFirstSlash($0, from: from)
            } ?? end
        }
        return next == end ? nil : KitCodeBreak(at: next, isInWord: next != word)
    }

    /// How wide the line is that begins at `from` and goes on, or nil where the
    /// rest of its line fits. Half of the next character is added, so that
    /// rounding moves no break.
    func width(from: Int, room: Double) -> Double? {
        next(from: from, room: room).map { widths[from..<$0.at].reduce(0, +) + widths[$0.at] / 2 }
    }

    /// How wide the last line of a text's own line is, with half a character
    /// more, where it begins at `from`.
    func restWidth(from: Int) -> Double {
        let end = line(of: from).upperBound
        let width = widths[from..<max(from, end)].reduce(0, +)
        return width + width / Double(max(end - from, 1)) / 2
    }

    /// The width in which each line stands as `next` has it. Only the spaces
    /// at a line's end make it more than the room.
    func widest(room: Double) -> Double {
        let starts = lines.map(\.lowerBound) + breaks(room: room).map(\.at)
        return starts.map { width(from: $0, room: room) ?? restWidth(from: $0) }.max() ?? 0
    }

    /// Words that someone wrote read by the first letter of each line of their
    /// own, whatever the app's language is (Unicode's P2 and P3).
    func isRightToLeft(from: Int) -> Bool {
        for scalar in String(decoding: units[line(of: from)], as: UTF16.self).unicodeScalars {
            if Self.rightToLeft.contains(where: { $0.contains(scalar.value) }) {
                return true
            }
            if scalar.properties.isAlphabetic {
                return false
            }
        }
        return false
    }

    /// Each line of the text's own, without what ends it.
    var ownLines: [Range<Int>] { lines }

    /// A line that ends before `at` would end with "/", "~/", "./" or "../",
    /// and its path would stand on the next line. So would one that begins at
    /// `from` with a slash inside a path and has nothing else.
    private func endsAtFirstSlash(_ at: Int, from: Int) -> Bool {
        guard units[at - 1] == Self.slash, at < units.count, !spaces[at] else { return false }
        var i = at - 1
        while from <= i, Self.pathBegins.contains(units[i]) {
            i -= 1
        }
        return i < from || spaces[i] || Self.wordBeginsAfter.contains(units[i])
    }

    private func line(of at: Int) -> Range<Int> {
        var low = 0
        var high = lines.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if lines[middle].lowerBound <= at {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return lines[low]
    }

    /// How wide the character is that begins at `at`.
    func width(at: Int) -> Double {
        widths.indices.contains(at) ? widths[at] : 0
    }

    private static func stopped(_ units: [UInt16], widths: [Double], tab: Double) -> [Double] {
        var widths = widths
        var x = 0.0
        for (i, unit) in units.enumerated() {
            if lineEnds.contains(unit) {
                x = 0
                continue
            }
            if unit == self.tab {
                // what stands a hair before a stop is at it
                widths[i] = (((x + tab / 100) / tab).rounded(.down) + 1) * tab - x
            }
            x += widths[i]
        }
        return widths
    }

    /// One line with spaces for its tabs, for where nobody can copy it.
    static func spaced(_ line: String) -> String {
        guard line.contains("\t") else { return line }
        var spaced = ""
        var columns = 0
        for character in line {
            let count = character == "\t" ? tabColumns - columns % tabColumns : 1
            spaced += character == "\t" ? String(repeating: " ", count: count) : String(character)
            columns += count
        }
        return spaced
    }

    static let tabColumns = 4
    private static let tab = UInt16(0x09)

    /// Hebrew to Arabic, their older forms, and the scripts written that way
    /// beyond the first plane.
    private static let rightToLeft: [ClosedRange<UInt32>] = [
        0x05BE...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFC, 0x10800...0x10FFF, 0x1E800...0x1EFFF,
    ]
    private static let slash = UInt16(0x2F)
    private static let pathBegins = Set("/.~".utf16)
    private static let wordBeginsAfter = Set("\"'`=:,;(){}[]<>|&".utf16)
    /// What begins a line of its own in the system's text views.
    private static let lineEnds: Set<UInt16> = [0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029]
}
