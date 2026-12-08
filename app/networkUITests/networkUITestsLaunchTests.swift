//
//  networkUITestsLaunchTests.swift
//  networkUITests
//
//  Created by brien on 11/18/24.
//

import XCTest

final class networkUITestsLaunchTests: XCTestCase {

    override class var runsForEachTargetApplicationUIConfiguration: Bool {
        true
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunch() throws {
        let app = XCUIApplication()
        // no crash report dialog (CrashReportPrompt.uiTestLaunchArgument)
        app.launchArguments.append("--urnetwork-ui-test")
        app.launch()

        // Insert steps here to perform after app launch but before taking a screenshot,
        // such as logging into a test account or navigating somewhere in the app

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Launch Screen"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
