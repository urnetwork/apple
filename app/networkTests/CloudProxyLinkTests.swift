//
//  CloudProxyLinkTests.swift
//  networkTests
//
//  The app has no protocol switch, so Settings links to the cloud proxies page
//  on ur.io for WireGuard, OpenVPN, SOCKS and HTTPS profiles ("Use on a TV,
//  console or router", SPEC D7). The link must be the
//  official page and carry no credential. Once the server reports hosted
//  proxies as part of Pro, the row's words and its tap follow it, and so do the
//  Pro features notice's words.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct CloudProxyLinkTests {

    // …/apple/app/networkTests/CloudProxyLinkTests.swift -> …/apple/app
    private static let appRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    // the App Store builds say so to the page, which then sells nothing; the
    // direct download opens it plain
    @Test func theLinkIsTheProxiesPageOnUrIo() {
        #expect(CloudProxyLink.url(for: .appStore).absoluteString == "https://ur.io/app/proxies?store_app=1")
        #expect(CloudProxyLink.url(for: .direct).absoluteString == "https://ur.io/app/proxies")
        #expect(CloudProxyLink.url == CloudProxyLink.url(for: BillingDistribution.current))
    }

    // never a token or an auth code in the url: ur.io signs the user in itself
    @Test func theLinkCarriesNoCredential() {
        #expect(CloudProxyLink.url(for: .appStore).query == "store_app=1")
        #expect(CloudProxyLink.url(for: .direct).query == nil)
        for distribution in [BillingDistribution.appStore, .direct] {
            let url = CloudProxyLink.url(for: distribution)
            #expect(url.fragment == nil)
            #expect(url.user == nil)
            #expect(url.password == nil)
        }
    }

    @Test func bothSettingsFormsOpenTheLink() throws {
        for form in ["SettingsForm-iOS.swift", "SettingsForm-macOS.swift"] {
            let url = Self.appRoot.appendingPathComponent("network/Main/Account/Settings/\(form)")
            let source = try String(contentsOf: url, encoding: .utf8)
            #expect(source.contains("CloudProxyLink.url"), "\(form) does not open the proxies page")
            #expect(source.contains("Text(\"Use on a TV, console or router\")"), "\(form) has no proxies row")
        }
    }

    // without the server's word, and for a value this app doesn't know, the row
    // reads and opens as it did
    @Test func theRowIsUnchangedUntilTheServerSaysOtherwise() {
        for value in ["", SdkHostedProxiesEntryUnchanged, "another"] {
            let entry = HostedProxiesEntry(value)
            #expect(entry == .unchanged)
            #expect(entry.note == String(localized: "Opens ur.io in your browser. WireGuard, OpenVPN and SOCKS need Pro; HTTPS doesn't."))
            #expect(entry.symbolName == "arrow.up.right.square")
            #expect(!entry.opensUpgrade)
        }
    }

    // the page sells Pro then, so the link beside it names no plan
    @Test func theRowNamesNoPlanBesideTheLink() {
        let entry = HostedProxiesEntry(SdkHostedProxiesEntrySite)
        #expect(entry.note == String(localized: "Opens ur.io in your browser."))
        #expect(entry.symbolName == "arrow.up.right.square")
        #expect(!entry.opensUpgrade)
    }

    @Test func theRowOpensGetProWhereAProxyNeedsPro() {
        let entry = HostedProxiesEntry(SdkHostedProxiesEntryUpgrade)
        #expect(entry.note == String(localized: "Get hosted proxies with UR Pro."))
        #expect(entry.symbolName == "chevron.right")
        #expect(entry.opensUpgrade)
    }

    // 2030-01-31T12:00:00Z: the same day in every time zone from -11 to +11
    private static let endTime: Int64 = 1_896_091_200_000

    @Test func theNoticeSaysTheDateTheServerSent() throws {
        let date = Date(timeIntervalSince1970: 1_896_091_200).formatted(date: .abbreviated, time: .omitted)
        let grace = try #require(ProFeaturesPrompt(SdkProFeaturesPromptHostedProxiesGrace, endTime: Self.endTime))
        #expect(grace.title == String(localized: "Hosted proxies"))
        #expect(grace.body == String(localized: "Your hosted proxies work until \(date). Keep them with UR Pro."))
        let stopped = try #require(ProFeaturesPrompt(SdkProFeaturesPromptStoppedGrace, endTime: Self.endTime))
        #expect(stopped.title == String(localized: "SOCKS, WireGuard and OpenVPN stopped working"))
        #expect(stopped.body == String(localized: "SOCKS, WireGuard and OpenVPN are part of Pro, so they no longer work on your proxies. HTTP and HTTPS are moving to Pro too: they work until \(date). Upgrade to keep using all of them. WireGuard can take up to 30 minutes to reconnect, and OpenVPN devices need to connect again."))
        #expect(!stopped.body.contains("still work"))
    }

    @Test func theNoticeSaysHostedProxiesArePartOfPro() throws {
        let prompt = try #require(ProFeaturesPrompt(SdkProFeaturesPromptHostedProxiesProRequired, endTime: 0))
        #expect(prompt.title == String(localized: "Hosted proxies"))
        #expect(prompt.body == String(localized: "Use hosted proxies again with UR Pro: HTTPS, SOCKS, WireGuard and OpenVPN."))
    }

    @Test func theNoticeReadsAsBeforeForTheOldPrompts() throws {
        #expect(ProFeaturesPrompt(SdkProFeaturesPromptNone, endTime: 0) == nil)
        #expect(ProFeaturesPrompt(SdkProFeaturesPromptUpgrade, endTime: 0) == .upgrade)
        let stopped = try #require(ProFeaturesPrompt(SdkProFeaturesPromptStopped, endTime: 0))
        #expect(stopped == .stopped)
        #expect(stopped.body.contains("HTTP"))
        #expect(stopped.proxyNeeds == nil)
    }

    // the App Store restricts pointing at a way to pay outside it: only the
    // direct download asks about special proxy needs
    @Test func onlyTheDirectDownloadAsksAboutProxyNeeds() {
        for prompt: ProFeaturesPrompt in [
            .stoppedGrace(endTime: Self.endTime), .hostedProxiesGrace(endTime: Self.endTime), .hostedProxiesProRequired,
        ] {
            #if os(macOS) && DIRECT_DOWNLOAD
            #expect(prompt.proxyNeeds?.url == SupportContact.emailUrl)
            #expect(prompt.proxyNeeds?.line.contains(SupportContact.email) == true)
            #else
            #expect(prompt.proxyNeeds == nil)
            #endif
        }
    }

    @Test func theRowIsLocalized() throws {
        let catalogUrl = Self.appRoot.appendingPathComponent("network/Shared/Resources/Localizable.xcstrings")
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: catalogUrl)) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: Any])
        for key in [
            "Use on a TV, console or router",
            "Opens ur.io in your browser. WireGuard, OpenVPN and SOCKS need Pro; HTTPS doesn't.",
            "Opens ur.io in your browser.",
            "Hosted proxies",
            "Get hosted proxies with UR Pro.",
            "Use hosted proxies again with UR Pro: HTTPS, SOCKS, WireGuard and OpenVPN.",
            "Your hosted proxies work until %@. Keep them with UR Pro.",
        ] {
            let entry = try #require(strings[key] as? [String: Any], "\(key) is not in the catalog")
            let localizations = try #require(entry["localizations"] as? [String: Any])
            for locale in ["ar", "de", "es", "ru", "zh-Hans", "ja", "fr"] {
                let unit = (localizations[locale] as? [String: Any])?["stringUnit"] as? [String: Any]
                #expect(unit?["value"] as? String != nil, "\(key) has no \(locale) translation")
            }
        }
    }
}
