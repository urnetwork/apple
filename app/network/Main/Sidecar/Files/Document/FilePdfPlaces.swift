//
//  FilePdfPlaces.swift
//  URnetwork
//
//  The places of a PDF page as the sdk counts them, from the top left of the
//  page as it is shown, and the drawing that a person puts on it.
//

import CoreGraphics
import CoreText
import Foundation

enum FilePdfPlaces {
    /// `point` is the file's own, from the bottom left of the page before it is
    /// turned; `box` is the part of the page that is shown, turned to the right
    /// by `rotation` degrees.
    static func shown(_ point: CGPoint, box: CGRect, rotation: Int) -> CGPoint {
        switch ((rotation % 360) + 360) % 360 {
        case 90: return CGPoint(x: point.y - box.minY, y: point.x - box.minX)
        case 180: return CGPoint(x: box.maxX - point.x, y: point.y - box.minY)
        case 270: return CGPoint(x: box.maxY - point.y, y: box.maxX - point.x)
        default: return CGPoint(x: point.x - box.minX, y: box.maxY - point.y)
        }
    }

    /// The way back, for going to a place.
    static func own(_ point: CGPoint, box: CGRect, rotation: Int) -> CGPoint {
        switch ((rotation % 360) + 360) % 360 {
        case 90: return CGPoint(x: point.y + box.minX, y: point.x + box.minY)
        case 180: return CGPoint(x: box.maxX - point.x, y: point.y + box.minY)
        case 270: return CGPoint(x: box.maxX - point.y, y: box.maxY - point.x)
        default: return CGPoint(x: point.x + box.minX, y: box.maxY - point.y)
        }
    }
}

/// Lines drawn with a finger, a pen or the mouse.
struct FileDrawing: Equatable {
    var lines: [[CGPoint]] = []

    var isEmpty: Bool { lines.allSatisfy(\.isEmpty) }

    /// What it covers, never without a size.
    var box: CGRect {
        let points = lines.flatMap { $0 }
        guard let first = points.first else { return .zero }
        let box = points.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        return CGRect(x: box.minX, y: box.minY, width: max(box.width, 1), height: max(box.height, 1))
    }

    /// The same lines, filling `width` from its top left.
    func fitted(width: CGFloat) -> FileDrawing {
        let box = box
        let scale = width / box.width
        return FileDrawing(lines: lines.map { line in
            line.map { CGPoint(x: ($0.x - box.minX) * scale, y: ($0.y - box.minY) * scale) }
        })
    }
}

/// Words that the form's own letters can't write, painted with the system's.
enum FilePdfInk {
    static func png(_ words: FileDocument.PdfWords) -> Data? {
        // a page's field, never more
        guard 0 < words.width, 0 < words.height, words.width <= 8192, words.height <= 8192, 0 < words.size,
              let context = CGContext(
                data: nil, width: words.width, height: words.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        let font = CTFontCreateUIFontForLanguage(.system, CGFloat(words.size), nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, CGFloat(words.size), nil)
        let text = NSAttributedString(string: words.text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ])
        if words.isLong {
            let setter = CTFramesetterCreateWithAttributedString(text)
            let room = CGPath(
                rect: CGRect(x: 0, y: 0, width: words.width, height: words.height), transform: nil
            )
            CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), room, nil), context)
        } else {
            context.textPosition = CGPoint(x: 0, y: CGFloat(words.height) - CTFontGetAscent(font))
            CTLineDraw(CTLineCreateWithAttributedString(text), context)
        }
        return context.makeImage().flatMap(FilePictureReading.png)
    }
}
