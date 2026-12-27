//
//  AdvancedSettingsEditorTests.swift
//  networkTests
//
//  The provider steppers' touch size, read from the source: the view tree
//  needs a device.
//

import Foundation
import Testing

struct AdvancedSettingsEditorTests {

    // …/apple/app/networkTests/AdvancedSettingsEditorTests.swift -> …/apple/app
    private static let appRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    /// Minus and plus sit side by side, so each is a full 44 pt: at 40 by 36 a
    /// tap near the edge took the other one.
    @Test func theStepperButtonsAreFortyFourPointsEachWay() throws {
        let editor = try String(
            contentsOf: Self.appRoot.appendingPathComponent("network/Main/Connect/AdvancedSettings/AdvancedSettingsEditor.swift"),
            encoding: .utf8
        )
        #expect(editor.components(separatedBy: ".frame(width: 44, height: 44)").count == 3)
        #expect(!editor.contains(".frame(width: 40, height: 36)"))
    }
}
