//
//  FilePageSelecting.swift
//  URnetwork
//
//  What is selected over the rows of a page, and what the person does to it.
//  Cut, Delete, Backspace, a paste and a typed letter are the one act EditRows of
//  the sdk, which joins the rows and says where the person is then. What is typed
//  until they are there comes after it.
//

import SwiftUI
import URnetworkSdk

/// Where the selection's ends are drawn, and whether its bar stands there now.
final class FilePageMarks: ObservableObject {
    @Published fileprivate(set) var start: CGRect?
    @Published fileprivate(set) var end: CGRect?
    /// no finger moves an end, and the page doesn't scroll
    @Published fileprivate(set) var isAtRest = false
}

/// The way from a row's field to the selection over rows.
struct FilePageRowLink {
    let selecting: FilePageSelecting
    let rowId: Int64
    /// code: its own words are selected in it, and it goes whole from outside
    let isWhole: Bool
}

final class FilePageSelecting: ObservableObject {
    /// A row that has to be in sight.
    struct Sight: Equatable {
        let index: Int
        let number: Int
    }

    /// What the finger or the mouse holds.
    private enum Grip {
        /// a word, and whole words from there on
        case word(FilePageSpot, FilePageSpot)
        /// one end: the other one stays. The finger is under the line it moves in
        case end(FilePageSpot, above: CGSize)
    }

    @Published private(set) var range: FilePageRange?
    @Published private(set) var sight: Sight?
    /// The keys are the selection's and no row's.
    @Published private(set) var takesKeys = false
    /// the keyboard was up as the selection began, and stays. A selection alone
    /// doesn't bring it
    private(set) var hasKeyboard = false
    /// an act is on its way that sends the person to another row
    private(set) var isSending = false
    /// where the sdk sent the person last
    private(set) var arrivedRevision: Int64

    var isEditable = false
    let marks = FilePageMarks()
    let ground: FilePageGround

    private let desk: FileDocumentDesk
    private var writingRowId: Int64?
    private var waiting: [FilePageKey] = []
    private var sendCount = 0
    private var grip: Grip?
    private var isScrolling = false
    private var scrollCount = 0
    /// a row to write in once it is in sight
    private var going: FilePageSpot?

    init(desk: FileDocumentDesk, arrivedRevision: Int64) {
        self.desk = desk
        self.arrivedRevision = arrivedRevision
        ground = FilePageGround()
        ground.scrolled = { [weak self] in self?.scrolled() }
        ground.moved = { [weak self] in self?.drag(to: $0) }
        ground.pressed = { [weak self] in self?.press(at: $0) }
        ground.released = { [weak self] in self?.settle() }
        ground.canPress = { [weak self] in self?.canPress(at: $0) ?? false }
        ground.cameIn = { [weak self] in self?.cameIn($0) }
    }

    // MARK: what is selected

    func choose(_ anchor: FilePageSpot, _ head: FilePageSpot) {
        if range == nil {
            hasKeyboard = writingRowId != nil
            forget()
        }
        let next = FilePageRange.between(anchor, head)
        if next != range { range = next }
        if !takesKeys { takesKeys = true }
        place()
    }

    /// The end stands. Within one row the tools act on what is selected.
    func settle() {
        grip = nil
        ground.pull(at: nil)
        place()
        guard let range, range.isOneRow else { return }
        let row = range.head.rowId
        let start = range.head.isWhole ? 0 : range.start.at
        let end = range.head.isWhole ? self.row(range.head)?.length ?? 0 : range.end.at
        desk.look { $0.selectRow(row, row: -1, column: -1, start: start, end: end) }
    }

    func unchoose() {
        forget()
        if range != nil { range = nil }
        if takesKeys { takesKeys = false }
        place()
    }

