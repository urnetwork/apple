//
//  FileEditorField.swift
//  URnetwork
//
//  A file's text as the person changes it, with its line numbers: a line that
//  wraps has its number beside its first part alone. The keyboard corrects
//  nothing (DESIGN-UI T44).
//

import SwiftUI

/// Where Find stands: the text that is looked for, from `start` on.
struct FileEditorMatch: Equatable {
    let start: Int
    let length: Int
    let count: Int

    init?(_ screen: FileEditorScreen) {
        guard !screen.find.isEmpty, 0 < screen.matchCount else { return nil }
        start = screen.cursor
        length = (screen.find as NSString).length
        count = screen.matchCount
    }
}

struct FileEditorField: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let text: FileEditorScreen.Text
    let isEditable: Bool
    let match: FileEditorMatch?
    let label: String
    let typing: FileEditorTyping

    var body: some View {
        FileEditorTextField(
            text: text, isEditable: isEditable, match: match, label: label, typing: typing,
            font: KitTextFace.code.font(at: dynamicTypeSize)
        )
        // a file reads left to right in every language
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// TextKit's first form, which has the lines' places and lays out only what is
/// near what shows.
private final class FileEditorLayout {
    let storage = NSTextStorage()
    let manager = NSLayoutManager()
    let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))

    init() {
        manager.allowsNonContiguousLayout = true
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
    }

    /// Calls `draw` for each line that starts within `rect` of the container.
    func eachLine(in rect: CGRect, of lines: FileEditorLines, _ draw: (_ number: Int, _ line: CGRect) -> Void) {
        let glyphs = manager.glyphRange(forBoundingRect: rect, in: container)
        // the layout manager calls its block before it returns, which its
        // header doesn't say
        withoutActuallyEscaping(draw) { draw in
            manager.enumerateLineFragments(forGlyphRange: glyphs) { line, _, _, range, _ in
                let start = self.manager.characterIndexForGlyph(at: range.location)
                if let number = lines.number(at: start) {
                    draw(number, line)
                }
            }
        }
        // the empty last line has no glyph
        let extra = manager.extraLineFragmentRect
        if extra.height != 0, extra.intersects(rect), let number = lines.number(at: storage.length) {
            draw(number, extra)
        }
    }

    static func gutter(_ lines: FileEditorLines, digit: CGFloat) -> CGFloat {
        let digits = max(String(lines.starts.count).count, 2)
        return (CGFloat(digits) * digit).rounded(.up) + KitSpace.m
    }
}

/// Hears each change of the field's text. Both platforms' text says the range
/// alone.
private final class FileEditorHearing: NSObject, NSTextStorageDelegate {
    /// the sdk's own text is being put in
    var isTaking = false
    var changed: (_ start: Int, _ had: Int, _ new: NSString) -> Void = { _, _, _ in }

    func textStorage(
        _ textStorage: NSTextStorage, didProcessEditing editedMask: FileEditorEditActions, range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        guard !isTaking, editedMask.contains(.editedCharacters) else { return }
        changed(
            editedRange.location, editedRange.length - delta,
            (textStorage.string as NSString).substring(with: editedRange) as NSString
        )
    }
}

#if os(iOS)
import UIKit

private typealias FileEditorEditActions = NSTextStorage.EditActions

private struct FileEditorTextField: UIViewRepresentable {
    let text: FileEditorScreen.Text
    let isEditable: Bool
    let match: FileEditorMatch?
    let label: String
    let typing: FileEditorTyping
    let font: UIFont

    func makeUIView(context: Context) -> FileEditorTextView {
        let view = FileEditorTextView(typing: typing)
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: FileEditorTextView, context: Context) {
        context.coordinator.typing = typing
        view.accessibilityLabel = label
        view.show(text, font: font)
        if view.isEditable != isEditable {
            view.isEditable = isEditable
        }
        view.mark(match)
    }

    func makeCoordinator() -> Coordinator { Coordinator(typing) }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var typing: FileEditorTyping

        init(_ typing: FileEditorTyping) {
            self.typing = typing
        }

        func textViewDidChange(_ textView: UITextView) {
            // a word the keyboard still composes is no change yet
            if textView.markedTextRange == nil {
                typing.flush()
            }
            (textView as? FileEditorTextView)?.settle()
        }
    }
}

private final class FileEditorTextView: UITextView {
    private let kit: FileEditorLayout
    private let hearing = FileEditorHearing()
    private let typing: FileEditorTyping
    private let numbers = FileEditorNumbers()
    private var marked: FileEditorMatch?
    private var markedRange: NSRange?

