//
//  BridgeSignInTests.swift
//  networkTests
//

import Testing
@testable import URnetwork

/// When the sign-in page of a public name has something to save.
struct BridgeSignInTests {

    @Test func paymentsThatStillEndCanBeSavedWithoutAnEdit() {
        #expect(!BridgeSignInScreen().hasSave)
        #expect(BridgeSignInScreen(isEdited: true).hasSave)
        #expect(BridgeSignInScreen(isEndingCharges: true).hasSave)
    }
}
