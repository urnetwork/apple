//
//  StartAtSignInTests.swift
//  networkTests
//

#if os(macOS)
import AppKit
import Foundation
import ServiceManagement
import Testing
@testable import URnetwork

/// The one switch for the Mac's app in the background, with a stand-in for the
/// login item that macOS keeps.
@MainActor
struct StartAtSignInTests {

    private final class Item: StartAtSignInItem {
        var status: SMAppService.Status
        var isAllowed = true
        private(set) var calls: [String] = []

        init(_ status: SMAppService.Status = .notRegistered) {
            self.status = status
        }

        func register() throws {
            calls.append("register")
            status = isAllowed ? .enabled : .requiresApproval
            if !isAllowed {
                throw CocoaError(.userCancelled)
            }
        }

        func unregister() throws {
            calls.append("unregister")
            status = .notRegistered
        }
    }

    @Test func itIsWhatMacOSHas() {
        #expect(StartAtSignIn(item: Item(.enabled), chose: {}).isOn)
        #expect(!StartAtSignIn(item: Item(), chose: {}).isOn)
    }

    @Test func thePersonsPressChangesItOnce() {
        let item = Item()
        var choices = 0
        let start = StartAtSignIn(item: item, chose: { choices += 1 })
        start.set(true)
        start.set(true)
        #expect(start.isOn)
        #expect(item.calls == ["register"])
        start.set(false)
        #expect(!start.isOn)
        #expect(item.calls == ["register", "unregister"])
        #expect(choices == 2)
    }

    /// macOS wants the person's yes in System Settings: the switch stays off,
    /// and the row can say why.
    @Test func aRefusalLeavesItOffAndIsSaid() {
        let item = Item()
        item.isAllowed = false
        let start = StartAtSignIn(item: item, chose: {})
        start.set(true)
        #expect(!start.isOn)
        #expect(start.isRefused)
    }

    @Test func aChangeInSystemSettingsIsRead() {
        let item = Item(.enabled)
        let start = StartAtSignIn(item: item, chose: {})
        item.status = .notRegistered
        start.read()
        #expect(!start.isOn)
    }

    /// Opened by macOS at the sign-in it has no window until one is asked for.
    @Test func itHidesOnlyAsMacOSOpenedIt() {
        let start = StartAtSignIn(item: Item(.enabled), chose: {})
        start.launched(atSignIn: false)
        #expect(!start.startsHidden)
        start.launched(atSignIn: true)
        #expect(start.startsHidden)
        start.windowAskedFor()
        #expect(!start.startsHidden)
    }

    /// Opened again from the Finder or the Dock, which asks the app's delegate
    /// alone.
    @Test func openingItAgainAsksForItsWindow() {
        StartAtSignIn.shared.launched(atSignIn: true)
        #expect(AppDelegate().applicationShouldHandleReopen(NSApplication.shared, hasVisibleWindows: false))
        #expect(!StartAtSignIn.shared.startsHidden)
    }
}
#endif
