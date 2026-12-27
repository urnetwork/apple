//
//  FileRowInk.swift
//  URnetwork
//
//  A row's text with its marks, as the system's text views draw it. A link is
//  only drawn as one: it opens by the person's tap alone, through the sheet that
//  shows the whole address.
//

import SwiftUI
import URnetworkSdk

#if os(iOS)
typealias FilePlatformFont = UIFont
typealias FilePlatformImage = UIImage
#elseif os(macOS)
typealias FilePlatformFont = NSFont
typealias FilePlatformImage = NSImage
#endif

/// Everything that a row's or a cell's text is drawn from.
struct FileRowInk: Equatable {
    var text: String
    /// the row's: a newer one is given back even where its letters are the same
    /// as before, since the person's act did nothing
    var revision: Int64 = 0
    var marks: [FileMark] = []
    /// how much larger than a page's text
    var scale: CGFloat = 1
    var isBold = false
    var isCode = false
    var isQuiet = false
    var isStruck = false
    /// "", center or right
    var alignId = ""
    /// 1 to 6 of a heading, 0 for none
    var level = 0
    /// where Find stands
    var match: NSRange?
    /// what is selected of it by a selection that goes over rows
    var selected: NSRange?
    /// the pictures that are there, by their keys
    var pictureKeys: [String] = []

    /// A heading's size over the text's: 28, 24, 20, 18, 16 and 16 over 16.
    static func scale(level: Int) -> CGFloat {
        switch level {
        case 1: return 1.75
        case 2: return 1.5
        case 3: return 1.25
        case 4: return 1.125
        default: return 1
        }
    }

    /// The marks within the text, whatever was given.
    func clean(_ range: NSRange, length: Int) -> NSRange? {
        guard 0 <= range.location, 0 < range.length, NSMaxRange(range) <= length else { return nil }
        return range
    }

    func link(at index: Int) -> String? {
        marks.first {
            $0.kindId == SdkFileMarkLink && !$0.target.isEmpty && NSLocationInRange(index, $0.range)
        }?.target
    }
}

/// A picture within a line, at most as wide as the line.
final class FileRowAttachment: NSTextAttachment {
    override func attachmentBounds(
        for textContainer: NSTextContainer?, proposedLineFragment lineFrag: CGRect, glyphPosition position: CGPoint,
        characterIndex charIndex: Int
    ) -> CGRect {
        guard let size = image?.size, 0 < size.width, 0 < size.height else { return .zero }
        let width = min(size.width, max(lineFrag.width, 1))
        return CGRect(x: 0, y: 0, width: width, height: size.height * width / size.width)
    }
}

extension FileRowInk {
    /// The attributes of the whole text, before its marks.
    private func base(_ size: DynamicTypeSize) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        switch alignId {
        case "center": paragraph.alignment = .center
        case "right": paragraph.alignment = .right
        default: paragraph.alignment = .natural
        }
        if isCode {
            // it is never wrapped: its row scrolls sideways
            paragraph.lineBreakMode = .byClipping
            paragraph.baseWritingDirection = .leftToRight
        }
        var attributes: [NSAttributedString.Key: Any] = [
            .font: Self.font(isCode: isCode, isBold: isBold || 0 < level, isItalic: false, scale: scale, size: size),
            .foregroundColor: KitPlatformColor(isQuiet ? ThemePalette.textMutedColor : ThemePalette.typedTextColor),
            .paragraphStyle: paragraph,
        ]
        if isStruck {
            attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        #if os(iOS)
        if 0 < level {
            attributes[.accessibilityTextHeadingLevel] = level
        }
        #endif
        return attributes
    }

    /// What is typed next at the end of the text.
    func typingAttributes(_ size: DynamicTypeSize) -> [NSAttributedString.Key: Any] { base(size) }

