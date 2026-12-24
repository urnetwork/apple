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
    let format = Bundle.main.localizedString(forKey: id, value: nil, table: "Sidecar")
    guard !arguments.isEmpty else { return format }
    return String(format: format, locale: .current, arguments: arguments)
}

func sidecarSize(_ byteCount: Int64) -> String {
    byteCount.formatted(.byteCount(style: .file))
}
