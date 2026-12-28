//
//  KitCodeText.swift
//  URnetwork
//
//  The exact text a person decides on, copies or types: a command, a path, a
//  key, what an agent wants to send. SwiftUI's text can't be told where a line
//  ends, so the system's text views draw it, by KitCodeBreaks.
//

import CoreText
import SwiftUI

#if os(iOS)
import UIKit
typealias KitPlatformFont = UIFont
typealias KitPlatformColor = UIColor
#elseif os(macOS)
import AppKit
typealias KitPlatformFont = NSFont
typealias KitPlatformColor = NSColor
#endif

/// The theme's faces and sizes for the system's text views, which SwiftUI's
/// Font doesn't give back.
enum KitTextFace {
    case body, detail, code
    /// a code to compare with another screen
    case largeCode

    #if os(iOS)
    func font(at size: DynamicTypeSize) -> UIFont {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        func face(_ points: CGFloat) -> UIFont {
            let font = UIFont(name: "PPNeueMontreal-Regular", size: points) ?? .systemFont(ofSize: points)
            return UIFontMetrics(forTextStyle: .body).scaledFont(for: font, compatibleWith: traits)
        }
        switch self {
        case .body: return face(16)
        case .detail: return face(14)
        case .code:
            let points = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits).pointSize
            return .monospacedSystemFont(ofSize: points, weight: .regular)
        case .largeCode:
            let points = UIFont.preferredFont(forTextStyle: .title1, compatibleWith: traits).pointSize
            return .monospacedSystemFont(ofSize: points, weight: .medium)
        }
    }
    #elseif os(macOS)
    func font(at size: DynamicTypeSize) -> NSFont {
        func face(_ points: CGFloat) -> NSFont {
            NSFont(name: "PPNeueMontreal-Regular", size: points) ?? .systemFont(ofSize: points)
        }
        switch self {
        case .body: return face(14)
        case .detail: return face(12)
        case .code:
            return .monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .body).pointSize, weight: .regular)
        case .largeCode:
            return .monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .title1).pointSize, weight: .medium)
        }
    }
    #endif
}

/// One more thing that can be done with what is selected, beside Copy.
struct KitSelectionAction {
    let label: String
    let symbol: String
    /// takes what is selected, and the whole text
    let run: (NSRange, String) -> Void
}

/// A part of the text in a color of its own, such as a line that was added.
struct KitCodeTint: Equatable {
    let range: NSRange
    let color: Color
}

/// The text by itself, whole, selectable, and left to right in every language;
/// `isWords` is for what someone wrote, such as a mail, which keeps the
/// direction of its own lines. A line that goes on has a small arrow at its
/// end, and where a word goes on the next line begins with one. The arrows
/// stand in the caller's margin, KitSpace.m wide, and are no part of the text:
/// what is selected and copied is `text`. An output or a diff, which nobody
/// decides by, has no arrows. A tab goes on to the next stop of 4 columns.
struct KitCodeText: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let text: String
    var face = KitTextFace.code
    var isMuted = false
    var isWords = false
    var tints: [KitCodeTint] = []
    var hasArrows = true
    var selectionAction: KitSelectionAction?

    var body: some View {
        KitCodeView(
            text: text,
            font: face.font(at: dynamicTypeSize),
            color: isMuted ? themeManager.currentTheme.textMutedColor : themeManager.currentTheme.textColor,
            arrowColor: hasArrows ? themeManager.currentTheme.textMutedColor : .clear,
            isWords: isWords,
            tints: tints,
            action: selectionAction
        )
        // it draws in the margin too
        .padding(.horizontal, -KitSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// A command or a path in the place of a row's title, whole, with what it is
/// under it.
struct KitCodeRow: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    var supporting: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            KitCodeText(text: text)
            if let supporting {
                Text(verbatim: supporting)
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, KitSpace.edge)
        .padding(.vertical, KitSpace.s)
        .frame(minHeight: KitSpace.row)
        .accessibilityElement(children: .contain)
    }
}

// MARK: the layout

