//
//  HoldTrafficWhileConnectedTests.swift
//  networkTests
//
//  Connected apps hold traffic until a provider is available (connect
//  CODESTYLE.md; owner rule 2026-12-16). On Apple the tunnel holds the traffic
//  while it is up: its default routes take everything but the local
//  destinations, and the sdk refuses what no provider can carry. The traffic
//  took the ordinary route only when the app itself stopped a connected tunnel
//  to recover or reconfigure it, until the next start applied its settings.
//  These tests pin that the app no longer does: a tunnel that holds the
//  traffic is recovered and reconfigured inside the running extension, and
//  only the user's Disconnect stops it. The kill switch still decides only a
//  tunnel that is not running.
//

import Foundation
import Testing
@testable import URnetwork

struct HoldTrafficWhileConnectedTests {

    // MARK: what holds the traffic

    @Test func aConnectionOrTheKillSwitchTakesTheTraffic() {
        #expect(VPNDesiredState(connectEnabled: true).capturesTraffic)
        #expect(VPNDesiredState(routeLocal: false).capturesTraffic)
        #expect(VPNDesiredState(connectEnabled: true, routeLocal: false).capturesTraffic)
        // up only to provide, the tunnel takes none of the device's traffic
        // (sdk DeviceLocal.TunnelCapturesTraffic), and is restarted as before
        #expect(!VPNDesiredState(provideEnabled: true).capturesTraffic)
        #expect(!VPNDesiredState().capturesTraffic)
    }

    // Connecting holds too since the owner's decision of 2026-12-16: a
    // connect's start applies its routes first (early capture), and its start
    // is never stopped under it.
    @Test func onlyAnUpOrStartingTunnelThatTakesTheTrafficHoldsIt() {
        for state in [VPNTunnelConnectionState.connected, .reasserting, .connecting] {
            #expect(vpnTunnelHoldsTraffic(connectionState: state, capturesTraffic: true))
            #expect(!vpnTunnelHoldsTraffic(connectionState: state, capturesTraffic: false))
        }
        // not running: the kill switch decides
        for state in [VPNTunnelConnectionState.invalid, .disconnected, .disconnecting] {
            #expect(!vpnTunnelHoldsTraffic(connectionState: state, capturesTraffic: true))
        }
        #expect(vpnTunnelStartInFlight(.connecting))
        for state in [VPNTunnelConnectionState.connected, .reasserting, .invalid, .disconnected, .disconnecting] {
            #expect(!vpnTunnelStartInFlight(state))
        }
    }

    // MARK: the health check

    // Until 2026-12-16 every unhealthy tunnel past its grace went to the
    // profile's recovery (restartCurrentProfileInPlace), which turned Connect
    // On Demand off, stopped the tunnel and started it again: the traffic left
    // in the clear meanwhile.
    @Test func anUnhealthyTunnelThatHoldsTheTrafficIsReconnectedInPlace() {
        #expect(vpnUnhealthyTunnelAction(expectedStarted: true, recovering: false, holdsTraffic: true) == .reconnectInPlace)
        #expect(vpnUnhealthyTunnelAction(expectedStarted: true, recovering: true, holdsTraffic: true) == .keepWaiting)
        #expect(vpnUnhealthyTunnelAction(expectedStarted: true, recovering: true, holdsTraffic: false) == .keepWaiting)
        // not holding: restarted, as before
        #expect(vpnUnhealthyTunnelAction(expectedStarted: true, recovering: false, holdsTraffic: false) == .recover)
        // a tunnel still up after the user's disconnect is stopped
        #expect(vpnUnhealthyTunnelAction(expectedStarted: false, recovering: false, holdsTraffic: true) == .recover)
    }

    /// The health check's decisions for one connected tunnel, a second at a
    /// time, as VPNManager.waitForRecoverableTunnelHealth makes them.
    private struct HealthCheckRun {
        let settings = VPNManagerSettings()
        var deadline: Date
        var recoveringSince: Date?
        var lastReconnectAt: Date?
        var stops = 0
        var reconnects: [Date] = []

        init(start: Date) {
            deadline = start.addingTimeInterval(VPNManagerSettings().tunnelCheckTimeout)
        }

