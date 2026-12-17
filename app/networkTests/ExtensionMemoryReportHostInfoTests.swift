//
//  ExtensionMemoryReportHostInfoTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * The packet tunnel extension's part of the sdk's memory report
 * (ExtensionMemoryReportHostInfo): the one JSON object the sdk reads, with
 * the field names it reads (sdk memoryReportHost), -1 for a byte count that
 * could not be read, and the release name, os version and network as the
 * app's own lines name them.
 */
struct ExtensionMemoryReportHostInfoTests {

    private static func object(_ json: String) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: Data(json.utf8))
        return try #require(object as? [String: Any])
    }

    @Test func theJsonHasTheFieldsTheSdkReads() throws {
        let info = ExtensionMemoryReportHostInfo(
            appVersion: "2026.12.16-1126789500",
            osVersion: "18.2.1",
            deviceModel: "iPhone15,2",
            network: "wifi",
            lastStopReason: "user-disabled (1)",
            footprintByteCount: 33_554_432,
            kernelPeakByteCount: 47_185_920,
            limitRemainingByteCount: 5_242_880
        )
        let object = try Self.object(info.json)
        #expect(object["app_version"] as? String == "2026.12.16-1126789500")
        #expect(object["os_version"] as? String == "18.2.1")
        #expect(object["device_model"] as? String == "iPhone15,2")
        #expect(object["network"] as? String == "wifi")
        #expect(object["last_stop_reason"] as? String == "user-disabled (1)")
        #expect((object["footprint_bytes"] as? NSNumber)?.int64Value == 33_554_432)
        #expect((object["kernel_peak_bytes"] as? NSNumber)?.int64Value == 47_185_920)
        #expect((object["limit_remaining_bytes"] as? NSNumber)?.int64Value == 5_242_880)
        #expect(object.count == 8)
    }

    /// A footprint read that failed goes as -1, which the sdk reads as
    /// unavailable, never as a zero footprint.
    @Test func anUnreadByteCountIsMinusOne() throws {
        let info = ExtensionMemoryReportHostInfo(
            appVersion: "",
            osVersion: "",
            deviceModel: "",
            network: "",
            lastStopReason: "",
            footprintByteCount: nil,
            kernelPeakByteCount: nil,
            limitRemainingByteCount: nil
        )
        let object = try Self.object(info.json)
        for key in ["footprint_bytes", "kernel_peak_bytes", "limit_remaining_bytes"] {
            #expect((object[key] as? NSNumber)?.int64Value == -1)
        }
    }

    @Test func theReleaseNameIsTheApps() {
        #expect(ExtensionMemoryReportHostInfo.appVersion(shortVersion: "2026.12.16", buildVersion: "1126789500") == "2026.12.16-1126789500")
        #expect(ExtensionMemoryReportHostInfo.appVersion(shortVersion: " 2026.12.16 ", buildVersion: "") == "2026.12.16")
        #expect(ExtensionMemoryReportHostInfo.appVersion(shortVersion: nil, buildVersion: "1126789500") == "")
        // the app's own name for the same bundle values
        #expect(
            ExtensionMemoryReportHostInfo.appVersion(shortVersion: "2026.12.16", buildVersion: "1126789500")
                == AppClientInfo.appVersion(shortVersion: "2026.12.16", buildVersion: "1126789500")
        )
    }

    @Test func theOsVersionLeavesOutAZeroPatch() {
        #expect(ExtensionMemoryReportHostInfo.osVersion(OperatingSystemVersion(majorVersion: 18, minorVersion: 2, patchVersion: 1)) == "18.2.1")
        #expect(ExtensionMemoryReportHostInfo.osVersion(OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0)) == "26.0")
    }

    @Test func theNetworkNamesTheInterfaceKinds() {
        #expect(ExtensionMemoryReportHostInfo.network(interfaceNames: ["wifi"]) == "wifi")
        #expect(ExtensionMemoryReportHostInfo.network(interfaceNames: ["wifi", "cellular"]) == "wifi,cellular")
        // the same kinds in another order, or twice, are the same network
        #expect(ExtensionMemoryReportHostInfo.network(interfaceNames: ["cellular", "wifi", "wifi"]) == "wifi,cellular")
        #expect(ExtensionMemoryReportHostInfo.network(interfaceNames: []) == "none")
        #expect(!ExtensionMemoryReportHostInfo.hardwareModelIdentifier().isEmpty)
    }

    @Test func theStateKeepsTheLastValues() {
        let state = ExtensionMemoryReportHostState()
        let empty = state.snapshot()
        #expect(empty.network.isEmpty && empty.lastStopReason.isEmpty)
        // the first network is no switch; another one is, the same one is not
        #expect(!state.setNetwork("wifi"))
        #expect(!state.setNetwork("wifi"))
        #expect(state.setNetwork("cellular"))
        state.setLastStopReason("superseded (2)")
        let snapshot = state.snapshot()
        #expect(snapshot.network == "cellular")
        #expect(snapshot.lastStopReason == "superseded (2)")
    }

    // …/apple/app/networkTests/ExtensionMemoryReportHostInfoTests.swift -> …/apple/app
    private static let appRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    /// The extension starts the report before its first memory sample, names
    /// each session's device, reports network switches and stop reasons, and
    /// writes the report when the app asks it to flush before reading the
    /// logs. Read from the source: the extension target is not linked into
    /// the tests.
    @Test func theExtensionWiresTheReport() throws {
        let provider = try String(
            contentsOf: Self.appRoot.appendingPathComponent("extension/PacketTunnelProvider.swift"),
            encoding: .utf8
        )
        let start = try #require(provider.range(of: "SdkStartExtensionMemoryReport(ExtensionMemoryReportHost.shared)"))
        let monitor = try #require(provider.range(of: "memoryMonitor = ExtensionMemoryMonitor(logger: logger)"))
        #expect(start.upperBound <= monitor.lowerBound)
        #expect(provider.contains("SdkSetExtensionMemoryReportDevice(device)"))
        #expect(provider.contains("if ExtensionMemoryReportHost.shared.state.setNetwork(network) {"))
        #expect(provider.contains("self?.memoryMonitor?.sample(event: \"network-changed\")"))
        #expect(provider.contains("ExtensionMemoryReportHost.shared.state.setLastStopReason("))
        let flushWrite = try #require(provider.range(of: "SdkWriteExtensionMemoryReport(\"flush-logs\")"))
        let flushMessage = try #require(provider.range(of: "== flushLogsProviderMessage {"))
        #expect(flushMessage.upperBound <= flushWrite.lowerBound)
    }
}
