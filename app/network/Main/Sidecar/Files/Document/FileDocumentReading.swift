//
//  FileDocumentReading.swift
//  URnetwork
//
//  The sdk's document, rows and cells as plain values.
//

import Foundation
import URnetworkSdk

private func sidecarInts(_ list: SdkIntList?) -> [Int] {
    (0..<(list?.len() ?? 0)).map { list?.get($0) ?? 0 }
}

extension FileMark {
    static func all(_ list: SdkFileMarkList?) -> [FileMark] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            FileMark(kindId: $0.kindId, start: $0.start, end: $0.end, target: $0.target)
        }
    }
}

extension FilePageRow {
    init(_ row: SdkFilePageRow) {
        self.init(
            id: row.id_, revision: row.revision, kindId: row.kindId, level: row.level, indent: row.indent,
            quote: row.quote, label: row.label, isChecked: row.isChecked, text: row.text,
            marks: FileMark.all(row.marks), alignId: row.alignId, language: row.language,
            cells: sidecarValues(row.cells?.len(), { row.cells?.get($0) }) {
                Cell(
                    row: $0.row, column: $0.column, text: $0.text, columnCount: $0.columnCount,
                    marks: FileMark.all($0.marks), canEdit: $0.canEdit
                )
            },
            rowCount: row.rowCount, columnCount: row.columnCount, pictureKey: row.pictureKey, target: row.target,
            words: row.words, width: row.width, height: row.height, keptId: row.keptId, canEdit: row.canEdit
        )
    }
}

extension FileDocument {
    init(_ document: SdkFileDocument) {
        self.init(
            kindId: document.kindId, showsId: document.showsId, canShowSource: document.canShowSource,
            revision: document.revision, page: document.page.map(Page.init), grid: document.grid.map(Grid.init),
            picture: document.picture.map(Picture.init), pdf: document.pdf.map(Pdf.init),
            readOnlyId: document.readOnlyId, keptIds: document.keptIds.map(sidecarStrings) ?? [],
            refusedId: document.refusedId, found: document.found.map(Found.init), byteCount: document.byteCount,
            canOpenElsewhere: document.canOpenElsewhere, elsewhereId: document.elsewhereId,
            elsewherePath: document.elsewherePath, mediaType: document.mediaType
        )
    }
}

private extension FileDocument.Page {
    init(_ page: SdkFilePage) {
        self.init(
            rowCount: page.rowCount, focusRowId: page.focusRowId, focusRow: page.focusRow, focusAt: page.focusAt,
            focusRevision: page.focusRevision, selectedRowId: page.selectedRowId,
            selectedKindId: page.selectedKindId, selectedLevel: page.selectedLevel,
            styleIds: page.styleIds.map(sidecarStrings) ?? [], selectedLink: page.selectedLink,
            canUnderline: page.canUnderline, canIndent: page.canIndent, canOutdent: page.canOutdent
        )
    }
}

private extension FileDocument.Grid {
    init(_ grid: SdkFileGrid) {
        self.init(
            sheets: sidecarValues(grid.sheets?.len(), { grid.sheets?.get($0) }) { .init(id: $0.id_, name: $0.name) },
            sheetId: grid.sheetId, rowCount: grid.rowCount, columnCount: grid.columnCount,
            frozenRowCount: grid.frozenRowCount, frozenColumnCount: grid.frozenColumnCount,
            columns: sidecarValues(grid.columns?.len(), { grid.columns?.get($0) }) {
                .init(name: $0.name, width: $0.width, isHidden: $0.isHidden)
            },
            row: grid.row, column: grid.column, cell: grid.cell, input: grid.input, result: grid.result,
            oldCount: grid.oldCount, canChangeRows: grid.canChangeRows, canChangeColumns: grid.canChangeColumns,
            canChangeSheets: grid.canChangeSheets
        )
    }
}

private extension FileDocument.Picture {
    init(_ picture: SdkFilePicture) {
        self.init(
            width: picture.width, height: picture.height, turnCount: picture.turnCount, left: picture.left,
            top: picture.top, fullWidth: picture.fullWidth, fullHeight: picture.fullHeight,
            marks: sidecarValues(picture.marks?.len(), { picture.marks?.get($0) }) { mark in
                .init(
                    kindId: mark.kindId, color: mark.color, width: mark.width,
                    points: sidecarInts(mark.points)
                )
            },
            hasLocation: picture.hasLocation, savesAs: picture.savesAs, needsOpening: picture.needsOpening,
            fileRevision: picture.fileRevision, colors: picture.colors.map(sidecarStrings) ?? [],
            widths: sidecarInts(picture.widths)
        )
    }
}

private extension FileDocument.Pdf {
    init(_ pdf: SdkFilePdf) {
        self.init(
            words: pdf.words.map {
                .init(text: $0.text, isLong: $0.isLong, width: $0.width, height: $0.height, size: $0.size)
            },
            pageCount: pdf.pages?.len() ?? 0,
            fields: sidecarValues(pdf.fields?.len(), { pdf.fields?.get($0) }) {
                .init(
                    name: $0.name, label: $0.label, kindId: $0.kindId, page: $0.page,
                    box: CGRect(x: $0.left, y: $0.top, width: $0.right - $0.left, height: $0.bottom - $0.top),
                    value: $0.value, onValue: $0.onValue, options: $0.options.map(sidecarStrings) ?? [],
                    isLong: $0.isLong, isSecret: $0.isSecret, isRequired: $0.isRequired, maxLength: $0.maxLength,
                    canEdit: $0.canEdit, canTypeAny: $0.canTypeAny
                )
            },
            added: sidecarValues(pdf.added?.len(), { pdf.added?.get($0) }) {
                .init(id: $0.id_, isNote: $0.isNote, text: $0.text, page: $0.page)
            },
            fileRevision: pdf.fileRevision, colors: pdf.colors.map(sidecarStrings) ?? [], widths: sidecarInts(pdf.widths)
        )
    }
}

private extension FileDocument.Found {
    init(_ found: SdkFileFound) {
        self.init(
            rowId: found.rowId, rowIndex: found.rowIndex, row: found.row, column: found.column, start: found.start, end: found.end,
            page: found.page, revision: found.revision
        )
    }
}
