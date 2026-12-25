//
//  SplitTunnelFlowDecision.swift
//  URnetwork
//
//  macOS per-app split tunnel: which flows the transparent proxy takes out
//  of the VPN. The split tunnel system extension (splittunnel/, a
//  NETransparentProxyProvider) sees every new TCP and UDP flow on the Mac.
//  A flow from an excluded app, to a destination the packet tunnel would
//  capture, is relayed by the proxy straight out of the physical interface;
//  every other flow is declined, which hands it back to the network stack
//  unchanged -- into the tunnel, as before.
//
//  The source app is NEFlowMetaData.sourceAppSigningIdentifier, which the
//  system fills from the code signature of the app the flow is attributed to
//  (the app itself for flows that WebKit or nsurlsessiond open on its
//  behalf). An app's own helper processes conventionally sign with the app's
//  identifier plus a suffix ("com.google.Chrome" ->
//  "com.google.Chrome.helper"), so an excluded app also covers identifiers
//  below it -- but only for identifiers of three or more labels, so a short
//  one can never take a whole vendor ("com.apple") out of the tunnel.
//
//  Pure Foundation, so it compiles into the extension targets, the app and
//  the unit tests (which run on the iOS simulator).
//

import Foundation

/// The excluded apps, matched against a flow's source app signing identifier.
struct SplitTunnelAppMatcher: Equatable {

    /// Identifiers this short only ever match exactly (see the file comment).
    static let minimumLabelsForHelpers = 3

    private let exact: Set<String>
    private let withHelpers: Set<String>

    /// Matching ignores case; empty identifiers are dropped.
    init(excludedApps: [String]) {
        var exact = Set<String>()
        var withHelpers = Set<String>()
        for app in excludedApps {
            let identifier = app.lowercased()
            guard !identifier.isEmpty else {
                continue
            }
            exact.insert(identifier)
            let labels = identifier.split(separator: ".", omittingEmptySubsequences: false)
            if Self.minimumLabelsForHelpers <= labels.count && !labels.contains(where: { $0.isEmpty }) {
                withHelpers.insert(identifier)
            }
        }
        self.exact = exact
        self.withHelpers = withHelpers
    }

    /// No app is excluded.
    var isEmpty: Bool {
        exact.isEmpty
    }

    /// Whether a flow signed with this identifier belongs to an excluded
    /// app: the app itself, or one of its helpers below an identifier of
    /// three or more labels.
    func matches(signingIdentifier: String) -> Bool {
        let identifier = signingIdentifier.lowercased()
        guard !identifier.isEmpty else {
            // a system process, or a flow the system could not attribute
            return false
        }
        if exact.contains(identifier) {
            return true
        }
        // walk up the parents: a.b.c.helper.renderer -> a.b.c.helper -> a.b.c
        var candidate = Substring(identifier)
        while let dot = candidate.lastIndex(of: ".") {
            candidate = candidate[..<dot]
            if withHelpers.contains(String(candidate)) {
                return true
            }
        }
        return false
    }
}

/// Whether a destination is one the packet tunnel captures. Everything else
/// already leaves the Mac without the tunnel: the sdk's local destinations
/// (sdk tunnel_local_routes.go, GetTunnelExcludedRoutesIpv4/Ipv6: the private
/// networks, the shared address space, link-local, multicast and broadcast)
/// are the tunnel's excluded routes, `excludeLocalNetworks` keeps on-link
/// subnets local, and loopback and the unspecified addresses never route. So
/// the proxy declines such a flow and the routing table decides, as it would
/// without the proxy. Forcing it out of the primary interface could only
/// break it: a LAN on another interface, or 100.64.0.0/10 behind another
/// VPN's more specific route.
///
/// The local destinations are the sdk's list, which the app hands the
/// extension in its configuration (the extension links no sdk); this file
/// keeps no copy of it.
struct SplitTunnelDestination: Equatable {

    private let localIpv4: [SplitTunnelPrefix]
    private let localIpv6: [SplitTunnelPrefix]

