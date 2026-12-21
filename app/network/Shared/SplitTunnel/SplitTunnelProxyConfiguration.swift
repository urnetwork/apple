//
//  SplitTunnelProxyConfiguration.swift
//  URnetwork
//
//  What the app tells the split tunnel system extension: the signing
//  identifiers of the excluded apps, and the sdk's local destinations
//  (SdkGetTunnelExcludedRoutesIpv4/Ipv6), which the extension leaves to the
//  routing table (SplitTunnelDestination) -- the extension links no sdk, so
//  the list reaches it here. The same value travels two ways. It is
//  stored in the NETransparentProxyManager's
//  NETunnelProviderProtocol.providerConfiguration, which is what the
//  extension reads when the proxy starts (the system extension runs as root
//  and never reads the user's app group), and it is sent as a provider
//  message when the list changes while the proxy runs, so a change applies
//  without restarting it.
//
//  The list is normalized on the way in and on the way out, so two lists
//  that mean the same thing compare equal and the app never rewrites the
//  system's VPN preferences for a reordering.
//
//  Pure Foundation: compiled into the app, the extension targets and the
//  unit tests.
//

import Foundation

/// The excluded apps as the extension receives them (see the file comment).
struct SplitTunnelProxyConfiguration: Equatable {

    // the providerConfiguration layout and its keys; version 2 adds the
    // local routes
    static let version = 2
    static let versionKey = "version"
    static let excludedAppsKey = "excluded_apps"
    static let localRoutesIpv4Key = "local_routes_ipv4"
    static let localRoutesIpv6Key = "local_routes_ipv6"

    /// More is not a list a person picked from /Applications.
    static let maximumExcludedApps = 256
    /// A code signing identifier is a short reverse-DNS string.
    static let maximumIdentifierLength = 255
    /// The sdk's list is a handful of prefixes per family.
    static let maximumLocalRoutes = 64

    /// Lowercase-insensitive unique, sorted signing identifiers.
    let excludedApps: [String]
    /// The sdk's local destinations, "address/length" prefixes in the sdk's
    /// order; empty from a build that did not send them.
    let localRoutesIpv4: [String]
    let localRoutesIpv6: [String]

    /// Takes any lists and normalizes them.
    init(excludedApps: [String], localRoutesIpv4: [String] = [], localRoutesIpv6: [String] = []) {
        self.excludedApps = Self.normalize(excludedApps)
        self.localRoutesIpv4 = Self.normalizeRoutes(localRoutesIpv4, byteCount: 4)
        self.localRoutesIpv6 = Self.normalizeRoutes(localRoutesIpv6, byteCount: 16)
    }

    /// Where the extension sends what: the local routes.
    var destination: SplitTunnelDestination {
        SplitTunnelDestination(localRoutesIpv4: localRoutesIpv4, localRoutesIpv6: localRoutesIpv6)
    }

    /// Trimmed prefixes of the family, unique, in order, bounded.
    static func normalizeRoutes(_ routes: [String], byteCount: Int) -> [String] {
        var seen = Set<String>()
        var normalized: [String] = []
        for route in routes {
            let value = route.trimmingCharacters(in: .whitespacesAndNewlines)
            guard SplitTunnelPrefix(value, byteCount: byteCount) != nil, seen.insert(value).inserted else {
                continue
            }
            normalized.append(value)
        }
        return Array(normalized.prefix(maximumLocalRoutes))
    }

    /// The configuration that excludes no app.
    static let empty = SplitTunnelProxyConfiguration(excludedApps: [])

    /// No app is excluded.
    var isEmpty: Bool {
        excludedApps.isEmpty
    }

    /// Trimmed, valid, unique (ignoring case, first spelling kept), sorted
    /// ignoring case, and bounded.
    static func normalize(_ apps: [String]) -> [String] {
        var seen = Set<String>()
        var normalized: [String] = []
        for app in apps {
            let identifier = app.trimmingCharacters(in: .whitespacesAndNewlines)
            guard isValidIdentifier(identifier) else {
                continue
            }
            if seen.insert(identifier.lowercased()).inserted {
                normalized.append(identifier)
            }
        }
        normalized.sort {
            let order = $0.caseInsensitiveCompare($1)
            return order == .orderedSame ? $0 < $1 : order == .orderedAscending
        }
        return Array(normalized.prefix(maximumExcludedApps))
    }

    /// Letters, digits, '.', '-' and '_', with no empty label: the shape of a
    /// bundle or signing identifier. Anything else is not something the
    /// picker produced and is dropped rather than matched.
    static func isValidIdentifier(_ identifier: String) -> Bool {
        guard !identifier.isEmpty, identifier.count <= maximumIdentifierLength else {
            return false
        }
        guard identifier.unicodeScalars.allSatisfy({ scalar in
            scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "." || scalar == "-" || scalar == "_")
        }) else {
            return false
        }
        return !identifier.split(separator: ".", omittingEmptySubsequences: false).contains(where: { $0.isEmpty })
    }

    // MARK: providerConfiguration

    /// The NETunnelProviderProtocol.providerConfiguration value.
    var providerConfiguration: [String: Any] {
        [
            Self.versionKey: Self.version,
            Self.excludedAppsKey: excludedApps,
            Self.localRoutesIpv4Key: localRoutesIpv4,
            Self.localRoutesIpv6Key: localRoutesIpv6,
        ]
    }

    /// nil when the dictionary does not carry a list (a profile this build
    /// did not write); entries that are not strings are dropped, and missing
    /// routes (version 1) read as none.
    init?(providerConfiguration: [String: Any]?) {
        guard let apps = providerConfiguration?[Self.excludedAppsKey] as? [Any] else {
            return nil
        }
        let ipv4 = (providerConfiguration?[Self.localRoutesIpv4Key] as? [Any]) ?? []
        let ipv6 = (providerConfiguration?[Self.localRoutesIpv6Key] as? [Any]) ?? []
        self.init(
            excludedApps: apps.compactMap { $0 as? String },
            localRoutesIpv4: ipv4.compactMap { $0 as? String },
            localRoutesIpv6: ipv6.compactMap { $0 as? String }
        )
    }

    // MARK: provider message

    /// The provider message: providerConfiguration as JSON.
    var messageData: Data {
        // a dictionary of a version and strings always serializes
        (try? JSONSerialization.data(withJSONObject: providerConfiguration, options: [.sortedKeys])) ?? Data()
    }

    /// nil when the message is not a JSON object carrying a list.
    init?(messageData: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: messageData),
              let dictionary = object as? [String: Any] else {
            return nil
        }
        self.init(providerConfiguration: dictionary)
    }
}
