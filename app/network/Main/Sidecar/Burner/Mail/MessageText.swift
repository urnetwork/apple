//
//  MessageText.swift
//  URnetwork
//

import Foundation

/// Which way a sender's words read. The app's own language doesn't decide it:
/// where the app reads right to left, "418 302 is your code" would show the
/// code's halves in each other's place.
enum BurnerDirection {
    case leftToRight
    case rightToLeft

    /// By the first letter. Words without one, such as "418 302", read left to
    /// right, as every number does.
    init(of text: some StringProtocol) {
        let first = text.unicodeScalars.first { $0.properties.isAlphabetic }
        self = first.map(Self.isRightToLeft) == true ? .rightToLeft : .leftToRight
    }

    // the blocks Unicode keeps for the scripts written from the right
    private static func isRightToLeft(_ letter: Unicode.Scalar) -> Bool {
        switch letter.value {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF:
            return true
        default:
            return false
        }
    }
}

/// Text, or an address on the web with whose it is.
struct MessagePart: Equatable {
    var text: String
    var url = ""
    var host = ""
}

/// Lines of a message that follow each other and read one way. Each run is
/// drawn as a text of its own, so what a person copies from it holds no
/// direction marks: a code with one inside is refused where it is pasted.
struct MessageRun: Identifiable, Equatable {
    let id: Int
    let direction: BurnerDirection
    /// false for numbers alone, which stand on the side the app reads from
    var hasLetters: Bool
    var parts: [MessagePart]

    /// The runs of a block, at most `maxCount`: a sender could make each line
    /// turn round, and each run is a view. The last one takes what is left.
    static func runs(of parts: [MessagePart], maxCount: Int = 100) -> [MessageRun] {
        var runs: [MessageRun] = []
        // blank lines go above the next line with words
        var blank: [MessagePart] = []
        for line in lines(of: parts) {
            let text = line.map(\.text).joined()
            if text.allSatisfy(\.isWhitespace) {
                blank.append(MessagePart(text: "\n"))
                continue
            }
            let direction = BurnerDirection(of: text)
            let hasLetters = text.unicodeScalars.contains { $0.properties.isAlphabetic }
            if let last = runs.indices.last, runs[last].direction == direction || maxCount <= runs.count {
                runs[last].hasLetters = runs[last].hasLetters || hasLetters
                runs[last].add([MessagePart(text: "\n")] + blank + line)
            } else {
                var run = MessageRun(id: runs.count, direction: direction, hasLetters: hasLetters, parts: [])
                run.add(blank + line)
                runs.append(run)
            }
            blank = []
        }
        return runs
    }

    private static func lines(of parts: [MessagePart]) -> [[MessagePart]] {
        var lines: [[MessagePart]] = [[]]
        for part in parts {
            for (index, text) in part.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                if 0 < index {
                    lines.append([])
                }
                if !text.isEmpty {
                    lines[lines.count - 1].append(MessagePart(text: String(text), url: part.url, host: part.host))
                }
            }
        }
        return lines
    }

    // plain text joins the plain text before it
    private mutating func add(_ more: [MessagePart]) {
        for part in more {
            if let last = parts.indices.last, parts[last].url.isEmpty, part.url.isEmpty {
                parts[last].text += part.text
            } else {
                parts.append(part)
            }
        }
    }
}
