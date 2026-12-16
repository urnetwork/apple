import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Buy data on the direct download (ConnectViewModel.buyDataAroundConnection,
/// SPEC D3 addendum, owner 2026-12-15: "Disconnect first, say so"). At the
/// data limit a running connection holds all of its traffic in the tunnel
/// until the user disconnects, so ur.io/buy-data cannot load through it: a
/// requested connection is dropped before the page opens, and nothing
/// reconnects after it. With none requested the page opens at once, and
/// nothing reaches the sdk. With the kill switch on and a tunnel there or
/// coming, a disconnect would leave the tunnel dropping the page's traffic,
/// so nothing is dropped and nothing opens (SPEC D3 addendum 2).
///
/// The sdk's commands are fakes and the view model the real one, set up as
/// PurchaseAroundConnectionTests sets it up. Nothing waits on time.
@MainActor
@Suite(.serialized)
struct BuyDataAroundConnectionTests {

    private static let now = Date(timeIntervalSince1970: 1_000_000)

    /// The view model on a fake device whose sdk reports `status`, and the
    /// list the commands and the page's opening go to, in order.
    private static func model(
        status: ConnectionStatus?,
        rpcUp: Bool = true,
        tunnelStarted: Bool = false,
        killSwitchOn: Bool = false
    ) -> (ConnectViewModel, PurchaseAroundConnectionTests.Events) {
        let events = PurchaseAroundConnectionTests.Events()
        let sdkStatus = PurchaseAroundConnectionTests.SdkStatus(status)
        let model = ConnectViewModel()
        model.now = { now }
        model.loadCachedBalance = {
            WidgetBalanceSnapshot(
                updatedAt: now,
                startBalanceByteCount: 1024,
                balanceByteCount: 0,
                openTransferByteCount: 0,
                isPro: true
            )
        }
        model.performConnectCommand = { command, _, _ in
            events.append(command == .disconnect ? "disconnect" : "connect")
            sdkStatus.rawValue = command.startStatus.rawValue
        }
        model.readConnectionStatus = { sdkStatus.rawValue }
        model.killSwitchOn = { killSwitchOn }
        let device = ConnectTapStateTests.FakeDevice(location: nil, tunnelStarted: tunnelStarted)
        device.remoteConnected = rpcUp
        model.setup(api: nil, device: device, connectViewController: nil)
        return (model, events)
    }

    @Test func aRequestedConnectionIsDroppedBeforeThePageOpens() async {
        for status in [ConnectionStatus.connecting, .destinationSet, .connected, .connectFailed] {
            let (model, events) = Self.model(status: status)
            var statusAtTheOpen: ConnectionStatus?
            #expect(model.buyDataNextStep == .disconnectThenOpen, "\(status)")
            let step = await model.buyDataAroundConnection {
                statusAtTheOpen = model.connectionStatus
                events.append("open")
            }
            await model.connectCommandsSettled()
            #expect(step == .disconnectThenOpen, "\(status)")
            // the disconnect reached the sdk first, and nothing reconnects
            #expect(events.all == ["disconnect", "open"], "\(status)")
            #expect(statusAtTheOpen == .disconnected, "\(status)")
            #expect(model.connectionStatus == .disconnected, "\(status)")
        }
    }

    @Test func notConnectedOpensThePageAtOnce() async {
        for rpcUp in [true, false] {
            let (model, events) = Self.model(status: .disconnected, rpcUp: rpcUp)
            let step = await model.buyDataAroundConnection {
                events.append("open")
            }
            await model.connectCommandsSettled()
            #expect(step == .open, "rpcUp \(rpcUp)")
            #expect(events.all == ["open"], "rpcUp \(rpcUp)")
        }
    }

    // MARK: the kill switch (SPEC D3 addendum 2)

    @Test func aKillSwitchThatIsOnDropsNothingAndOpensNothing() async {
        for status in [ConnectionStatus.connecting, .destinationSet, .connected, .connectFailed] {
            let (model, events) = Self.model(status: status, killSwitchOn: true)
            #expect(model.buyDataNextStep == .killSwitchBlocks, "\(status)")
            let step = await model.buyDataAroundConnection {
                events.append("open")
            }
            await model.connectCommandsSettled()
            #expect(step == .killSwitchBlocks, "\(status)")
            #expect(events.all.isEmpty, "\(status)")
            #expect(model.connectionStatus == status, "\(status)")
        }
    }

    /// With no connection requested the kill switch still runs the tunnel and
    /// drops what it captures, so the page can't load either.
    @Test func aKillSwitchWithTheTunnelUpAndNoConnectionOpensNothing() async {
        let (model, events) = Self.model(status: .disconnected, tunnelStarted: true, killSwitchOn: true)
        await model.connectCommandsSettled()
        #expect(model.tunnelConnected)
        let step = await model.buyDataAroundConnection {
            events.append("open")
        }
        #expect(step == .killSwitchBlocks)
        #expect(events.all.isEmpty)
    }

    /// With no tunnel and no connection nothing stands in the page's way.
    @Test func aKillSwitchWithNoTunnelAndNoConnectionOpensThePage() async {
        let (model, events) = Self.model(status: .disconnected, rpcUp: false, killSwitchOn: true)
        await model.connectCommandsSettled()
        #expect(!model.tunnelConnected)
        let step = await model.buyDataAroundConnection {
            events.append("open")
        }
        #expect(step == .open)
        #expect(events.all == ["open"])
    }

    /// The rule the sheet's lines and the tap share.
    @Test func aDisconnectThatNeverSettlesOpensThePageAfterTheWait() async {
        // SPEC P3: at most buyDataDisconnectWait (10 s), then the page anyway
        #expect(OutOfDataUpsell.buyDataDisconnectWait == 10)
        let (model, events) = Self.model(status: .connected)
        let release = DispatchSemaphore(value: 0)
        let perform = model.performConnectCommand
        model.performConnectCommand = { command, controller, device in
            perform(command, controller, device)
            // the sdk call never returns until the test lets it
            release.wait()
        }
        model.buyDataDisconnectWait = 0.2
        let started = Date()
        let step = await model.buyDataAroundConnection {
            events.append("open")
        }
        #expect(step == .disconnectThenOpen)
        #expect(events.all == ["disconnect", "open"])
        #expect(Date().timeIntervalSince(started) < 5)
        release.signal()
        await model.connectCommandsSettled()
    }

    @Test func theStepFollowsTheConnectionTheTunnelAndTheKillSwitch() {
        for tunnelRunning in [false, true] {
            #expect(buyDataStep(connectionStatus: nil, tunnelRunning: tunnelRunning, killSwitchOn: false) == .open)
            #expect(buyDataStep(connectionStatus: .disconnected, tunnelRunning: tunnelRunning, killSwitchOn: false) == .open)
        }
        #expect(buyDataStep(connectionStatus: .disconnected, tunnelRunning: false, killSwitchOn: true) == .open)
        #expect(buyDataStep(connectionStatus: .disconnected, tunnelRunning: true, killSwitchOn: true) == .killSwitchBlocks)
        for status in [ConnectionStatus.connecting, .destinationSet, .connected, .connectFailed] {
            #expect(buyDataStep(connectionStatus: status, tunnelRunning: false, killSwitchOn: false) == .disconnectThenOpen, "\(status)")
            #expect(buyDataStep(connectionStatus: status, tunnelRunning: true, killSwitchOn: false) == .disconnectThenOpen, "\(status)")
            #expect(buyDataStep(connectionStatus: status, tunnelRunning: false, killSwitchOn: true) == .killSwitchBlocks, "\(status)")
        }
    }
}
