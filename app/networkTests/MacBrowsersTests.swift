//
//  MacBrowsersTests.swift
//  networkTests
//
//  Burner in this Mac's web browsers and Find a login: the files that the
//  browsers read, the keys of the shortcut, and what a click may lead to.
//

#if os(macOS)

import AppKit
import Carbon.HIToolbox
import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct MacBrowserManifestTests {
    private static func home() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private static let chrome = MacBrowserManifest(
        name: "Chrome", folder: "Browsers/Chrome", path: "Browsers/Chrome/NativeMessagingHosts/host.json", content: "{}"
    )

    private static func grants(open: @escaping (Data) throws -> (URL, Bool) = { _ in throw CocoaError(.fileNoSuchFile) }) -> FolderGrants {
        FolderGrants(make: { Data($0.path.utf8) }, open: open, start: { _ in true }, stop: { _ in })
    }

    private static func defaults() -> UserDefaults { UserDefaults(suiteName: "browsers-\(UUID().uuidString)")! }

    @Test func aBrowserThatIsNotHereGetsNoFolder() throws {
        let home = try Self.home()
        defer { try? FileManager.default.removeItem(at: home) }
        #expect(!Self.chrome.write(home: home))
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.path).isEmpty)
    }

    @Test func theFileIsWrittenWhereTheBrowserIsAndFollowsTheApp() throws {
        let home = try Self.home()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appendingPathComponent(Self.chrome.folder, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifests = MacBrowserManifests(defaults: Self.defaults(), grants: Self.grants(), home: home)

        manifests.write([Self.chrome], needsPerson: false)
        let file = home.appendingPathComponent(Self.chrome.path)
        #expect(try String(contentsOf: file, encoding: .utf8) == "{}")

        // the app was moved
        let moved = MacBrowserManifest(name: "Chrome", folder: Self.chrome.folder, path: Self.chrome.path, content: "{1}")
        manifests.write([moved], needsPerson: false)
        #expect(try String(contentsOf: file, encoding: .utf8) == "{1}")
    }

    @Test func inTheStoresAppOnlyThePersonLetsItIn() throws {
        let home = try Self.home()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appendingPathComponent(Self.chrome.folder, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = home.appendingPathComponent(Self.chrome.path)
        let manifests = MacBrowserManifests(
            defaults: Self.defaults(), grants: Self.grants(open: { _ in (folder, false) }), home: home
        )

        manifests.write([Self.chrome], needsPerson: true)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(!manifests.isConnected(Self.chrome))

        // another folder than the browser's own
        #expect(!manifests.connect(Self.chrome, folder: home))
        #expect(!manifests.isConnected(Self.chrome))

        #expect(manifests.connect(Self.chrome, folder: folder))
        #expect(manifests.isConnected(Self.chrome))
        #expect(FileManager.default.fileExists(atPath: file.path))

        try FileManager.default.removeItem(at: file)
        manifests.write([Self.chrome], needsPerson: true)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    /// The build from ur.io may write in these folders and no others.
    @Test func eachFileIsInAFolderThatTheSignatureNames() throws {
        let entitlements = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("network/network-macOS-direct.entitlements")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: entitlements), format: nil)
        let key = "com.apple.security.temporary-exception.files.home-relative-path.read-write"
        let named = try #require((plist as? [String: Any])?[key] as? [String])
        let manifests = MacBrowserManifest.all()
        #expect(!manifests.isEmpty)
        #expect(Set(manifests.map { "/" + ($0.path as NSString).deletingLastPathComponent + "/" }) == Set(named))
        for manifest in manifests {
            #expect(manifest.path.hasPrefix(manifest.folder + "/"))
        }
    }
}

struct MacNativeHostTests {
    /// The tests' own process, a person's start and a link of the app's.
    @Test func onlyABrowserStartsTheHost() {
        #expect(MacNativeHost.run(["/Applications/URnetwork.app/Contents/MacOS/URnetwork"]) == nil)
        #expect(MacNativeHost.run(["URnetwork", "-NSDocumentRevisionsDebugMode", "YES"]) == nil)
        #expect(MacNativeHost.run(["URnetwork", "urnetwork://widgets/connect"]) == nil)
    }
}

