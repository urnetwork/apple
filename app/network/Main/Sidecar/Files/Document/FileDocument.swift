//
//  FileDocument.swift
//  URnetwork
//
//  An open file that is more than plain text (DESIGN-UI T43 to T46): Markdown, a
//  table, a workbook, a document, a picture, a PDF file. The sdk says what it is,
//  how it is shown and what may be done to it (file_document_view.go); its rows
//  and cells are read apart, those in sight alone (FileDocumentDesk). All its
//  words are someone's: none is markup here, and none is printed.
//

import Foundation

/// A place on a text is in UTF-16.
struct FileMark: Equatable {
    /// an SdkFileMark*
    let kindId: String
    let start: Int
    let end: Int
    /// where a link leads, or a picture's key
    let target: String

    var range: NSRange { NSRange(location: start, length: max(end - start, 0)) }
}

/// One row of a page, from top to bottom.
struct FilePageRow: Equatable, CustomStringConvertible {
    struct Cell: Equatable {
        let row: Int
        let column: Int
        let text: String
        /// 0 for one that another stands over
        let columnCount: Int
        let marks: [FileMark]
        let canEdit: Bool
    }

    let id: Int64
    let revision: Int64
    /// an SdkFileRow*
    let kindId: String
    let level: Int
    let indent: Int
    let quote: Int
    /// "3."
    let label: String
    let isChecked: Bool
    let text: String
    let marks: [FileMark]
    /// "", center or right
    let alignId: String
    /// a code block's
    let language: String
    let cells: [Cell]
    let rowCount: Int
    let columnCount: Int
    /// "" for a picture that isn't in the file: `target` is its address then,
    /// which nothing loads
    let pictureKey: String
    let target: String
    let words: String
    let width: Int
    let height: Int
    let keptId: String
    let canEdit: Bool

    var description: String { "FilePageRow" }
}

struct FileGridCell: Equatable, CustomStringConvertible {
    let text: String
    /// "", center or right
    let alignId: String
    let isBold: Bool
    let isItalic: Bool
    let isError: Bool
    /// a result from before the person's change
    let isOld: Bool
    /// both 0 for one that another stands over
    let rowCount: Int
    let columnCount: Int

    var description: String { "FileGridCell" }
}

struct FileGridPlace: Hashable {
    let row: Int
    let column: Int
}

struct FileDocument: Equatable, CustomStringConvertible {
    struct Page: Equatable {
        let rowCount: Int
        /// where the person writes on, once `focusRevision` rose
        let focusRowId: Int64
        /// its place from 0
        let focusRow: Int
        let focusAt: Int
        let focusRevision: Int64
        let selectedRowId: Int64
        let selectedKindId: String
        let selectedLevel: Int
        let styleIds: [String]
        let selectedLink: String
        let canUnderline: Bool
        let canIndent: Bool
        let canOutdent: Bool
    }

    struct Sheet: Identifiable, Equatable {
        let id: Int
        let name: String
    }

    struct Column: Equatable {
        let name: String
        /// in letters
        let width: Double
        let isHidden: Bool
    }

    struct Grid: Equatable {
        let sheets: [Sheet]
        let sheetId: Int
        let rowCount: Int
        let columnCount: Int
        let frozenRowCount: Int
        let frozenColumnCount: Int
        let columns: [Column]
        /// the chosen cell, its name, and what stands in it as it was typed
        let row: Int
        let column: Int
        let cell: String
        let input: String
        /// what a formula gives, "" for none
        let result: String
        let oldCount: Int
        let canChangeRows: Bool
        let canChangeColumns: Bool
        let canChangeSheets: Bool
    }

    struct PictureMark: Equatable {
        /// an SdkFilePicture*
        let kindId: String
        let color: String
        let width: Int
        /// across and down, one after the other
        let points: [Int]
    }

    struct Picture: Equatable {
        let width: Int
        let height: Int
        /// how often the file's own picture is turned to the right, and what is cut
        let turnCount: Int
        let left: Int
        let top: Int
        let fullWidth: Int
        let fullHeight: Int
        let marks: [PictureMark]
        let hasLocation: Bool
        /// the name of the new file that Save makes, "" for the file itself
        let savesAs: String
        /// the system's own reader has to open it first
        let needsOpening: Bool
        /// the file's own picture is another one once it rose
        let fileRevision: Int64
        /// what there is for marks: "#RRGGBB", and widths in pixels
        let colors: [String]
        let widths: [Int]
    }

    struct PdfField: Equatable {
        let name: String
        let label: String
        /// an SdkFilePdfField*
        let kindId: String
        let page: Int
        /// in points from the page's top left, as it is shown
        let box: CGRect
        let value: String
        let onValue: String
        let options: [String]
        let isLong: Bool
        let isSecret: Bool
        let isRequired: Bool
        /// 0 for none
        let maxLength: Int
        let canEdit: Bool
        let canTypeAny: Bool
    }

    /// A note or a drawing that isn't saved.
    struct PdfAdded: Identifiable, Equatable {
        let id: Int64
        let isNote: Bool
        let text: String
        let page: Int
    }

    /// What the form's own letters can't write, for the app to paint.
    struct PdfWords: Equatable {
        let text: String
        let isLong: Bool
        let width: Int
        let height: Int
        let size: Int
    }

    struct Pdf: Equatable {
        let words: PdfWords?
        let pageCount: Int
        let fields: [PdfField]
        let added: [PdfAdded]
        /// the file is read again once it rose
        let fileRevision: Int64
        /// what there is for a drawing: "#RRGGBB", and widths in points
        let colors: [String]
        let widths: [Int]
    }

    struct Found: Equatable {
        let rowId: Int64
        /// the row's place from 0
        let rowIndex: Int
        /// of a table's cell or a sheet's, -1 for none
        let row: Int
        let column: Int
        let start: Int
        let end: Int
        /// of a PDF file, -1 for none
        let page: Int
        let revision: Int64

        var range: NSRange { NSRange(location: start, length: max(end - start, 0)) }
    }

    /// an SdkFileDocument* kind, and one of its SdkFileDocumentShows*
    let kindId: String
    let showsId: String
    let canShowSource: Bool
    let revision: Int64
    let page: Page?
    let grid: Grid?
    let picture: Picture?
    let pdf: Pdf?
    let readOnlyId: String
    let keptIds: [String]
    /// why the last action did nothing
    let refusedId: String
    let found: Found?
    let byteCount: Int64
    let canOpenElsewhere: Bool
    /// an SdkFileElsewhere*, "" for none
    let elsewhereId: String
    let elsewherePath: String
    let mediaType: String

    var description: String { "FileDocument" }

    /// It is drawn as the text itself, as any text file.
    var isText: Bool { showsId.isEmpty || showsId == "text" }
}

/// Which rows are asked for: those in sight and some around them, and another
/// part only once the person comes near the end of what there is.
struct FileWindow: Equatable {
    let around: Int
    private(set) var held = 0..<0

    init(around: Int) {
        self.around = around
    }

    /// The rows to read now, nil while those that are held do.
    mutating func next(seen: Range<Int>, count: Int) -> Range<Int>? {
        let seen = seen.clamped(to: 0..<max(count, 0))
        guard !seen.isEmpty else { return nil }
        let half = around / 2
        let near = max(seen.lowerBound - half, 0)..<min(seen.upperBound + half, count)
        guard near.lowerBound < held.lowerBound || held.upperBound < near.upperBound else { return nil }
        held = max(seen.lowerBound - around, 0)..<min(seen.upperBound + around, count)
        return held
    }
}
