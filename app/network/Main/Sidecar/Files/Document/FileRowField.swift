//
//  FileRowField.swift
//  URnetwork
//
//  One row of a page, or one cell of a table in it, as a text of its own that
//  the person types in. What was typed shows at once and goes to the sdk as the
//  range that changed; the sdk's text comes back only where it is another one.
//

import SwiftUI

/// Where the person writes on. A page asks for it once for each `revision`.
struct FileRowFocus: Equatable {
    let at: Int
    let revision: Int64
}

/// What the person did in the field, in UTF-16.
struct FileRowActs {
    var edit: (_ edit: FileEditorEdit) -> Void = { _ in }
    var select: (_ range: NSRange) -> Void = { _ in }
    /// Backspace before the first letter
    var join: () -> Void = {}
    /// Tab, and with Shift less deep
    var indent: (_ isDeeper: Bool) -> Void = { _ in }
    /// a tap on a link, nil where only its tool opens it
    var openLink: ((_ address: String) -> Void)?
    /// the field has the keyboard, or lost it
    var began: () -> Void = {}
    var ended: () -> Void = {}
    /// what was typed since the act that sent the person here
    var waiting: () -> [FilePageKey] = { [] }
    /// what goes over the row's ends, nil for a cell and for code, whose own
    /// words are selected in them
    var page: FilePageRowLink?
}

struct FileRowField: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let ink: FileRowInk
    let isEditable: Bool
    /// names the field to a screen reader, "" for its text alone
    var label = ""
    var focus: FileRowFocus?
    /// the pictures within the text
    var pictures: [String: Data] = [:]
    let acts: FileRowActs

    var body: some View {
        FileRowTextField(
            ink: ink, isEditable: isEditable, label: label, focus: focus, pictures: pictures, acts: acts,
            size: dynamicTypeSize
        )
    }
}

/// What was typed in the field and isn't sent: while the keyboard composes a
/// word, it waits.
struct FileRowTyping {
    private var change: FileEditorChange?

    mutating func changed(at start: Int, had: Int, has: Int) {
        if change == nil {
            change = FileEditorChange(at: start, had: had, has: has)
        } else {
            change?.add(at: start, had: had, has: has)
        }
    }

    /// The one edit that makes the sdk's text the field's, nil for none.
    mutating func take(from text: NSString) -> FileEditorEdit? {
        guard let change else { return nil }
        self.change = nil
        let range = NSRange(location: change.start, length: change.has)
        guard NSMaxRange(range) <= text.length else { return nil }
        return FileEditorEdit(start: change.start, end: change.start + change.had, text: text.substring(with: range))
    }

    mutating func forget() { change = nil }
}

/// The text's own storage and layout, in the form that both platforms have, and
/// how the sdk's text and the person's come together.
final class FileRowKit {
    let storage = NSTextStorage()
    let manager = NSLayoutManager()
    let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
    let hearing = FileEditorHearing()
    var typing = FileRowTyping()
    var acts = FileRowActs()
    private(set) var ink = FileRowInk(text: "")
    private var size = DynamicTypeSize.large
    private var focusRevision: Int64 = 0
    private var images: [String: FilePlatformImage] = [:]

    init() {
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        storage.delegate = hearing
        hearing.changed = { [weak self] in self?.typing.changed(at: $0, had: $1, has: $2.length) }
    }

    /// Puts the sdk's text in, where it isn't what the field has, and its marks.
    /// Answers whether the letters changed.
    func show(_ ink: FileRowInk, size: DynamicTypeSize, pictures: [String: Data]) -> Bool {
        let isOther = storage.string != ink.text
        let isNew = isOther && (ink.text != self.ink.text || ink.revision != self.ink.revision)
        // the person's letters are on their way, and the sdk's marks come with them
        if isOther, !isNew { return false }
        guard isNew || ink != self.ink || size != self.size else { return false }
        self.ink = ink
        self.size = size
        hearing.isTaking = true
        storage.beginEditing()
        if isNew {
            typing.forget()
            storage.replaceCharacters(in: NSRange(location: 0, length: storage.length), with: ink.text)
        }
        ink.draw(on: storage, size: size) { self.image($0, of: pictures) }
        storage.endEditing()
        hearing.isTaking = false
        return isNew
    }

