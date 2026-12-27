//
//  TunnelIpv6Routes.swift
//  URnetworkVPN
//
//  The routes the tunnel leaves to the native network, for both families,
//  and the settings signature (connect/IPV6.md C2). The list is the sdk's
//  (sdk tunnel_local_routes.go, read through SdkGetTunnelExcludedRoutesIpv4
//  and SdkGetTunnelExcludedRoutesIpv6): the local and private destinations
//  every platform keeps off the tunnel, so the router, printers, casting and
//  a NAS stay reachable while connected. This file only turns the sdk's
//  "address/length" strings into NetworkExtension routes. Pure values and
//  free functions with no sdk calls, compiled into the extension and into the
//  unit tests, so the conversion the tunnel installs is the one the tests
//  check. The name is from when the file held only the IPv6 half.
//
//  Loopback is never an excluded route: it never routes to a tunnel, and iOS
//  refuses the whole settings apply over an excluded route to ::1 ("IPv6Route
//  Destination address in loopback"), so the parsers drop one.
//

import Foundation
import NetworkExtension

/// One IPv4 destination prefix, as NEIPv4Route spells it: a dotted network
/// address and a dotted subnet mask.
struct TunnelIpv4Route: Equatable {
    let address: String
    let prefixLength: Int

    /// The prefix length as a dotted subnet mask, e.g. 12 is "255.240.0.0".
    var subnetMask: String {
        let mask = tunnelIpv4Mask(prefixLength)
        return [24, 16, 8, 0].map { String((mask >> UInt32($0)) & 0xff) }.joined(separator: ".")
    }

    var neRoute: NEIPv4Route {
        NEIPv4Route(destinationAddress: address, subnetMask: subnetMask)
    }
}

/// One IPv6 destination prefix, as NEIPv6Route spells it.
struct TunnelIpv6Route: Equatable {
    let address: String
    let prefixLength: Int

    var neRoute: NEIPv6Route {
        NEIPv6Route(destinationAddress: address, networkPrefixLength: NSNumber(value: prefixLength))
    }
}

/// The sdk's IPv4 routes ("169.254.0.0/16"), parsed. Strict: a network
/// address in canonical dotted decimal (no leading zeros, which another
/// parser could read as octal) with no host bits set, not loopback, and a
/// canonical decimal length in 0...32, or the entry is dropped. The sdk's list
/// is constant and canonical, so a dropped entry means this parser and the sdk
/// disagree; the provider logs it and installs the rest, because failing the
/// whole settings apply would take the tunnel down over one range.
func tunnelIpv4Routes(_ routes: [String]) -> [TunnelIpv4Route] {
    routes.compactMap { route -> TunnelIpv4Route? in
        guard let parts = tunnelRouteParts(route, maxPrefixLength: 32),
              let bytes = tunnelIpv4Bytes(parts.address),
              bytes.map({ String($0) }).joined(separator: ".") == parts.address,
              bytes[0] != 127 else {
            return nil
        }
        let value = bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard value & ~tunnelIpv4Mask(parts.prefixLength) == 0 else {
            // host bits past the prefix: not a network address
            return nil
        }
        return TunnelIpv4Route(address: parts.address, prefixLength: parts.prefixLength)
    }
}

/// The sdk's IPv6 routes ("fe80::/10"), parsed with the same strict rules as
/// `tunnelIpv4Routes`: a network address in canonical text (lower case, the
/// longest zero run compressed, as the sdk prints it) without a zone, no host
/// bits set, not loopback, and a canonical decimal length in 0...128, or the
/// entry is dropped.
func tunnelIpv6Routes(_ routes: [String]) -> [TunnelIpv6Route] {
    routes.compactMap { route -> TunnelIpv6Route? in
        guard let parts = tunnelRouteParts(route, maxPrefixLength: 128),
              let bytes = tunnelIpv6Bytes(parts.address),
              tunnelIpv6Text(bytes) == parts.address,
              bytes != Array(repeating: 0, count: 15) + [1] else {
            return nil
        }
        for (i, byte) in bytes.enumerated() {
            let networkBitCount = min(max(parts.prefixLength - i * 8, 0), 8)
            let hostMask = UInt8(truncatingIfNeeded: 0xff >> networkBitCount)
            if byte & hostMask != 0 {
                // host bits past the prefix: not a network address
                return nil
            }
        }
        return TunnelIpv6Route(address: parts.address, prefixLength: parts.prefixLength)
    }
}

