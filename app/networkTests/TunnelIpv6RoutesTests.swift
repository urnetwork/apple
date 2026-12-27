//
//  TunnelIpv6RoutesTests.swift
//  networkTests
//

import Foundation
import Testing

/// The sdk's excluded routes (sdk tunnel_local_routes.go), which the packet
/// tunnel reads at runtime through SdkGetTunnelExcludedRoutesIpv4 and
/// SdkGetTunnelExcludedRoutesIpv6. This bundle does not link the sdk, so the
/// tests read this copy; the Go root test test-tunnel-local-routes_test.go
/// keeps it equal to the sdk's list, and so does build.sh, with the sdk's
/// tools/localroutescopy.
enum TunnelRouteFixtures {
    static let sdkExcludedRoutesIpv4 = [
        "10.0.0.0/8",
        "172.16.0.0/12",
        "192.168.0.0/16",
        "100.64.0.0/10",
        "169.254.0.0/16",
        "224.0.0.0/4",
        "255.255.255.255/32",
    ]

    static let sdkExcludedRoutesIpv6 = [
        "fe80::/10",
        "fc00::/7",
        "ff00::/8",
    ]

    /// Whether the tunnel installed from the sdk's lists leaves an address
    /// literal of either family off the tunnel.
    static func excluded(_ address: String) -> Bool {
        tunnelIpv4Routes(sdkExcludedRoutesIpv4).contains { tunnelIpv4RouteContains($0, address) }
            || tunnelIpv6Routes(sdkExcludedRoutesIpv6).contains { tunnelIpv6RouteContains($0, address) }
    }
}

/**
 * The tunnel's excluded routes, as parsed from the sdk's list, and the
 * settings signature. The route helpers are compiled into this bundle from
 * the extension sources, so what is checked here is what the packet tunnel
 * installs.
 */
struct TunnelIpv6RoutesTests {

