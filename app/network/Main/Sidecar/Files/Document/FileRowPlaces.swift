//
//  FileRowPlaces.swift
//  URnetwork
//
//  Where the letters of a row are drawn: from a point to a place in the text and
//  back, and from one line to the next. Points are the text's own.
//

import SwiftUI

extension FileRowKit {
    /// The place in the text nearest to a point.
    func place(at point: CGPoint) -> Int {
        let text = storage.string as NSString
        guard 0 < text.length else { return 0 }
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container)
        if used.maxY <= point.y { return text.length }
        if point.y < used.minY { return 0 }
        var part: CGFloat = 0
        let index = manager.characterIndex(for: point, in: container, fractionOfDistanceBetweenInsertionPoints: &part)
        guard index < text.length else { return text.length }
        let letter = text.rangeOfComposedCharacterSequence(at: index)
        // the break of a line is in no line but its own
        return part < 0.5 || text.character(at: index) == 0x2028 ? letter.location : NSMaxRange(letter)
    }

    /// The cursor's line at a place.
    func caret(at place: Int) -> CGRect {
        let length = storage.length
        guard 0 < length else { return CGRect(x: 0, y: 0, width: 0, height: lineHeight) }
        manager.ensureLayout(for: container)
        let place = min(max(place, 0), length)
        if place == length, manager.extraLineFragmentTextContainer != nil {
            let line = manager.extraLineFragmentRect
            return CGRect(x: line.minX, y: line.minY, width: 0, height: line.height)
        }
        let isAfter = place == length
        let glyph = manager.glyphIndexForCharacter(at: isAfter ? length - 1 : place)
        let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let box = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        let isAtLeft = isAfter == isRightToLeft(at: place)
        return CGRect(x: isAtLeft ? box.minX : box.maxX, y: line.minY, width: 0, height: line.height)
    }

    func isRightToLeft(at place: Int) -> Bool {
        guard 0 < storage.length else { return false }
        let glyph = manager.glyphIndexForCharacter(at: min(max(place, 0), storage.length - 1))
        var level: UInt8 = 0
        _ = manager.getGlyphs(
            in: NSRange(location: glyph, length: 1), glyphs: nil, properties: nil, characterIndexes: nil,
            bidiLevels: &level
        )
        return level % 2 == 1
    }

    /// The place over or under one; nil from the first line and the last.
    func line(from place: Int, isDown: Bool) -> Int? {
        guard 0 < storage.length else { return nil }
        let caret = caret(at: place)
        let used = manager.usedRect(for: container)
        let y = isDown ? caret.maxY + 1 : caret.minY - 1
        guard used.minY <= y, y < used.maxY else { return nil }
        return self.place(at: CGPoint(x: caret.midX, y: y))
    }

    /// The place in the first line or the last that is under or over `across`.
    func place(across: CGFloat, isLastLine: Bool) -> Int {
        guard 0 < storage.length else { return 0 }
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container)
        return place(at: CGPoint(x: across, y: isLastLine ? used.maxY - 1 : used.minY + 1))
    }

    /// The letters of the line that a place is in, without its break.
    func line(of place: Int) -> NSRange? {
        let text = storage.string as NSString
        guard 0 < text.length else { return nil }
        manager.ensureLayout(for: container)
        if place == text.length, manager.extraLineFragmentTextContainer != nil {
            return NSRange(location: text.length, length: 0)
        }
        let glyph = manager.glyphIndexForCharacter(at: min(max(place, 0), text.length - 1))
        var glyphs = NSRange()
        _ = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &glyphs)
        var line = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        if 0 < line.length, text.character(at: NSMaxRange(line) - 1) == 0x2028 { line.length -= 1 }
        return line
    }
}