/// Gives each line that goes on just the width that KitCodeBreaks says, and
/// the text has no character more for it.
final class KitCodeContainer: NSTextContainer {
    /// where the line stands that begins at a character, nil for all there is
    var span: (Int) -> ClosedRange<CGFloat>? = { _ in nil }

    override var isSimpleRectangularTextContainer: Bool { false }

    override func lineFragmentRect(
        forProposedRect proposedRect: CGRect, at characterIndex: Int, writingDirection: NSWritingDirection,
        remaining remainingRect: UnsafeMutablePointer<CGRect>?
    ) -> CGRect {
        var line = super.lineFragmentRect(
            forProposedRect: proposedRect, at: characterIndex, writingDirection: writingDirection, remaining: remainingRect
        )
        if let span = span(characterIndex) {
            line.origin.x = span.lowerBound
            line.size.width = span.upperBound - span.lowerBound
            // nothing else stands beside it
            remainingRect?.pointee = .zero
        }
        return line
    }
}

final class KitCodeLayout: NSObject, NSLayoutManagerDelegate {
    /// An arrow: at the end of a line that goes on, or at the beginning of the
    /// next. Both have one form, in the left margin the other way round.
    struct Mark {
        let middle: CGFloat
        let isOnRight: Bool
    }

    let container = KitCodeContainer(size: .zero)
    let manager = NSLayoutManager()
    // nothing else keeps it
    private let storage = NSTextStorage()
    private var rule = KitCodeBreaks("", widths: [])
    private var isWords = false
    private var tints: [KitCodeTint] = []
    /// what it is laid out for, and what its view has
    private var room: CGFloat = -1
    private var viewRoom: CGFloat = -1
    private var sizes: [CGFloat: CGSize] = [:]
    private var font: KitPlatformFont?
    private var leading: CGFloat = 0
    private var color: Color?

    override init() {
        super.init()
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        container.span = { [weak self] in self?.span(from: $0) }
        manager.delegate = self
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
    }

    private func isRightToLeft(_ character: Int) -> Bool {
        isWords && rule.isRightToLeft(from: character)
    }

    private func span(from character: Int) -> ClosedRange<CGFloat>? {
        let width = rule.width(from: character, room: room)
        if isRightToLeft(character) {
            // it begins at the right edge of the room there is
            let right = room < Self.anyRoom ? room : container.size.width
            return right - CGFloat(width ?? rule.restWidth(from: character))...right
        }
        return width.map { 0...CGFloat($0) }
    }

