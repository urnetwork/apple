import Foundation
import Testing
@testable import URnetwork

/// Whether a start connect may start is the sdk's start gate's
/// (connect_start_gate.go, tested in the sdk; owner 2026-12-08: "Fix now,
/// through the SDK"). What is left here: which status counts as a requested
/// connection, and the widget extension's stand-in, which runs without the
/// SDK: a start is refused only on an App Group balance read in the last
/// minute with nothing left (urnetwork/android#483).
struct StartConnectPolicyTests {

    private static let now = Date(timeIntervalSince1970: 1_000_000)
    private static let gib: Int64 = 1024 * 1024 * 1024

    private static func balance(
        _ balanceByteCount: Int64,
        openTransferByteCount: Int64 = 0,
        isPro: Bool = false,
        age: TimeInterval = 0
    ) -> WidgetBalanceSnapshot {
        WidgetBalanceSnapshot(
            updatedAt: now.addingTimeInterval(-age),
            startBalanceByteCount: gib,
            balanceByteCount: balanceByteCount,
            openTransferByteCount: openTransferByteCount,
            isPro: isPro
        )
    }

    @Test func nothingRequestedIsAStartAndAnyRequestIsAlreadyConnected() {
        #expect(connectAttempt(connectionStatus: nil) == .start)
        #expect(connectAttempt(connectionStatus: .disconnected) == .start)
        for status in [ConnectionStatus.connecting, .destinationSet, .connected] {
            #expect(connectAttempt(connectionStatus: status) == .alreadyConnected)
        }
    }

    // MARK: quick connect (Control Center control, widget)

    @Test func quickConnectOnAnEmptyAccountDoesNotStartTheTunnel() {
        #expect(quickConnectDecision(on: true, tunnelActive: false, cachedBalance: Self.balance(0, age: 5), now: Self.now) == .upgrade)
    }

    /// The widget extension cannot fetch: a stale or missing balance allows
    /// the start, like a failed fetch in the app.
    @Test func quickConnectOnAStaleBalanceProceeds() {
        #expect(quickConnectDecision(on: true, tunnelActive: false, cachedBalance: Self.balance(0, age: 61), now: Self.now) == .connect)
        #expect(quickConnectDecision(on: true, tunnelActive: false, cachedBalance: nil, now: Self.now) == .connect)
    }

    @Test func quickConnectNeverRefusesARunningTunnelOrATurnOff() {
        for balanceByteCount: Int64 in [-1, 0, 1] {
            let balance = Self.balance(balanceByteCount)
            #expect(quickConnectDecision(on: true, tunnelActive: true, cachedBalance: balance, now: Self.now) == .connect)
            for tunnelActive in [false, true] {
                #expect(quickConnectDecision(on: false, tunnelActive: tunnelActive, cachedBalance: balance, now: Self.now) == .connect)
            }
        }
    }
}
