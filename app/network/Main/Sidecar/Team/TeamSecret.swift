//
//  TeamSecret.swift
//  URnetwork
//
//  A secret of the Team's pages as they hold it. It needs nothing but
//  Foundation, so its tests and those of what holds one run anywhere.
//

import Foundation

/// A thing the sdk gives once, such as a new auth key or the sign-in of
/// another network. It is copied, drawn as a code or handed on, and never in a
/// description of what holds it.
struct TeamSecret: Equatable, CustomStringConvertible, CustomReflectable {
    let text: String

    init?(_ text: String) {
        guard !text.isEmpty else { return nil }
        self.text = text
    }

    var description: String { "secret" }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}
