//
//  TunnelLocalAddressesTests.swift
//  networkTests
//
//  What a Mac tells the sdk that it uses outside the tunnel: all of it, or
//  nothing, since a gateway left out would be routed into the tunnel.
//

#if os(macOS)
import Foundation
import Testing

struct TunnelLocalAddressesTests {
    private static let store: [String: [String: Any]] = [
        "State:/Network/Service/ONE/IPv4": ["InterfaceName": "en0", "Router": "192.0.2.1", "Addresses": ["192.0.2.7"]],
        "State:/Network/Service/ONE/IPv6": ["InterfaceName": "en0", "Router": "fe80::1%en0"],
        "State:/Network/Service/ONE/DNS": ["ServerAddresses": ["192.0.2.53", "192.0.2.1"]],
        "State:/Network/Service/VPN/IPv4": ["InterfaceName": "utun4", "Router": "198.51.100.1"],
        "State:/Network/Service/VPN/DNS": ["ServerAddresses": ["198.51.100.53"]],
    ]
    private static let interfaces = [
        (name: "lo0", address: "127.0.0.1"), (name: "en0", address: "192.0.2.7"), (name: "en0", address: "fe80::7%en0"),
        (name: "utun4", address: "198.51.100.7"),
    ]

    @Test func allThreeAreToldWithoutTheTunnelsOwn() {
        let addresses = TunnelLocalAddresses.all(
            interfaces: Self.interfaces, services: TunnelLocalAddresses.services(Self.store)
        )
        #expect(Set(addresses ?? []) == ["192.0.2.7", "fe80::7", "192.0.2.1", "fe80::1", "192.0.2.53"])
        #expect(addresses?.count == 5)
    }

    @Test(arguments: ["IPv4", "DNS"])
    func withoutOneOfThemNothingIsTold(_ missing: String) {
        var store = Self.store
        store["State:/Network/Service/ONE/\(missing)"]?["Router"] = nil
        store["State:/Network/Service/ONE/\(missing)"]?["ServerAddresses"] = nil
        store["State:/Network/Service/ONE/IPv6"]?["Router"] = nil
        #expect(TunnelLocalAddresses.all(
            interfaces: Self.interfaces, services: TunnelLocalAddresses.services(store)
        ) == nil)
        #expect(TunnelLocalAddresses.all(interfaces: [], services: TunnelLocalAddresses.services(Self.store)) == nil)
    }
}
#endif
