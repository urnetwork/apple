//
//  FileDocumentTests.swift
//  networkTests
//
//  An open file that is more than text: where a tap lands, what is read, and
//  what of the person's typing is sent. A wrong place here writes in another
//  cell, or draws beside what it should cover.
//

import CoreGraphics
import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct FileDocumentTests {
    private func grid(
        rows: Int = 100, columns: Int = 10, hidden: Set<Int> = [], width: Double = 10, frozenRows: Int = 0,
        frozenColumns: Int = 0
    ) -> FileDocument.Grid {
        FileDocument.Grid(
            sheets: [], sheetId: 0, rowCount: rows, columnCount: columns, frozenRowCount: frozenRows,
            frozenColumnCount: frozenColumns,
            columns: (0..<columns).map { .init(name: "C\($0)", width: width, isHidden: hidden.contains($0)) },
            row: 0, column: 0, cell: "", input: "", result: "", oldCount: 0, canChangeRows: true,
            canChangeColumns: true, canChangeSheets: true
        )
    }

    private let screen = CGSize(width: 390, height: 600)

    private func layout(_ grid: FileDocument.Grid) -> FileGridLayout {
        FileGridLayout(grid, rowHeight: 40, letter: 8, size: screen)
    }

    // MARK: a sheet

    /// A tap in the middle of a drawn cell is that cell, wherever the sheet was
    /// scrolled, frozen parts and hidden columns included.
    @Test func aTapLandsInTheCellThatIsDrawnThere() {
        let layout = layout(grid(hidden: [3], frozenRows: 2, frozenColumns: 1))
        for offset in [CGPoint.zero, CGPoint(x: 130, y: 415), CGPoint(x: 37, y: 1999)] {
            let seen = layout.seen(offset: offset, size: screen)
            for row in Array(0..<layout.frozenRowCount) + Array(seen.rows) {
                for column in Array(0..<layout.frozenColumnCount) + Array(seen.columns) where column != 3 {
                    let box = layout.box(row: row, column: column, offset: offset)
                    let middle = CGPoint(x: box.midX, y: box.midY)
                    let isFrozenRow = row < layout.frozenRowCount
                    let isFrozenColumn = column < layout.frozenColumnCount
                    // under what is frozen, or off the screen
                    guard isFrozenRow || layout.corner.y <= middle.y, isFrozenColumn || layout.corner.x <= middle.x,
                          middle.x < screen.width, middle.y < screen.height else { continue }
                    #expect(layout.place(at: middle, offset: offset) == FileGridPlace(row: row, column: column))
                }
            }
        }
    }

    @Test func aTapOnTheNamesOrTheNumbersIsNoCell() {
        let layout = layout(grid())
        #expect(layout.place(at: CGPoint(x: 100, y: 10), offset: .zero) == nil)
        #expect(layout.place(at: CGPoint(x: 10, y: 100), offset: .zero) == nil)
    }

    @Test func aTapPastTheLastCellIsNoCell() {
        let layout = layout(grid(rows: 2, columns: 1, width: 5))
        #expect(layout.place(at: CGPoint(x: 380, y: 60), offset: .zero) == nil)
        #expect(layout.place(at: CGPoint(x: 60, y: 500), offset: .zero) == nil)
    }

    /// Frozen rows that fill a small screen would hide the rest for good.
    @Test func frozenPartsNeverTakeTheWholeScreen() {
        let layout = layout(grid(frozenRows: 60, frozenColumns: 8))
        #expect(layout.frozenRowCount == 0)
        #expect(layout.frozenColumnCount == 0)
        #expect(!layout.seen(offset: .zero, size: screen).rows.isEmpty)
    }

    @Test func aMillionRowsAreReadOnlyWhereTheyAreSeen() {
        let layout = layout(grid(rows: 1_048_576))
        let seen = layout.seen(offset: CGPoint(x: 0, y: 40 * 1_000_000), size: screen)
        #expect(seen.rows.lowerBound == 1_000_000)
        #expect(seen.rows.count <= 16)
        // the numbers have room for their digits
        #expect(CGFloat(7 * 8) < layout.headWidth)
    }

    @Test func theKeysStepOverHiddenColumnsAndStopAtTheEdge() {
        let layout = layout(grid(rows: 3, columns: 4, hidden: [1, 3]))
        #expect(layout.next(.right, from: .init(row: 0, column: 0)) == .init(row: 0, column: 2))
        #expect(layout.next(.right, from: .init(row: 0, column: 2)) == .init(row: 0, column: 2))
        #expect(layout.next(.left, from: .init(row: 0, column: 2)) == .init(row: 0, column: 0))
        #expect(layout.next(.up, from: .init(row: 0, column: 0)) == .init(row: 0, column: 0))
        #expect(layout.next(.down, from: .init(row: 2, column: 0)) == .init(row: 2, column: 0))
    }

    @Test func anEmptySheetIsDrawnWithoutACell() {
        let layout = layout(grid(rows: 0, columns: 0))
        #expect(layout.seen(offset: .zero, size: screen).rows.isEmpty)
        #expect(layout.place(at: CGPoint(x: 200, y: 200), offset: .zero) == nil)
        #expect(FileGridParts.all(grid(rows: 0, columns: 0), rows: 0..<0, columns: 0..<0).isEmpty)
    }

    /// The frozen names stay readable while the person is far below them.
    @Test func theFrozenPartsAreReadWithWhatIsInSight() {
        let parts = FileGridParts.all(grid(frozenRows: 1, frozenColumns: 1), rows: 50..<80, columns: 4..<9)
        #expect(parts.contains(.init(rows: 0..<1, columns: 0..<1)))
        #expect(parts.contains(.init(rows: 0..<1, columns: 4..<9)))
        #expect(parts.contains(.init(rows: 50..<80, columns: 0..<1)))
        #expect(parts.contains(.init(rows: 50..<80, columns: 4..<9)))
    }

    @Test func aSelectionDrawnUpwardsCoversTheSameCells() {
        let selection = FileGridSelection(from: .init(row: 5, column: 4), to: .init(row: 2, column: 1))
        #expect(selection.row == 2 && selection.column == 1)
        #expect(selection.rowCount == 4 && selection.columnCount == 4)
    }

    // MARK: what is read

    @Test func rowsAreReadAgainBeforeThePersonReachesTheirEnd() {
        var window = FileWindow(around: 50)
        #expect(window.next(seen: 0..<10, count: 1000) == 0..<60)
        // nothing new is needed yet
        #expect(window.next(seen: 5..<15, count: 1000) == nil)
        #expect(window.next(seen: 40..<50, count: 1000) == 0..<100)
        #expect(window.next(seen: 990..<1000, count: 1000) == 940..<1000)
        // the end is the end, and not asked for again and again
        #expect(window.next(seen: 990..<1000, count: 1000) == nil)
    }

    @Test func aFileWithoutRowsAsksForNone() {
        var window = FileWindow(around: 50)
        #expect(window.next(seen: 0..<10, count: 0) == nil)
    }

    // MARK: a row

    @Test func twoStylesOnOnePlaceAreBothDrawn() {
        let marks = [
            FileMark(kindId: SdkFileMarkBold, start: 0, end: 6, target: ""),
            FileMark(kindId: SdkFileMarkItalic, start: 4, end: 10, target: ""),
        ]
        let styles = FileRowInk.styles(marks, length: 10)
        #expect(styles.map(\.range) == [
            NSRange(location: 0, length: 4), NSRange(location: 4, length: 2), NSRange(location: 6, length: 4),
        ])
        #expect(styles[1].kindIds == [SdkFileMarkBold, SdkFileMarkItalic])
    }

    /// The text may be shorter than the marks that came for the one before.
    @Test func aMarkPastTheTextIsLeftOut() {
        let marks = [FileMark(kindId: SdkFileMarkBold, start: 2, end: 9, target: "")]
        #expect(FileRowInk.styles(marks, length: 5).isEmpty)
        #expect(FileRowInk(text: "short", marks: marks).clean(marks[0].range, length: 5) == nil)
    }

    @Test func onlyALinkWithAnAddressOpens() {
        let ink = FileRowInk(text: "one two", marks: [
            FileMark(kindId: SdkFileMarkLink, start: 0, end: 3, target: ""),
            FileMark(kindId: SdkFileMarkLink, start: 4, end: 7, target: "https://example.com/"),
        ])
        #expect(ink.link(at: 1) == nil)
        #expect(ink.link(at: 3) == nil)
        #expect(ink.link(at: 5) == "https://example.com/")
    }

    @Test func whatIsTypedIsSentAsTheOneRangeThatChanged() {
        var typing = FileRowTyping()
        #expect(typing.take(from: "word") == nil)
        typing.changed(at: 2, had: 0, has: 1)
        typing.changed(at: 3, had: 0, has: 1)
        #expect(typing.take(from: "woxyrd") == FileEditorEdit(start: 2, end: 2, text: "xy"))
        // it is sent once
        #expect(typing.take(from: "woxyrd") == nil)
    }

    // MARK: a picture

    @Test func aFingerPastTheEdgeStaysOnThePicture() {
        let place = FilePicturePlace(
            width: 4000, height: 3000, room: CGSize(width: 400, height: 600), zoom: 1, pan: .zero
        )
        #expect(place.pixel(CGPoint(x: -50, y: -50)) == .zero)
        #expect(place.pixel(CGPoint(x: 900, y: 900)) == CGPoint(x: 4000, y: 3000))
        let middle = place.pixel(CGPoint(x: 200, y: 300))
        #expect(abs(middle.x - 2000) < 1 && abs(middle.y - 1500) < 1)
    }

    /// What is blurred is what the finger was on, enlarged and moved too.
    @Test func aPlaceIsTheSameOnAnEnlargedPicture() {
        let room = CGSize(width: 400, height: 400)
        let place = FilePicturePlace(
            width: 1000, height: 1000, room: room, zoom: 4, pan: CGSize(width: 9000, height: -9000)
        )
        // moved as far as it goes: its left edge and its lower one are in sight
        #expect(place.origin == CGPoint(x: 0, y: -1200))
        let pixel = place.pixel(CGPoint(x: 200, y: 200))
        #expect(abs(pixel.x - 125) < 0.01 && abs(pixel.y - 875) < 0.01)
    }

    @Test func aBoxIsTheSameFromEveryCorner() {
        let box = CGRect(x: 10, y: 20, width: 30, height: 40)
        #expect(FilePictureView.box([CGPoint(x: 40, y: 60), CGPoint(x: 10, y: 20)]) == box)
        #expect(FilePictureView.box([CGPoint(x: 10, y: 60), CGPoint(x: 40, y: 20)]) == box)
        #expect(FilePictureView.box([]) == .zero)
    }

    /// The sdk reads them, so no language's comma may stand in a number.
    @Test func placesAreWrittenTheSameInEveryLanguage() {
        let lines = [[CGPoint(x: 12, y: 30), CGPoint(x: 14.4, y: 31)], [CGPoint(x: 1, y: 2)]]
        #expect(FilePoints.text(lines) == "12,30 14,31;1,2")
        #expect(FilePoints.text([[CGPoint(x: 1.5, y: 2.25)]], digits: 2) == "1.50,2.25")
    }

    @Test func aThinLineOnASmallPictureIsStillThere() {
        #expect(FileInk.pixels(0, width: 40, height: 30) == 1)
        #expect(FileInk.pixels(1, width: 3000, height: 4000) == 32)
    }

    // MARK: a PDF page

    @Test(arguments: [0, 90, 180, 270, -90, 450])
    func aNoteStandsWhereItWasTappedOnATurnedPage(rotation: Int) {
        let box = CGRect(x: 10, y: 20, width: 600, height: 800)
        for point in [CGPoint(x: 10, y: 20), CGPoint(x: 610, y: 820), CGPoint(x: 100, y: 300)] {
            let shown = FilePdfPlaces.shown(point, box: box, rotation: rotation)
            #expect(FilePdfPlaces.own(shown, box: box, rotation: rotation) == point)
            let isTurned = rotation % 180 != 0
            #expect(0 <= shown.x && shown.x <= (isTurned ? 800 : 600))
            #expect(0 <= shown.y && shown.y <= (isTurned ? 600 : 800))
        }
    }

    @Test func aPagesTopLeftIsItsBeginning() {
        let box = CGRect(x: 0, y: 0, width: 600, height: 800)
        #expect(FilePdfPlaces.shown(CGPoint(x: 0, y: 800), box: box, rotation: 0) == .zero)
        // turned to the right, its lower left corner is there
        #expect(FilePdfPlaces.shown(CGPoint(x: 0, y: 0), box: box, rotation: 90) == .zero)
        #expect(FilePdfPlaces.shown(CGPoint(x: 600, y: 0), box: box, rotation: 180) == .zero)
        #expect(FilePdfPlaces.shown(CGPoint(x: 600, y: 800), box: box, rotation: 270) == .zero)
    }

    @Test func aDrawnNameKeepsItsShape() {
        let drawing = FileDrawing(lines: [[CGPoint(x: 100, y: 50), CGPoint(x: 300, y: 150)]])
        let fitted = drawing.fitted(width: 50)
        #expect(fitted.box == CGRect(x: 0, y: 0, width: 50, height: 25))
        #expect(FileDrawing().isEmpty)
        #expect(FileDrawing(lines: [[]]).isEmpty)
        // one dot has no size to divide by
        #expect(FileDrawing(lines: [[CGPoint(x: 5, y: 5)]]).fitted(width: 50).box.width == 1)
    }

    // MARK: words

    @Test func eachRefusalAndEachReasonSaysSomethingElse() {
        let refused = ["kept", "shape", "value", "too_large", "name", "letters", "gone"].compactMap(FileDocumentWords.refused)
        #expect(Set(refused).count == 7)
        let readOnly = ["too_large", "password", "signed", "damaged", "picture", "form"].compactMap(FileDocumentWords.readOnly)
        #expect(Set(readOnly).count == 6)
        #expect(FileDocumentWords.refused("") == nil)
        #expect(FileDocumentWords.readOnly("") == nil)
        #expect(FileDocumentWords.kept([]) == nil)
    }
}