    /// A tap on a picture or a line, which has no letters to write in.
    func chooseRow(_ rowId: Int64) {
        guard let index = index(of: rowId), let row = desk.rows[index] else { return }
        choose(
            FilePageSpot(rowId: rowId, index: index, at: 0, isWhole: row.isWhole),
            FilePageSpot(rowId: rowId, index: index, at: row.lastPlace, isWhole: row.isWhole)
        )
        settle()
    }

    /// All of the page, whose ends may be out of sight.
    func chooseAll() {
        desk.ask({ editor -> (FilePageRow, FilePageRow, Int)? in
            let count = editor.getView()?.document?.page?.rowCount ?? 0
            guard 0 < count, let first = editor.getPageRows(0, count: 1)?.get(0),
                  let last = editor.getPageRows(count - 1, count: 1)?.get(0) else { return nil }
            return (FilePageRow(first), FilePageRow(last), count)
        }) { [weak self] ends in
            guard let self, let (first, last, count) = ends else { return }
            self.choose(
                FilePageSpot(rowId: first.id, index: 0, at: 0, isWhole: first.isWhole),
                FilePageSpot(rowId: last.id, index: count - 1, at: last.lastPlace, isWhole: last.isWhole)
            )
            self.settle()
        }
    }

    /// The rows are others now.
    func take(_ rows: [Int: FilePageRow]) {
        guard let range, !isSending else { return }
        guard let next = range.among(rows) else { return unchoose() }
        if next != range { self.range = next }
        place()
    }

    private func row(_ spot: FilePageSpot) -> FilePageRow? {
        desk.rows[spot.index].flatMap { $0.id == spot.rowId ? $0 : nil }
            ?? desk.rows.values.first { $0.id == spot.rowId }
    }

    private func index(of rowId: Int64) -> Int? { desk.rows.first { $0.value.id == rowId }?.key }

    // MARK: a finger or a mouse

    private func canPress(at point: CGPoint) -> Bool {
        guard let index = ground.row(at: point, among: desk.rows), let row = desk.rows[index] else { return false }
        return !row.selectsInside
    }

    /// A long press takes the word, or the place where something can be put.
    private func press(at point: CGPoint) {
        guard let spot = ground.spot(at: point, among: desk.rows) else { return }
        var (from, to) = (spot, spot)
        if spot.isWhole {
            (from.at, to.at) = (0, 1)
        } else if let text = ground.kit(spot.rowId)?.storage.string {
            let word = FileRowWords.word(at: spot.at, in: text as NSString)
            (from.at, to.at) = (word.location, NSMaxRange(word))
        }
        guard from != to || isEditable else { return }
        grip = .word(from, to)
        choose(from, to)
    }

    func holdEnd(_ range: FilePageRange, isEnd: Bool, above: CGSize) {
        grip = .end(isEnd ? range.start : range.end, above: above)
    }

    /// The mouse went over a row's end, from a place in it.
    func hold(_ anchor: FilePageSpot) { grip = .end(anchor, above: .zero) }

    func drag(to point: CGPoint) {
        guard let grip else { return }
        ground.pull(at: point)
        switch grip {
        case .end(let other, let above):
            let at = CGPoint(x: point.x + above.width, y: point.y + above.height)
            if let head = ground.spot(at: at, among: desk.rows) { choose(other, head) }
        case .word(let from, let to):
            guard var head = ground.spot(at: point, among: desk.rows) else { return }
            let isBack = head < from
            if !head.isWhole, let text = ground.kit(head.rowId)?.storage.string {
                let word = FileRowWords.word(at: head.at, in: text as NSString)
                head.at = isBack ? word.location : NSMaxRange(word)
            }
            if isBack {
                choose(to, head)
            } else {
                choose(from, head < to ? to : head)
            }
        }
    }

    /// The place that a click with Shift selects from: where the selection
    /// began, or the cursor in another row.
    func shiftAnchor(besides rowId: Int64) -> FilePageSpot? {
        if let range { return range.anchor }
        guard let writingRowId, writingRowId != rowId, let index = index(of: writingRowId),
              let row = desk.rows[index], let place = ground.text(writingRowId)?.anchorPlace else { return nil }
        return FilePageSpot(rowId: writingRowId, index: index, at: place, isWhole: row.isWhole)
    }

