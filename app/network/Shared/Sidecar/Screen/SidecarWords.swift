//
//  SidecarWords.swift
//  URnetwork
//
//  The sidecar screens' words, from their own string table (Sidecar.xcstrings,
//  which the localizations repo generates). It is keyed by the shared key id,
//  the same name as on Android, so an id is never read off its English. A word
//  the shipped app already has stays where it is: Text("Retry").
//

import Foundation

/// The words of the shared key `id`. `arguments` fill its placeholders in
/// their order and choose its plural form.
///
/// An id is written out where it is used, since a test finds the ones the
/// table lacks (test-sidecar-foundation_test.go).
func sidecarText(_ id: String, _ arguments: CVarArg...) -> String {
    SidecarTable.main.text(id, arguments)
}

/// The table in the app's language, and in English for a word that this language
/// lacks: a bundle answers with the bare id there, and never with the English.
struct SidecarTable {
    static let main = SidecarTable(
        own: .main, english: Bundle.main.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:))
    )

    /// no word is this, so it says that there is none
    private static let none = "\u{1}"

    let own: Bundle
    let english: Bundle?

    func text(_ id: String, _ arguments: [CVarArg]) -> String {
        if let format = Self.format(id, in: own) {
            return Self.fill(format, arguments, .current)
        }
        guard let english, let format = Self.format(id, in: english) else { return id }
        // its plural forms are English too
        return Self.fill(format, arguments, Locale(identifier: "en"))
    }

    private static func format(_ id: String, in bundle: Bundle) -> String? {
        let format = bundle.localizedString(forKey: id, value: none, table: "Sidecar")
        return format == none ? nil : format
    }

    private static func fill(_ format: String, _ arguments: [CVarArg], _ locale: Locale) -> String {
        arguments.isEmpty ? format : String(format: format, locale: locale, arguments: arguments)
    }
}

func sidecarSize(_ byteCount: Int64) -> String {
    byteCount.formatted(.byteCount(style: .file))
}