@MainActor
struct QuickLoginTests {
    private final class Keys {
        var registered: [String] = []
        var isTaken = false
        var system: KeyShortcutSystem {
            KeyShortcutSystem(
                register: { [self] shortcut in
                    registered.append(shortcut.words)
                    return isTaken ? nil : OpaquePointer(bitPattern: 1)
                },
                unregister: { [self] _ in registered.append("-") }
            )
        }
    }

    private static func defaults() -> UserDefaults { UserDefaults(suiteName: "quick-\(UUID().uuidString)")! }

    @Test func theKeysAreControlOptionLUntilThePersonChooses() {
        let keys = Keys()
        let defaults = Self.defaults()
        let shortcut = QuickLoginShortcut(defaults: defaults, system: keys.system)
        #expect(shortcut.shortcut?.words == "⌃⌥L")
        // nobody is signed in
        #expect(keys.registered.isEmpty)

        shortcut.setOn(true)
        #expect(keys.registered == ["⌃⌥L"])

        let other = KeyShortcut(
            keyCode: UInt16(kVK_ANSI_P), modifierFlags: NSEvent.ModifierFlags([.command, .shift]).rawValue, key: "P"
        )
        shortcut.choose(other)
        #expect(keys.registered == ["⌃⌥L", "-", "⇧⌘P"])
        #expect(QuickLoginShortcut(defaults: defaults, system: keys.system).shortcut == other)

        shortcut.choose(nil)
        #expect(keys.registered.last == "-")
        #expect(QuickLoginShortcut(defaults: defaults, system: keys.system).shortcut == nil)
    }

    @Test func keysThatAnotherProgramHasAreSaid() {
        let keys = Keys()
        keys.isTaken = true
        let shortcut = QuickLoginShortcut(defaults: Self.defaults(), system: keys.system)
        shortcut.setOn(true)
        #expect(shortcut.isTaken)
        shortcut.choose(nil)
        #expect(!shortcut.isTaken)
    }

    @Test func theArrowsStayInTheList() {
        let ids = ["a", "b", "c"]
        #expect(QuickLoginModel.moved("a", by: 1, in: ids) == "b")
        #expect(QuickLoginModel.moved("c", by: 1, in: ids) == "c")
        #expect(QuickLoginModel.moved("a", by: -1, in: ids) == "a")
        #expect(QuickLoginModel.moved("gone", by: 1, in: ids) == "a")
        #expect(QuickLoginModel.moved("a", by: 1, in: []) == "")
    }

    @Test func aLoginOffersOnlyWhatItHas() {
        let login = QuickLoginScreen.Login(id: "1", title: "example.com", hasCode: true)
        #expect(login.secrets == [SdkSidecarMailSecretCode])
        #expect("\(login)" == "Login")
        #expect("\(QuickLoginUse(text: "hunter2", isSecret: true, clearSeconds: 60))" == "QuickLoginUse")
    }

    @Test func whatIsLeftOnTheClipboardGoesAsTheAppQuits() {
        let pasteboard = NSPasteboard(name: .init("quick-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        SensitivePasteboard.copy("hunter2", to: pasteboard, lifetime: 30) { _, _ in }
        SensitivePasteboard.clearHeld()
        #expect(pasteboard.string(forType: .string) == nil)

        SensitivePasteboard.copy("hunter2", to: pasteboard, lifetime: 30) { _, _ in }
        // the person's own
        pasteboard.clearContents()
        pasteboard.setString("words", forType: .string)
        SensitivePasteboard.clearHeld()
        #expect(pasteboard.string(forType: .string) == "words")
    }

    /// The notification names the browser, and never the number to compare.
    @Test func theNoticeSaysNoNumber() {
        let content = BrowserNotice.content(.init(id: "one", name: "Firefox", code: "12 34"))
        #expect(content.title.contains("Firefox"))
        #expect(!content.title.contains("12"))
        #expect(content.body.isEmpty)
    }
}

#endif
