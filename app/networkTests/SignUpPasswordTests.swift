//
//  SignUpPasswordTests.swift
//  networkTests
//
//  A person who signs up on Wi-Fi and enters the code on mobile data keeps
//  their password: the sdk sends it with the code, and it is gone when the
//  step is (sdk api_sign_up_password.go, whose tests hold the sending). The
//  server ended it before, and the app didn't say so.
//

import XCTest
import URnetworkSdk
@testable import URnetwork

@MainActor
final class SignUpPasswordTests: XCTestCase {

    private func step() -> CreateNetworkVerifyView.ViewModel {
        let model = CreateNetworkVerifyView.ViewModel(api: SdkApi(), userAuth: "test@example.invalid", sendNotice: .sent)
        model.otp = "123456"
        return model
    }

    private func signedIn(passwordRetired: Bool) -> SdkAuthVerifyResult {
        let network = SdkAuthVerifyResultNetwork()
        network.byJwt = "synthetic-verify-admin"
        let result = SdkAuthVerifyResult()
        result.network = network
        result.passwordRetired = passwordRetired
        return result
    }

    // the step sends no password of its own: the sdk adds the one it holds
    func testTheStepHoldsNoPassword() async {
        var password: String?
        _ = await step().submit(send: { _, args, callback in
            password = args.password
            callback.result(self.signedIn(passwordRetired: false), err: nil)
        })
        XCTAssertEqual(password, "")
    }

    func testLeavingTheStepDropsThePasswordOnItsApi() {
        var drops = 0
        step().leave(drop: { _ in drops += 1 })
        XCTAssertEqual(drops, 1)
        // no api, nothing held
        CreateNetworkVerifyView.ViewModel(api: nil, userAuth: "test@example.invalid", sendNotice: .sent)
            .leave(drop: { _ in drops += 1 })
        XCTAssertEqual(drops, 1)
    }

    func testARetiredPasswordIsSaidAfterTheSignIn() async {
        for retired in [false, true] {
            let model = step()
            let result = await model.submit(send: { _, _, callback in
                callback.result(self.signedIn(passwordRetired: retired), err: nil)
            })
            guard case .success = result else {
                return XCTFail("the right code did not sign in")
            }
            XCTAssertEqual(model.passwordRetired, retired)
        }
    }
}
