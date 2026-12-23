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

extension EnvironmentValues {
    /// Nil while the run can't be redacted.
    var botRedaction: BotRedaction? {
        get { self[BotRedactionKey.self] }
        set { self[BotRedactionKey.self] = newValue }
    }
}

/// A finished text of the run.
struct BotRunText: View {
    enum Style {
        case body, detail, code
    }

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.botRedaction) private var redaction

    let text: String
    var style = Style.body
    /// the person's own words. The app has the face in one weight, so this
    /// shows only where the system's stands in for it
    var isStrong = false
    let color: Color

    var body: some View {
        if let redaction {
            BotRedactableText(text: text, style: style, color: color, redaction: redaction)
        } else {
            Text(verbatim: text)
                .fontWeight(isStrong ? .medium : nil)
                .font(font)
                .foregroundColor(color)
                .textSelection(.enabled)
        }
    }

    private var font: Font {
        switch style {
        case .body: return themeManager.currentTheme.kitBodyFont
        case .detail: return themeManager.currentTheme.kitDetailFont
        case .code: return themeManager.currentTheme.kitCodeFont
        }
    }
}

#if os(iOS)
import UIKit

/// The same faces and sizes as the theme's, which SwiftUI's Font doesn't give
/// back.
private extension BotRunText.Style {
    var systemFont: UIFont {
        func face(_ size: CGFloat) -> UIFont {
            let font = UIFont(name: "PPNeueMontreal-Regular", size: size) ?? .systemFont(ofSize: size)
            return UIFontMetrics(forTextStyle: .body).scaledFont(for: font)
        }
        switch self {
        case .body: return face(16)
        case .detail: return face(14)
        case .code:
            let size = UIFont.preferredFont(forTextStyle: .callout).pointSize
            return .monospacedSystemFont(ofSize: size, weight: .regular)
        }
    }
}

private struct BotRedactableText: UIViewRepresentable {
    // read so that another text size draws it again
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let text: String
    let style: BotRunText.Style
    let color: Color
    let redaction: BotRedaction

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
        let font = style.systemFont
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

    func makeCoordinator() -> Coordinator { Coordinator(redaction) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var redaction: BotRedaction

        init(_ redaction: BotRedaction) {
            self.redaction = redaction
        }

        func textView(
            _ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            guard 0 < range.length else { return nil }
            let redact = UIAction(title: sidecarText("private_redact"), image: UIImage(systemName: "eye.slash")) {
                [weak self, weak textView] _ in
                guard let self, let textView,
                      let secret = PrivateBytes.selected(textView.selectedRange, of: textView.text) else { return }
                textView.selectedRange = NSRange(location: 0, length: 0)
                self.redaction.select(secret)
            }
            return UIMenu(children: suggestedActions + [redact])
        }
    }
}

#elseif os(macOS)
import AppKit

private extension BotRunText.Style {
    var systemFont: NSFont {
        func face(_ size: CGFloat) -> NSFont {
            NSFont(name: "PPNeueMontreal-Regular", size: size) ?? .systemFont(ofSize: size)
        }
        switch self {
        case .body: return face(14)
        case .detail: return face(12)
        case .code:
            let size = NSFont.preferredFont(forTextStyle: .callout).pointSize
            return .monospacedSystemFont(ofSize: size, weight: .regular)
        }
    }
}

private struct BotRedactableText: NSViewRepresentable {
    let text: String
    let style: BotRunText.Style
    let color: Color
    let redaction: BotRedaction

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
        if view.string != text {
            view.string = text
        }
        let font = style.systemFont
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
            attributes: [.font: style.systemFont]
        ).size
        return CGSize(width: min(size.width.rounded(.up), width), height: size.height.rounded(.up))
    }
}

private final class BotRedactableTextView: NSTextView {
    var redaction: BotRedaction?

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        if 0 < selectedRange().length {
            let redact = NSMenuItem(title: sidecarText("private_redact"), action: #selector(redactSelected), keyEquivalent: "")
            redact.target = self
            menu.insertItem(redact, at: min(1, menu.items.count))
        }
        return menu
    }

    @objc private func redactSelected() {
        guard let secret = PrivateBytes.selected(selectedRange(), of: string) else { return }
        setSelectedRange(NSRange(location: 0, length: 0))
        redaction?.select(secret)
    }
}
#endif
