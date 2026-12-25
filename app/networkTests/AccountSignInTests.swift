//
//  AccountSignInTests.swift
//  networkTests
//

import Foundation
import URnetworkSdk
import XCTest
@testable import URnetwork

/// Signing in to the account beside a device that stays signed in: what the
/// sdk answered is what the page does, and a sign-out ends it.
@MainActor
final class AccountSignInTests: XCTestCase {

    private var directory: URL!
    private var spaces: SdkNetworkSpaceManager!
    private var space: SdkNetworkSpace!
    private var manager: DeviceManager!

    override func setUpWithError() throws {
        _ = SdkSetExtenderNetworkClientEnabled(false)
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("account-sign-in-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        spaces = try XCTUnwrap(SdkNewNetworkSpaceManager(directory.path))
        let values = SdkNetworkSpaceValues()
        values.apiUrl = "https://api.account-sign-in.example"
        values.platformUrl = "wss://connect.account-sign-in.example"
        space = try XCTUnwrap(spaces.updateNetworkSpaceValues(
            SdkNewNetworkSpaceKey("account-sign-in.example", "test"), values: values
        ))
        manager = DeviceManager(startupMode: .production, automaticallyInitialize: false)
        manager.setActiveNetworkSpace(space)
    }

    override func tearDown() {
        manager.clearDevice()
        spaces.close()
        try? FileManager.default.removeItem(at: directory)
    }

    private func begin() throws -> NetworkLoginRequest {
        try XCTUnwrap(NetworkLoginContext(manager: manager, origin: manager.networkLoginOrigin).begin())
    }

    func testEachAnswerIsWhatThePageDoes() async throws {
        let ends: [(String, AccountSignInEnd)] = [
            (SdkAccountSignInKept, .kept),
            (SdkAccountSignInOtherAccount, .otherAccount),
            (SdkAccountSignInNotUsable, .failed),
            (SdkAccountSignInNotStored, .failed),
        ]
        for (outcome, want) in ends {
            let origin = manager.networkLoginOrigin
            let end = await manager.keepAccountSignIn(.existing("synthetic-account"), request: try begin()) { _, jwt in
                XCTAssertEqual(jwt, "synthetic-account")
                XCTAssertFalse(Thread.isMainThread)
                return outcome
            }
            XCTAssertEqual(end, want)
            // the page closes on a kept one alone, and says every other
            XCTAssertEqual(end.message == nil, want == .kept)
            // no sign-in replaced this device's: another try starts at once
            XCTAssertTrue(manager.networkLoginOrigin === origin)
            XCTAssertNotNil(manager.beginNetworkLoginRequest(origin: origin))
        }
    }

    func testOneRequestIsKeptOnceAndALaterOneTakesItsPlace() async throws {
        let first = try begin()
        let second = try begin()
        let replaced = await manager.keepAccountSignIn(.existing("synthetic-account"), request: first) { _, _ in
            XCTFail("a replaced sign-in was kept")
            return SdkAccountSignInKept
        }
        XCTAssertEqual(replaced, .retired)
        let kept = await manager.keepAccountSignIn(.existing("synthetic-account"), request: second) { _, _ in SdkAccountSignInKept }
        XCTAssertEqual(kept, .kept)
        let again = await manager.keepAccountSignIn(.existing("synthetic-account"), request: second) { _, _ in
            XCTFail("one sign-in was kept twice")
            return SdkAccountSignInKept
        }
        XCTAssertEqual(again, .retired)
    }

    /// This device isn't signed in, so the sdk itself keeps nothing.
    func testTheSdkKeepsNothingBesideNoDevice() async throws {
        let end = await manager.keepAccountSignIn(.existing("synthetic-account"), request: try begin())
        XCTAssertEqual(end, .failed)
        XCTAssertEqual(manager.api?.getByJwt(), "")
    }

    func testNoAccountIsMadeThere() {
        XCTAssertTrue(LoginInitialNavigationPath.createInstant.makesAccount)
        XCTAssertTrue(LoginInitialNavigationPath.createNetwork(SdkAuthLoginArgs()).makesAccount)
        for path in [LoginInitialNavigationPath.password("a"), .resetPassword("a"), .seedphrase, .authCode] {
            XCTAssertFalse(path.makesAccount)
        }
    }
}