    /// `localRoutesIpv4` and `localRoutesIpv6` are "address/length"
    /// prefixes; an entry that is not one is skipped.
    init(localRoutesIpv4: [String], localRoutesIpv6: [String]) {
        localIpv4 = localRoutesIpv4.compactMap { SplitTunnelPrefix($0, byteCount: 4) }
        localIpv6 = localRoutesIpv6.compactMap { SplitTunnelPrefix($0, byteCount: 16) }
    }

    /// No local destinations: the configuration came from a build that did
    /// not send them, so the proxy cannot tell the LAN from the internet.
    var isEmpty: Bool {
        localIpv4.isEmpty && localIpv6.isEmpty
    }

    /// An address literal (a scoped IPv6 literal included) or a name. A name
    /// is tunneled unless it is local (`isLocalName`).
    func isTunneled(host: String) -> Bool {
        // a scoped IPv6 literal (fe80::1%en0) is link-local by construction
        let address = host.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? host
        if let bytes = Self.ipv4Bytes(address) {
            return isTunneled(ipv4: bytes)
        }
        if let bytes = Self.ipv6Bytes(address) {
            return isTunneled(ipv6: bytes)
        }
        return !Self.isLocalName(host)
    }

    /// localhost, or a multicast DNS name: resolved on the device or the
    /// link, never through a resolver. The empty name too.
    static func isLocalName(_ host: String) -> Bool {
        let name = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if name.isEmpty || name == "localhost" || name.hasSuffix(".localhost") {
            return true
        }
        return name == "local" || name.hasSuffix(".local")
    }

    /// The 4 bytes of an IPv4 address in network order; any other count is
    /// not an address the tunnel captures.
    func isTunneled(ipv4 bytes: [UInt8]) -> Bool {
        guard bytes.count == 4 else {
            return false
        }
        // "this network" and loopback never route
        if bytes[0] == 0 || bytes[0] == 127 {
            return false
        }
        return !localIpv4.contains { $0.contains(bytes) }
    }

    /// The 16 bytes of an IPv6 address in network order; an IPv4-mapped
    /// address is classified as its IPv4 address.
    func isTunneled(ipv6 bytes: [UInt8]) -> Bool {
        guard bytes.count == 16 else {
            return false
        }
        // ::ffff:a.b.c.d is an IPv4 destination
        if bytes[0..<10].allSatisfy({ $0 == 0 }) && bytes[10] == 0xff && bytes[11] == 0xff {
            return isTunneled(ipv4: Array(bytes[12..<16]))
        }
        if bytes[0..<15].allSatisfy({ $0 == 0 }) && (bytes[15] == 0 || bytes[15] == 1) {
            // unspecified, loopback
            return false
        }
        return !localIpv6.contains { $0.contains(bytes) }
    }

    /// The bytes of a dotted IPv4 literal; nil for anything else.
    static func ipv4Bytes(_ address: String) -> [UInt8]? {
        var addr = in_addr()
        guard inet_pton(AF_INET, address, &addr) == 1 else {
            return nil
        }
        return withUnsafeBytes(of: &addr) { Array($0) }
    }

    /// The bytes of an IPv6 literal without a zone; nil for anything else.
    static func ipv6Bytes(_ address: String) -> [UInt8]? {
        var addr = in6_addr()
        guard inet_pton(AF_INET6, address, &addr) == 1 else {
            return nil
        }
        return withUnsafeBytes(of: &addr) { Array($0) }
    }
}

/// One "address/length" prefix of the sdk's local destinations.
struct SplitTunnelPrefix: Equatable {
    let bytes: [UInt8]
    let length: Int

    /// nil unless `value` is an address of `byteCount` bytes and a length
    /// that fits it.
    init?(_ value: String, byteCount: Int) {
        let parts = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let length = Int(parts[1]), 0 <= length, length <= byteCount * 8 else {
            return nil
        }
        let address = String(parts[0])
        let bytes = byteCount == 4 ? SplitTunnelDestination.ipv4Bytes(address) : SplitTunnelDestination.ipv6Bytes(address)
        guard let bytes, bytes.count == byteCount else {
            return nil
        }
        self.bytes = bytes
        self.length = length
    }

