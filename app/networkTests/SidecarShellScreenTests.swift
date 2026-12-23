//
//  SidecarShellScreenTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/// The shell before the sdk has answered, and what the app writes itself.
struct SidecarShellScreenTests {

    @Test func aClosedShellIsTheShippedAppsFourTabs() {
        let closed = SidecarShellScreen.closed
        #expect(!closed.isOpen)
        #expect(closed.tabs.map(\.id) == [.connect, .account, .leaderboard, .support])
        #expect(closed.tabs.allSatisfy { $0.badge == nil })
        #expect(closed.settingsGroups.isEmpty)
        #expect(!closed.isPreview)
        #expect(closed.bar == nil)
        #expect(!closed.has(.burner))
    }

    @Test func aBadgeIsItsCountWithAPlusWhereThereAreMore() {
        let locale = Locale(identifier: "en_US")
        #expect(SidecarShellScreen.badge(count: 3, over: false, locale: locale) == "3")
        #expect(SidecarShellScreen.badge(count: 99, over: true, locale: locale) == "99+")
    }
}
