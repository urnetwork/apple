//
//  FilePageKeys.swift
//  URnetwork
//
//  Has the keys while something is selected over the rows of a page, in the place
//  of a row's field: a word that the keyboard composes is typed here first, and
//  goes over the selection once it is whole.
//

import SwiftUI

struct FilePageKeys {
    let selecting: FilePageSelecting
    let takes: Bool
    let isEditable: Bool
}

#if os(iOS)
import UIKit

extension FilePageKeys: UIViewRepresentable {
    func makeUIView(context: Context) -> FilePageKeysView { FilePageKeysView() }

    func updateUIView(_ view: FilePageKeysView, context: Context) {
        selecting.isEditable = isEditable
        view.selecting = selecting
        view.take(takes)
    }
}

final class FilePageKeysView: UITextView, UITextViewDelegate {
    weak var selecting: FilePageSelecting?
    private var hasKeys = false
    /// in the place of the keyboard, where only a real one is listened to
    private let noKeyboard = UIView()

    init() {
        super.init(frame: .zero, textContainer: nil)
        delegate = self
        backgroundColor = .clear
        textColor = .clear
        tintColor = .clear
        isScrollEnabled = false
        autocorrectionType = .no
        autocapitalizationType = .none
        spellCheckingType = .no
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
    }

    required init?(coder: NSCoder) { nil }

    override var undoManager: UndoManager? { nil }

    func take(_ takes: Bool) {
        guard hasKeys != takes else { return }
        hasKeys = takes
        DispatchQueue.main.async { [weak self] in
            guard let self, self.hasKeys == takes, let selecting = self.selecting else { return }
            if takes {
                self.inputView = selecting.hasKeyboard && selecting.isEditable ? nil : self.noKeyboard
                self.becomeFirstResponder()
            } else if self.isFirstResponder {
                self.resignFirstResponder()
            }
        }
    }

    func textViewDidChange(_ textView: UITextView) {
        guard markedTextRange == nil, let typed = text, !typed.isEmpty else { return }
        text = ""
        selecting?.press(.text(FileRowReturn.clean(typed)))
    }

    override func deleteBackward() {
        if text.isEmpty {
            selecting?.press(.back)
        } else {
            super.deleteBackward()
        }
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        guard let selecting else { return false }
        let hasAny = selecting.range?.isEmpty == false
        switch action {
        case #selector(copy(_:)): return hasAny
        case #selector(cut(_:)), #selector(delete(_:)): return hasAny && selecting.isEditable
        case #selector(paste(_:)): return selecting.isEditable && UIPasteboard.general.hasStrings
        case #selector(selectAll(_:)), #selector(pressed(_:)): return true
        default: return false
        }
    }

    override func copy(_ sender: Any?) { selecting?.copy() }
    override func cut(_ sender: Any?) { selecting?.cut() }
    override func paste(_ sender: Any?) { selecting?.paste() }
    override func delete(_ sender: Any?) { selecting?.replace("") }
    override func selectAll(_ sender: Any?) { selecting?.chooseAll() }

    // MARK: a real keyboard

    private static let arrows: [String: FilePageArrow] = [
        UIKeyCommand.inputLeftArrow: .left, UIKeyCommand.inputRightArrow: .right,
        UIKeyCommand.inputUpArrow: .up, UIKeyCommand.inputDownArrow: .down,
        UIKeyCommand.inputHome: .lineStart, UIKeyCommand.inputEnd: .lineEnd,
    ]

    private static let commands: [UIKeyCommand] = {
        var keys: [(String, UIKeyModifierFlags)] = [
            (UIKeyCommand.inputEscape, []), (UIKeyCommand.inputDelete, []), ("\t", []), ("\t", .shift), ("\r", .shift),
        ]
        for arrow in arrows.keys {
            let flags: [UIKeyModifierFlags] = [[], .shift, [.shift, .alternate]]
            keys += flags.map { (arrow, $0) }
        }
        return keys.map { input, flags in
            let command = UIKeyCommand(input: input, modifierFlags: flags, action: #selector(pressed(_:)))
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }()

    override var keyCommands: [UIKeyCommand]? { Self.commands }

    @objc private func pressed(_ command: UIKeyCommand) {
        guard let selecting, let input = command.input else { return }
        if let arrow = Self.arrows[input] {
            selecting.arrow(
                arrow, isSelecting: command.modifierFlags.contains(.shift),
                byWord: command.modifierFlags.contains(.alternate)
            )
        } else if input == UIKeyCommand.inputEscape {
            selecting.escape()
        } else if input == UIKeyCommand.inputDelete {
            selecting.replace("")
        } else if input == "\r" {
            selecting.press(.text(FileRowReturn.line))
        }
        // Tab does nothing to a selection
    }
}

#elseif os(macOS)
import AppKit

extension FilePageKeys: NSViewRepresentable {
    func makeNSView(context: Context) -> FilePageKeysView { FilePageKeysView() }

    func updateNSView(_ view: FilePageKeysView, context: Context) {
        selecting.isEditable = isEditable
        view.selecting = selecting
        view.take(takes)
    }
}

final class FilePageKeysView: NSTextView, NSTextViewDelegate {
    weak var selecting: FilePageSelecting?
    private var hasKeys = false
    // a text view holds only the container
    private let words: NSTextStorage

    init() {
        let words = NSTextStorage()
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: 100, height: 100))
        manager.addTextContainer(container)
        words.addLayoutManager(manager)
        self.words = words
        super.init(frame: .zero, textContainer: container)
        delegate = self
        drawsBackground = false
        textColor = .clear
        insertionPointColor = .clear
        allowsUndo = false
        focusRingType = .none
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
    }