    /// Whether the address bytes fall inside the prefix.
    func contains(_ address: [UInt8]) -> Bool {
        guard address.count == bytes.count else {
            return false
        }
        var remaining = length
        for i in 0..<bytes.count where 0 < remaining {
            let bits = min(8, remaining)
            let mask = UInt8(truncatingIfNeeded: 0xff << (8 - bits))
            if address[i] & mask != bytes[i] & mask {
                return false
            }
            remaining -= bits
        }
        return true
    }
}

/// What the proxy does with a new flow.
enum SplitTunnelFlowVerdict: Equatable {
    /// The proxy takes the flow and relays it outside the tunnel.
    case relay
    /// The flow continues as if the proxy did not exist.
    case decline
}

/// The one decision the extension makes per flow, here so the tests pin it.
enum SplitTunnelFlowDecision {

    /// Relays a flow only when it comes from an excluded app, on a socket
    /// the app did not bind, to a destination the tunnel captures; declines
    /// every other flow.
    ///
    /// - Parameters:
    ///   - signingIdentifier: NEFlowMetaData.sourceAppSigningIdentifier
    ///   - destinationTunneled: whether the flow's remote address is one the
    ///     tunnel captures (`SplitTunnelDestination`); nil when the remote
    ///     endpoint is not an address the proxy can dial
    ///   - isBound: NEAppProxyFlow.isBound. An app that bound its socket to
    ///     an interface chose its path itself, and keeps it.
    static func verdict(
        signingIdentifier: String,
        destinationTunneled: Bool?,
        isBound: Bool,
        matcher: SplitTunnelAppMatcher
    ) -> SplitTunnelFlowVerdict {
        guard matcher.matches(signingIdentifier: signingIdentifier) else {
            return .decline
        }
        guard !isBound else {
            return .decline
        }
        guard destinationTunneled == true else {
            return .decline
        }
        return .relay
    }
}

/// The name a relay dials instead of the flow's address, so an excluded app
/// gets the native network's answer for it (owner 2026-12-21: bypassed apps
/// use NATIVE DNS). The system resolves a connect-by-name before the proxy
/// sees the flow, through the tunnel's resolver, which answers for the exit's
/// region; the relay resolves the name again on the physical interface it
/// leaves from, so the excluded app reaches the server its own network would
/// pick. A flow opened to an address, or a name that is not a DNS name, keeps
/// its address.
enum SplitTunnelDialName {

    /// The longest DNS name (RFC 1035), dots included.
    static let maximumNameLength = 253
    static let maximumLabelLength = 63

    /// NEAppProxyFlow.remoteHostname, lowercased without a trailing dot, when
    /// it is a DNS name; nil for none, an address literal or anything else.
    static func name(remoteHostname: String?) -> String? {
        guard var name = remoteHostname?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return nil
        }
        if name.hasSuffix(".") {
            name.removeLast()
        }
        guard !name.isEmpty, name.count <= maximumNameLength else {
            return nil
        }
        // an address literal is already what the flow dials
        let address = name.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? name
        var ipv4 = in_addr()
        var ipv6 = in6_addr()
        if inet_pton(AF_INET, address, &ipv4) == 1 || inet_pton(AF_INET6, address, &ipv6) == 1 {
            return nil
        }
        let labels = name.split(separator: ".", omittingEmptySubsequences: false)
        for label in labels {
            guard !label.isEmpty, label.count <= maximumLabelLength,
                  label.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_") }) else {
                return nil
            }
        }
        // a local name resolves on the link, never through a resolver
        guard !SplitTunnelDestination.isLocalName(name) else {
            return nil
        }
        return name
    }
}

/// Why a relayed flow could not reach its destination, in the terms the
/// source app understands (NEAppProxyFlowError codes in the extension).
enum SplitTunnelFlowFailure: Equatable {
    case refused
    case timedOut
    case hostUnreachable
    case peerReset
    case aborted

    /// The failure for the POSIX error the outbound connection failed with.
    static func from(posixErrorCode code: Int32) -> SplitTunnelFlowFailure {
        switch code {
        case ECONNREFUSED:
            return .refused
        case ETIMEDOUT:
            return .timedOut
        case EHOSTUNREACH, ENETUNREACH, EHOSTDOWN, ENETDOWN, EADDRNOTAVAIL:
            return .hostUnreachable
        case ECONNRESET, EPIPE:
            return .peerReset
        default:
            return .aborted
        }
    }
}