    func spot(in rowId: Int64, at place: Int) -> FilePageSpot? {
        index(of: rowId).map { FilePageSpot(rowId: rowId, index: $0, at: place) }
    }

    func spot(at point: CGPoint) -> FilePageSpot? { ground.spot(at: point, among: desk.rows) }

    // MARK: keys

    /// An arrow in a row's field, where it leads over the row's end. False where
    /// it stays in the row, and is the field's.
    func leave(
        _ link: FilePageRowLink, _ selection: NSRange, isHeadFirst: Bool, _ arrow: FilePageArrow, isSelecting: Bool,
        byWord: Bool = false
    ) -> Bool {
        guard !isSending, isSelecting || selection.length == 0, let index = index(of: link.rowId) else { return false }
        let head = isHeadFirst ? selection.location : NSMaxRange(selection)
        let spot = FilePageSpot(rowId: link.rowId, index: index, at: head)
        guard let next = step(from: spot, arrow, byWord), next.rowId != link.rowId else { return false }
        guard isSelecting else { return write(from: next, arrow) }
        let anchor = isHeadFirst ? NSMaxRange(selection) : selection.location
        choose(FilePageSpot(rowId: link.rowId, index: index, at: anchor, isWhole: link.isWhole), next)
        settle()
        see(next.index)
        return true
    }

    private func step(from spot: FilePageSpot, _ arrow: FilePageArrow, _ byWord: Bool) -> FilePageSpot? {
        FilePageStep.next(from: spot, arrow, byWord: byWord, rows: desk.rows) { ground.kit($0) }
    }

    /// Goes on in the next row that can be written in.
    private func write(from spot: FilePageSpot, _ arrow: FilePageArrow) -> Bool {
        var next: FilePageSpot? = spot
        while let spot = next {
            if let row = row(spot), row.isText, row.canEdit, isEditable {
                var place = spot
                if row.isWhole { place.at = arrow.isBack ? row.length : 0 }
                go(to: place)
                return true
            }
            next = step(from: spot, arrow, false)
        }
        return false
    }

    /// An arrow while something is selected over rows.
    func arrow(_ arrow: FilePageArrow, isSelecting: Bool, byWord: Bool = false) {
        guard let range, !isSending else { return }
        guard isSelecting else { return end(at: arrow.isBack ? range.start : range.end) }
        guard let next = step(from: range.head, arrow, byWord) else { return }
        choose(range.anchor, next)
        settle()
        see(next.index)
    }

    /// Escape: nothing is selected, and the person is where the end was.
    func escape() {
        if let range, !isSending { end(at: range.head) }
    }

    private func end(at spot: FilePageSpot) {
        unchoose()
        guard isEditable, let row = row(spot), row.isText, row.canEdit else { return }
        var place = spot
        if row.isWhole { place.at = spot.at == 1 ? row.length : 0 }
        go(to: place)
    }

    private func go(to spot: FilePageSpot) {
        if let text = ground.text(spot.rowId) {
            text.write(at: spot.at)
        } else {
            going = spot
        }
        see(spot.index)
    }

    private func see(_ index: Int) { sight = Sight(index: index, number: (sight?.number ?? 0) + 1) }

    private func cameIn(_ rowId: Int64) {
        guard let going, going.rowId == rowId else { return }
        self.going = nil
        ground.text(rowId)?.write(at: going.at)
    }

    /// A letter, Return or Backspace over the selection, or while an act is on
    /// its way.
    func press(_ key: FilePageKey) {
        if isSending { return waiting.append(key) }
        guard range != nil else { return }
        switch key {
        case .text(let text): replace(text)
        case .back: replace("")
        }
    }

    // MARK: acts

