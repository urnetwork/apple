//
//  ApiEgressTests.swift
//  networkTests
//
//  The app's own API calls leave outside the tunnel (SPEC P20): while this
//  app's own tunnel is up, the sdk's sockets in the app bind to the first
//  physical interface the path lists, never the tunnel's own, and a change of
//  interface binds again; while it is off, nothing is bound.
//

import Foundation
import Network
import Testing
import URnetworkSdk
@testable import URnetwork

struct ApiEgressTests {

    @Test func theFirstPhysicalInterfaceIsBoundNeverTheTunnels() {
        // with the tunnel up the path lists its utun first
        #expect(apiEgressInterfaceIndex([
            ApiEgressCandidate(type: .other, index: 24),
            ApiEgressCandidate(type: .wifi, index: 14),
            ApiEgressCandidate(type: .cellular, index: 3),
        ]) == 14)
        #expect(apiEgressInterfaceIndex([
            ApiEgressCandidate(type: .other, index: 24),
            ApiEgressCandidate(type: .cellular, index: 3),
        ]) == 3)
        #expect(apiEgressInterfaceIndex([
            ApiEgressCandidate(type: .wiredEthernet, index: 6),
            ApiEgressCandidate(type: .wifi, index: 14),
        ]) == 6)
        // nothing physical: unbound, the routing table decides
        #expect(apiEgressInterfaceIndex([
            ApiEgressCandidate(type: .other, index: 24),
            ApiEgressCandidate(type: .loopback, index: 1),
        ]) == 0)
        #expect(apiEgressInterfaceIndex([]) == 0)
        #expect(apiEgressInterfaceIndex([ApiEgressCandidate(type: .wifi, index: 0)]) == 0)
    }

    @Test func theBindingFollowsTheNetworkWhileTheTunnelIsUp() {
        var bound: [Int] = []
        let binding = ApiEgressBinding(bind: { bound.append($0) })
        let wifi = ApiEgressCandidate(type: .wifi, index: 14)
        let tunnel = ApiEgressCandidate(type: .other, index: 24)
        binding.pathUpdated([wifi])
        // the VPN off: nothing bound, whatever the network
        #expect(bound.isEmpty)
        binding.tunnelStatusChanged(SdkAppProviderTunnelStatusConnecting)
        #expect(bound == [14])
        // the tunnel coming up changes nothing: the API stays on Wi-Fi
        binding.pathUpdated([tunnel, wifi])
        binding.tunnelStatusChanged(SdkAppProviderTunnelStatusConnected)
        #expect(bound == [14])
        // Wi-Fi gone: cellular
        binding.pathUpdated([tunnel, ApiEgressCandidate(type: .cellular, index: 3)])
        // no network at all: unbound
        binding.pathUpdated([tunnel])
        #expect(bound == [14, 3, 0])
        #expect(binding.boundIndex == 0)
    }

    @Test func nothingIsBoundWhileOurVpnIsOff() {
        // parity 2026-12-15: never step around another VPN the user runs
        var bound: [Int] = []
        let binding = ApiEgressBinding(bind: { bound.append($0) })
        let wifi = ApiEgressCandidate(type: .wifi, index: 14)
        let otherVpn = ApiEgressCandidate(type: .other, index: 30)
        binding.tunnelStatusChanged(SdkAppProviderTunnelStatusConnected)
        binding.pathUpdated([wifi])
        #expect(bound == [14])
        // our VPN stops (another VPN may be running): unbound
        binding.tunnelStatusChanged(SdkAppProviderTunnelStatusDisconnecting)
        #expect(bound == [14])
        binding.tunnelStatusChanged(SdkAppProviderTunnelStatusDisconnected)
        #expect(bound == [14, 0])
        binding.pathUpdated([otherVpn, wifi])
        #expect(bound == [14, 0])
        // an unread status keeps what was known
        binding.tunnelStatusChanged(SdkAppProviderTunnelStatusUnknown)
        #expect(bound == [14, 0])
        // no profile at all is off too
        binding.tunnelStatusChanged(SdkAppProviderTunnelStatusReasserting)
        binding.tunnelStatusChanged(SdkAppProviderTunnelStatusInvalid)
        #expect(bound == [14, 0, 14, 0])
    }

    @Test func theTunnelIsUpConnectingConnectedAndHeld() {
        #expect(apiEgressTunnelUp(SdkAppProviderTunnelStatusConnecting) == true)
        // held at the data limit and kept up by the kill switch read connected
        #expect(apiEgressTunnelUp(SdkAppProviderTunnelStatusConnected) == true)
        #expect(apiEgressTunnelUp(SdkAppProviderTunnelStatusReasserting) == true)
        #expect(apiEgressTunnelUp(SdkAppProviderTunnelStatusDisconnecting) == true)
        #expect(apiEgressTunnelUp(SdkAppProviderTunnelStatusDisconnected) == false)
        #expect(apiEgressTunnelUp(SdkAppProviderTunnelStatusInvalid) == false)
        #expect(apiEgressTunnelUp(SdkAppProviderTunnelStatusUnknown) == nil)
    }
}
