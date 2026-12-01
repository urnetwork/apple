//
//  DnsLookupsTests.swift
//  networkTests
//
//  The dns screen's recent lookups (DnsLookupsStore): the rows newest first,
//  each built once since a lookup never changes, and what a row's result and
//  detail lines show (DnsLookupItem, DnsPresetCopy).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct DnsLookupsTests {

    /// A lookup as the view controller lists it.
    private struct Lookup {
        let id: String?
    }

    private static func item(
        id: String = "id",
        result: String = SdkDnsLookupResultAnswered,
        rcode: String = "NOERROR",
        addrs: [String] = [],
        resultKey: String = ""
    ) -> DnsLookupItem {
        DnsLookupItem(
            id: id,
            time: Date(timeIntervalSince1970: 0),
            name: "example.com",
            type: "A",
            result: result,
            rcode: rcode,
            addrs: addrs,
            cached: false,
            stale: false,
            latencyMillis: 12,
            server: "",
            resultKey: resultKey,
            sourceKey: "",
            sourceNameProvider: "",
            sourceCountryCode: ""
        )
    }

    /// The controller lists the oldest first; the rows show the newest first.
    @Test func theRowsAreNewestFirst() {
        var projection = DnsLookupsProjection()
        let rows = projection.refresh(
            [Lookup(id: "a"), Lookup(id: "b"), Lookup(id: "c")],
            id: { $0.id },
            make: { _, id in Self.item(id: id) }
        )
        #expect(rows.map(\.id) == ["c", "b", "a"])
    }

    /// As the window slides, only the new lookups are built: the rows that
    /// stay are the ones already built.
    @Test func aLookupIsBuiltOnce() {
        var projection = DnsLookupsProjection()
        var built: [String] = []
        _ = projection.refresh([Lookup(id: "a"), Lookup(id: "b")], id: { $0.id }, make: { _, id in
            built.append(id)
            return Self.item(id: id)
        })
        let rows = projection.refresh([Lookup(id: "b"), Lookup(id: "c")], id: { $0.id }, make: { _, id in
            built.append(id)
            return Self.item(id: id)
        })
        #expect(rows.map(\.id) == ["c", "b"])
        #expect(built == ["b", "a", "c"])
    }

    /// A lookup without an id, or with one the list already has, gets one of
    /// its own, so no row id repeats.
    @Test func noRowIdRepeats() {
        var projection = DnsLookupsProjection()
        let rows = projection.refresh(
            [Lookup(id: nil), Lookup(id: "a"), Lookup(id: "a"), Lookup(id: "")],
            id: { $0.id },
            make: { _, id in Self.item(id: id) }
        )
        #expect(rows.count == 4)
        #expect(Set(rows.map(\.id)).count == 4)
        #expect(rows.contains { $0.id == "a" })
    }

    /// The sdk's result key when it gives one, else the addresses, else the
    /// response code.
    @Test func theResultLine() {
        let blocked = Self.item(result: SdkDnsLookupResultBlocked, addrs: ["0.0.0.0"], resultKey: DnsPresetKey.lookupBlocked)
        #expect(blocked.resultLine == .key(DnsPresetKey.lookupBlocked))
        #expect(Self.item(addrs: ["192.0.2.1", "2001:db8::1"]).resultLine == .answer("192.0.2.1, 2001:db8::1"))
        #expect(Self.item(rcode: "NOERROR").resultLine == .answer("NOERROR"))
    }

    /// A block reads in the blocked color and a failure muted.
    @Test func theResultTone() {
        #expect(Self.item(result: SdkDnsLookupResultBlocked).resultTone == .blocked)
        #expect(Self.item(result: SdkDnsLookupResultFailed).resultTone == .failed)
        for result in [SdkDnsLookupResultAnswered, SdkDnsLookupResultNoRecords, SdkDnsLookupResultTruncated] {
            #expect(Self.item(result: result).resultTone == .normal, "\(result)")
        }
    }

    @Test func theDetailLineLeavesOutEmptyParts() {
        #expect(DnsLookupItem.detailLine(["AdGuard Family", "", "", "12 ms", "dns.example"]) == "AdGuard Family · 12 ms · dns.example")
        #expect(DnsLookupItem.detailLine(["", "3 ms", ""]) == "3 ms")
    }

    /// Every key the sdk describes a lookup with has its message (the sdk's
    /// testingDnsLookupLocalizationKeys); a key this build does not know
    /// shows nothing. The arguments show as they are, in every language.
    @Test func everyLookupKeyHasItsMessage() {
        for key in [DnsPresetKey.lookupNoRecords, DnsPresetKey.lookupBlocked, DnsPresetKey.lookupFailed, DnsPresetKey.lookupTruncated] {
            #expect(dnsLookupResultText(key) != nil, "\(key)")
        }
        #expect(dnsLookupResultText("dns_lookup_unknown") == nil)

        for key in [
            DnsPresetKey.lookupSourceFailover,
            DnsPresetKey.lookupSourceLocal,
            DnsPresetKey.lookupSourceFallback,
            DnsPresetKey.lookupSourceBlocker,
            DnsPresetKey.providerDefault,
            DnsPresetKey.providerCustom,
            DnsPresetKey.providerRegional,
            DnsPresetKey.nameAdBlocking,
        ] {
            #expect(dnsLookupSourceText(key, provider: "AdGuard", country: "Japan") != nil, "\(key)")
        }
        #expect(dnsLookupSourceText("", provider: "", country: "") == nil)
        #expect(dnsLookupSourceText("dns_lookup_source_unknown", provider: "", country: "") == nil)
        #expect(dnsLookupSourceText(DnsPresetKey.providerRegional, provider: "", country: "Japan")?.contains("Japan") == true)
        #expect(dnsLookupSourceText(DnsPresetKey.nameFamily, provider: "AdGuard", country: "")?.contains("AdGuard") == true)
    }

    /// Apple keys a string by its English text, so the fixed words must be
    /// the localizations store's sources exactly.
    @Test func theFixedWordsAreTheStoreSources() {
        #expect(DnsLookupCopy.title.key == "Recent lookups")
        #expect(DnsLookupCopy.empty.key == "DNS lookups appear here while connected.")
        #expect(DnsLookupCopy.note.key == "Kept only on this device for a few minutes. Never sent anywhere.")
        #expect(DnsLookupCopy.cached.key == "Cached")
        #expect(DnsLookupCopy.stale.key == "Stale")
        #expect(DnsLookupCopy.latency(milliseconds: 12).key == "%lld ms")
    }
}