    init(typing: FileEditorTyping) {
        let kit = FileEditorLayout()
        self.kit = kit
        self.typing = typing
        super.init(frame: .zero, textContainer: kit.container)
        kit.storage.delegate = hearing
        hearing.changed = { typing.changed(at: $0, had: $1, with: $2) }
        typing.held = { [weak self] in
            guard let self else { return ("", 0) }
            return (self.kit.storage.string as NSString, NSMaxRange(self.selectedRange))
        }
        backgroundColor = .clear
        textColor = UIColor(ThemePalette.typedTextColor)
        alwaysBounceVertical = true
        keyboardDismissMode = .interactive
        autocorrectionType = .no
        autocapitalizationType = .none
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        dataDetectorTypes = []
        allowsEditingTextAttributes = false
        semanticContentAttribute = .forceLeftToRight
        textAlignment = .left
        numbers.isUserInteractionEnabled = false
        numbers.isAccessibilityElement = false
        numbers.backgroundColor = .clear
        numbers.contentMode = .redraw
        numbers.onDraw = { [weak self] in self?.drawNumbers(in: $0) }
        addSubview(numbers)
    }

    required init?(coder: NSCoder) { nil }

    /// Undo is the sdk's, which also knows what a merge changed.
    override var undoManager: UndoManager? { nil }

    func show(_ text: FileEditorScreen.Text, font: UIFont) {
        if typing.take(revision: text.revision, text: text.text) {
            hearing.isTaking = true
            self.text = text.text
            textColor = UIColor(ThemePalette.typedTextColor)
            hearing.isTaking = false
            markedRange = nil
            marked = nil
            select(NSRange(location: min(text.cursor, kit.storage.length), length: 0))
        }
        if self.font != font {
            self.font = font
        }
        settle()
    }

    /// Shows a match in the text and goes to it, unless the keyboard is in the
    /// middle of a word.
    func mark(_ match: FileEditorMatch?) {
        guard match != marked, markedTextRange == nil else { return }
        marked = match
        if let markedRange, NSMaxRange(markedRange) <= kit.storage.length {
            kit.storage.removeAttribute(.backgroundColor, range: markedRange)
        }
        markedRange = nil
        guard let match, match.start + match.length <= kit.storage.length else { return }
        let range = NSRange(location: match.start, length: match.length)
        kit.storage.addAttribute(.backgroundColor, value: UIColor(KitTone.caution.tint), range: range)
        markedRange = range
        select(range)
        // what is typed there is no match
        typingAttributes[.backgroundColor] = nil
    }

    private func select(_ range: NSRange) {
        selectedRange = range
        layoutIfNeeded()
        scrollRangeToVisible(range)
    }

    /// The numbers' room, which grows with their digits.
    func settle() {
        guard let font else { return }
        let gutter = FileEditorLayout.gutter(typing.lines, digit: ("0" as NSString).size(withAttributes: [.font: font]).width)
        if textContainerInset.left != gutter {
            textContainerInset = UIEdgeInsets(top: KitSpace.s, left: gutter, bottom: KitSpace.l, right: 0)
        }
        numbers.setNeedsDisplay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // stays where the text scrolls under it
        numbers.frame = CGRect(x: 0, y: contentOffset.y, width: textContainerInset.left, height: bounds.height)
        numbers.setNeedsDisplay()
    }

    private func drawNumbers(in rect: CGRect) {
        guard let font else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: UIColor(ThemePalette.textFaintColor),
        ]
        let top = contentOffset.y - textContainerInset.top
        let shown = CGRect(x: 0, y: top, width: bounds.width, height: bounds.height)
        kit.eachLine(in: shown, of: typing.lines) { number, line in
            let words = String(number) as NSString
            let width = words.size(withAttributes: attributes).width
            words.draw(
                at: CGPoint(x: textContainerInset.left - KitSpace.s - width, y: line.minY - top), withAttributes: attributes
            )
        }
    }
}

private final class FileEditorNumbers: UIView {
    var onDraw: (CGRect) -> Void = { _ in }

    override func draw(_ rect: CGRect) {
        onDraw(rect)
    }
}

#elseif os(macOS)
import AppKit

private typealias FileEditorEditActions = NSTextStorageEditActions

private struct FileEditorTextField: NSViewRepresentable {
    let text: FileEditorScreen.Text
    let isEditable: Bool
    let match: FileEditorMatch?
    let label: String
    let typing: FileEditorTyping
    let font: NSFont