        mutating func check(
            now: Date,
            desired: VPNDesiredState,
            state: VPNTunnelConnectionState,
            rpcConnected: Bool,
            requiresProvider: Bool,
            providerCount: Int,
            windowFailed: Bool
        ) {
            let satisfied = vpnTunnelHealthIsSatisfied(
                expectedStarted: true,
                connectionState: state,
                rpcConnected: rpcConnected,
                sdkTunnelStarted: rpcConnected,
                requiresProvider: requiresProvider,
                providerCount: providerCount
            )
            if satisfied {
                recoveringSince = nil
                lastReconnectAt = nil
                return
            }
            let inProgress = vpnTunnelRecoveryInProgress(
                connectionState: state,
                rpcConnected: rpcConnected,
                sdkTunnelStarted: rpcConnected,
                requiresProvider: requiresProvider,
                windowTargetSize: 4,
                windowFailed: windowFailed
            )
            if inProgress && recoveringSince == nil {
                recoveringSince = now
            }
            guard now >= deadline else {
                return
            }
            let recovering = inProgress
                && (recoveringSince.map { now.timeIntervalSince($0) < settings.recoveryPatience } ?? false)
            switch vpnUnhealthyTunnelAction(
                expectedStarted: true,
                recovering: recovering,
                holdsTraffic: vpnTunnelHoldsTraffic(connectionState: state, capturesTraffic: desired.capturesTraffic)
            ) {
            case .keepWaiting:
                break
            case .reconnectInPlace:
                recoveringSince = nil
                let schedule = vpnInPlaceReconnectSchedule(
                    lastReconnectAt: lastReconnectAt,
                    now: now,
                    interval: settings.reconnectInPlaceInterval
                )
                if schedule.reconnectNow {
                    lastReconnectAt = now
                    reconnects.append(now)
                }
                deadline = schedule.next
            case .recover:
                stops += 1
                // a restart begins a new grace window
                deadline = now.addingTimeInterval(settings.tunnelCheckTimeout)
            }
        }
    }

