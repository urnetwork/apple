//
//  KitCodeBreaksTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * Where a command goes on in a next line, the same cases as in the other apps.
 * A person reads a line as a command: the end of "rm -rf
 * /srv/web/releases/2.9.4 /srv/web/releases/3.0.0" once stood on a line of its
 * own after "/", which reads as "rm -rf /".
 */
struct KitCodeBreaksTests {

    private static let command = "rm -rf /srv/web/releases/2.9.4 /srv/web/releases/3.0.0"

    private func rule(_ text: String, between: Set<Int> = []) -> KitCodeBreaks {
        KitCodeBreaks(text, widths: text.utf16.map { UTF16.isTrailSurrogate($0) ? 0 : 1 }, between: between)
    }

    private func breaks(_ text: String, _ columns: Int, between: Set<Int> = []) -> [KitCodeBreak] {
        rule(text, between: between).breaks(room: Double(columns))
    }

    private func lines(_ text: String, _ columns: Int) -> [String] {
        let units = Array(text.utf16)
        let at = [0] + breaks(text, columns).map(\.at) + [units.count]
        return zip(at, at.dropFirst()).map { String(decoding: units[$0..<$1], as: UTF16.self) }
    }

    /// Where what stands after a tab begins, in columns.
    @Test func aTabGoesOnToTheNextStop() {
        func after(_ text: String) -> [Double] {
            let rule = KitCodeBreaks(text, widths: text.utf16.map { _ in 1 }, tab: 4)
            var x = 0.0
            var after: [Double] = []
            for (i, unit) in text.utf16.enumerated() {
                x = unit == 0x0A ? 0 : x + rule.width(at: i)
                if unit == 0x09 {
                    after.append(x)
                }
            }
            return after
        }
        #expect(after("+\treturn n < maxCount") == [4])
        #expect(after("+\t\treturn") == [4, 8])
        #expect(after("\ta") == [4])
        #expect(after("abc\td") == [4])
        #expect(after("abcd\te") == [8])
        // each line is counted from its own beginning
        #expect(after("+\tif a {\n-\t\tb\n") == [4, 4, 8])
        #expect(KitCodeBreaks.spaced("+\treturn n < maxCount") == "+   return n < maxCount")
        #expect(KitCodeBreaks.spaced("\t\ta\tb") == "        a   b")
        #expect(KitCodeBreaks.spaced("a b") == "a b")
    }

    @Test func aPathStandsWholeOnTheNextLine() {
        #expect(lines(Self.command, 32) == ["rm -rf /srv/web/releases/2.9.4 ", "/srv/web/releases/3.0.0"])
        #expect(lines(Self.command, 16) == ["rm -rf ", "/srv/web/", "releases/2.9.4 ", "/srv/web/", "releases/3.0.0"])
        #expect(breaks(Self.command, 16).map(\.isInWord) == [false, true, false, true])
    }

    @Test func noLineEndsAtTheSlashThatBeginsAPath() throws {
        let first = try NSRegularExpression(pattern: "(^|[\\s\"'`=:,;(){}\\[\\]<>|&])[/.~]*/$")
        let texts = [
            Self.command, "rm -rf a /srv/b", "/srv", "rm ~/old ../x ./y", "cp a host:/srv --to=/b \"/c d\"",
            "https://a.example/b", "a/b/c", "ls / ", "echo one\n  rm -rf /srv/b\n/srv/c",
        ]
        for text in texts {
            for columns in 4...60 {
                let shown = lines(text, columns)
                #expect(shown.joined() == text)
                for line in shown.flatMap({ $0.split(separator: "\n") }) {
                    #expect(line.trimmingCharacters(in: .whitespaces).count <= columns, "\(columns): \(line)")
                }
                for (line, next) in zip(shown, shown.dropFirst()) {
                    let before = String(line.split(separator: "\n", omittingEmptySubsequences: false).last ?? "")
                    let isPath = first.firstMatch(in: before, range: NSRange(before.startIndex..., in: before)) != nil
                    #expect(!isPath || next.first?.isWhitespace == true, "\(columns): \(before)")
                    let hasBegun = before.contains { !$0.isWhitespace }
                    #expect(hasBegun, "\(columns): a line of nothing")
                }
            }
        }
    }

    @Test func aLineThatGoesOnWithASlashHasMoreThanTheSlash() {
        #expect(lines("/srv/web/a", 4) == ["/srv", "/web", "/a"])
    }

    @Test func aSlashThatIsAWordStaysWhereItIs() {
        #expect(lines("ls / /srv", 6) == ["ls / ", "/srv"])
        #expect(lines("ls / ", 4) == ["ls / "])
    }

    @Test func aCharacterOfTwoUnitsStaysWhole() {
        #expect(lines("\u{1F600}\u{1F600}", 1) == ["\u{1F600}", "\u{1F600}"])
    }

    @Test func aScriptWithoutSpacesWrapsWhereItMay() {
        #expect(breaks("发送这封邮件", 5, between: [4]) == [KitCodeBreak(at: 4, isInWord: false)])
    }

    /// The text view asks for one line after another. Each that goes on has the
    /// room for itself and never for the next line's first character.
    @Test func aLineIsAsWideAsItsText() {
        let rule = rule(Self.command)
        for columns in 4...60 {
            let room = Double(columns)
            let starts = [0] + rule.breaks(room: room).map(\.at)
            for (from, to) in zip(starts, starts.dropFirst()) {
                #expect(rule.width(from: from, room: room) == Double(to - from) + 0.5)
            }
            #expect(rule.width(from: starts.last ?? 0, room: room) == nil)
            #expect(rule.widest(room: room) <= room + 1.5, "one space may stand past the room")
        }
        #expect(rule.widest(room: .greatestFiniteMagnitude) == Double(Self.command.utf16.count) + 0.5)
    }

    @Test func eachLineOfATextIsItsOwn() {
        let rule = rule("ls\r\n\n/srv/a\n")
        #expect(rule.breaks(room: 5) == [KitCodeBreak(at: 10, isInWord: true)])
        #expect(rule.width(from: 0, room: 5) == nil)
        #expect(rule.width(from: 5, room: 5) == 5.5)
        #expect(rule.width(from: 12, room: 5) == nil)
        #expect(rule.widest(room: 5) == 5.5)
    }

    @Test func wordsReadByTheirOwnFirstLetter() {
        let rule = rule("1. مرحبا\nHi مرحبا\n12:30 /")
        #expect(rule.isRightToLeft(from: 0))
        #expect(rule.isRightToLeft(from: 4))
        #expect(!rule.isRightToLeft(from: 9))
        #expect(!rule.isRightToLeft(from: 18))
    }

    @Test func aTextWithoutRoomIsStillDrawn() {
        #expect(lines("/srv", 0) == ["/s", "r", "v"])
        #expect(lines("", 0) == [""])
    }
}