    func makeNSView(context: Context) -> NSScrollView {
        let view = FileEditorTextView(typing: typing)
        view.delegate = context.coordinator
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.typing = typing
        guard let view = scroll.documentView as? FileEditorTextView else { return }
        view.setAccessibilityLabel(label)
        view.show(text, font: font)
        if view.isEditable != isEditable {
            view.isEditable = isEditable
        }
        view.mark(match)
    }

    func makeCoordinator() -> Coordinator { Coordinator(typing) }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var typing: FileEditorTyping

        init(_ typing: FileEditorTyping) {
            self.typing = typing
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? FileEditorTextView else { return }
            // a word the keyboard still composes is no change yet
            if !view.hasMarkedText() {
                typing.flush()
            }
            view.settle()
        }
    }
}

private final class FileEditorTextView: NSTextView {
    private let kit: FileEditorLayout
    private let hearing = FileEditorHearing()
    private let typing: FileEditorTyping
    private var gutter: CGFloat = 0
    private var marked: FileEditorMatch?
    private var markedRange: NSRange?

    init(typing: FileEditorTyping) {
        let kit = FileEditorLayout()
        self.kit = kit
        self.typing = typing
        super.init(frame: .zero, textContainer: kit.container)
        kit.storage.delegate = hearing
        hearing.changed = { typing.changed(at: $0, had: $1, with: $2) }
        typing.held = { [weak self] in
            guard let self else { return ("", 0) }
            return (self.kit.storage.string as NSString, NSMaxRange(self.selectedRange()))
        }
        drawsBackground = false
        isRichText = false
        importsGraphics = false
        // Undo is the sdk's, which also knows what a merge changed
        allowsUndo = false
        usesFindBar = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isAutomaticTextCompletionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        smartInsertDeleteEnabled = false
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textColor = NSColor(ThemePalette.typedTextColor)
        insertionPointColor = NSColor(ThemePalette.typedTextColor)
        baseWritingDirection = .leftToRight
        alignment = .left
    }

    required init?(coder: NSCoder) { nil }

    func show(_ text: FileEditorScreen.Text, font: NSFont) {
        if typing.take(revision: text.revision, text: text.text) {
            hearing.isTaking = true
            string = text.text
            textColor = NSColor(ThemePalette.typedTextColor)
            hearing.isTaking = false
            markedRange = nil
            marked = nil
            select(NSRange(location: min(text.cursor, kit.storage.length), length: 0))
        }
        if self.font != font {
            self.font = font
        }
        settle()
    }

    /// Shows a match in the text and goes to it, unless the keyboard is in the
    /// middle of a word.
    func mark(_ match: FileEditorMatch?) {
        guard match != marked, !hasMarkedText() else { return }
        marked = match
        if let markedRange, NSMaxRange(markedRange) <= kit.storage.length {
            kit.manager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: markedRange)
        }
        markedRange = nil
        guard let match, match.start + match.length <= kit.storage.length else { return }
        let range = NSRange(location: match.start, length: match.length)
        kit.manager.addTemporaryAttribute(
            .backgroundColor, value: NSColor(KitTone.caution.tint), forCharacterRange: range
        )
        markedRange = range
        select(range)
    }

    private func select(_ range: NSRange) {
        setSelectedRange(range)
        scrollRangeToVisible(range)
    }

    /// The numbers' room, which grows with their digits. The text's width is
    /// the view's without twice the inset, so the inset is half of the room.
    func settle() {
        guard let font else { return }
        let next = FileEditorLayout.gutter(typing.lines, digit: ("0" as NSString).size(withAttributes: [.font: font]).width)
        if next != gutter {
            gutter = next
            textContainerInset = NSSize(width: next / 2, height: KitSpace.s)
            invalidateTextContainerOrigin()
        }
        needsDisplay = true
    }

    override var textContainerOrigin: NSPoint { NSPoint(x: gutter, y: textContainerInset.height) }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let font else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor(ThemePalette.textFaintColor),
        ]
        let origin = textContainerOrigin
        let shown = rect.offsetBy(dx: 0, dy: -origin.y)
        kit.eachLine(in: CGRect(x: 0, y: shown.minY, width: bounds.width, height: shown.height), of: typing.lines) {
            number, line in
            let words = String(number) as NSString
            let width = words.size(withAttributes: attributes).width
            words.draw(at: NSPoint(x: gutter - KitSpace.s - width, y: line.minY + origin.y), withAttributes: attributes)
        }
    }
}
#endif
