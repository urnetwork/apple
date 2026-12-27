//
//  SidecarSendTimeTests.swift
//  networkTests
//

#if os(iOS)

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// How long a mail that is being sent works on after the person left the app.
struct SidecarSendTimeTests {

    @Test func twoSecondsOfTheSystemsTimeAreKeptBack() {
        #expect(SidecarAppConnection.budgetMillis(SdkSidecarAppWindowSend, remaining: 30) == 28_000)
        #expect(SidecarAppConnection.budgetMillis(SdkSidecarAppWindowSend, remaining: 2.5) == 500)
    }

    @Test func itIsNeverLongerThanTheLimit() {
        #expect(SidecarAppConnection.budgetMillis(SdkSidecarAppWindowSend, remaining: 172) == 170_000)
        #expect(SidecarAppConnection.budgetMillis(SdkSidecarAppWindowSend, remaining: 600) == 170_000)
        // what iOS says while the app is still in front
        #expect(SidecarAppConnection.budgetMillis(SdkSidecarAppWindowSend, remaining: .greatestFiniteMagnitude) == 170_000)
        #expect(SidecarAppConnection.budgetMillis(SdkSidecarAppWindowSend, remaining: .infinity) == 170_000)
    }

    /// 0 would end a window in the sdk, so none is asked for then.
    @Test func withNoTimeLeftThereIsNone() {
        #expect(SidecarAppConnection.budgetMillis(SdkSidecarAppWindowSend, remaining: 2) == 0)
        #expect(SidecarAppConnection.budgetMillis(SdkSidecarAppWindowSend, remaining: 0) == 0)
    }
}

#endif