    /// False where it was there already.
    func show(
        _ text: String, font: KitPlatformFont, color: Color, isWords: Bool, tints: [KitCodeTint] = []
    ) -> Bool {
        if storage.string == text, self.font == font, self.color == color, self.isWords == isWords,
           self.tints == tints { return false }
        self.font = font
        self.color = color
        self.isWords = isWords
        self.tints = tints
        // words are in the brand face, everything else is code
        leading = font.fontName.hasPrefix("PPNeueMontreal") ? KitSpace.leading : KitSpace.codeLeading
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: KitPlatformColor(color),
            .paragraphStyle: Self.paragraph(isRightToLeft: false, leading: leading),
        ]
        if storage.string == text {
            storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length))
        } else {
            storage.setAttributedString(NSAttributedString(string: text, attributes: attributes))
        }
        for tint in tints where NSMaxRange(tint.range) <= storage.length {
            storage.addAttribute(.foregroundColor, value: KitPlatformColor(tint.color), range: tint.range)
        }
        // the fonts that stand in for what this one lacks
        storage.ensureAttributesAreFixed(in: NSRange(location: 0, length: storage.length))
        let column = ("0" as NSString).size(withAttributes: [.font: font]).width
        rule = KitCodeBreaks(
            text, widths: Self.widths(of: storage), tab: Double(KitCodeBreaks.tabColumns) * Double(column),
            between: Self.scriptBreaks(text)
        )
        for line in rule.ownLines where isRightToLeft(line.lowerBound) {
            storage.addAttribute(
                .paragraphStyle, value: Self.paragraph(isRightToLeft: true, leading: leading),
                range: (text as NSString).paragraphRange(for: NSRange(location: line.lowerBound, length: 0))
            )
        }
        room = -1
        sizes = [:]
        return true
    }

    private static func paragraph(isRightToLeft: Bool, leading: CGFloat) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = leading
        // each line's width says where it ends
        paragraph.lineBreakMode = .byCharWrapping
        paragraph.alignment = isRightToLeft ? .right : .left
        paragraph.baseWritingDirection = isRightToLeft ? .rightToLeft : .leftToRight
        return paragraph
    }

    /// more than a screen has: no line is broken there
    private static let anyRoom: CGFloat = 1e5

    /// Lays it out for the room that its view has.
    func settle(_ room: CGFloat) {
        viewRoom = room
        fit(room)
    }

    /// How much it takes in lines of `room`, asked again and again while a page
    /// is laid out.
    func size(_ room: CGFloat) -> CGSize {
        if let size = sizes[room] { return size }
        fit(room)
        let used = manager.usedRect(for: container)
        // the room under the last line is between no two lines
        let height = max(0, used.height - (storage.length == 0 ? 0 : leading))
        let size = CGSize(width: used.width.rounded(.up), height: height.rounded(.up))
        sizes[room] = size
        if 0 <= viewRoom {
            // what is drawn, and touched, is still what its view has
            fit(viewRoom)
        }
        return size
    }

    private func fit(_ room: CGFloat) {
        if room != self.room {
            self.room = room
            let widest = CGFloat(rule.widest(room: room))
            container.size = CGSize(
                width: room < Self.anyRoom ? max(widest, room) : widest, height: .greatestFiniteMagnitude
            )
            manager.textContainerChangedGeometry(container)
        }
        manager.ensureLayout(for: container)
    }

    func marks() -> [Mark] {
        rule.breaks(room: room).flatMap { next -> [Mark] in
            let isTurned = isRightToLeft(next.at)
            let end = Mark(middle: middle(ofLineWith: next.at - 1), isOnRight: !isTurned)
            return next.isInWord
                ? [end, Mark(middle: middle(ofLineWith: next.at), isOnRight: isTurned)] : [end]
        }
    }

    private func middle(ofLineWith character: Int) -> CGFloat {
        manager.lineFragmentRect(forGlyphAt: manager.glyphIndexForCharacter(at: character), effectiveRange: nil).midY
    }

    // a tab is as wide as the rule says, so a line is as wide as it was measured

    func layoutManager(
        _ layoutManager: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction,
        forControlCharacterAt character: Int
    ) -> NSLayoutManager.ControlCharacterAction {
        // what is over the end of a page in a book is over the next line here:
        // there is no next page to go on in
        if action.contains(.containerBreak) {
            return .lineBreak
        }
        return action.contains(.horizontalTab) ? .whitespace : action
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager, boundingBoxForControlGlyphAt glyph: Int, for textContainer: NSTextContainer,
        proposedLineFragment line: CGRect, glyphPosition position: CGPoint, characterIndex character: Int
    ) -> CGRect {
        CGRect(x: position.x, y: position.y, width: CGFloat(rule.width(at: character)), height: line.height)
    }

    /// One for each unit of the text, all of a character's in its first.
    private static func widths(of text: NSAttributedString) -> [Double] {
        var widths = [Double](repeating: 0, count: text.length)
        let runs = CTLineGetGlyphRuns(CTLineCreateWithAttributedString(text as CFAttributedString)) as? [CTRun] ?? []
        for run in runs {
            let count = CTRunGetGlyphCount(run)
            var advances = [CGSize](repeating: .zero, count: count)
            var characters = [CFIndex](repeating: 0, count: count)
            CTRunGetAdvances(run, CFRange(), &advances)
            CTRunGetStringIndices(run, CFRange(), &characters)
            for (character, advance) in zip(characters, advances) where widths.indices.contains(character) {
                widths[character] += Double(advance.width)
            }
        }
        let string = text.string as NSString
        var at = 0
        while at < string.length {
            let character = string.rangeOfComposedCharacterSequence(at: at)
            let units = character.location..<NSMaxRange(character)
            let whole = widths[units].reduce(0, +)
            for unit in units {
                widths[unit] = 0
            }
            widths[character.location] = whole
            at = units.upperBound
        }
        return widths
    }

    /// Where a script without spaces between its words, such as Chinese or
    /// Thai, may wrap.
    private static func scriptBreaks(_ text: String) -> Set<Int> {
        // Thai is the first of them in Unicode
        let first = UInt16(0x0E00)
        let units = Array(text.utf16)
        guard units.contains(where: { first <= $0 }) else { return [] }
        let whole = CFRange(location: 0, length: units.count)
        let places = CFStringTokenizerCreate(nil, text as CFString, whole, kCFStringTokenizerUnitLineBreak, CFLocaleCopyCurrent())
        var breaks: Set<Int> = []
        while !CFStringTokenizerAdvanceToNextToken(places).isEmpty {
            let at = CFStringTokenizerGetCurrentTokenRange(places).location
            if 0 < at, at < units.count, first <= units[at - 1], first <= units[at] {
                breaks.insert(at)
            }
        }
        return breaks
    }
}

