//
//  CatalogCopy.swift
//  networkTests
//
//  Holds that copy is in the generated string catalog, translated into every
//  language the app ships. The key is the English text as Swift looks it up,
//  with %@ where a value goes.
//

import Foundation
import Testing

enum CatalogCopy {

    // …/apple/app/networkTests/CatalogCopy.swift -> …/apple/app/network
    private static let catalog = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("network/Shared/Resources/Localizable.xcstrings")

    static func expectTranslated(_ keys: [String]) throws {
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: catalog)) as? [String: Any]
        let strings = try #require(json?["strings"] as? [String: Any])
        var locales = Set<String>()
        for case let entry as [String: Any] in strings.values {
            if let localizations = entry["localizations"] as? [String: Any] {
                locales.formUnion(localizations.keys)
            }
        }
        #expect(locales.count > 1)
        for key in keys {
            let entry = try #require(strings[key] as? [String: Any], "\(key.debugDescription) is not in the catalog")
            let localizations = try #require(entry["localizations"] as? [String: Any])
            for locale in locales.sorted() {
                let translation = try #require(localizations[locale] as? [String: Any], "\(key.debugDescription) has no \(locale)")
                let unit = try #require(translation["stringUnit"] as? [String: Any])
                let value = try #require(unit["value"] as? String)
                #expect(unit["state"] as? String == "translated")
                #expect(!value.isEmpty)
                #expect(
                    value.components(separatedBy: "@").count == key.components(separatedBy: "@").count,
                    "\(locale) of \(key.debugDescription) lost a value"
                )
            }
        }
    }
}