    private func image(_ key: String, of pictures: [String: Data]) -> FilePlatformImage? {
        if let image = images[key] { return image }
        guard let content = pictures[key], let image = FilePlatformImage(data: content) else { return nil }
        images[key] = image
        return image
    }

    var typingAttributes: [NSAttributedString.Key: Any] { ink.typingAttributes(size) }

    /// Sends what was typed.
    func flush() {
        if let edit = typing.take(from: storage.string as NSString) {
            acts.edit(edit)
        }
    }

    /// Return, or a paste with lines: the sdk makes rows of it, and says where
    /// the person is then.
    func newRow(_ text: String, in range: NSRange) {
        flush()
        let edit = FileEditorEdit(start: range.location, end: NSMaxRange(range), text: FileRowReturn.clean(text))
        if let page = acts.page {
            page.selecting.split(page.rowId, edit)
        } else {
            acts.edit(edit)
        }
    }

    /// What is typed until the person is in the row that the sdk sends them to
    /// goes there.
    func waits(for key: FilePageKey) -> Bool {
        guard let page = acts.page, page.selecting.isSending else { return false }
        page.selecting.press(key)
        return true
    }

    /// Which end of a selection moved last: the one that is another than before.
    func isHeadFirst(_ now: NSRange, before: NSRange, _ was: Bool) -> Bool {
        if now.length == 0 { return false }
        if NSMaxRange(now) == NSMaxRange(before), now.location != before.location { return true }
        if now.location == before.location, NSMaxRange(now) != NSMaxRange(before) { return false }
        return was
    }

    /// Where to go, once for each time that the page asks.
    func goes(to focus: FileRowFocus?) -> NSRange? {
        guard let focus, focusRevision < focus.revision else { return nil }
        focusRevision = focus.revision
        return NSRange(location: min(max(focus.at, 0), storage.length), length: 0)
    }

    /// The link under a point of the container, nil for none.
    func link(at point: CGPoint) -> String? {
        guard 0 < storage.length else { return nil }
        let glyph = manager.glyphIndex(for: point, in: container)
        let box = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        guard box.contains(point) else { return nil }
        return ink.link(at: manager.characterIndexForGlyph(at: glyph))
    }

    func size(in width: CGFloat?) -> CGSize {
        let width = width.flatMap { $0.isFinite ? $0 : nil }
        // code has the width of its longest line
        let room = ink.isCode ? CGFloat.greatestFiniteMagnitude : width ?? CGFloat.greatestFiniteMagnitude
        let text = storage.length == 0
            ? NSAttributedString(string: " ", attributes: typingAttributes) : NSAttributedString(attributedString: storage)
        let box = text.boundingRect(
            with: CGSize(width: room, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
        )
        // the cursor after the last letter needs its room too
        let wide = box.width.rounded(.up) + 2
        var height = box.height.rounded(.up)
        if storage.string.hasSuffix("\n") || storage.string.hasSuffix("\u{2028}") {
            // the empty last line has no letter to measure
            height += lineHeight
        }
        return CGSize(width: ink.isCode ? max(wide, width ?? 0) : width ?? wide, height: height)
    }

    var lineHeight: CGFloat {
        NSAttributedString(string: " ", attributes: typingAttributes).size().height.rounded(.up)
    }
}

/// A pasted text has no form of its own, and a row's line break is U+2028: a
/// line feed makes a new row, which the sdk does.
enum FileRowReturn {
    static let line = "\u{2028}"

    static func isNewRow(_ text: String) -> Bool { text.contains("\n") || text.contains("\r") }

    static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }
}

#if os(iOS)
import UIKit

private struct FileRowTextField: UIViewRepresentable {
    let ink: FileRowInk
    let isEditable: Bool
    let label: String
    let focus: FileRowFocus?
    let pictures: [String: Data]
    let acts: FileRowActs
    let size: DynamicTypeSize

    func makeUIView(context: Context) -> FileRowTextView { FileRowTextView() }

    func updateUIView(_ view: FileRowTextView, context: Context) {
        view.kit.acts = acts
        view.accessibilityLabel = label.isEmpty ? nil : label
        if 0 < ink.level {
            view.accessibilityTraits.insert(.header)
        } else {
            view.accessibilityTraits.remove(.header)
        }
        if view.isEditable != isEditable { view.isEditable = isEditable }
        view.show(ink, size: size, pictures: pictures, focus: focus)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: FileRowTextView, context: Context) -> CGSize? {
        view.kit.size(in: proposal.width)
    }
}