    /// Puts the attributes on `storage`, whose letters are `text` already.
    func draw(on storage: NSTextStorage, size: DynamicTypeSize, picture: (String) -> FilePlatformImage?) {
        let whole = NSRange(location: 0, length: storage.length)
        storage.setAttributes(base(size), range: whole)
        // where two styles meet, the font has both
        for (range, kindIds) in Self.styles(marks, length: storage.length) {
            let isBold = self.isBold || 0 < level || kindIds.contains(SdkFileMarkBold)
            let isItalic = kindIds.contains(SdkFileMarkItalic)
            let isCode = self.isCode || kindIds.contains(SdkFileMarkCode)
            storage.addAttribute(
                .font, value: Self.font(isCode: isCode, isBold: isBold, isItalic: isItalic, scale: scale, size: size),
                range: range
            )
            if kindIds.contains(SdkFileMarkCode) {
                storage.addAttribute(
                    .backgroundColor, value: KitPlatformColor(ThemePalette.connectShapeHoverColor), range: range
                )
            }
            if kindIds.contains(SdkFileMarkStrike) {
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            }
            let isLink = kindIds.contains(SdkFileMarkLink)
            if isLink || kindIds.contains(SdkFileMarkUnderline) {
                storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            }
            if isLink {
                storage.addAttribute(
                    .foregroundColor, value: KitPlatformColor(ThemePalette.blueTintTextColor), range: range
                )
            }
        }
        for mark in marks {
            guard let range = clean(mark.range, length: storage.length) else { continue }
            if mark.kindId == SdkFileMarkPicture || mark.kindId == SdkFileMarkKept {
                stand(for: mark, in: range, on: storage, picture)
            }
        }
        if let match, let range = clean(match, length: storage.length) {
            storage.addAttribute(.backgroundColor, value: KitPlatformColor(KitTone.caution.tint), range: range)
        }
        if let selected, let range = clean(selected, length: storage.length) {
            storage.addAttribute(.backgroundColor, value: KitPlatformColor(FilePageTint.color), range: range)
        }
    }

    /// The one letter that stands for a picture, or for what isn't shown.
    private func stand(
        for mark: FileMark, in range: NSRange, on storage: NSTextStorage, _ picture: (String) -> FilePlatformImage?
    ) {
        guard (storage.string as NSString).substring(with: range) == "\u{FFFC}" else {
            // words that are kept as they are
            storage.addAttribute(
                .backgroundColor, value: KitPlatformColor(ThemePalette.connectShapeHoverColor), range: range
            )
            return
        }
        let attachment = FileRowAttachment()
        attachment.image = (mark.kindId == SdkFileMarkPicture ? picture(mark.target) : nil) ?? Self.box
        storage.addAttribute(.attachment, value: attachment, range: range)
    }

    private static var box: FilePlatformImage? {
        #if os(iOS)
        return UIImage(systemName: "square.dashed")?
            .withTintColor(UIColor(ThemePalette.textFaintColor), renderingMode: .alwaysOriginal)
        #elseif os(macOS)
        return NSImage(systemSymbolName: "square.dashed", accessibilityDescription: nil)
        #endif
    }

    /// The pieces of a text on which the same styles lie.
    static func styles(_ marks: [FileMark], length: Int) -> [(range: NSRange, kindIds: Set<String>)] {
        let marks = marks.filter { 0 <= $0.start && $0.start < $0.end && $0.end <= length }
        let ends = Set(marks.flatMap { [$0.start, $0.end] }).sorted()
        return zip(ends, ends.dropFirst()).compactMap { start, end in
            let on = marks.filter { $0.start <= start && end <= $0.end }.map(\.kindId)
            return on.isEmpty ? nil : (NSRange(location: start, length: end - start), Set(on))
        }
    }

    static func font(
        isCode: Bool, isBold: Bool, isItalic: Bool, scale: CGFloat, size: DynamicTypeSize
    ) -> FilePlatformFont {
        let plain = (isCode ? KitTextFace.code : KitTextFace.body).font(at: size)
        let points = plain.pointSize * scale
        let sized = plain.withSize(points)
        guard isBold || isItalic else { return sized }
        #if os(iOS)
        var traits: UIFontDescriptor.SymbolicTraits = []
        if isBold { traits.insert(.traitBold) }
        if isItalic { traits.insert(.traitItalic) }
        // the app's own face may lack one, and the system's has all
        let system = isCode
            ? UIFont.monospacedSystemFont(ofSize: points, weight: .regular) : UIFont.systemFont(ofSize: points)
        let descriptor = sized.fontDescriptor.withSymbolicTraits(traits)
            ?? system.fontDescriptor.withSymbolicTraits(traits)
        return descriptor.map { UIFont(descriptor: $0, size: points) } ?? sized
        #elseif os(macOS)
        var traits: NSFontDescriptor.SymbolicTraits = []
        if isBold { traits.insert(.bold) }
        if isItalic { traits.insert(.italic) }
        let own = NSFont(descriptor: sized.fontDescriptor.withSymbolicTraits(traits), size: points)
        if let own, own.fontDescriptor.symbolicTraits.isSuperset(of: traits) { return own }
        let system = isCode
            ? NSFont.monospacedSystemFont(ofSize: points, weight: .regular) : NSFont.systemFont(ofSize: points)
        return NSFont(descriptor: system.fontDescriptor.withSymbolicTraits(traits), size: points) ?? sized
        #endif
    }
}
