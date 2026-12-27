//
//  FilePageSelection.swift
//  URnetwork
//
//  A selection that goes over the rows of a page: where it begins and ends, and
//  what of each row it has. What it does to the rows is the sdk's (EditRows).
//

import CoreGraphics
import Foundation
import SwiftUI
import URnetworkSdk

extension FilePageRow {
    /// It holds letters: everything but a table, a picture, a line and what is
    /// kept as it is.
    var isText: Bool { isWritten || kindId == SdkFileRowCode || kindId == SdkFileRowSource }

    /// A selection over rows has it whole or not at all.
    var isWhole: Bool { !isWritten }

    /// Its own words are selected in it, by the system.
    var selectsInside: Bool { kindId == SdkFileRowTable || (isText && isWhole) }

    private var isWritten: Bool {
        [SdkFileRowText, SdkFileRowHeading, SdkFileRowBullet, SdkFileRowNumber, SdkFileRowCheck].contains(kindId)
    }

    var length: Int { (text as NSString).length }

    /// Its last place. One that goes whole has two: 0 before it, 1 after it.
    var lastPlace: Int { isWhole ? 1 : length }
}

/// A place in a page: in the text of the row at `index`, or before (0) and after
/// (1) one that goes whole.
struct FilePageSpot: Equatable {
    let rowId: Int64
    let index: Int
    var at: Int
    var isWhole = false

    static func < (one: FilePageSpot, other: FilePageSpot) -> Bool {
        (one.index, one.at) < (other.index, other.at)
    }
}

/// From where the person began, `anchor`, to where they are, `head`.
struct FilePageRange: Equatable {
    let anchor: FilePageSpot
    let head: FilePageSpot

    var start: FilePageSpot { head < anchor ? head : anchor }
    var end: FilePageSpot { head < anchor ? anchor : head }
    var isEmpty: Bool { anchor == head }
    var isOneRow: Bool { anchor.rowId == head.rowId }

    /// With the rows that go whole at either end.
    static func between(_ anchor: FilePageSpot, _ head: FilePageSpot) -> FilePageRange {
        var (anchor, head) = (anchor, head)
        let isDown = anchor.rowId == head.rowId || anchor.index < head.index
        if anchor.isWhole { anchor.at = isDown ? 0 : 1 }
        if head.isWhole { head.at = isDown ? 1 : 0 }
        return FilePageRange(anchor: anchor, head: head)
    }

    /// What is selected of the row at `index`, whose last place is `last`; nil
    /// for nothing.
    func within(_ index: Int, last: Int) -> NSRange? {
        guard start.index <= index, index <= end.index else { return nil }
        let from = index == start.index ? min(max(start.at, 0), last) : 0
        let to = index == end.index ? min(max(end.at, from), last) : last
        return from < to ? NSRange(location: from, length: to - from) : nil
    }

    /// The same among the rows as they are now, by their places; nil when one
    /// that it begins or ends in is gone. One out of sight isn't held.
    func among(_ rows: [Int: FilePageRow]) -> FilePageRange? {
        guard let anchor = Self.among(rows, anchor), let head = Self.among(rows, head) else { return nil }
        return FilePageRange(anchor: anchor, head: head)
    }

    private static func among(_ rows: [Int: FilePageRow], _ spot: FilePageSpot) -> FilePageSpot? {
        if let (index, row) = rows.first(where: { $0.value.id == spot.rowId }) {
            return FilePageSpot(
                rowId: row.id, index: index, at: min(max(spot.at, 0), row.lastPlace), isWhole: row.isWhole
            )
        }
        return rows[spot.index] == nil ? spot : nil
    }
}

/// A key that moves the cursor, or the end of a selection.
enum FilePageArrow {
    case left, right, up, down, lineStart, lineEnd

    var isBack: Bool { self == .left || self == .up || self == .lineStart }
}

/// What the person typed while the sdk puts something in place of a selection.
enum FilePageKey: Equatable {
    case text(String)
    /// Backspace
    case back
}

/// The words and letters of a row, as a person counts them.
enum FileRowWords {
    /// The word at a place, empty where there is none.
    static func word(at place: Int, in text: NSString) -> NSRange {
        let words = all(text)
        return words.first { NSLocationInRange(place, $0) } ?? words.first { NSMaxRange($0) == place }
            ?? NSRange(location: min(max(place, 0), text.length), length: 0)
    }