    @Test func theSdkListParsesToEveryLocalDestination() {
        #expect(tunnelIpv4Routes(TunnelRouteFixtures.sdkExcludedRoutesIpv4) == [
            TunnelIpv4Route(address: "10.0.0.0", prefixLength: 8),
            TunnelIpv4Route(address: "172.16.0.0", prefixLength: 12),
            TunnelIpv4Route(address: "192.168.0.0", prefixLength: 16),
            TunnelIpv4Route(address: "100.64.0.0", prefixLength: 10),
            TunnelIpv4Route(address: "169.254.0.0", prefixLength: 16),
            TunnelIpv4Route(address: "224.0.0.0", prefixLength: 4),
            TunnelIpv4Route(address: "255.255.255.255", prefixLength: 32),
        ])
        #expect(tunnelIpv6Routes(TunnelRouteFixtures.sdkExcludedRoutesIpv6) == [
            TunnelIpv6Route(address: "fe80::", prefixLength: 10),
            TunnelIpv6Route(address: "fc00::", prefixLength: 7),
            TunnelIpv6Route(address: "ff00::", prefixLength: 8),
        ])
    }

    @Test func subnetMasksSpellThePrefixLength() {
        let masks = [0: "0.0.0.0", 4: "240.0.0.0", 8: "255.0.0.0", 12: "255.240.0.0", 16: "255.255.0.0", 31: "255.255.255.254", 32: "255.255.255.255"]
        for (prefixLength, mask) in masks {
            #expect(TunnelIpv4Route(address: "0.0.0.0", prefixLength: prefixLength).subnetMask == mask)
        }
    }

    // The sdk's list is canonical; anything else is dropped, never guessed.
    @Test func malformedEntriesAreDropped() {
        #expect(tunnelIpv4Routes([
            "10.0.0.1/8", "10.0.0.0/33", "10.0.0.0", "10.0.0.0/", "10.0.0.0/+8", "10.0.0.0/08",
            "10.0.0.0/8/8", "010.0.0.0/8", "10.0.0/8", "fe80::/10", "", "/8",
        ]).isEmpty)
        #expect(tunnelIpv6Routes([
            "fe80::1/10", "fe80::/129", "fe80::", "fe80::%en0/10", "fe80::/ 10", "10.0.0.0/8", "",
            "FE80::/10", "fe80:0::/10",
        ]).isEmpty)
        #expect(tunnelIpv4Routes(["0.0.0.0/0", "bad", "192.0.2.0/24"]) == [
            TunnelIpv4Route(address: "0.0.0.0", prefixLength: 0),
            TunnelIpv4Route(address: "192.0.2.0", prefixLength: 24),
        ])
    }

    // iOS rejects an excluded route to loopback on every settings apply
    // ("IPv6Route Destination address in loopback", "failed to add an IPv6
    // route"), and loopback never routes to the tunnel, so the parsers drop
    // one even if the list ever names it.
    @Test func noExclusionCoversLoopback() {
        #expect(!TunnelRouteFixtures.excluded("::1"))
        #expect(!TunnelRouteFixtures.excluded("127.0.0.1"))
        #expect(tunnelIpv6Routes(["::1/128"]).isEmpty)
        #expect(tunnelIpv4Routes(["127.0.0.0/8", "127.0.0.1/32"]).isEmpty)
    }

    @Test func localAddressesBypassTheTunnel() {
        for address in [
            "10.1.2.3",                     // a private network
            "172.31.255.254",
            "192.168.1.1",                  // a home router
            "100.64.0.1",                   // the shared address space: a carrier's nat
            "100.127.255.254",
            "169.254.1.1",                  // a self-assigned link
            "224.0.0.251",                  // mdns
            "239.255.255.250",              // ssdp
            "255.255.255.255",              // the limited broadcast address
            "fe80::1",                      // link-local
            "febf:ffff::1",                 // the top of fe80::/10
            "fc00::1",                      // ULA
            "fd12:3456:789a::1",            // a home network's ULA
            "fd00:7572:6e65:1234::abcd",    // the tunnel interface's own ULA /48
            "ff02::1",                      // multicast
            "ff02::fb",
            "ff05::1:3",
        ] {
            #expect(TunnelRouteFixtures.excluded(address), "\(address) must bypass the tunnel")
        }
    }

    @Test func routableAddressesGoThroughTheTunnel() {
        for address in [
            "65.49.70.65",                  // the tunnel's own resolver address
            "203.0.113.1",                  // a public destination (documentation address)
            "100.63.255.255",               // just below 100.64.0.0/10
            "100.128.0.0",                  // just above 100.64.0.0/10
            "169.255.0.1",                  // just above 169.254.0.0/16
            "172.32.0.1",                   // just above 172.16.0.0/12
            "223.255.255.255",              // just below multicast
            "255.255.255.254",              // just below the broadcast address
            "2001:db8::1",                  // public destinations (documentation addresses)
            "2001:db8:ffff::200e",
            "2001:db8::65:49:70:65",        // the tunnel's own IPv6 resolver address
            "fec0::1",                      // deprecated site-local, just above fe80::/10
            "::",                           // unspecified
            "::ffff:10.0.0.1",              // v4-mapped: not an IPv6 exclusion (the v4 routes decide)
            "64:ff9b::a00:1",               // NAT64
        ] {
            #expect(!TunnelRouteFixtures.excluded(address), "\(address) must go through the tunnel")
        }
    }

    @Test func routeContainmentHonorsThePrefixLength() {
        let route = TunnelIpv6Route(address: "2001:db8::", prefixLength: 32)
        #expect(tunnelIpv6RouteContains(route, "2001:db8:ffff::1"))
        #expect(!tunnelIpv6RouteContains(route, "2001:db9::1"))
        #expect(tunnelIpv6RouteContains(TunnelIpv6Route(address: "::", prefixLength: 0), "2001:db9::1"))
        #expect(!tunnelIpv6RouteContains(route, "not an address"))
        #expect(!tunnelIpv6RouteContains(TunnelIpv6Route(address: "2001:db8::", prefixLength: 129), "2001:db8::1"))
        let routeIpv4 = TunnelIpv4Route(address: "192.0.2.0", prefixLength: 24)
        #expect(tunnelIpv4RouteContains(routeIpv4, "192.0.2.255"))
        #expect(!tunnelIpv4RouteContains(routeIpv4, "192.0.3.0"))
        #expect(tunnelIpv4RouteContains(TunnelIpv4Route(address: "0.0.0.0", prefixLength: 0), "198.51.100.1"))
        #expect(!tunnelIpv4RouteContains(routeIpv4, "2001:db8::1"))
        #expect(!tunnelIpv4RouteContains(TunnelIpv4Route(address: "192.0.2.0", prefixLength: 33), "192.0.2.1"))
    }

    @Test func neRoutesMirrorTheExclusions() {
        let routesIpv4 = tunnelIpv4Routes(TunnelRouteFixtures.sdkExcludedRoutesIpv4).map { $0.neRoute }
        #expect(routesIpv4.map { $0.destinationAddress } == ["10.0.0.0", "172.16.0.0", "192.168.0.0", "100.64.0.0", "169.254.0.0", "224.0.0.0", "255.255.255.255"])
        #expect(routesIpv4.map { $0.destinationSubnetMask } == ["255.0.0.0", "255.240.0.0", "255.255.0.0", "255.192.0.0", "255.255.0.0", "240.0.0.0", "255.255.255.255"])
        let routesIpv6 = tunnelIpv6Routes(TunnelRouteFixtures.sdkExcludedRoutesIpv6).map { $0.neRoute }
        #expect(routesIpv6.map { $0.destinationAddress } == ["fe80::", "fc00::", "ff00::"])
        #expect(routesIpv6.map { $0.destinationNetworkPrefixLength.intValue } == [10, 7, 8])
    }

    // Every input that changes the applied settings changes the signature, and
    // the same inputs always give the same signature.
    @Test func signatureCoversEveryInput() {
        #expect(
            tunnelNetworkSettingsSignature(
                ipv4Address: "10.1.2.3", ipv6Address: nil, dnsServers: [], mtu: 1280, bridgeRoutes: ["100.64.0.2/32"]
            ) != tunnelNetworkSettingsSignature(ipv4Address: "10.1.2.3", ipv6Address: nil, dnsServers: [], mtu: 1280)
        )
        let base = tunnelNetworkSettingsSignature(
            ipv4Address: "10.1.2.3",
            ipv6Address: "fd00:7572:6e65:1::1",
            dnsServers: ["65.49.70.65", "2001:db8::65:49:70:65"],
            mtu: 1420
        )
        #expect(base == "v4=10.1.2.3|v6=fd00:7572:6e65:1::1|dns=65.49.70.65,2001:db8::65:49:70:65|mtu=1420")
        #expect(base == tunnelNetworkSettingsSignature(
            ipv4Address: "10.1.2.3",
            ipv6Address: "fd00:7572:6e65:1::1",
            dnsServers: ["65.49.70.65", "2001:db8::65:49:70:65"],
            mtu: 1420
        ))
        #expect(base != tunnelNetworkSettingsSignature(ipv4Address: "10.1.2.4", ipv6Address: "fd00:7572:6e65:1::1", dnsServers: ["65.49.70.65", "2001:db8::65:49:70:65"], mtu: 1420))
        #expect(base != tunnelNetworkSettingsSignature(ipv4Address: "10.1.2.3", ipv6Address: "fd00:7572:6e65:1::2", dnsServers: ["65.49.70.65", "2001:db8::65:49:70:65"], mtu: 1420))
        #expect(base != tunnelNetworkSettingsSignature(ipv4Address: "10.1.2.3", ipv6Address: nil, dnsServers: ["65.49.70.65", "2001:db8::65:49:70:65"], mtu: 1420))
        #expect(base != tunnelNetworkSettingsSignature(ipv4Address: "10.1.2.3", ipv6Address: "fd00:7572:6e65:1::1", dnsServers: ["65.49.70.65"], mtu: 1420))
        #expect(base != tunnelNetworkSettingsSignature(ipv4Address: "10.1.2.3", ipv6Address: "fd00:7572:6e65:1::1", dnsServers: ["65.49.70.65", "2001:db8::65:49:70:65"], mtu: 1280))
        #expect(base != tunnelNetworkSettingsSignature(ipv4Address: "10.1.2.3", ipv6Address: "fd00:7572:6e65:1::1", dnsServers: ["65.49.70.65", "2001:db8::65:49:70:65"], mtu: 1420, capture: false))
    }

    // A tunnel up only to provide installs no routes, and switching to or from
    // it re-applies the settings.
    @Test func signatureSpellsATunnelThatTakesNoTrafficAsRoutesOff() {
        let signature = tunnelNetworkSettingsSignature(ipv4Address: "10.1.2.3", ipv6Address: "fd00:7572:6e65:1::1", dnsServers: [], mtu: 1280, capture: false)
        #expect(signature == "v4=10.1.2.3|v6=fd00:7572:6e65:1::1|dns=|mtu=1280|routes=off")
    }

    @Test func signatureSpellsAMissingIpv6InterfaceAsOff() {
        let signature = tunnelNetworkSettingsSignature(ipv4Address: "10.1.2.3", ipv6Address: nil, dnsServers: [], mtu: 1420)
        #expect(signature == "v4=10.1.2.3|v6=off|dns=|mtu=1420")
    }
}