private final class FileRowTextView: UITextView, UITextViewDelegate, FilePageRowText {
    let kit: FileRowKit
    /// the end that moved last is the selection's first
    private var isHeadFirst = false
    private var selected = NSRange()

    init() {
        let kit = FileRowKit()
        self.kit = kit
        super.init(frame: .zero, textContainer: kit.container)
        delegate = self
        isScrollEnabled = false
        backgroundColor = .clear
        textContainerInset = .zero
        allowsEditingTextAttributes = false
        dataDetectorTypes = []
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { nil }

    /// Undo is the sdk's.
    override var undoManager: UndoManager? { nil }

    func show(_ ink: FileRowInk, size: DynamicTypeSize, pictures: [String: Data], focus: FileRowFocus?) {
        // the keyboard is in the middle of a word
        guard markedTextRange == nil else { return }
        let was = selectedRange
        if kit.show(ink, size: size, pictures: pictures) {
            let length = kit.storage.length
            selectedRange = NSRange(location: min(was.location, length), length: 0)
            invalidateIntrinsicContentSize()
        }
        typingAttributes = kit.typingAttributes
        if let page = kit.acts.page { page.selecting.ground.put(self, for: page.rowId) }
        if let range = kit.goes(to: focus) {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let typed = self.kit.acts.waiting()
                self.write(at: range.location)
                self.type(typed)
            }
        }
    }

    var anchorPlace: Int { isHeadFirst ? NSMaxRange(selectedRange) : selectedRange.location }

    func write(at place: Int) {
        guard becomeFirstResponder() else { return }
        selectedRange = NSRange(location: min(max(place, 0), kit.storage.length), length: 0)
    }

    func type(_ keys: [FilePageKey]) {
        guard isEditable else { return }
        for (index, key) in keys.enumerated() {
            switch key {
            case .back: deleteBackward()
            case .text(let text) where FileRowReturn.isNewRow(text): kit.newRow(text, in: selectedRange)
            case .text(let text): insertText(text)
            }
            if let page = kit.acts.page, page.selecting.isSending {
                return page.selecting.keep(Array(keys.dropFirst(index + 1)))
            }
        }
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if kit.waits(for: .text(FileRowReturn.clean(text))) { return false }
        guard FileRowReturn.isNewRow(text) else { return true }
        kit.newRow(text, in: range)
        return false
    }

    func textViewDidBeginEditing(_ textView: UITextView) { kit.acts.began() }

    func textViewDidChange(_ textView: UITextView) {
        if markedTextRange == nil { kit.flush() }
        invalidateIntrinsicContentSize()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        isHeadFirst = kit.isHeadFirst(selectedRange, before: selected, isHeadFirst)
        selected = selectedRange
        guard !kit.hearing.isTaking, isFirstResponder, markedTextRange == nil else { return }
        kit.acts.select(selectedRange)
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        kit.flush()
        kit.acts.ended()
    }

    override func deleteBackward() {
        if kit.waits(for: .back) { return }
        if selectedRange == NSRange(location: 0, length: 0), markedTextRange == nil {
            kit.acts.join()
        } else {
            super.deleteBackward()
        }
    }

    /// All of the row first, and then all of the page.
    override func selectAll(_ sender: Any?) {
        if let page = kit.acts.page, selectedRange.length == kit.storage.length {
            page.selecting.chooseAll()
        } else {
            super.selectAll(sender)
        }
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        // by the keys: the menu over a row whose text is all selected has nothing to add
        if action == #selector(selectAll(_:)), sender is UIKeyCommand, kit.acts.page != nil { return true }
        return super.canPerformAction(action, withSender: sender)
    }