    /// Puts `text` in place of what is selected, "" to take it out. Where the
    /// sdk refuses, all stays selected.
    func replace(_ text: String) {
        guard isEditable, !isSending, let range, !range.isEmpty || !text.isEmpty else { return }
        let (start, end) = (range.start, range.end)
        send({ $0.editRows(start.rowId, start: start.at, endRowId: end.rowId, end: end.at, text: text) }) { _ in }
    }

    /// Return in a row, which makes another one.
    func split(_ rowId: Int64, _ edit: FileEditorEdit) {
        send({ $0.editRow(rowId, start: edit.start, end: edit.end, text: edit.text) }) { [weak self] in
            self?.ground.text(rowId)?.type($0)
        }
    }

    /// Backspace before a row's first letter.
    func join(_ rowId: Int64) {
        send({ $0.joinRow(rowId) }) { [weak self] in self?.ground.text(rowId)?.type($0) }
    }

    /// `stayed` has what was typed since, where the person isn't sent on.
    private func send(
        _ run: @escaping (SdkFileEditorViewController) -> Void, stayed: @escaping ([FilePageKey]) -> Void
    ) {
        isSending = true
        sendCount += 1
        let count = sendCount
        desk.act(run) { [weak self] isSent in
            guard let self, self.sendCount == count, self.isSending else { return }
            if isSent {
                self.range = nil
                self.place()
                // no row there takes letters
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                    if let self, self.sendCount == count, self.isSending { self.unchoose() }
                }
            } else {
                let keys = self.waiting
                self.forget()
                stayed(keys)
            }
        }
    }

    /// What a row's field didn't take, since it sent the person on.
    func keep(_ keys: [FilePageKey]) { waiting += keys }

    private func forget() {
        isSending = false
        sendCount += 1
        waiting = []
        going = nil
    }

    func copy() { copy { _ in } }

    /// Takes it out once the clipboard has it, and only what was copied.
    func cut() {
        guard isEditable else { return }
        copy { [weak self] range in
            if self?.range == range { self?.replace("") }
        }
    }

    private func copy(then: @escaping (FilePageRange) -> Void) {
        guard !isSending, let range, !range.isEmpty else { return }
        let (start, end) = (range.start, range.end)
        desk.ask({ $0.copyRows(start.rowId, start: start.at, endRowId: end.rowId, end: end.at) }) { text in
            if FileClipboard.put(text) { then(range) }
        }
    }

    func paste() {
        guard isEditable, let text = FileClipboard.text, !text.isEmpty else { return }
        replace(FileRowReturn.clean(text))
    }

    // MARK: the row that is written in

    /// A row or a cell has the keyboard: nothing over rows is selected.
    func began(_ rowId: Int64) {
        writingRowId = rowId
        unchoose()
    }

    func ended(_ rowId: Int64) {
        if writingRowId == rowId { writingRowId = nil }
    }

    /// The person is where the sdk sent them, with what they typed since.
    func arrive(_ revision: Int64) -> [FilePageKey] {
        arrivedRevision = max(arrivedRevision, revision)
        let keys = waiting
        // the field may be the one that has the keyboard already
        unchoose()
        return keys
    }

    // MARK: where it is drawn

    private func scrolled() {
        guard range != nil else { return }
        isScrolling = true
        scrollCount += 1
        let count = scrollCount
        draw()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, self.scrollCount == count else { return }
            self.isScrolling = false
            self.draw()
        }
    }

    /// Once the rows are drawn as they are now.
    func place() {
        if grip != nil { draw() }
        DispatchQueue.main.async { [weak self] in self?.draw() }
    }

    private func draw() {
        let start = range.flatMap { ground.end(of: $0.start) }
        let end = range.flatMap { ground.end(of: $0.end) }
        if marks.start != start { marks.start = start }
        if marks.end != end { marks.end = end }
        let isAtRest = range != nil && grip == nil && !isScrolling && !isSending
        if marks.isAtRest != isAtRest { marks.isAtRest = isAtRest }
    }
}
