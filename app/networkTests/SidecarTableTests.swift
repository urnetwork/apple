//
//  SidecarTableTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/// A text that a language lacks is there in English, and never as its bare id.
final class SidecarTableTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "table-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: root) }

    /// A language as the app has it once it is built.
    private func language(_ name: String, words: [String: String], sessions: [String: String]?) throws -> Bundle {
        let folder = root.appending(path: "\(name).lproj", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func write(_ table: Any, _ file: String) throws {
            try PropertyListSerialization.data(fromPropertyList: table, format: .xml, options: 0)
                .write(to: folder.appending(path: file))
        }
        try write(words, "Sidecar.strings")
        if let sessions {
            let forms = sessions.merging([
                "NSStringFormatSpecTypeKey": "NSStringPluralRuleType", "NSStringFormatValueTypeKey": "lld",
            ]) { form, _ in form }
            try write(["sessions": ["NSStringLocalizedFormatKey": "%#@n@", "n": forms]], "Sidecar.stringsdict")
        }
        return try #require(Bundle(path: folder.path))
    }

    private func german() throws -> SidecarTable {
        SidecarTable(
            own: try language("de", words: ["auto": "auto", "send": "Senden"], sessions: nil),
            english: try language(
                "en", words: ["auto": "Automatic", "send": "Send", "from": "From %@", "stop": "Stop"],
                sessions: ["one": "%lld session", "other": "%lld sessions"]
            )
        )
    }

    @Test func aWordThatALanguageLacksIsEnglish() throws {
        let table = try german()
        #expect(table.text("send", []) == "Senden")
        #expect(table.text("stop", []) == "Stop")
        #expect(table.text("from", ["Ana"]) == "From Ana")
        // a word can be the same as its id
        #expect(table.text("auto", []) == "auto")
    }

    #if canImport(Darwin)
    /// Linux's Foundation crashes on a table of plural forms.
    @Test func aCountIsEnglishToo() throws {
        let table = try german()
        #expect(table.text("sessions", [Int64(1)]) == "1 session")
        #expect(table.text("sessions", [Int64(3)]) == "3 sessions")
    }

    /// Linux has no app here.
    @Test func theAppHasItsEnglishTable() {
        #expect(SidecarTable.main.english != nil)
        #expect(sidecarText("team_custom_domain") != "team_custom_domain")
    }
    #endif
}