extension KitCodeLayout {
    /// The arrows, down and back at the end of a line, down and on where a word
    /// goes on, in the margins of a view as wide as `width`.
    func arrows(in width: CGFloat) -> CGPath {
        let side: CGFloat = 6
        let gap: CGFloat = 3
        let path = CGMutablePath()
        for mark in marks() {
            // the arrow points at the text from either side
            let edge = mark.isOnRight ? width - KitSpace.m + gap : KitSpace.m - gap
            let onward: CGFloat = mark.isOnRight ? 1 : -1
            let top = mark.middle - side / 2
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: edge + onward * x * side, y: top + y * side)
            }
            path.move(to: point(1, 0))
            path.addLine(to: point(1, 0.6))
            path.addLine(to: point(0, 0.6))
            path.move(to: point(0.35, 0.25))
            path.addLine(to: point(0, 0.6))
            path.addLine(to: point(0.35, 0.95))
        }
        return path
    }

    static let stroke: CGFloat = 1.25
}

// MARK: the views

#if os(iOS)
private struct KitCodeView: UIViewRepresentable {
    let text: String
    let font: UIFont
    let color: Color
    let arrowColor: Color
    let isWords: Bool
    let tints: [KitCodeTint]
    let action: KitSelectionAction?

    func makeUIView(context: Context) -> KitCodeTextView {
        let view = KitCodeTextView()
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: KitCodeTextView, context: Context) {
        context.coordinator.action = action
        view.show(text, font: font, color: color, arrowColor: arrowColor, isWords: isWords, tints: tints)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: KitCodeTextView, context: Context) -> CGSize? {
        view.size(in: proposal.width)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UITextViewDelegate {
        var action: KitSelectionAction?

        func textView(
            _ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            guard 0 < range.length, let action else { return nil }
            let run = UIAction(title: action.label, image: UIImage(systemName: action.symbol)) { [weak textView] _ in
                guard let textView else { return }
                let selected = textView.selectedRange
                textView.selectedRange = NSRange(location: 0, length: 0)
                action.run(selected, textView.text)
            }
            return UIMenu(children: suggestedActions + [run])
        }
    }
}

private final class KitCodeTextView: UITextView {
    private let code: KitCodeLayout
    private let arrows = CAShapeLayer()
    private var arrowColor = Color.clear

    init() {
        let code = KitCodeLayout()
        self.code = code
        super.init(frame: .zero, textContainer: code.container)
        isEditable = false
        isSelectable = true
        isScrollEnabled = false
        backgroundColor = .clear
        textContainerInset = UIEdgeInsets(top: 0, left: KitSpace.m, bottom: 0, right: KitSpace.m)
        semanticContentAttribute = .forceLeftToRight
        // no link of a text that someone else wrote is made active
        dataDetectorTypes = []
        arrows.fillColor = nil
        arrows.lineWidth = KitCodeLayout.stroke
        arrows.lineCap = .round
        arrows.lineJoin = .round
        layer.addSublayer(arrows)
    }

