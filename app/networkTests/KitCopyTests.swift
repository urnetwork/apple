//
//  KitCopyTests.swift
//  networkTests
//

import Foundation
import Testing
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif
@testable import URnetwork

/// A screen says "copied" only when KitCopy says that the pasteboard took the
/// text. Never the general pasteboard here.
@MainActor
struct KitCopyTests {

    #if os(iOS)

    @Test func aCopyIsOnThePasteboard() {
        let pasteboard = UIPasteboard.withUniqueName()
        defer {
            UIPasteboard.remove(withName: pasteboard.name)
        }
        #expect(KitCopy.copy("v=DMARC1; p=quarantine", to: pasteboard))
        #expect(pasteboard.string == "v=DMARC1; p=quarantine")
    }

    #elseif os(macOS)

    /// Another program took the pasteboard between the clear and the write.
    private final class RefusingPasteboard: NSPasteboard {
        override func clearContents() -> Int { 0 }
        override func setString(_ string: String, forType dataType: NSPasteboard.PasteboardType) -> Bool { false }
    }

    @Test func aCopyIsOnThePasteboard() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("network.ur.tests.copy." + UUID().uuidString))
        defer {
            pasteboard.releaseGlobally()
        }
        #expect(KitCopy.copy("v=DMARC1; p=quarantine", to: pasteboard))
        #expect(pasteboard.string(forType: .string) == "v=DMARC1; p=quarantine")
    }

    @Test func aPasteboardThatRefusesIsNoCopy() {
        #expect(!KitCopy.copy("v=DMARC1; p=quarantine", to: RefusingPasteboard()))
    }

    #endif
}
