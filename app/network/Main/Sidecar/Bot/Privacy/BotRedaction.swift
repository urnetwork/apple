//
//  BotRedaction.swift
//  URnetwork
//
//  A run's texts that can be selected and, while the run's own privacy is
//  there, redacted from the selection's menu beside Copy (DESIGN-UI T39). Only
//  the system's text views give the selected range without the clipboard.
//

import SwiftUI

/// Takes the text that was selected. One object for the run's page, so the
/// rows that read it are not drawn again as the page changes.
final class BotRedaction {
    var select: (PrivateBytes) -> Void = { _ in }
}

private struct BotRedactionKey: EnvironmentKey {
    static let defaultValue: BotRedaction? = nil
}

private struct BotEraseKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    /// Nil while the run can't be redacted.
    var botRedaction: BotRedaction? {
        get { self[BotRedactionKey.self] }
        set { self[BotRedactionKey.self] = newValue }
    }

    /// Opens what the record holds of the message that a text is of, nil while
    /// there is nothing to erase. It stands in the text's menu beside Copy.
    var botErase: (() -> Void)? {
        get { self[BotEraseKey.self] }
        set { self[BotEraseKey.self] = newValue }
    }
}

extension BotRedaction {
    /// Redact, for the kit's own text views.
    var selectionAction: KitSelectionAction {
        KitSelectionAction(label: sidecarText("private_redact"), symbol: "eye.slash") { [weak self] range, text in
            if let secret = PrivateBytes.selected(range, of: text) {
                self?.select(secret)
            }
        }
    }
}

/// A finished text of the run.
struct BotRunText: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.botRedaction) private var redaction
    @Environment(\.botErase) private var erase

    let text: String
    var style = KitTextFace.body
    /// the person's own words. The app has the face in one weight, so this
    /// shows only where the system's stands in for it
    var isStrong = false
    let color: Color

    var body: some View {
        if let erase {
            BotRedactableText(text: text, style: style, color: color, redaction: redaction, erase: erase)
                .accessibilityAction(named: Text(verbatim: sidecarText("record_erase_menu")), erase)
        } else if let redaction {
            BotRedactableText(text: text, style: style, color: color, redaction: redaction, erase: nil)
        } else {
            Text(verbatim: text)
                .fontWeight(isStrong ? KitType.strong : nil)
                .font(font)
                .foregroundColor(color)
                .textSelection(.enabled)
        }
    }

    private var font: Font {
        switch style {
        case .body: return themeManager.currentTheme.kitBodyFont
        case .detail: return themeManager.currentTheme.kitDetailFont
        // nothing of a run is a code to compare
        case .code, .largeCode: return themeManager.currentTheme.kitCodeFont
        }
    }
}

#if os(iOS)
import UIKit

private struct BotRedactableText: UIViewRepresentable {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let text: String
    let style: KitTextFace
    let color: Color
    /// nil while the run can't be redacted
    let redaction: BotRedaction?
    let erase: (() -> Void)?

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        // no link of a text that someone else wrote is made active
        view.dataDetectorTypes = []
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.redaction = redaction
        context.coordinator.erase = erase
        let font = style.font(at: dynamicTypeSize)
        if view.text != text {
            view.text = text
        }
        if view.font != font {
            view.font = font
        }
        view.textColor = UIColor(color)
        // code reads left to right in every language
        view.semanticContentAttribute = style == .code ? .forceLeftToRight : .unspecified
        view.textAlignment = style == .code ? .left : .natural
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: UITextView, context: Context) -> CGSize? {
        let width = proposal.width.map { $0.isFinite ? max($0, 1) : CGFloat.greatestFiniteMagnitude }
            ?? .greatestFiniteMagnitude
        let size = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: min(size.width.rounded(.up), width), height: size.height.rounded(.up))
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UITextViewDelegate {
        var redaction: BotRedaction?
        var erase: (() -> Void)?

        func textView(
            _ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            guard 0 < range.length else { return nil }
            let redact = UIAction(title: sidecarText("private_redact"), image: UIImage(systemName: "eye.slash")) {
                [weak self, weak textView] _ in
                guard let self, let textView,
                      let secret = PrivateBytes.selected(textView.selectedRange, of: textView.text) else { return }
                textView.selectedRange = NSRange(location: 0, length: 0)
                self.redaction?.select(secret)
            }
            // the whole message, not what is selected of it: its page says so
            let erase = UIAction(
                title: sidecarText("record_erase_menu"), image: UIImage(systemName: "trash"), attributes: .destructive
            ) { [weak self] _ in self?.erase?() }
            return UIMenu(
                children: suggestedActions + (redaction == nil ? [] : [redact]) + (self.erase == nil ? [] : [erase])
            )
        }
    }
}

#elseif os(macOS)
import AppKit

private struct BotRedactableText: NSViewRepresentable {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let text: String
    let style: KitTextFace
    let color: Color
    /// nil while the run can't be redacted
    let redaction: BotRedaction?
    let erase: (() -> Void)?

    func makeNSView(context: Context) -> BotRedactableTextView {
        let view = BotRedactableTextView()
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        // no link of a text that someone else wrote is made active
        view.isAutomaticLinkDetectionEnabled = false
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateNSView(_ view: BotRedactableTextView, context: Context) {
        view.redaction = redaction
        view.erase = erase
        if view.string != text {
            view.string = text
        }
        let font = style.font(at: dynamicTypeSize)
        if view.font != font {
            view.font = font
        }
        view.textColor = NSColor(color)
        // code reads left to right in every language
        view.baseWritingDirection = style == .code ? .leftToRight : .natural
        view.alignment = style == .code ? .left : .natural
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: BotRedactableTextView, context: Context) -> CGSize? {
        let width = proposal.width.map { $0.isFinite ? max($0, 1) : CGFloat.greatestFiniteMagnitude }
            ?? .greatestFiniteMagnitude
        let size = (view.string as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: style.font(at: dynamicTypeSize)]
        ).size
        return CGSize(width: min(size.width.rounded(.up), width), height: size.height.rounded(.up))
    }
}

private final class BotRedactableTextView: NSTextView {
    var redaction: BotRedaction?
    var erase: (() -> Void)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        if redaction != nil, 0 < selectedRange().length {
            let redact = NSMenuItem(title: sidecarText("private_redact"), action: #selector(redactSelected), keyEquivalent: "")
            redact.target = self
            menu.insertItem(redact, at: min(1, menu.items.count))
        }
        if erase != nil {
            // the whole message, not what is selected of it: its page says so
            let item = NSMenuItem(title: sidecarText("record_erase_menu"), action: #selector(eraseMessage), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    @objc private func eraseMessage() { erase?() }

    @objc private func redactSelected() {
        guard let secret = PrivateBytes.selected(selectedRange(), of: string) else { return }
        setSelectedRange(NSRange(location: 0, length: 0))
        redaction?.select(secret)
    }
}
#endif
