//
//  ManageDevicesListTests.swift
//  networkTests
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// The words over a list of devices of any size.
struct ManageDevicesListTests {
    private func state(_ change: (inout ManageDevicesState) -> Void) -> ManageDevicesState {
        var state = ManageDevicesState()
        change(&state)
        return state
    }

    @Test func aCountThatEndsEarlySaysSo() {
        let whole = state { $0.totalCount = 40; $0.connectedCount = 3 }
        let more = state { $0.totalCount = 40; $0.connectedCount = 3; $0.countsMore = true }
        #expect(ManageDevicesLabels.all(whole) != ManageDevicesLabels.all(more))
        #expect(ManageDevicesLabels.connected(whole) != ManageDevicesLabels.connected(more))
    }

    /// The number of hits stands only over a search that found some.
    @Test func hitsAreCountedOnlyWhereSomethingWasSearched() {
        #expect(ManageDevicesLabels.matches(state { $0.matchCount = 40 }) == nil)
        #expect(ManageDevicesLabels.matches(state { $0.search = "mac"; $0.matchCount = 4 }) != nil)
        #expect(ManageDevicesLabels.matches(state {
            $0.search = "mac"
            $0.emptyId = SdkManageDevicesEmptyNoMatch
        }) == nil)
    }

    @Test func anEmptyListSaysWhy() throws {
        #expect(ManageDevicesLabels.empty(state { _ in }) == nil)
        let noMatch = try #require(ManageDevicesLabels.empty(state {
            $0.search = "mac"
            $0.emptyId = SdkManageDevicesEmptyNoMatch
        }))
        #expect(noMatch.contains("mac"))
        #expect(ManageDevicesLabels.empty(state { $0.emptyId = SdkManageDevicesEmptyNoneConnected })
            != ManageDevicesLabels.empty(state { $0.emptyId = SdkManageDevicesEmptyNoDevices }))
    }
}
