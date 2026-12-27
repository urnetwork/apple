//
//  FileDocumentDesk.swift
//  URnetwork
//
//  Where the person works on an open file: every act goes to the sdk's editor on
//  one queue, in the order it was done, since one may take a tenth of a second
//  for a large file; and what is in sight is read back after the last of them.
//

import Foundation
import URnetworkSdk

final class FileDocumentDesk: ObservableObject {
    /// The last act that did nothing, and why. `number` tells the same reason
    /// twice apart.
    struct Refusal: Equatable {
        let id: String
        let number: Int
    }

    /// What is in sight, asked for by the page and read with the document.
    private struct Wanted {
        var rows = 0..<0
        var gridRows = 0..<0
        var gridColumns = 0..<0
    }

    /// What stands in a field of a PDF file while the person types, not sent.
    struct Filling: Equatable {
        let name: String
        var text: String
    }

    private struct Reading {
        let document: FileDocument?
        let rows: [Int: FilePageRow]
        let cells: [FileGridPlace: FileGridCell]
        /// what was done when it was read, and how many of that were acts on the
        /// file
        let doneCount: Int
        let actCount: Int
    }

    /// What of an act the sdk's refusal is about.
    private enum Kind {
        /// it changes the file, or says why it doesn't
        case act
        /// it says where the person is, or is the whole file's: a refusal before
        /// it stands, and isn't said again
        case look
        /// an act where it did something
        case bringBack
    }

    // MARK: the main thread's

    /// Nil until it was read. Its rows and cells are of the same moment.
    @Published private(set) var document: FileDocument?
    @Published private(set) var rows: [Int: FilePageRow] = [:]
    @Published private(set) var cells: [FileGridPlace: FileGridCell] = [:]
    @Published private(set) var refusal: Refusal?
    /// pictures within a page, by their keys
    @Published private(set) var pictures: [String: Data] = [:]
    /// what stands in the chosen cell while the person types, not sent; nil for
    /// none
    @Published private(set) var draft: String?
    /// the person went to another cell, and the sdk isn't there yet
    @Published private(set) var isMoving = false
    private var moveCount = 0
    @Published private(set) var filling: Filling?
    /// the copy that the person asked another app to open, until it was handed over
    @Published private(set) var handedOver: URL?
    private var isHandingOver = false
    /// the copy that was there before, which nobody asked for now
    private var handedPath = ""
    private var shownActCount = 0
    private var refusalCount = 0
    private var askedPictures: Set<String> = []
    private var rowWindow = FileWindow(around: 50)
    private var seenRows: Set<Int> = []

    private let editor: SdkFileEditorViewController
    private let queue = DispatchQueue(label: "network.ur.sidecar.file", qos: .userInitiated)

    private let lock = NSLock()
    // the lock's
    private var askedCount = 0
    private var isFollowed = false
    private var wanted = Wanted()
    // the queue's
    private var doneCount = 0
    private var actCount = 0

    init(_ editor: SdkFileEditorViewController) {
        self.editor = editor
    }

    // MARK: acts

    /// Does `run` once all before it are done. What the page reads after it is
    /// the text that the person has.
    func act(_ run: @escaping (SdkFileEditorViewController) -> Void) { work(.act, run) }

    /// The same for what is no change of the document: where the cursor is, which
    /// cell is chosen, Save, Undo.
    func look(_ run: @escaping (SdkFileEditorViewController) -> Void) { work(.look, run) }

    /// An act after which the person writes on where the sdk says. `answer` comes
    /// on the main thread, false where it did nothing.
    func act(
        _ run: @escaping (SdkFileEditorViewController) -> Void, sending answer: @escaping (_ isSent: Bool) -> Void
    ) {
        func focus(_ editor: SdkFileEditorViewController) -> Int64 {
            editor.getView()?.document?.page?.focusRevision ?? 0
        }
        // both are the queue's
        var isSent = false
        act { editor in
            let before = focus(editor)
            run(editor)
            isSent = before < focus(editor)
        }
        ask({ _ in isSent }, answer)
    }

