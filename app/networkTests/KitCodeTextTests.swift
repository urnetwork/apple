//
//  KitCodeTextTests.swift
//  networkTests
//

import SwiftUI
import Testing
@testable import URnetwork

/**
 * The system's text layout does what KitCodeBreaks says: each line it draws is
 * the rule's, the text it holds is the exact text, and an arrow stands at each
 * line that goes on. Needs Apple's text system, so it runs on a Mac.
 */
@MainActor
struct KitCodeTextTests {

    private static let command = "rm -rf /srv/web/releases/2.9.4 /srv/web/releases/3.0.0"

    private let font = KitTextFace.code.font(at: .large)

    private var column: CGFloat { ("0" as NSString).size(withAttributes: [.font: font]).width }

    private func layout(_ text: String, columns: Int, isWords: Bool = false) -> KitCodeLayout {
        let layout = KitCodeLayout()
        _ = layout.show(text, font: font, color: .black, isWords: isWords)
        layout.settle((CGFloat(columns) + 0.5) * column)
        return layout
    }

    private func lines(_ text: String, columns: Int) -> [String] {
        let layout = layout(text, columns: columns)
        var lines: [String] = []
        let glyphs = layout.manager.glyphRange(for: layout.container)
        layout.manager.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, line, _ in
            let characters = layout.manager.characterRange(forGlyphRange: line, actualGlyphRange: nil)
            lines.append((text as NSString).substring(with: characters))
        }
        return lines
    }

    @Test func aPathStandsWholeOnTheNextLine() {
        #expect(lines(Self.command, columns: 32) == ["rm -rf /srv/web/releases/2.9.4 ", "/srv/web/releases/3.0.0"])
        #expect(
            lines(Self.command, columns: 16)
                == ["rm -rf ", "/srv/web/", "releases/2.9.4 ", "/srv/web/", "releases/3.0.0"]
        )
    }

    @Test func whatFollowsATabStandsAtItsStop() {
        let text = "+\treturn n < maxCount\n+\t\tb"
        let layout = layout(text, columns: 60)
        func column(of character: Int) -> CGFloat {
            let glyph = layout.manager.glyphIndexForCharacter(at: character)
            return layout.manager.location(forGlyphAt: glyph).x / self.column
        }
        #expect(abs(column(of: 2) - 4) < 0.1)
        #expect(abs(column(of: (text as NSString).range(of: "b").location) - 8) < 0.1)
        #expect(layout.manager.textStorage?.string == text)
    }

    @Test func eachWidthHasTheRulesLines() {
        let texts = [
            Self.command, "cp a host:/srv --to=/b \"/c d\"", "echo one\n  rm -rf /srv/b\n/srv/c", "a\tb\tc/d/e\tf",
            "echo \u{1F600}\u{1F600} é /srv/ñ", "发送 /srv/这封邮件 a", "echo a\u{0C}rm -rf /srv/b",
        ]
        for text in texts {
            for columns in 4...60 {
                let layout = layout(text, columns: columns)
                let shown = lines(text, columns: columns)
                #expect(shown.joined() == text, "\(columns)")
                // one arrow at the end of each line that goes on, and one more
                // where a word does
                let goingOn = shown.dropLast().filter { $0.last?.isNewline != true }.count
                #expect(goingOn <= layout.marks().count, "\(columns): \(shown)")
                #expect(layout.marks().filter(\.isOnRight).count == goingOn, "\(columns): \(shown)")
            }
        }
    }

    @Test func wordsKeepTheDirectionOfTheirLines() {
        let text = "احذف الملفات القديمة من الخادم\nrm -rf /srv/web/releases"
        let marks = layout(text, columns: 12, isWords: true).marks()
        #expect(Set(marks.map(\.isOnRight)) == [false, true])
    }

    /// The page asks for the size at other widths while it is laid out, and
    /// what is drawn stays what its view has.
    @Test func measuringLeavesWhatIsDrawn() {
        let layout = layout(Self.command, columns: 16)
        let height = layout.size((16 + 0.5) * column).height
        #expect(layout.size((32 + 0.5) * column).height < height)
        #expect(layout.marks().count == 6)
    }
}
