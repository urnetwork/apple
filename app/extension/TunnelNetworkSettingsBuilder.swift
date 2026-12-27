//
//  TunnelNetworkSettingsBuilder.swift
//  URnetworkVPN
//
//  The packet tunnel's NEPacketTunnelNetworkSettings, built from the plain
//  values the provider reads from the sdk and the device
//  (PacketTunnelProvider.makeTunnelNetworkSettingsPlan). Pure: no sdk calls
//  and no provider state, so the settings the tunnel applies are the ones the
//  Go root test test-tunnel-local-routes_test.go builds for every mode and
//  reads back from the real NetworkExtension. iOS, the App Store macOS
//  extension and the direct-download system extension all compile it from
//  this folder.
//

import Foundation
import NetworkExtension

/// What `tunnelNetworkSettings` built: the settings, and for each family the
/// entries of the sdk's list its route parser could not read, which the
/// provider logs. A plan that does not capture parses no routes, so it drops
/// none.
struct TunnelNetworkSettingsBuild {
    let settings: NEPacketTunnelNetworkSettings
    let droppedRoutesIpv4: [String]
    let droppedRoutesIpv6: [String]
}

/// The tunnel's network settings.
///
/// A tunnel that captures (`capture`, the sdk's
/// DeviceLocal.TunnelCapturesTraffic: a connect intended, a destination, or
/// the kill switch) installs both families' default routes, and with them,
/// always, the sdk's local destinations as excluded routes
/// (`excludedRoutesIpv4` and `excludedRoutesIpv6`, from
/// SdkGetTunnelExcludedRoutesIpv4/Ipv6, sdk tunnel_local_routes.go: the
/// private networks, the shared address space, link-local, multicast and the
/// limited broadcast address; link-local, unique local and multicast), so the
/// local network stays reachable in every mode that captures. Its DNS servers
/// take every query (matchDomains [""]); they are the tunnel's resolver
/// stand-ins, public addresses inside the default routes, so DNS goes to the
/// tunnel resolver.
///
/// The addresses of the network's own devices (`bridgeRoutes`, the sdk's
/// DeviceLocal.GetBridgeRoutes, of either family) are private ones that the
/// exclusions would leave out: each is one more included route, and the longer
/// prefix wins.
///
/// A tunnel that does not capture (up only to provide) keeps its addresses
/// and installs no routes and no DNS, whatever it is handed, so the device's
/// traffic keeps its native path, as android's escape mode does.
///
/// An entry a parser cannot read is dropped, and the rest are installed:
/// failing the whole settings apply would take the tunnel down over one range.
func tunnelNetworkSettings(
    capture: Bool,
    ipv4Address: String,
    ipv6Address: String,
    ipv6PrefixLength: Int,
    excludedRoutesIpv4: [String],
    excludedRoutesIpv6: [String],
    bridgeRoutes: [String] = [],
    dnsServers: [String],
    mtu: Int32
) -> TunnelNetworkSettingsBuild {
    let networkSettings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
    var droppedRoutesIpv4: [String] = []
    var droppedRoutesIpv6: [String] = []

    // IPv4: the tunnel's address on its /24, the default route, and the sdk's
    // local destinations around it
    let ipv4Settings = NEIPv4Settings(addresses: [ipv4Address], subnetMasks: ["255.255.255.0"])
    if capture {
        ipv4Settings.includedRoutes = [NEIPv4Route.default()]
        ipv4Settings.excludedRoutes = tunnelIpv4Routes(excludedRoutesIpv4).map { $0.neRoute }
        droppedRoutesIpv4 = excludedRoutesIpv4.filter { tunnelIpv4Routes([$0]).isEmpty }
        ipv4Settings.includedRoutes? += tunnelIpv4Routes(bridgeRoutes).map { $0.neRoute }
    }
    networkSettings.ipv4Settings = ipv4Settings

    // IPv6, the same shape (the tunnel is dual-stack, connect/IPV6.md C2): the
    // device's ULA tunnel address on its /64, the ::/0 default route and the
    // sdk's IPv6 local destinations. Capturing ::/0 also closes the bypass a
    // dual-stack network had while the tunnel advertised no IPv6 interface:
    // applications preferred the native IPv6 path around it.
    let ipv6Settings = NEIPv6Settings(
        addresses: [ipv6Address],
        networkPrefixLengths: [NSNumber(value: ipv6PrefixLength)]
    )
    if capture {
        ipv6Settings.includedRoutes = [NEIPv6Route.default()]
        ipv6Settings.excludedRoutes = tunnelIpv6Routes(excludedRoutesIpv6).map { $0.neRoute }
        droppedRoutesIpv6 = excludedRoutesIpv6.filter { tunnelIpv6Routes([$0]).isEmpty }
        ipv6Settings.includedRoutes? += tunnelIpv6Routes(bridgeRoutes).map { $0.neRoute }
    }
    networkSettings.ipv6Settings = ipv6Settings

    // Plain :53 only, never OS-level encrypted DNS (NEDNSOverHTTPSSettings,
    // NEDNSOverTLSSettings): the UpgradeMux claims :53 and upgrades the query
    // to DoH itself, and an OS-level encrypted resolver would bypass it. A
    // tunnel that takes no traffic claims no DNS either.
    if capture && !dnsServers.isEmpty {
        let dnsSettings = NEDNSSettings(servers: dnsServers)
        dnsSettings.matchDomains = [""]
        networkSettings.dnsSettings = dnsSettings
    }

    networkSettings.mtu = NSNumber(value: mtu)
    return TunnelNetworkSettingsBuild(
        settings: networkSettings,
        droppedRoutesIpv4: droppedRoutesIpv4,
        droppedRoutesIpv6: droppedRoutesIpv6
    )
}
