//
//  SidecarSendTimeTests.swift
//  networkTests
//

#if os(iOS)

import Foundation
import Testing
@testable import URnetwork

/// How long a mail that is being sent works on after the person left the app.
struct SidecarSendTimeTests {

    @Test func twoSecondsOfTheSystemsTimeAreKeptBack() {
        #expect(SidecarAppConnection.sendBudgetMillis(remaining: 30) == 28_000)
        #expect(SidecarAppConnection.sendBudgetMillis(remaining: 2.5) == 500)
    }

    @Test func itIsNeverLongerThanTheLimit() {
        #expect(SidecarAppConnection.sendBudgetMillis(remaining: 172) == 170_000)
        #expect(SidecarAppConnection.sendBudgetMillis(remaining: 600) == 170_000)
        // what iOS says while the app is still in front
        #expect(SidecarAppConnection.sendBudgetMillis(remaining: .greatestFiniteMagnitude) == 170_000)
        #expect(SidecarAppConnection.sendBudgetMillis(remaining: .infinity) == 170_000)
    }

    /// 0 would end a window in the sdk, so none is asked for then.
    @Test func withNoTimeLeftThereIsNone() {
        #expect(SidecarAppConnection.sendBudgetMillis(remaining: 2) == 0)
        #expect(SidecarAppConnection.sendBudgetMillis(remaining: 0) == 0)
    }
}

#endif
