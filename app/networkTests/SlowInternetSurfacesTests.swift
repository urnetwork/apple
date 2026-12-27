//
//  SlowInternetSurfacesTests.swift
//  networkTests
//
//  Where a slow connection shows (apple/DELAY.md §1): the tunnel extension's
//  notification, the pill on the connect screen and the pill on the dashboard
//  widget. There is no Live Activity: iOS lets only the running app update
//  one, so it would show an old state once the app is suspended. These read
//  the sources, since no unit test can see another target's code.
//

import Foundation
import Testing
@testable import URnetwork

struct SlowInternetSurfacesTests {

    // …/apple/app/networkTests/SlowInternetSurfacesTests.swift -> …/apple/app
    private static let appRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: appRoot.appendingPathComponent(path), encoding: .utf8)
    }

    /// The Swift sources and property lists of every shipped target.
    private static func shippedFiles() throws -> [URL] {
        var files: [URL] = []
        for target in ["network", "extension", "widgets"] {
            let enumerator = try #require(FileManager.default.enumerator(
                at: appRoot.appendingPathComponent(target),
                includingPropertiesForKeys: nil
            ))
            for case let file as URL in enumerator where ["swift", "plist"].contains(file.pathExtension) {
                files.append(file)
            }
        }
        files.append(appRoot.appendingPathComponent("URnetwork-Info.plist"))
        return files
    }

    @Test func noTargetHasALiveActivity() throws {
        let files = try Self.shippedFiles()
        #expect(100 < files.count)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for name in ["import ActivityKit", "ActivityConfiguration(", "NSSupportsLiveActivities"] {
                #expect(!text.contains(name), "\(file.lastPathComponent) has \(name)")
            }
        }
        let project = try Self.source("app.xcodeproj/project.pbxproj")
        #expect(!project.contains("NSSupportsLiveActivities"))
        #expect(!project.contains("TransportDelayActivityPresenter"))
    }

    @Test func theNotificationAndThePillsStay() throws {
        let controller = try Self.source("extension/TransportDelayActivityController.swift")
        #expect(controller.contains("UNNotificationRequest("))
        #expect(controller.contains("localized(\"URnetwork is still connected\")"))
        #expect(controller.contains("TransportDelaySnapshotStore.save(snapshot)"))
        let provider = try Self.source("extension/PacketTunnelProvider.swift")
        #expect(provider.contains("transportDelayActivity.start()"))
        #expect(provider.contains("transportDelayActivity.tunnelStarted()"))
        #expect(provider.contains("transportDelayActivity?.tunnelStopped()"))
        let connect = try Self.source("network/Main/Connect/ConnectView-iOS.swift")
        #expect(connect.contains("SlowInternetPillOverlay("))
        let dashboard = try Self.source("widgets/Dashboard/DashboardView.swift")
        #expect(dashboard.contains("DashboardSlowInternetPill(pill: slowInternet)"))
    }

    // the switch keeps the key it was first saved under: a new key would turn
    // the notification back on for everyone who turned it off
    @Test func theNotifySwitchKeepsItsKey() {
        #expect(TransportDelayLiveActivitySetting.key == "network.ur.transport-delay.live-activity")
    }
}
