//
//  DeveloperScreenTests.swift
//  networkTests
//
//  The developer screen shows logs and measurements and changes nothing about
//  how the connection picks or drops providers. A switch for that, left
//  changed, weakens a person's connection with nothing on screen to say so.
//  These read the sources: the screen draws only inside the app.
//

import Foundation
import Testing

struct DeveloperScreenTests {

    // …/apple/app/networkTests/DeveloperScreenTests.swift -> …/apple/app
    private static let appRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static let screen = "network/Main/Account/Settings/Developer/DeveloperView.swift"

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: appRoot.appendingPathComponent(path), encoding: .utf8)
    }

    /// No shipped source overrides the sdk's reliability settings or acts on a
    /// single exit. The tunnel's probe of all exits on wake is no override.
    @Test func noSourceOverridesTheConnection() throws {
        var count = 0
        for target in ["network", "extension", "widgets"] {
            let enumerator = try #require(FileManager.default.enumerator(
                at: Self.appRoot.appendingPathComponent(target),
                includingPropertiesForKeys: nil
            ))
            for case let file as URL in enumerator where file.pathExtension == "swift" {
                count += 1
                let text = try String(contentsOf: file, encoding: .utf8)
                for call in [
                    ".setReliabilitySettings(", ".resetReliabilitySettings(", ".migrateExit(",
                    ".dropExit(", ".stallExit(", ".shuffleExits(", ".simulateNetworkChange(",
                ] {
                    #expect(!text.contains(call), "\(file.lastPathComponent) calls \(call)")
                }
            }
        }
        #expect(100 < count)
    }

    @Test func theScreenKeepsTheLogsAndTheReadout() throws {
        let screen = try Self.source(Self.screen)
        for part in [
            "\"Export all logs (raw)\"", "\"Export redacted logs\"", "\"Choose logs…\"",
            "\"Log detail\"", "\"Control connections\"",
            "measurementsSection", "exitsSection", "reliabilityStore.refresh()",
        ] {
            #expect(screen.contains(part), "the developer screen lost \(part)")
        }
        // two controls stay, both about diagnosis: the log detail's stepper and
        // the address family's row
        #expect(screen.components(separatedBy: "Stepper(").count == 2)
        #expect(!screen.contains("Toggle("))
        #expect(!screen.contains("TextField("))
    }
}