    required init?(coder: NSCoder) { nil }

    func take(_ takes: Bool) {
        guard hasKeys != takes else { return }
        hasKeys = takes
        DispatchQueue.main.async { [weak self] in
            guard let self, self.hasKeys == takes, let window = self.window else { return }
            if takes {
                window.makeFirstResponder(self)
            } else if window.firstResponder === self {
                window.makeFirstResponder(nil)
            }
        }
    }

    func textDidChange(_ notification: Notification) {
        guard !hasMarkedText(), !string.isEmpty else { return }
        let typed = string
        string = ""
        selecting?.press(.text(FileRowReturn.clean(typed)))
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        guard let selecting else { return false }
        let hasAny = selecting.range?.isEmpty == false
        switch item.action {
        case #selector(copy(_:)): return hasAny
        case #selector(cut(_:)), #selector(delete(_:)): return hasAny && selecting.isEditable
        case #selector(paste(_:)), #selector(pasteAsPlainText(_:)): return selecting.isEditable
        case #selector(selectAll(_:)): return true
        default: return false
        }
    }

    override func copy(_ sender: Any?) { selecting?.copy() }
    override func cut(_ sender: Any?) { selecting?.cut() }
    override func paste(_ sender: Any?) { selecting?.paste() }
    override func pasteAsPlainText(_ sender: Any?) { selecting?.paste() }
    override func delete(_ sender: Any?) { selecting?.replace("") }
    override func selectAll(_ sender: Any?) { selecting?.chooseAll() }

    func textView(_ textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard let selecting else { return false }
        if let (arrow, isSelecting, byWord) = FileRowArrows.of(command) {
            selecting.arrow(arrow, isSelecting: isSelecting, byWord: byWord)
            return true
        }
        switch command {
        case #selector(NSResponder.deleteBackward(_:)): selecting.press(.back)
        case #selector(NSResponder.deleteForward(_:)), #selector(NSResponder.deleteWordBackward(_:)),
             #selector(NSResponder.deleteWordForward(_:)):
            selecting.replace("")
        case #selector(NSResponder.insertNewline(_:)):
            let isBreak = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
            selecting.press(.text(isBreak ? FileRowReturn.line : "\n"))
        case #selector(NSResponder.cancelOperation(_:)): selecting.escape()
        // Tab does nothing to a selection, and doesn't leave the page
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): break
        default: return false
        }
        return true
    }
}

/// The arrows of a Mac's keyboard, by what they are bound to.
enum FileRowArrows {
    static func of(_ command: Selector) -> (arrow: FilePageArrow, isSelecting: Bool, byWord: Bool)? {
        switch command {
        case #selector(NSResponder.moveLeft(_:)): return (.left, false, false)
        case #selector(NSResponder.moveRight(_:)): return (.right, false, false)
        case #selector(NSResponder.moveUp(_:)): return (.up, false, false)
        case #selector(NSResponder.moveDown(_:)): return (.down, false, false)
        case #selector(NSResponder.moveWordLeft(_:)): return (.left, false, true)
        case #selector(NSResponder.moveWordRight(_:)): return (.right, false, true)
        case #selector(NSResponder.moveLeftAndModifySelection(_:)): return (.left, true, false)
        case #selector(NSResponder.moveRightAndModifySelection(_:)): return (.right, true, false)
        case #selector(NSResponder.moveUpAndModifySelection(_:)): return (.up, true, false)
        case #selector(NSResponder.moveDownAndModifySelection(_:)): return (.down, true, false)
        case #selector(NSResponder.moveWordLeftAndModifySelection(_:)): return (.left, true, true)
        case #selector(NSResponder.moveWordRightAndModifySelection(_:)): return (.right, true, true)
        case #selector(NSResponder.moveToLeftEndOfLineAndModifySelection(_:)): return (.lineStart, true, false)
        case #selector(NSResponder.moveToRightEndOfLineAndModifySelection(_:)): return (.lineEnd, true, false)
        default: return nil
        }
    }
}
#endif