    private func work(_ kind: Kind, _ run: @escaping (SdkFileEditorViewController) -> Void) {
        lock.withLock { askedCount += 1 }
        queue.async { [self] in
            func revision() -> Int64 { kind == .bringBack ? editor.getView()?.document?.revision ?? 0 : 0 }
            let before = revision()
            run(editor)
            doneCount += 1
            if kind == .act || before != revision() { actCount += 1 }
            read()
        }
    }

    /// Gives the answer of `run` on the main thread, in its order among the acts.
    func ask<Answer>(
        _ run: @escaping (SdkFileEditorViewController) -> Answer, _ answer: @escaping (Answer) -> Void
    ) {
        queue.async { [self] in
            let value = run(editor)
            DispatchQueue.main.async { answer(value) }
        }
    }

    // MARK: a cell

    func type(_ text: String) { draft = text }

    /// Goes to a cell, after what was typed in the one before.
    func move(_ run: @escaping (SdkFileEditorViewController) -> Void) {
        putDraft()
        isMoving = true
        moveCount += 1
        let count = moveCount
        look(run)
        ask({ _ in }) { [weak self] _ in
            if self?.moveCount == count { self?.isMoving = false }
        }
    }

    func fill(_ text: String, in name: String) {
        if filling?.name != name { putDraft() }
        filling = Filling(name: name, text: text)
    }

    /// Puts what was typed in its cell or its field. Every way off it and off the
    /// page comes here first.
    func putDraft() {
        if let draft {
            self.draft = nil
            act {
                // every way to another cell is behind this one, so the chosen cell
                // is the one that the person typed in
                guard let grid = $0.getView()?.document?.grid else { return }
                $0.setCell(grid.row, column: grid.column, text: draft)
            }
        }
        if let filling {
            self.filling = nil
            act { $0.fillField(filling.name, text: filling.text) }
        }
    }

    func dropDraft() { draft = nil }

    // MARK: another app

    /// By the person's tap alone. A copy that was made before is not opened again
    /// by coming back to the page.
    func openElsewhere() {
        putDraft()
        isHandingOver = true
        handedPath = document?.elsewherePath ?? ""
        look { $0.openElsewhere() }
    }

    /// Takes what another app saved, and does nothing where it saved nothing.
    func bringBack() { work(.bringBack) { $0.bringBack() } }

    func handedOver(_ url: URL) {
        if handedOver == url { handedOver = nil }
    }

    /// Waits for what was asked, before the editor stops: nothing typed is lost.
    func finish() {
        queue.sync {}
    }

    // MARK: reading

    /// The page shows, or went.
    func follow(_ isFollowed: Bool) {
        lock.withLock { self.isFollowed = isFollowed }
        if isFollowed {
            refresh()
        }
    }

    /// The editor changed by itself, or the file did.
    func refresh() {
        queue.async { [self] in read() }
    }

    /// A row of a page came into sight or left it.
    func see(_ row: Int, _ isSeen: Bool) {
        if isSeen {
            seenRows.insert(row)
        } else {
            seenRows.remove(row)
        }
        guard isSeen, let first = seenRows.min(), let last = seenRows.max() else { return }
        if let next = rowWindow.next(seen: first..<last + 1, count: document?.page?.rowCount ?? 0) {
            want { $0.rows = next }
        }
    }

    func seeGrid(rows: Range<Int>, columns: Range<Int>) {
        let isNew: Bool = lock.withLock { wanted.gridRows != rows || wanted.gridColumns != columns }
        if isNew {
            want {
                $0.gridRows = rows
                $0.gridColumns = columns
            }
        }
    }

    private func want(_ change: (inout Wanted) -> Void) {
        lock.withLock { change(&wanted) }
        refresh()
    }

    /// Reads a picture of the file, once.
    func loadPicture(_ key: String) {
        guard !key.isEmpty, askedPictures.insert(key).inserted else { return }
        ask({ $0.getPicture(key) }) { [weak self] content in
            if let content { self?.pictures[key] = content }
        }
    }