/// Whether an IPv4 literal falls inside a route's prefix; false for anything
/// that does not parse as IPv4.
func tunnelIpv4RouteContains(_ route: TunnelIpv4Route, _ address: String) -> Bool {
    guard let routeBytes = tunnelIpv4Bytes(route.address),
          let addressBytes = tunnelIpv4Bytes(address),
          0...32 ~= route.prefixLength else {
        return false
    }
    let mask = tunnelIpv4Mask(route.prefixLength)
    let routeValue = routeBytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    let addressValue = addressBytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    return routeValue & mask == addressValue & mask
}

/// Whether an IPv6 literal falls inside a route's prefix; false for anything
/// that does not parse as IPv6.
func tunnelIpv6RouteContains(_ route: TunnelIpv6Route, _ address: String) -> Bool {
    guard let routeBytes = tunnelIpv6Bytes(route.address),
          let addressBytes = tunnelIpv6Bytes(address),
          0...128 ~= route.prefixLength else {
        return false
    }
    var remaining = route.prefixLength
    for i in 0..<16 {
        if remaining <= 0 {
            return true
        }
        let bits = min(8, remaining)
        let mask = UInt8(truncatingIfNeeded: 0xff << (8 - bits))
        if routeBytes[i] & mask != addressBytes[i] & mask {
            return false
        }
        remaining -= bits
    }
    return true
}

/// The network mask of an IPv4 prefix length; 0 for a length outside 1...32.
private func tunnelIpv4Mask(_ prefixLength: Int) -> UInt32 {
    guard 0 < prefixLength && prefixLength <= 32 else {
        return 0
    }
    return UInt32.max << UInt32(32 - prefixLength)
}

/// An "address/length" route split into its address and its length. The
/// length is canonical decimal: one to three ASCII digits, no sign, no
/// leading zero, at most the family's maximum. nil otherwise.
private func tunnelRouteParts(_ route: String, maxPrefixLength: Int) -> (address: String, prefixLength: Int)? {
    let parts = route.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 2,
          !parts[0].isEmpty,
          (1...3).contains(parts[1].count),
          parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
          parts[1].count == 1 || parts[1].first != "0",
          let prefixLength = Int(parts[1]),
          prefixLength <= maxPrefixLength else {
        return nil
    }
    return (address: String(parts[0]), prefixLength: prefixLength)
}

private func tunnelIpv4Bytes(_ address: String) -> [UInt8]? {
    var addr = in_addr()
    guard inet_pton(AF_INET, address, &addr) == 1 else {
        return nil
    }
    return withUnsafeBytes(of: &addr) { Array($0) }
}

private func tunnelIpv6Bytes(_ address: String) -> [UInt8]? {
    var addr = in6_addr()
    guard inet_pton(AF_INET6, address, &addr) == 1 else {
        return nil
    }
    return withUnsafeBytes(of: &addr) { Array($0) }
}

/// The canonical text of 16 IPv6 address bytes; nil for any other count.
private func tunnelIpv6Text(_ bytes: [UInt8]) -> String? {
    guard bytes.count == 16 else {
        return nil
    }
    var addr = in6_addr()
    withUnsafeMutableBytes(of: &addr) { $0.copyBytes(from: bytes) }
    var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
    guard inet_ntop(AF_INET6, &addr, &text, socklen_t(text.count)) != nil else {
        return nil
    }
    return text.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
}

/// The signature the provider compares to decide whether a settings plan is
/// already applied. Every input that changes the NE settings is in it: both
/// tunnel addresses, the DNS servers in order, the MTU, and whether the tunnel
/// takes the device's traffic, and the routes to the network's own devices.
/// The excluded routes are not: they are the sdk's constant list. `ipv6Address` is nil when the tunnel advertises no
/// IPv6 interface. A tunnel that takes no traffic (up only to provide)
/// installs no routes and is spelled `routes=off`.
func tunnelNetworkSettingsSignature(
    ipv4Address: String,
    ipv6Address: String?,
    dnsServers: [String],
    mtu: Int32,
    capture: Bool = true,
    bridgeRoutes: [String] = []
) -> String {
    let bridge = bridgeRoutes.isEmpty ? "" : "|bridge=\(bridgeRoutes.sorted().joined(separator: ","))"
    let routes = (capture ? "" : "|routes=off") + bridge
    return "v4=\(ipv4Address)|v6=\(ipv6Address ?? "off")|dns=\(dnsServers.joined(separator: ","))|mtu=\(mtu)\(routes)"
}
