//
//  SupportDeviceLogsTests.swift
//  networkTests
//

import Testing
@testable import URnetwork

/// This device's logs beside the pictures of a message to support.
struct SupportDeviceLogsTests {
    private let picture = SupportScreen.File(id: "p", name: "a.png", path: "a.png", byteCount: 1)
    private let logs = SupportScreen.File(
        id: "device_logs", name: "device-logs.txt", path: "device-logs-1.txt", byteCount: 2, isDeviceLogs: true
    )

    /// The logs are no picture, and the pictures' switch isn't theirs.
    @Test func theLogsGoByTheirOwnSwitch() {
        var attached = SupportScreen.Attachments(files: [picture, logs], areFilesChecked: false)
        #expect(attached.pictures.map(\.id) == ["p"])
        #expect(attached.going.map(\.id) == ["device_logs"])
        attached.areFilesChecked = true
        #expect(attached.going.map(\.id) == ["p", "device_logs"])
    }
}