    /// On the queue. An act that waits behind this one reads for it.
    private func read() {
        let (wanted, isLast): (Wanted, Bool) = lock.withLock {
            (self.wanted, isFollowed && doneCount == askedCount)
        }
        guard isLast else { return }
        let document = editor.getView()?.document.map(FileDocument.init)
        var rows: [Int: FilePageRow] = [:]
        var cells: [FileGridPlace: FileGridCell] = [:]
        if let page = document?.page {
            // before anything was seen, what a first screen can hold
            let range = (wanted.rows.isEmpty ? 0..<50 : wanted.rows).clamped(to: 0..<page.rowCount)
            let list = editor.getPageRows(range.lowerBound, count: range.count)
            for index in 0..<(list?.len() ?? 0) {
                rows[range.lowerBound + index] = (list?.get(index)).map(FilePageRow.init)
            }
        }
        if let grid = document?.grid {
            // the frozen rows and columns stay in sight, wherever the rest is
            for part in FileGridParts.all(grid, rows: wanted.gridRows, columns: wanted.gridColumns) {
                read(part, into: &cells)
            }
        }
        let reading = Reading(
            document: document, rows: rows, cells: cells, doneCount: doneCount, actCount: actCount
        )
        DispatchQueue.main.async { [weak self] in self?.show(reading) }
    }

    private func read(_ part: FileGridParts.Part, into cells: inout [FileGridPlace: FileGridCell]) {
        guard !part.rows.isEmpty, !part.columns.isEmpty else { return }
        let list = editor.getGridRows(
            part.rows.lowerBound, count: part.rows.count, fromColumn: part.columns.lowerBound,
            columnCount: part.columns.count
        )
        for index in 0..<(list?.len() ?? 0) {
            guard let row = list?.get(index) else { continue }
            for index in 0..<(row.cells?.len() ?? 0) {
                guard let cell = row.cells?.get(index) else { continue }
                cells[FileGridPlace(row: row.row, column: cell.column)] = FileGridCell(
                    text: cell.text, alignId: cell.alignId, isBold: cell.isBold, isItalic: cell.isItalic,
                    isError: cell.isError, isOld: cell.isOld, rowCount: cell.rowCount, columnCount: cell.columnCount
                )
            }
        }
    }

    private func show(_ reading: Reading) {
        // the person did more since, and that is read next
        guard lock.withLock({ askedCount }) == reading.doneCount else { return }
        if document?.page?.rowCount != reading.document?.page?.rowCount {
            rowWindow = FileWindow(around: 50)
        }
        if document != reading.document { document = reading.document }
        if rows != reading.rows { rows = reading.rows }
        if cells != reading.cells { cells = reading.cells }
        // each copy has a path of its own. A file that can only be read has one
        // too, and nothing comes back from it
        if isHandingOver, let path = document?.elsewherePath, !path.isEmpty, path != handedPath {
            isHandingOver = false
            handedOver = URL(fileURLWithPath: path)
        }
        if shownActCount < reading.actCount {
            shownActCount = reading.actCount
            refusalCount += 1
            let id = reading.document?.refusedId ?? ""
            refusal = id.isEmpty ? nil : Refusal(id: id, number: refusalCount)
        }
    }

    func dismiss(_ refusal: Refusal) {
        if self.refusal == refusal { self.refusal = nil }
    }
}

/// What of a grid is read: the frozen corner, the frozen rows and columns, and
/// what is in sight.
enum FileGridParts {
    struct Part: Equatable {
        let rows: Range<Int>
        let columns: Range<Int>
    }

    static func all(_ grid: FileDocument.Grid, rows: Range<Int>, columns: Range<Int>) -> [Part] {
        let frozenRows = 0..<min(grid.frozenRowCount, grid.rowCount)
        let frozenColumns = 0..<min(grid.frozenColumnCount, grid.columnCount)
        let rows = rest(rows, after: frozenRows, count: grid.rowCount)
        let columns = rest(columns, after: frozenColumns, count: grid.columnCount)
        return [
            Part(rows: frozenRows, columns: frozenColumns), Part(rows: frozenRows, columns: columns),
            Part(rows: rows, columns: frozenColumns), Part(rows: rows, columns: columns),
        ].filter { !$0.rows.isEmpty && !$0.columns.isEmpty }
    }

    private static func rest(_ range: Range<Int>, after frozen: Range<Int>, count: Int) -> Range<Int> {
        range.clamped(to: min(frozen.upperBound, count)..<count)
    }
}