    /// An arrow of a real keyboard goes over the row's end to the next row. In
    /// the row it is the system's.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let left = presses.filter { !leaves($0.key) }
        if !left.isEmpty { super.pressesBegan(left, with: event) }
    }

    private func leaves(_ key: UIKey?) -> Bool {
        guard let key, let page = kit.acts.page, markedTextRange == nil,
              key.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
        let arrow: FilePageArrow
        switch key.keyCode {
        case .keyboardLeftArrow: arrow = .left
        case .keyboardRightArrow: arrow = .right
        case .keyboardUpArrow: arrow = .up
        case .keyboardDownArrow: arrow = .down
        default: return false
        }
        return page.selecting.leave(
            page, selectedRange, isHeadFirst: isHeadFirst, arrow, isSelecting: key.modifierFlags.contains(.shift),
            byWord: key.modifierFlags.contains(.alternate)
        )
    }

    override var keyCommands: [UIKeyCommand]? {
        let commands = [
            UIKeyCommand(input: "\r", modifierFlags: .shift, action: #selector(breakLine)),
            UIKeyCommand(input: "\t", modifierFlags: [], action: #selector(goDeeper)),
            UIKeyCommand(input: "\t", modifierFlags: .shift, action: #selector(goLessDeep)),
        ]
        commands.forEach { $0.wantsPriorityOverSystemBehavior = true }
        return isEditable ? commands : nil
    }

    @objc private func breakLine() { insertText(FileRowReturn.line) }
    @objc private func goDeeper() { kit.acts.indent(true) }
    @objc private func goLessDeep() { kit.acts.indent(false) }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        // while it is written in, a tap sets the cursor
        guard !isEditable else { return }
        kit.acts.page?.selecting.unchoose()
        guard let open = kit.acts.openLink, let address = kit.link(at: tap.location(in: self)) else { return }
        open(address)
    }
}

#elseif os(macOS)
import AppKit

private struct FileRowTextField: NSViewRepresentable {
    let ink: FileRowInk
    let isEditable: Bool
    let label: String
    let focus: FileRowFocus?
    let pictures: [String: Data]
    let acts: FileRowActs
    let size: DynamicTypeSize

    func makeNSView(context: Context) -> FileRowTextView { FileRowTextView() }

    func updateNSView(_ view: FileRowTextView, context: Context) {
        view.kit.acts = acts
        view.setAccessibilityLabel(label.isEmpty ? nil : label)
        if view.isEditable != isEditable { view.isEditable = isEditable }
        view.show(ink, size: size, pictures: pictures, focus: focus)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: FileRowTextView, context: Context) -> CGSize? {
        view.kit.size(in: proposal.width)
    }
}

private final class FileRowTextView: NSTextView, NSTextViewDelegate, FilePageRowText {
    let kit: FileRowKit
    /// the end that moved last is the selection's first
    private var isHeadFirst = false
    private var selected = NSRange()

    init() {
        let kit = FileRowKit()
        self.kit = kit
        super.init(frame: .zero, textContainer: kit.container)
        delegate = self
        drawsBackground = false
        // the marks are the sdk's, and what is pasted has none
        isRichText = true
        importsGraphics = false
        usesFontPanel = false
        usesRuler = false
        allowsUndo = false
        usesFindBar = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        smartInsertDeleteEnabled = false
        isVerticallyResizable = false
        isHorizontallyResizable = false
        textContainerInset = .zero
        insertionPointColor = NSColor(ThemePalette.typedTextColor)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ ink: FileRowInk, size: DynamicTypeSize, pictures: [String: Data], focus: FileRowFocus?) {
        guard !hasMarkedText() else { return }
        let was = selectedRange()
        if kit.show(ink, size: size, pictures: pictures) {
            setSelectedRange(NSRange(location: min(was.location, kit.storage.length), length: 0))
            invalidateIntrinsicContentSize()
        }
        typingAttributes = kit.typingAttributes
        if let page = kit.acts.page { page.selecting.ground.put(self, for: page.rowId) }
        if let range = kit.goes(to: focus) {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let typed = self.kit.acts.waiting()
                self.write(at: range.location)
                self.type(typed)
            }
        }
    }

    var anchorPlace: Int { isHeadFirst ? NSMaxRange(selectedRange()) : selectedRange().location }

    func write(at place: Int) {
        guard let window, window.makeFirstResponder(self) else { return }
        setSelectedRange(NSRange(location: min(max(place, 0), kit.storage.length), length: 0))
    }

    func type(_ keys: [FilePageKey]) {
        guard isEditable else { return }
        for (index, key) in keys.enumerated() {
            switch key {
            case .back: doCommand(by: #selector(NSResponder.deleteBackward(_:)))
            case .text(let text) where FileRowReturn.isNewRow(text): kit.newRow(text, in: selectedRange())
            case .text(let text): insertText(text, replacementRange: selectedRange())
            }
            if let page = kit.acts.page, page.selecting.isSending {
                return page.selecting.keep(Array(keys.dropFirst(index + 1)))
            }
        }
    }

    /// It is a row's field only while it has the keyboard, and keeps no
    /// selection that nothing acts on.
    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        kit.acts.began()
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        kit.flush()
        kit.acts.ended()
        setSelectedRange(NSRange(location: selectedRange().location, length: 0))
        return true
    }

    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        guard let text else { return true }
        if kit.waits(for: .text(FileRowReturn.clean(text))) { return false }
        guard FileRowReturn.isNewRow(text) else { return true }
        kit.newRow(text, in: range)
        return false
    }

    func textDidChange(_ notification: Notification) {
        if !hasMarkedText() { kit.flush() }
        invalidateIntrinsicContentSize()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        isHeadFirst = kit.isHeadFirst(selectedRange(), before: selected, isHeadFirst)
        selected = selectedRange()
        guard !kit.hearing.isTaking, window?.firstResponder === self, !hasMarkedText() else { return }
        kit.acts.select(selectedRange())
    }

    func textDidEndEditing(_ notification: Notification) { kit.flush() }

    func textView(_ textView: NSTextView, doCommandBy command: Selector) -> Bool {
        if command == #selector(NSResponder.deleteBackward(_:)), kit.waits(for: .back) { return true }
        if let page = kit.acts.page, let (arrow, isSelecting, byWord) = FileRowArrows.of(command) {
            // in the row the system's own arrow goes on
            return page.selecting.leave(
                page, selectedRange(), isHeadFirst: isHeadFirst, arrow, isSelecting: isSelecting, byWord: byWord
            )
        }
        switch command {
        case #selector(NSResponder.insertNewline(_:)) where NSApp.currentEvent?.modifierFlags.contains(.shift) == true:
            insertText(FileRowReturn.line, replacementRange: selectedRange())
        case #selector(NSResponder.insertTab(_:)):
            kit.acts.indent(true)
        case #selector(NSResponder.insertBacktab(_:)):
            kit.acts.indent(false)
        case #selector(NSResponder.deleteBackward(_:)) where selectedRange() == NSRange(location: 0, length: 0):
            kit.acts.join()
        default:
            return false
        }
        return true
    }

    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }

    /// All of the row first, and then all of the page.
    override func selectAll(_ sender: Any?) {
        if let page = kit.acts.page, selectedRange().length == kit.storage.length {
            page.selecting.chooseAll()
        } else {
            super.selectAll(sender)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if !isEditable || event.modifierFlags.contains(.command), let open = kit.acts.openLink,
           let address = kit.link(at: point) {
            open(address)
        } else if let page = kit.acts.page, !page.isWhole, event.clickCount == 1 {
            follow(event, from: kit.place(at: point), page)
        } else {
            kit.acts.page?.selecting.unchoose()
            super.mouseDown(with: event)
        }
    }

    /// Selects as the mouse goes: in the row as every text, and over its end the
    /// rows of the page.
    private func follow(_ down: NSEvent, from place: Int, _ page: FilePageRowLink) {
        guard let window else { return }
        let selecting = page.selecting
        let isShift = down.modifierFlags.contains(.shift)
        let hadKeys = window.firstResponder === self
        var from = place
        if isShift, let anchor = selecting.shiftAnchor(besides: page.rowId) {
            selecting.hold(anchor)
            drag(down, selecting)
        } else {
            if isShift, hadKeys { from = anchorPlace }
            selecting.unchoose()
            guard hadKeys || window.makeFirstResponder(self) else { return }
            select(from, place)
        }
        while let event = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), event.type != .leftMouseUp {
            if selecting.range == nil {
                guard let room = selecting.ground.page,
                      let spot = selecting.spot(at: room.convert(event.locationInWindow, from: nil)) else { continue }
                if spot.rowId == page.rowId {
                    select(from, spot.at)
                    continue
                }
                guard let anchor = selecting.spot(in: page.rowId, at: from) else { continue }
                selecting.hold(anchor)
            }
            drag(event, selecting)
        }
        if selecting.range != nil { selecting.settle() }
    }

    private func drag(_ event: NSEvent, _ selecting: FilePageSelecting) {
        guard let room = selecting.ground.page else { return }
        selecting.drag(to: room.convert(event.locationInWindow, from: nil))
    }

    private func select(_ from: Int, _ to: Int) {
        setSelectedRange(NSRange(location: min(from, to), length: abs(to - from)))
    }
}
#endif
