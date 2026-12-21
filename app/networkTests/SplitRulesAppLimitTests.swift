//
//  SplitRulesAppLimitTests.swift
//  networkTests
//
//  Users asked to keep apps (banking, local apps) off the VPN. iOS and macOS
//  allow per-app VPN only on devices an organization manages (MDM), so the
//  split rules screen now says why its rules match sites and addresses, how
//  to keep an app off the VPN anyway, and offers presets built from the
//  ranges a service publishes for use outside a VPN.
//
//  Reads the view and tunnel sources and the generated string catalog.
//

import Foundation
import Testing
@testable import URnetwork

struct SplitRulesAppLimitTests {

    private static let limit = "Split rules match sites and addresses, not apps: Apple allows per-app VPN only on devices managed by an organization (MDM). To keep an app off the VPN, route the sites it uses locally, or start from a preset. Local network addresses already bypass the VPN."

    private static let newStrings = [
        limit,
        "Start from a preset",
        "Ranges each service publishes for use outside a VPN",
        "Microsoft Teams calls",
        "Google Meet calls",
    ]

    // …/apple/app/networkTests/SplitRulesAppLimitTests.swift -> …/apple/app
    private static let appRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: appRoot.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func theSplitRulesScreenSaysWhyRulesMatchSitesNotApps() throws {
        let view = try Self.source("network/Shared/Views/Stats/SplitRulesView.swift")
        #expect(view.contains("Text(\"\(Self.limit)\")"))
        #expect(view.contains("Text(\"Start from a preset\")"))
        // the presets are the sdk's (SplitPresets), named by this app
        #expect(view.contains("ForEach(splitRulesStore.presets)"))
    }

    /// The help text says local network addresses already bypass the VPN;
    /// that holds only while the tunnel leaves the sdk's local destinations
    /// out (sdk tunnel_local_routes.go).
    @Test func localNetworkAddressesStayOutOfTheTunnel() throws {
        let tunnel = try Self.source("extension/PacketTunnelProvider.swift")
        #expect(tunnel.contains("let excludedRoutesIpv4 = capture ? sdkRouteStrings(SdkGetTunnelExcludedRoutesIpv4()) : []"))
        #expect(tunnel.contains("let excludedRoutesIpv6 = capture ? sdkRouteStrings(SdkGetTunnelExcludedRoutesIpv6()) : []"))
        let builder = try Self.source("extension/TunnelNetworkSettingsBuilder.swift")
        #expect(builder.contains("ipv4Settings.excludedRoutes = tunnelIpv4Routes(excludedRoutesIpv4).map { $0.neRoute }"))
        #expect(builder.contains("ipv6Settings.excludedRoutes = tunnelIpv6Routes(excludedRoutesIpv6).map { $0.neRoute }"))
        for address in ["192.168.1.20", "10.0.0.5", "172.16.4.4", "100.64.0.5", "169.254.10.1", "224.0.0.251", "239.255.255.250", "255.255.255.255", "fe80::1", "fd12:3456:789a::1", "ff02::fb"] {
            #expect(TunnelRouteFixtures.excluded(address), "\(address) must bypass the tunnel")
        }
    }

    @Test func theNewStringsAreTranslatedInEveryLocale() throws {
        let data = try Data(contentsOf: Self.appRoot.appendingPathComponent("network/Shared/Resources/Localizable.xcstrings"))
        let catalog = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: Any])
        // every locale the catalog ships a translation for
        var locales = Set<String>()
        for case let entry as [String: Any] in strings.values {
            if let localizations = entry["localizations"] as? [String: Any] {
                locales.formUnion(localizations.keys)
            }
        }

        for key in Self.newStrings {
            let entry = try #require(strings[key] as? [String: Any], "the catalog has no \(key)")
            #expect(entry["extractionState"] as? String != "stale")
            let localizations = try #require(entry["localizations"] as? [String: Any])
            for locale in locales.sorted() {
                let unit = (localizations[locale] as? [String: Any])?["stringUnit"] as? [String: Any]
                let value = unit?["value"] as? String ?? ""
                #expect(!value.isEmpty, "\(locale) has no \(key)")
                if locale != "en" {
                    #expect(value != key, "\(locale) \(key) is English")
                }
            }
        }
    }
}
