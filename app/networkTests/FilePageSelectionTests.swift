//
//  FilePageSelectionTests.swift
//  networkTests
//
//  A selection over the rows of a page. A wrong place here takes out what the
//  person never selected.
//

import CoreGraphics
import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

@MainActor
struct FilePageSelectionTests {
    private func row(_ id: Int64, _ text: String, _ kindId: String = SdkFileRowText) -> FilePageRow {
        FilePageRow(
            id: id, revision: 1, kindId: kindId, level: 0, indent: 0, quote: 0, label: "", isChecked: false,
            text: text, marks: [], alignId: "", language: "", cells: [], rowCount: 0, columnCount: 0, pictureKey: "",
            target: "", words: "", width: 0, height: 0, keptId: "", canEdit: true
        )
    }

    private func rows(_ rows: [FilePageRow]) -> [Int: FilePageRow] {
        Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($0.offset, $0.element) })
    }

    private func spot(_ rowId: Int64, _ index: Int, _ at: Int, isWhole: Bool = false) -> FilePageSpot {
        FilePageSpot(rowId: rowId, index: index, at: at, isWhole: isWhole)
    }

    private func kit(_ text: String, width: CGFloat = 1000) -> FileRowKit {
        let kit = FileRowKit()
        kit.container.widthTracksTextView = false
        kit.container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        _ = kit.show(FileRowInk(text: text, revision: 1), size: .large, pictures: [:])
        return kit
    }

    private func next(
        _ spot: FilePageSpot, _ arrow: FilePageArrow, byWord: Bool = false, _ rows: [Int: FilePageRow]
    ) -> FilePageSpot? {
        let kits = Dictionary(uniqueKeysWithValues: rows.values.filter(\.isText).map { ($0.id, kit($0.text)) })
        return FilePageStep.next(from: spot, arrow, byWord: byWord, rows: rows) { kits[$0] }
    }

    // MARK: what is selected

    @Test(arguments: [false, true])
    func aSelectionHasTheSameLettersFromBothEnds(isUpwards: Bool) {
        let (one, other) = (spot(1, 0, 2), spot(3, 2, 1))
        let range = isUpwards ? FilePageRange.between(other, one) : FilePageRange.between(one, other)
        #expect(range.start == one && range.end == other)
        #expect(range.within(0, last: 5) == NSRange(location: 2, length: 3))
        #expect(range.within(1, last: 4) == NSRange(location: 0, length: 4))
        #expect(range.within(2, last: 6) == NSRange(location: 0, length: 1))
        #expect(range.within(3, last: 6) == nil)
    }

    /// A picture or a table at either end is in the selection as a whole, however
    /// the finger went.
    @Test func aRowWithoutLettersGoesWholeOrNotAtAll() {
        let (text, picture) = (spot(1, 0, 2), spot(2, 1, 0, isWhole: true))
        #expect(FilePageRange.between(text, picture).end.at == 1)
        #expect(FilePageRange.between(picture, text).end.at == 1)
        let above = FilePageRange.between(spot(3, 2, 1), picture)
        #expect(above.start == spot(2, 1, 0, isWhole: true))
        let alone = FilePageRange.between(picture, picture)
        #expect(!alone.isEmpty && alone.within(1, last: 1) == NSRange(location: 0, length: 1))
    }

    @Test func aSelectionStaysOnItsRowsAsOthersComeBeforeThem() {
        let range = FilePageRange.between(spot(1, 0, 1), spot(2, 1, 4))
        let moved = range.among(rows([row(9, "new"), row(1, "one"), row(2, "two")]))
        #expect(moved?.start == spot(1, 1, 1))
        // the row is shorter now
        #expect(moved?.end == spot(2, 2, 3))
    }

    @Test func aSelectionWhoseEndIsGoneIsNone() {
        let range = FilePageRange.between(spot(1, 0, 1), spot(2, 1, 2))
        #expect(range.among(rows([row(1, "one"), row(3, "three")])) == nil)
        // one that is only out of sight isn't gone
        #expect(range.among([0: row(1, "one")]) == range)
    }

    // MARK: keys

    @Test func anArrowGoesOverARowsEndToTheNextRow() {
        let rows = rows([row(1, "one"), row(2, ""), row(3, "x", SdkFileRowPicture), row(4, "four")])
        #expect(next(spot(1, 0, 1), .right, rows) == spot(1, 0, 2))
        #expect(next(spot(1, 0, 3), .right, rows) == spot(2, 1, 0))
        #expect(next(spot(2, 1, 0), .left, rows) == spot(1, 0, 3))
        #expect(next(spot(2, 1, 0), .down, rows) == spot(3, 2, 1, isWhole: true))
        #expect(next(spot(3, 2, 1, isWhole: true), .right, rows) == spot(4, 3, 0))
        #expect(next(spot(4, 3, 0), .up, rows) == spot(3, 2, 0, isWhole: true))
        #expect(next(spot(1, 0, 0), .left, rows) == nil)
        #expect(next(spot(4, 3, 4), .down, rows) == nil)
    }

    @Test func aStepIsOneLetterAsAPersonCountsThem() {
        let rows = rows([row(1, "a👩‍👩‍👧b two")])
        let letter = ("a👩‍👩‍👧" as NSString).length
        #expect(next(spot(1, 0, 1), .right, rows)?.at == letter)
        #expect(next(spot(1, 0, letter), .left, rows)?.at == 1)
        #expect(next(spot(1, 0, letter + 1), .right, byWord: true, rows)?.at == letter + 5)
    }

    @Test func aPressTakesTheWordUnderIt() {
        let text = "one two" as NSString
        #expect(FileRowWords.word(at: 5, in: text) == NSRange(location: 4, length: 3))
        // at a word's end it is that word
        #expect(FileRowWords.word(at: 7, in: text) == NSRange(location: 4, length: 3))
        #expect(FileRowWords.word(at: 0, in: "") == NSRange(location: 0, length: 0))
        #expect(FileRowWords.word(at: 1, in: "   ").length == 0)
    }

    // MARK: places in a row's text

    @Test func aPlaceIsFoundWhereItIsDrawn() {
        let kit = kit("one two three four five six", width: 90)
        for place in [0, 5, 12, 26] {
            let caret = kit.caret(at: place)
            #expect(kit.place(at: CGPoint(x: caret.midX, y: caret.midY)) == place)
        }
        #expect(kit.line(from: 0, isDown: false) == nil)
        #expect(kit.line(from: 27, isDown: true) == nil)
        #expect(kit.line(from: 0, isDown: true) ?? 0 > 0)
        #expect(kit.place(at: CGPoint(x: 0, y: 10_000)) == 27)
    }

    // MARK: what comes back from the sdk

    /// The letters on their way aren't taken from under the person's fingers, and
    /// a refusal puts the row's text back.
    @Test func theRowsTextIsPutBackOnlyWithANewRevision() {
        let kit = kit("word")
        kit.storage.replaceCharacters(in: NSRange(location: 4, length: 0), with: "s")
        #expect(!kit.show(FileRowInk(text: "word", revision: 1, selected: NSRange(location: 0, length: 1)), size: .large, pictures: [:]))
        #expect(kit.storage.string == "words")
        #expect(kit.show(FileRowInk(text: "word", revision: 2), size: .large, pictures: [:]))
        #expect(kit.storage.string == "word")
    }

    /// Shift and an arrow go on from the end that moved last.
    @Test func theEndThatMovedLastIsTheHead() {
        let kit = kit("one two")
        let (word, longer) = (NSRange(location: 4, length: 3), NSRange(location: 3, length: 4))
        #expect(kit.isHeadFirst(longer, before: word, false))
        #expect(!kit.isHeadFirst(word, before: NSRange(location: 4, length: 2), true))
        #expect(!kit.isHeadFirst(NSRange(location: 4, length: 0), before: word, true))
    }

    // MARK: the bar

    @Test func theBarStandsOverTheSelectionOrUnderItOrInTheMiddle() {
        let (room, bar) = (CGSize(width: 390, height: 600), CGSize(width: 200, height: 44))
        func line(_ y: CGFloat) -> CGRect { CGRect(x: 100, y: y, width: 0, height: 20) }
        let over = FilePageBarPlace.origin(start: line(200), end: line(300), bar: bar, room: room)
        #expect(over.y + bar.height < 200)
        let under = FilePageBarPlace.origin(start: line(10), end: line(300), bar: bar, room: room)
        #expect(320 < under.y)
        let middle = FilePageBarPlace.origin(start: line(-900), end: line(900), bar: bar, room: room)
        #expect(middle.y == (600 - 44) / 2)
        // a bar as wide as the page stays on it
        let wide = FilePageBarPlace.origin(start: line(200), end: nil, bar: CGSize(width: 800, height: 44), room: room)
        #expect(wide.x == KitSpace.edge)
    }
}
