//
//  FileCellField.swift
//  URnetwork
//
//  What stands in a cell of a table, exactly as it is typed: no curly quotes and
//  no words of the keyboard's own, which a formula would not survive. Return and
//  Tab go on to the next cell, and a line break within a cell is kept.
//

import SwiftUI
import URnetworkSdk

struct FileCellActs {
    let change: (String) -> Void
    /// what was typed stands, and the person goes on: an SdkFileMove*
    let put: (_ moveId: String) -> Void
    /// Escape: the cell keeps what it had
    let drop: () -> Void
    /// the field was left in another way
    let leave: () -> Void
}

struct FileCellField: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let text: String
    let label: String
    let isEditable: Bool
    /// takes the keyboard once for each number above 0
    let focus: Int
    let acts: FileCellActs

    var body: some View {
        FileCellInput(
            text: text, label: label, isEditable: isEditable, focus: focus, acts: acts,
            font: KitTextFace.code.font(at: dynamicTypeSize)
        )
    }
}

#if os(iOS)
import UIKit

private struct FileCellInput: UIViewRepresentable {
    let text: String
    let label: String
    let isEditable: Bool
    let focus: Int
    let acts: FileCellActs
    let font: UIFont

    func makeUIView(context: Context) -> FileCellTextView { FileCellTextView() }

    func updateUIView(_ view: FileCellTextView, context: Context) {
        view.acts = acts
        view.font = font
        view.isEditable = isEditable
        view.accessibilityLabel = label
        view.show(text, focus: focus)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: FileCellTextView, context: Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 160
        let fits = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        // a long text scrolls within three lines
        return CGSize(width: width, height: min(fits, font.lineHeight * 3 + 2 * KitSpace.xs))
    }
}

private final class FileCellTextView: UITextView, UITextViewDelegate {
    var acts: FileCellActs?
    private var focusCount = 0

    init() {
        super.init(frame: .zero, textContainer: nil)
        delegate = self
        backgroundColor = .clear
        textColor = UIColor(ThemePalette.typedTextColor)
        textContainerInset = UIEdgeInsets(top: KitSpace.xs, left: 0, bottom: KitSpace.xs, right: 0)
        textContainer.lineFragmentPadding = 0
        autocorrectionType = .no
        autocapitalizationType = .none
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        returnKeyType = .next
    }

    required init?(coder: NSCoder) { nil }

    func show(_ text: String, focus: Int) {
        if markedTextRange == nil, self.text != text { self.text = text }
        if focusCount < focus {
            focusCount = focus
            DispatchQueue.main.async { [weak self] in self?.becomeFirstResponder() }
        }
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        switch text {
        case "\n":
            put(SdkFileMoveBelow)
            return false
        case "\t":
            put(SdkFileMoveNext)
            return false
        default:
            return true
        }
    }

    func textViewDidChange(_ textView: UITextView) { acts?.change(textView.text) }
    func textViewDidEndEditing(_ textView: UITextView) { acts?.leave() }

    override var keyCommands: [UIKeyCommand]? {
        let commands = [
            UIKeyCommand(input: "\r", modifierFlags: .alternate, action: #selector(breakLine)),
            UIKeyCommand(input: "\t", modifierFlags: .shift, action: #selector(goBack)),
            UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(drop)),
        ]
        commands.forEach { $0.wantsPriorityOverSystemBehavior = true }
        return commands
    }

    /// Past the delegate, which takes a Return for the next cell.
    @objc private func breakLine() {
        guard let range = selectedTextRange else { return }
        replace(range, withText: "\n")
        acts?.change(text)
    }

    /// What is typed next is the next cell's, before that one is there.
    private func put(_ moveId: String) {
        acts?.put(moveId)
        text = ""
    }

    @objc private func goBack() { put(SdkFileMoveBack) }
    @objc private func drop() {
        acts?.drop()
        resignFirstResponder()
    }
}

#elseif os(macOS)
import AppKit

private struct FileCellInput: NSViewRepresentable {
    let text: String
    let label: String
    let isEditable: Bool
    let focus: Int
    let acts: FileCellActs
    let font: NSFont

    func makeNSView(context: Context) -> FileCellTextView { FileCellTextView() }

    func updateNSView(_ view: FileCellTextView, context: Context) {
        view.acts = acts
        view.font = font
        view.isEditable = isEditable
        view.setAccessibilityLabel(label)
        view.show(text, focus: focus)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: FileCellTextView, context: Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 160
        let words = view.string.isEmpty ? " " : view.string
        let box = (words as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font]
        )
        return CGSize(width: width, height: box.height.rounded(.up) + 2 * KitSpace.xs)
    }
}

private final class FileCellTextView: NSTextView, NSTextViewDelegate {
    var acts: FileCellActs?
    private var focusCount = 0

    init() {
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        self.storage = storage
        super.init(frame: .zero, textContainer: container)
        delegate = self
        drawsBackground = false
        isRichText = false
        importsGraphics = false
        usesFindBar = false
        allowsUndo = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        smartInsertDeleteEnabled = false
        isVerticallyResizable = false
        isHorizontallyResizable = false
        textContainerInset = NSSize(width: 0, height: KitSpace.xs)
        textColor = NSColor(ThemePalette.typedTextColor)
        insertionPointColor = NSColor(ThemePalette.typedTextColor)
    }

    /// The view holds only its container, and the text would go without this.
    private let storage: NSTextStorage

    required init?(coder: NSCoder) { nil }

    func show(_ text: String, focus: Int) {
        if !hasMarkedText(), string != text { string = text }
        if focusCount < focus {
            focusCount = focus
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, window.makeFirstResponder(self) else { return }
                self.setSelectedRange(NSRange(location: (self.string as NSString).length, length: 0))
            }
        }
    }

    /// What is typed next is the next cell's, before that one is there.
    private func put(_ moveId: String) {
        acts?.put(moveId)
        string = ""
    }

    func textDidChange(_ notification: Notification) { acts?.change(string) }
    func textDidEndEditing(_ notification: Notification) { acts?.leave() }

    func textView(_ textView: NSTextView, doCommandBy command: Selector) -> Bool {
        let flags = NSApp.currentEvent?.modifierFlags ?? []
        switch command {
        case #selector(NSResponder.insertNewline(_:)) where flags.contains(.shift):
            put(SdkFileMoveUp)
        case #selector(NSResponder.insertNewline(_:)):
            put(SdkFileMoveBelow)
        case #selector(NSResponder.insertTab(_:)):
            put(SdkFileMoveNext)
        case #selector(NSResponder.insertBacktab(_:)):
            put(SdkFileMoveBack)
        case #selector(NSResponder.cancelOperation(_:)):
            acts?.drop()
        default:
            // Option and Return break the line, as the system has it
            return false
        }
        return true
    }
}
#endif
