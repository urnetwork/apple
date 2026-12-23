//
//  SectionLinkTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/// Links that open the app at Burner, the Bot, Support or Account. Which
/// addresses mean a section is the sdk's rule, with its own tests
/// (TestSidecarShellSectionForAddress); these are the app's part.
@MainActor
struct SectionLinkTests {

    private func section(_ address: String) -> String? {
        URL(string: address).flatMap(SidecarSectionLink.section(of:))
    }

    @Test func bothFormsMeanTheSection() {
        for id in ["burner", "bot", "support", "account"] {
            #expect(section("urnetwork://open/\(id)") == id)
            #expect(section("https://ur.io/app/\(id)") == id)
            #expect(section("https://ur.io/de/app/\(id)?auth_code=example#x") == id)
        }
    }

    @Test func otherAddressesMeanNone() {
        #expect(section("urnetwork://onboarding/connect") == nil)
        #expect(section("urnetwork://widgets/connect") == nil)
        #expect(section("urnetwork://open/settings") == nil)
        #expect(section("https://ur.io/app") == nil)
        #expect(section("https://ur.io/app/%62urner") == nil)
        #expect(section("https://ur.io.evil.example/app/burner") == nil)
    }

    /// A section's tab exists under its name, so a landing can select it.
    @Test func eachSectionIsATab() {
        for id in ["burner", "bot", "support", "account"] {
            #expect(MainNavigationTab(rawValue: id) != nil)
        }
    }

    @Test func theNewestSectionWaitsUntilItIsTakenOnce() {
        let router = DeepLinkRouter()
        #expect(router.consumeSection() == nil)
        router.openSection("burner")
        router.openSection("support")
        #expect(router.pendingSection == "support")
        #expect(router.consumeSection() == "support")
        #expect(router.pendingSection == nil)
        #expect(router.consumeSection() == nil)
    }
}