    /// The place one letter or word on; nil at the text's end.
    static func beside(_ place: Int, in text: NSString, isForward: Bool, byWord: Bool) -> Int? {
        guard isForward ? place < text.length : 0 < place else { return nil }
        if byWord {
            return isForward
                ? all(text).map(NSMaxRange).first { place < $0 } ?? text.length
                : all(text).map(\.location).last { $0 < place } ?? 0
        }
        return isForward
            ? NSMaxRange(text.rangeOfComposedCharacterSequence(at: place))
            : text.rangeOfComposedCharacterSequence(at: place - 1).location
    }

    private static func all(_ text: NSString) -> [NSRange] {
        var words: [NSRange] = []
        text.enumerateSubstrings(
            in: NSRange(location: 0, length: text.length), options: [.byWords, .substringNotRequired]
        ) { _, range, _, _ in words.append(range) }
        return words
    }
}

/// Where an arrow leads.
enum FilePageStep {
    /// Into the row beside at a row's end; nil where the page ends, or where no
    /// row is held. `text` gives a row's text as it is drawn.
    static func next(
        from spot: FilePageSpot, _ arrow: FilePageArrow, byWord: Bool = false, rows: [Int: FilePageRow],
        text: (Int64) -> FileRowKit?
    ) -> FilePageSpot? {
        // a row that goes whole, too, has its places while the person is in it
        let kit = spot.isWhole ? nil : text(spot.rowId)
        let words = (kit?.storage.string ?? rows[spot.index]?.text ?? "") as NSString
        let at = min(max(spot.at, 0), spot.isWhole ? 1 : words.length)

        func beside(isDown: Bool, _ place: (FilePageRow, FileRowKit?) -> Int) -> FilePageSpot? {
            let index = spot.index + (isDown ? 1 : -1)
            guard let row = rows[index] else { return nil }
            if row.isWhole { return FilePageSpot(rowId: row.id, index: index, at: isDown ? 1 : 0, isWhole: true) }
            let kit = text(row.id)
            let length = kit?.storage.length ?? row.length
            return FilePageSpot(rowId: row.id, index: index, at: min(max(place(row, kit), 0), length))
        }

        func within(_ at: Int) -> FilePageSpot {
            var next = spot
            next.at = at
            return next
        }

        switch arrow {
        case .left, .right:
            let isDown = (arrow == .right) != (kit?.isRightToLeft(at: at) ?? false)
            if !spot.isWhole,
               let next = FileRowWords.beside(at, in: words, isForward: isDown, byWord: byWord) {
                return within(next)
            }
            return beside(isDown: isDown) { row, kit in isDown ? 0 : kit?.storage.length ?? row.length }
        case .up, .down:
            let isDown = arrow == .down
            if let next = kit?.line(from: at, isDown: isDown) { return within(next) }
            let across = kit?.caret(at: at).midX ?? 0
            return beside(isDown: isDown) { row, kit in
                kit?.place(across: across, isLastLine: !isDown) ?? (isDown ? 0 : row.length)
            }
        case .lineStart, .lineEnd:
            guard let line = kit?.line(of: at) else { return within(arrow == .lineStart ? 0 : spot.isWhole ? 1 : words.length) }
            return within(arrow == .lineStart ? line.location : NSMaxRange(line))
        }
    }
}

/// Where the bar over a selection stands: over its beginning, else under its end,
/// else in the middle of the page. An end is nil out of sight.
enum FilePageBarPlace {
    static func origin(start: CGRect?, end: CGRect?, bar: CGSize, room: CGSize) -> CGPoint {
        let inSight = [start, end].compactMap { $0 }
        let middle = inSight.isEmpty ? room.width / 2 : inSight.map(\.midX).reduce(0, +) / CGFloat(inSight.count)
        let left = min(max(middle - bar.width / 2, KitSpace.edge), max(KitSpace.edge, room.width - KitSpace.edge - bar.width))
        func fits(_ top: CGFloat) -> CGFloat? { 0 <= top && top + bar.height <= room.height ? top : nil }
        // a handle stands over the beginning and under the end
        let top = start.flatMap { fits($0.minY - KitSpace.l - bar.height) } ?? end.flatMap { fits($0.maxY + KitSpace.xl) }
            ?? (room.height - bar.height) / 2
        return CGPoint(x: left, y: top)
    }
}

/// How a selection over rows is drawn.
enum FilePageTint {
    static var color: Color { ThemePalette.accentMarkColor.opacity(0.28) }
}