    /// Ten minutes of a connected session whose window has no provider: lost
    /// mid-session (forming, never latching failed) and then failed. The
    /// tunnel is never stopped, so its routes never go and nothing the user
    /// sends takes the ordinary route; it is reconnected in place, at most
    /// once per interval.
    @Test func aConnectedSessionWithNoProviderIsNeverStopped() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var run = HealthCheckRun(start: start)
        for second in 0..<600 {
            run.check(
                now: start.addingTimeInterval(TimeInterval(second)),
                desired: VPNDesiredState(connectEnabled: true),
                // an extension with no provider reports reasserting
                state: .reasserting,
                rpcConnected: true,
                requiresProvider: true,
                providerCount: 0,
                windowFailed: 300 <= second
            )
        }
        #expect(run.stops == 0)
        #expect(2 <= run.reconnects.count)
        for (earlier, later) in zip(run.reconnects, run.reconnects.dropFirst()) {
            #expect(run.settings.reconnectInPlaceInterval <= later.timeIntervalSince(earlier))
        }
    }

    /// The app's device rpc to a connected tunnel is down, so the app cannot
    /// see inside it: the tunnel still holds the traffic, and it is asked to
    /// open its rpc again, never stopped.
    @Test func aConnectedTunnelTheAppCannotReachIsNeverStopped() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var run = HealthCheckRun(start: start)
        for second in 0..<300 {
            run.check(
                now: start.addingTimeInterval(TimeInterval(second)),
                desired: VPNDesiredState(connectEnabled: true),
                state: .connected,
                rpcConnected: false,
                requiresProvider: false,
                providerCount: 0,
                windowFailed: false
            )
        }
        #expect(run.stops == 0)
        #expect(!run.reconnects.isEmpty)
    }

    /// A connect whose start has not finished past the grace (owner
    /// 2026-12-16): it is reconnected in place, never stopped and started
    /// again. Until then it was restarted at the grace deadline.
    @Test func aConnectingTunnelIsNeverStopped() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var run = HealthCheckRun(start: start)
        for second in 0..<180 {
            run.check(
                now: start.addingTimeInterval(TimeInterval(second)),
                desired: VPNDesiredState(connectEnabled: true),
                state: .connecting,
                rpcConnected: false,
                requiresProvider: false,
                providerCount: 0,
                windowFailed: false
            )
        }
        #expect(run.stops == 0)
        #expect(!run.reconnects.isEmpty)
    }

    /// The kill switch with no connection holds the traffic too (it blocks
    /// it): an unreachable tunnel is reconnected in place, not stopped.
    @Test func theKillSwitchTunnelIsNeverStoppedEither() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var run = HealthCheckRun(start: start)
        for second in 0..<300 {
            run.check(
                now: start.addingTimeInterval(TimeInterval(second)),
                desired: VPNDesiredState(routeLocal: false),
                state: .connected,
                rpcConnected: false,
                requiresProvider: false,
                providerCount: 0,
                windowFailed: false
            )
        }
        #expect(run.stops == 0)
    }

    /// A tunnel up only to provide takes no traffic, so the old recovery
    /// stands: it is restarted.
    @Test func aProvideOnlyTunnelIsStillRestarted() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var run = HealthCheckRun(start: start)
        for second in 0..<60 {
            run.check(
                now: start.addingTimeInterval(TimeInterval(second)),
                desired: VPNDesiredState(provideEnabled: true),
                state: .connected,
                rpcConnected: false,
                requiresProvider: false,
                providerCount: 0,
                windowFailed: false
            )
        }
        #expect(0 < run.stops)
        #expect(run.reconnects.isEmpty)
    }

    @Test func inPlaceReconnectsArePaced() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let first = vpnInPlaceReconnectSchedule(lastReconnectAt: nil, now: now, interval: 30)
        #expect(first.reconnectNow)
        #expect(first.next == now.addingTimeInterval(30))
        let soon = vpnInPlaceReconnectSchedule(lastReconnectAt: now, now: now.addingTimeInterval(10), interval: 30)
        #expect(!soon.reconnectNow)
        #expect(soon.next == now.addingTimeInterval(30))
        let due = vpnInPlaceReconnectSchedule(lastReconnectAt: now, now: now.addingTimeInterval(30), interval: 30)
        #expect(due.reconnectNow)
        #expect(due.next == now.addingTimeInterval(60))
        #expect(vpnInPlaceReconnectSchedule(lastReconnectAt: now, now: now, interval: 0).reconnectNow)
    }

    @Test func theIntervalComesFromTheSettings() {
        let settings = VPNManagerSettings()
        #expect(settings.reconnectInPlaceInterval == 30)
        #expect(0 < settings.inPlaceMessageTimeout)
    }

    // MARK: the start

    // Until 2026-12-16 a reset skipped adoption and restarted the profile
    // (vpnRunningTunnelAdoptionIndex(reset: true) is nil, still pinned by
    // VPNReconciliationSupportTests.runningTunnelAdoptionDoesNotBypassExplicitReset).
    // A tunnel that holds the traffic is adopted instead.
    @Test func aResetAdoptsATunnelThatHoldsTheTraffic() {
        let identity = testIdentity()
        for state in [VPNTunnelConnectionState.connected, .reasserting] {
            #expect(decide(reset: true, captures: true, [(state, identity)], desired: identity) == .adopt(0))
        }
    }

    @Test func aResetAdoptsAConnectingTunnelThatHoldsTheTraffic() {
        let identity = testIdentity()
        #expect(decide(reset: true, captures: true, [(.connecting, identity)], desired: identity) == .adopt(0))
    }

    @Test func aResetStillRestartsATunnelThatDoesNotHoldTheTraffic() {
        let identity = testIdentity()
        #expect(decide(reset: true, captures: true, [(.disconnected, identity)], desired: identity) == .restart)
        #expect(decide(reset: true, captures: false, [(.connected, identity)], desired: identity) == .restart)
        #expect(decide(reset: true, captures: false, [(.connecting, identity)], desired: identity) == .restart)
    }

    @Test func anOrdinaryStartAdoptsAsBefore() {
        let identity = testIdentity()
        #expect(decide(reset: false, captures: true, [(.connected, identity)], desired: identity) == .adopt(0))
        #expect(decide(reset: false, captures: false, [(.connected, identity)], desired: identity) == .adopt(0))
        #expect(decide(reset: false, captures: true, [(.connecting, identity)], desired: identity) == .adopt(0))
        #expect(decide(reset: false, captures: true, [(.disconnected, identity)], desired: identity) == .restart)
        #expect(decide(reset: false, captures: true, [], desired: identity) == .restart)
    }

    // Until 2026-12-16 a running tunnel whose profile carried another rpc
    // session or network space was stopped and installed again.
    @Test func anotherSessionOrNetworkSpaceIsReconfiguredInPlace() {
        let identity = testIdentity()
        let otherRpc = VPNTunnelConfigurationIdentity(
            rpcListenHostPort: "127.0.0.1:12001",
            rpcServerPemSha256: "server-b",
            rpcClientPem: "client-b",
            networkSpaceJson: identity.networkSpaceJson,
            instanceId: identity.instanceId
        )
        let otherSpace = VPNTunnelConfigurationIdentity(
            rpcListenHostPort: identity.rpcListenHostPort,
            rpcServerPemSha256: identity.rpcServerPemSha256,
            rpcClientPem: identity.rpcClientPem,
            networkSpaceJson: "{\"env\":\"test\",\"store\":\"b\"}",
            instanceId: identity.instanceId
        )
        for installed in [otherRpc, otherSpace] {
            for reset in [false, true] {
                #expect(decide(reset: reset, captures: true, [(.connected, installed)], desired: identity) == .reconfigureInPlace(0))
            }
            // not holding the traffic: installed again, as before
            #expect(decide(reset: false, captures: false, [(.connected, installed)], desired: identity) == .restart)
            // a start in flight is left to finish, then reconfigured
            #expect(decide(reset: false, captures: true, [(.connecting, installed)], desired: identity) == .keep(0))
        }
    }

    // The tunnel left from another sign-in was stopped and installed again
    // until the owner's decision of 2026-12-16; its session is now replaced
    // inside the running extension, with the routes kept.
    @Test func anotherSignInsTunnelIsRestartedInPlace() {
        let identity = testIdentity()
        let otherInstance = VPNTunnelConfigurationIdentity(
            rpcListenHostPort: identity.rpcListenHostPort,
            rpcServerPemSha256: identity.rpcServerPemSha256,
            rpcClientPem: identity.rpcClientPem,
            networkSpaceJson: identity.networkSpaceJson,
            instanceId: "instance-b"
        )
        for state in [VPNTunnelConnectionState.connected, .reasserting] {
            for reset in [false, true] {
                #expect(decide(reset: reset, captures: true, [(state, otherInstance)], desired: identity) == .restartSessionInPlace(0))
                #expect(decide(reset: reset, captures: true, [(state, nil)], desired: identity) == .restartSessionInPlace(0))
            }
        }
        // its start still running: left to finish
        #expect(decide(reset: false, captures: true, [(.connecting, otherInstance)], desired: identity) == .keep(0))
        // held by the kill switch alone: kept, since the new device would not
        // know the kill switch before the app's sync
        #expect(vpnRunningTunnelDecision(
            reset: false,
            syncRejected: false,
            capturesTraffic: true,
            connectEnabled: false,
            candidates: [(connectionState: .connected, identity: Optional(otherInstance))],
            desiredIdentity: identity
        ) == .keep(0))
        // not holding the traffic: installed again, as before
        #expect(decide(reset: false, captures: false, [(.connected, otherInstance)], desired: identity) == .restart)
    }

    // A tunnel that rejected this app's rpc sync (an older extension) was
    // stopped and replaced until the owner's decision of 2026-12-16; it now
    // keeps holding the traffic until the user disconnects.
    @Test func aTunnelThatRejectedTheSyncKeepsHolding() {
        let identity = testIdentity()
        for state in [VPNTunnelConnectionState.connected, .reasserting, .connecting] {
            for reset in [false, true] {
                #expect(vpnRunningTunnelDecision(
                    reset: reset,
                    syncRejected: true,
                    capturesTraffic: true,
                    candidates: [(connectionState: state, identity: Optional(identity))],
                    desiredIdentity: identity
                ) == .keep(0))
            }
        }
        // a tunnel up only to provide holds nothing, and is replaced as before
        #expect(vpnRunningTunnelDecision(
            reset: true,
            syncRejected: true,
            capturesTraffic: false,
            candidates: [(connectionState: .connected, identity: Optional(identity))],
            desiredIdentity: identity
        ) == .restart)
    }

    @Test func aHeldTunnelTheAppHasNoSessionForIsKept() {
        let identity = testIdentity()
        #expect(decide(reset: true, captures: true, [(.reasserting, identity)], desired: nil) == .keep(0))
        #expect(decide(reset: false, captures: false, [(.connected, identity)], desired: nil) == .restart)
    }

    @Test func theHeldTunnelIsTheConnectedOne() {
        let identity = testIdentity()
        let otherRpc = VPNTunnelConfigurationIdentity(
            rpcListenHostPort: "127.0.0.1:12001",
            rpcServerPemSha256: "server-b",
            rpcClientPem: "client-b",
            networkSpaceJson: identity.networkSpaceJson,
            instanceId: identity.instanceId
        )
        #expect(decide(
            reset: true,
            captures: true,
            [(.disconnected, identity), (.reasserting, otherRpc), (.connected, otherRpc)],
            desired: identity
        ) == .reconfigureInPlace(2))
    }

    // MARK: the provider messages

    @Test func theRequestsRoundTrip() {
        for rpcUnreachable in [false, true] {
            let request = TunnelReconnectRequest(rpcUnreachable: rpcUnreachable)
            #expect(TunnelReconnectRequest.decode(request.encode()) == request)
            #expect(TunnelRpcSessionRequest.decode(request.encode()) == nil)
        }
        let session = TunnelRpcSessionRequest(
            instanceId: "instance",
            serverPem: "server-private",
            clientCertPem: "client-public",
            hostPort: "127.0.0.1:12000"
        )
        #expect(TunnelRpcSessionRequest.decode(session.encode()) == session)
        #expect(TunnelReconnectRequest.decode(session.encode()) == nil)
        let restart = TunnelSessionRestartRequest(providerConfiguration: [
            "by_jwt": "jwt", "instance_id": "instance", "network_space": "{}",
            "rpc_server_pem": "server-private", "rpc_client_pem": "client-public",
            "rpc_listen_hostport": "127.0.0.1:12000",
        ])
        #expect(TunnelSessionRestartRequest.decode(restart.encode()) == restart)
        #expect(TunnelRpcSessionRequest.decode(restart.encode()) == nil)
        #expect(TunnelReconnectRequest.decode(restart.encode()) == nil)
        #expect(TunnelSessionRestartRequest.decode(session.encode()) == nil)
    }

    @Test func theOtherProviderMessagesAreNotRequests() {
        for message in [
            Data("logout".utf8),
            Data("flush-logs".utf8),
            Data("client-identity".utf8),
            ProvidePowerModeMessage.encode(.defaultMode),
            Data(TunnelReconnectRequest.prefix.utf8),
            Data((TunnelReconnectRequest.prefix + "not json").utf8),
        ] {
            #expect(TunnelReconnectRequest.decode(message) == nil)
            #expect(TunnelRpcSessionRequest.decode(message) == nil)
            #expect(TunnelSessionRestartRequest.decode(message) == nil)
        }
    }

    // An extension that does not know a message echoes it back
    // (PacketTunnelProvider.handleAppMessage): that is no reply.
    @Test func anEchoIsNoReply() {
        #expect(TunnelInPlaceReply.decode(nil) == nil)
        #expect(TunnelInPlaceReply.decode(Data("ok".utf8)) == nil)
        #expect(TunnelInPlaceReply.decode(TunnelReconnectRequest(rpcUnreachable: true).encode()) == nil)
        for reply in [TunnelInPlaceReply.reconnecting, .rekeyed, .restarted, .noSession, .busy, .refused] {
            #expect(TunnelInPlaceReply.decode(reply.encode()) == reply)
        }
    }

    // MARK: the extension's side (extension/TunnelLocalStateIdentity.swift)

    @Test func theExtensionRebuildsOnlyAConnectionWithNoProvider() {
        // the window lost every provider: kicked and built again
        #expect(tunnelAppReconnectPlan(
            rpcUnreachable: false, connectIntended: true,
            destinationPresent: true, consumerPresent: true, providerCount: 0
        ) == TunnelAppReconnectPlan(kickTransports: true, rebuildConnection: true))
        // providers are there: the flows that work are left alone
        #expect(tunnelAppReconnectPlan(
            rpcUnreachable: false, connectIntended: true,
            destinationPresent: true, consumerPresent: true, providerCount: 3
        ) == TunnelAppReconnectPlan())
        // the intended destination has no consumer: rebuilt, as a wake does
        #expect(tunnelAppReconnectPlan(
            rpcUnreachable: false, connectIntended: true,
            destinationPresent: false, consumerPresent: false, providerCount: 0
        ) == TunnelAppReconnectPlan(restoreDestination: true))
        #expect(tunnelAppReconnectPlan(
            rpcUnreachable: false, connectIntended: true,
            destinationPresent: true, consumerPresent: false, providerCount: 0
        ) == TunnelAppReconnectPlan(restoreDestination: true))
        // the kill switch with no connection: nothing to rebuild, it blocks
        #expect(tunnelAppReconnectPlan(
            rpcUnreachable: false, connectIntended: false,
            destinationPresent: false, consumerPresent: false, providerCount: 0
        ) == TunnelAppReconnectPlan())
        // the app cannot reach the rpc: the listener is opened again, and
        // the data plane only if it needs it too
        #expect(tunnelAppReconnectPlan(
            rpcUnreachable: true, connectIntended: true,
            destinationPresent: true, consumerPresent: true, providerCount: 2
        ) == TunnelAppReconnectPlan(reopenRpc: true))
        #expect(tunnelAppReconnectPlan(
            rpcUnreachable: true, connectIntended: true,
            destinationPresent: true, consumerPresent: true, providerCount: 0
        ) == TunnelAppReconnectPlan(reopenRpc: true, kickTransports: true, rebuildConnection: true))
        // a connecting tunnel's start is still running: its transports are
        // kicked, nothing else is touched
        #expect(tunnelAppReconnectPlan(
            sessionStarted: false, rpcUnreachable: true, connectIntended: true,
            destinationPresent: false, consumerPresent: false, providerCount: 0
        ) == TunnelAppReconnectPlan(kickTransports: true))
    }

    @Test func theExtensionStartsOnlyACompleteSessionInPlace() {
        let complete = [
            "by_jwt": "jwt", "instance_id": "instance", "network_space": "{}",
            "rpc_server_pem": "server-private", "rpc_client_pem": "client-public",
            "rpc_listen_hostport": "127.0.0.1:12000",
        ]
        #expect(tunnelSessionRestartConfigurationIsServed(complete))
        for key in complete.keys {
            var missing = complete
            missing[key] = ""
            #expect(!tunnelSessionRestartConfigurationIsServed(missing), "served without \(key)")
            missing[key] = nil
            #expect(!tunnelSessionRestartConfigurationIsServed(missing), "served without \(key)")
        }
        var elsewhere = complete
        elsewhere["rpc_listen_hostport"] = "192.0.2.1:12000"
        #expect(!tunnelSessionRestartConfigurationIsServed(elsewhere))
    }

    // MARK: Capture at Connect (the extension's early capture)

    @Test func aConnectsStartCapturesBeforeItsDevice() {
        #expect(tunnelEarlyCaptureApplies(connectIntended: true, settingsAlreadyApplied: false))
        // a start that only provides, or the kill switch the device decides
        #expect(!tunnelEarlyCaptureApplies(connectIntended: false, settingsAlreadyApplied: false))
        // an in-place session restart keeps the settings already there
        #expect(!tunnelEarlyCaptureApplies(connectIntended: true, settingsAlreadyApplied: true))
        // with no capture plan yet, or one on a subnet that is local now, the
        // start captures with the sdk's defaults since 2026-12-18
        // (ConnectStartHoldTests)
    }

    @Test func theEarlySubnetAvoidsTheLocalNetworks() {
        #expect(tunnelEarlyCaptureSubnetIsFree(ipv4Address: "10.7.9.150", localNetworks: []))
        #expect(tunnelEarlyCaptureSubnetIsFree(ipv4Address: "10.7.9.150", localNetworks: ["10.7.10.2/24", "192.0.2.4/24"]))
        #expect(!tunnelEarlyCaptureSubnetIsFree(ipv4Address: "10.7.9.150", localNetworks: ["10.7.9.200/24"]))
        #expect(!tunnelEarlyCaptureSubnetIsFree(ipv4Address: "10.7.9.150", localNetworks: ["10.7.9.129/25"]))
        #expect(!tunnelEarlyCaptureSubnetIsFree(ipv4Address: "10.7.9.150", localNetworks: ["10.0.0.1/8"]))
        #expect(!tunnelEarlyCaptureSubnetIsFree(ipv4Address: "not-an-address", localNetworks: []))
        // malformed entries are skipped
        #expect(tunnelEarlyCaptureSubnetIsFree(ipv4Address: "10.7.9.150", localNetworks: ["junk", "10.7.9.1"]))
    }

    @Test func theEarlyCaptureInputsAreKept() throws {
        let defaults = try #require(UserDefaults(suiteName: "hold-traffic-early-capture-\(UUID().uuidString)"))
        #expect(TunnelEarlyCaptureStore.load(from: defaults) == nil)
        let inputs = TunnelEarlyCaptureInputs(
            ipv4Address: "10.7.9.150", ipv6Address: "fd00:7572:6e65::2",
            ipv6PrefixLength: 64, dnsServers: ["192.0.2.53", "2001:db8::53"]
        )
        TunnelEarlyCaptureStore.save(inputs, to: defaults)
        #expect(TunnelEarlyCaptureStore.load(from: defaults) == inputs)
        var moved = inputs
        moved.ipv4Address = "10.7.10.150"
        TunnelEarlyCaptureStore.save(moved, to: defaults)
        #expect(TunnelEarlyCaptureStore.load(from: defaults) == moved)
    }

    @Test func theExtensionServesOnlyItsOwnInstancesFullRpcSession() {
        func served(
            configured: String? = "instance",
            instance: String = "instance",
            server: String = "server-private",
            client: String = "client-public",
            hostPort: String = "127.0.0.1:12000"
        ) -> Bool {
            tunnelRpcSessionRequestIsServed(
                configuredInstanceId: configured,
                requestInstanceId: instance,
                serverPem: server,
                clientCertPem: client,
                hostPort: hostPort
            )
        }
        #expect(served())
        #expect(!served(instance: "instance-b"))
        #expect(!served(configured: nil))
        #expect(!served(configured: "", instance: ""))
        // never a session that would listen unencrypted or without mutual TLS
        #expect(!served(server: ""))
        #expect(!served(client: ""))
        // only on IPv4 loopback, on a real port
        #expect(!served(hostPort: "0.0.0.0:12000"))
        #expect(!served(hostPort: "192.0.2.1:12000"))
        #expect(!served(hostPort: "127.0.0.1:0"))
        #expect(!served(hostPort: "127.0.0.1:70000"))
        #expect(!served(hostPort: "127.0.0.1"))
    }

    // MARK: the wiring (the sources, since VPNManager and the provider need
    // NetworkExtension)

    @Test func theHealthCheckDecidesBeforeItRecovers() throws {
        let source = try Self.source("network/Shared/ViewModels/VPNManager.swift")
        let wait = try Self.section(source, from: "private func waitForRecoverableTunnelHealth(", to: "private func reconnectHeldTunnelInPlace(")
        try Self.expectInOrder(wait, [
            "let action = vpnUnhealthyTunnelAction(",
            "holdsTraffic: vpnTunnelHoldsTraffic(",
            "capturesTraffic: desiredState.capturesTraffic",
            "case .reconnectInPlace:",
            "nextDeadline = reconnectHeldTunnelInPlace(",
            "case .recover:",
            "requestVpnRecovery(",
        ])
        let reconnect = try Self.section(source, from: "private func reconnectHeldTunnelInPlace(", to: "private func sendInPlaceMessage(")
        #expect(reconnect.contains("TunnelReconnectRequest(rpcUnreachable: !snapshot.rpcConnected)"))
        for stop in ["stopVPNTunnel", "isOnDemandEnabled", "requestVpnRecovery", "requestVpnServiceUpdate", "prepareTunnelManagerForConfiguration"] {
            #expect(!reconnect.contains(stop), "the in-place reconnect reaches \(stop)")
        }
    }

    @Test func theStartDecidesBeforeItStops() throws {
        let source = try Self.source("network/Shared/ViewModels/VPNManager.swift")
        try Self.expectInOrder(source, [
            "let decision = vpnRunningTunnelDecision(",
            "syncRejected: syncRejectedTunnelHeld,",
            "capturesTraffic: desiredState.capturesTraffic,",
            "case .adopt(let adoptionIndex):",
            "case .reconfigureInPlace(let heldIndex):",
            "restartSession: false,",
            "case .restartSessionInPlace(let heldIndex):",
            "restartSession: true,",
            "case .keep(let heldIndex):",
            "case .restart:",
            "self.prepareTunnelManagerForConfiguration(",
        ])
        let reconfigure = try Self.section(source, from: "private func reconfigureHeldTunnelInPlace(", to: "private func tunnelProviderConfiguration(")
        for stop in ["stopVPNTunnel", "isOnDemandEnabled = false", "prepareTunnelManagerForConfiguration", "startVPNTunnel"] {
            #expect(!reconfigure.contains(stop), "the in-place reconfiguration reaches \(stop)")
        }
        // the extension takes the session before the profile names it
        try Self.expectInOrder(reconfigure, [
            "TunnelSessionRestartRequest(",
            "guard reply == .restarted else {",
            "saveAndAdopt()",
            "TunnelRpcSessionRequest(",
            "case .rekeyed:",
            "saveAndAdopt()",
            "case .noSession where self.desiredState.connectEnabled:",
            "restartSessionThenSave()",
        ])
        // a rejected sync holding the traffic is kept, not replaced
        let wait = try Self.section(source, from: "private func waitForRecoverableTunnelHealth(", to: "private func reconnectHeldTunnelInPlace(")
        try Self.expectInOrder(wait, [
            "if expectedStarted, !syncError.isEmpty {",
            "if vpnTunnelHoldsTraffic(",
            "syncRejectedTunnelHeld = true",
            "return",
            "requestVpnRecovery(",
        ])
    }

    @Test func theExtensionReconnectsWithoutTouchingItsRoutes() throws {
        let provider = try Self.source("extension/PacketTunnelProvider.swift")
        try Self.expectInOrder(provider, [
            "override func handleAppMessage(",
            "if let request = TunnelReconnectRequest.decode(messageData) {",
            "completionHandler?(reconnectInPlace(request).encode())",
            "if let request = TunnelRpcSessionRequest.decode(messageData) {",
            "completionHandler?(serveRpcSessionInPlace(request).encode())",
        ])
        let inPlace = try Self.section(provider, from: "private func reconnectInPlace(", to: "private func beginPacketReads(")
        for forbidden in [
            "setTunnelNetworkSettings", "applyTunnelNetworkSettings", "prepareTunnelSettingsSession",
            "cancelTunnelWithError", "stopPacketReads", "retireProviderSession", ".close()",
        ] {
            #expect(!inPlace.contains(forbidden), "the extension's in-place work reaches \(forbidden)")
        }
        #expect(inPlace.contains("tunnelAppReconnectPlan("))
        #expect(inPlace.contains("tunnelRpcSessionRequestIsServed("))
        // the session restart is NetworkExtension's own start, with the
        // configuration handed over, never while a start is in flight
        try Self.expectInOrder(inPlace, [
            "private func restartSessionInPlace(",
            "guard tunnelSessionRestartConfigurationIsServed(",
            "providerSessions.startupInFlight",
            "guard !stopping, !startInFlight else {",
            "startSession(",
        ])
    }

    @Test func theStartCapturesBeforeItsDeviceAndNetworkWork() throws {
        let provider = try Self.source("extension/PacketTunnelProvider.swift")
        // first in the session's start, before the client lease (macOS) and
        // the start that builds the device (owner 2026-12-18)
        let session = try Self.section(provider, from: "private func startSession(", to: "private func startTunnelHoldingClientLease(")
        try Self.expectInOrder(session, [
            "applyEarlyCaptureIfIntended(providerConfiguration: providerConfiguration)",
            "#if os(macOS)",
            "lease.acquire(",
            "self.startTunnelHoldingClientLease(",
        ])
        let start = try Self.section(provider, from: "private func startTunnelHoldingClientLease(", to: "let documentsPath = FileManager.default.urls(")
        #expect(!start.contains("applyEarlyCaptureIfIntended("))
        try Self.expectInOrder(start, [
            "guard let configuredByJwt = providerConfiguration[\"by_jwt\"] as? String else {",
            "guard let rpcListenHostPort = providerConfiguration[\"rpc_listen_hostport\"] as? String else {",
            "switch providerSessions.beginStartup(",
        ])
        // every settings apply, the early one included, is NetworkExtension's
        // one call, one at a time (comment lines aside: the provider keeps an
        // old call commented out)
        let code = provider.split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        #expect(code.components(separatedBy: ".setTunnelNetworkSettings(").count == 2)
        let serial = try Self.section(provider, from: "private func applyNextToNetworkExtension(", to: "private func applyEarlyCaptureIfIntended(")
        try Self.expectInOrder(serial, [
            "guard !networkExtensionApplyOutstanding",
            "networkExtensionApplyOutstanding = true",
            "self.setTunnelNetworkSettings(plan.settings)",
            "self.networkExtensionApplyOutstanding = false",
            "self.applyNextToNetworkExtension()",
        ])
        let early = try Self.section(provider, from: "private func applyEarlyCaptureIfIntended(", to: "private static func localIpv4Networks(")
        try Self.expectInOrder(early, [
            "let connectIntended = intent.map { $0.connect && $0.applies(to: owner) } ?? false",
            "guard tunnelEarlyCaptureApplies(",
            "let inputs = earlyCaptureInputs()",
            "self?.applyToNetworkExtension(plan)",
            "tunnelEarlyCaptureInputs(",
            "saved: TunnelEarlyCaptureStore.load(),",
            "defaultDnsServers: Self.tunnelDnsStandIns()",
            "capture: true,",
        ])
    }

    private func decide(
        reset: Bool,
        captures: Bool,
        _ candidates: [(VPNTunnelConnectionState, VPNTunnelConfigurationIdentity?)],
        desired: VPNTunnelConfigurationIdentity?
    ) -> VPNRunningTunnelDecision {
        vpnRunningTunnelDecision(
            reset: reset,
            syncRejected: false,
            capturesTraffic: captures,
            candidates: candidates.map { (connectionState: $0.0, identity: $0.1) },
            desiredIdentity: desired
        )
    }

    private func testIdentity() -> VPNTunnelConfigurationIdentity {
        VPNTunnelConfigurationIdentity(
            rpcListenHostPort: "127.0.0.1:12000",
            rpcServerPemSha256: "server",
            rpcClientPem: "client",
            networkSpaceJson: "{\"env\":\"test\"}",
            instanceId: "instance"
        )
    }

    private static func source(_ relative: String) throws -> String {
        let appRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: appRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    private struct MissingSource: Error, CustomStringConvertible {
        let description: String
    }

    private static func section(_ source: String, from: String, to: String) throws -> String {
        guard let start = source.range(of: from),
              let end = source.range(of: to, range: start.upperBound..<source.endIndex) else {
            throw MissingSource(description: "no \(from) … \(to)")
        }
        return String(source[start.lowerBound..<end.lowerBound])
    }

    private static func expectInOrder(_ source: String, _ needles: [String]) throws {
        var from = source.startIndex
        for needle in needles {
            let range = source.range(of: needle, range: from..<source.endIndex)
            #expect(range != nil, "missing, or out of order: \(needle)")
            if let range { from = range.upperBound }
        }
    }
}