    required init?(coder: NSCoder) { nil }

    func show(
        _ text: String, font: UIFont, color: Color, arrowColor: Color, isWords: Bool, tints: [KitCodeTint]
    ) {
        let isNew = code.show(text, font: font, color: color, isWords: isWords, tints: tints)
        if isNew || arrowColor != self.arrowColor {
            self.arrowColor = arrowColor
            setNeedsLayout()
        }
    }

    func size(in width: CGFloat?) -> CGSize {
        guard let width, width.isFinite else {
            let size = code.size(.greatestFiniteMagnitude)
            return CGSize(width: size.width + 2 * KitSpace.m, height: size.height)
        }
        return CGSize(width: width, height: code.size(max(width - 2 * KitSpace.m, 0)).height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        code.settle(max(bounds.width - 2 * KitSpace.m, 0))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arrows.path = code.arrows(in: bounds.width)
        arrows.strokeColor = UIColor(arrowColor).resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        setNeedsLayout()
    }
}

#elseif os(macOS)
private struct KitCodeView: NSViewRepresentable {
    let text: String
    let font: NSFont
    let color: Color
    let arrowColor: Color
    let isWords: Bool
    let tints: [KitCodeTint]
    let action: KitSelectionAction?

    func makeNSView(context: Context) -> KitCodeTextView {
        let view = KitCodeTextView()
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateNSView(_ view: KitCodeTextView, context: Context) {
        view.action = action
        view.show(text, font: font, color: color, arrowColor: arrowColor, isWords: isWords, tints: tints)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: KitCodeTextView, context: Context) -> CGSize? {
        view.size(in: proposal.width)
    }
}

private final class KitCodeTextView: NSTextView {
    var action: KitSelectionAction?
    private let code: KitCodeLayout
    private var arrowColor = Color.clear

    init() {
        let code = KitCodeLayout()
        self.code = code
        super.init(frame: .zero, textContainer: code.container)
        isEditable = false
        isSelectable = true
        isRichText = false
        drawsBackground = false
        // no link of a text that someone else wrote is made active
        isAutomaticLinkDetectionEnabled = false
        isVerticallyResizable = false
        isHorizontallyResizable = false
    }

    required init?(coder: NSCoder) { nil }

    override var textContainerOrigin: NSPoint { NSPoint(x: KitSpace.m, y: 0) }

    func show(
        _ text: String, font: NSFont, color: Color, arrowColor: Color, isWords: Bool, tints: [KitCodeTint]
    ) {
        let isNew = code.show(text, font: font, color: color, isWords: isWords, tints: tints)
        if isNew || arrowColor != self.arrowColor {
            self.arrowColor = arrowColor
            code.settle(max(bounds.width - 2 * KitSpace.m, 0))
            needsDisplay = true
        }
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        code.settle(max(size.width - 2 * KitSpace.m, 0))
        needsDisplay = true
    }

    func size(in width: CGFloat?) -> CGSize {
        guard let width, width.isFinite else {
            let size = code.size(.greatestFiniteMagnitude)
            return CGSize(width: size.width + 2 * KitSpace.m, height: size.height)
        }
        return CGSize(width: width, height: code.size(max(width - 2 * KitSpace.m, 0)).height)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.addPath(code.arrows(in: bounds.width))
        context.setStrokeColor(NSColor(arrowColor).cgColor)
        context.setLineWidth(KitCodeLayout.stroke)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
        context.restoreGState()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        if let action, 0 < selectedRange().length {
            let run = NSMenuItem(title: action.label, action: #selector(runAction), keyEquivalent: "")
            run.target = self
            menu.insertItem(run, at: min(1, menu.items.count))
        }
        return menu
    }

    @objc private func runAction() {
        let selected = selectedRange()
        setSelectedRange(NSRange(location: 0, length: 0))
        action?.run(selected, string)
    }
}
#endif
