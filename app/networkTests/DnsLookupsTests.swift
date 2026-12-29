//
//  DnsLookupsTests.swift
//  networkTests
//
//  The dns screen's recent lookups (DnsLookupsStore): the rows newest first,
//  each built once since a lookup never changes, what a row's result and
//  detail lines show (DnsLookupItem, DnsPresetCopy), and when the screen's
//  list is at the top of the lookups (DnsLookupsTop), which the controller
//  hears from the store for the "N new" pill.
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
            DnsPresetKey.lookupSourceNative,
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

    // MARK: the top of the lookups

    /// The place of the lookups in a list that shows from 100 to 700.
    private static func place(titleBottom: CGFloat? = nil, rowsTop: CGFloat? = nil) -> DnsLookupsPlace {
        DnsLookupsPlace(listTop: 100, listBottom: 700, titleBottom: titleBottom, rowsTop: rowsTop)
    }

    // `atTop` changes the value it is called on, which `#expect` takes only as
    // one side of a comparison: hence `== true` and `== false` below.

    /// The list is away only while the whole title is above what shows: not
    /// while a part of it shows, and not while it is still below.
    @Test func theListIsAwayOnlyWhileTheTitleIsAboveIt() {
        var top = DnsLookupsTop()
        #expect(top.atTop(Self.place(titleBottom: 900, rowsTop: 950)) == true)
        #expect(top.atTop(Self.place(titleBottom: 400, rowsTop: 450)) == true)
        #expect(top.atTop(Self.place(titleBottom: 101, rowsTop: 151)) == true)
        #expect(top.atTop(Self.place(titleBottom: 100, rowsTop: 150)) == false)
        #expect(top.atTop(Self.place(titleBottom: -800, rowsTop: -750)) == false)
        #expect(top.atTop(Self.place(titleBottom: 120, rowsTop: 170)) == true)
    }

    /// A screen that just opened has not reached the lookups: nothing
    /// reports, or the list alone.
    @Test func lookupsNotReachedAreAtTheTop() {
        var top = DnsLookupsTop()
        #expect(top.atTop(DnsLookupsPlace()) == true)
        #expect(top.atTop(Self.place()) == true)
        // rows alone never say that the title is above: it has not reported
        #expect(top.atTop(Self.place(rowsTop: 300)) == true)
    }

    /// A title that is not laid out is above the rows that show, also when
    /// the list moved so fast that it was last seen below, and below when no
    /// row shows any more.
    @Test func aTitleThatIsNotLaidOut() {
        var top = DnsLookupsTop()
        #expect(top.atTop(Self.place(titleBottom: 690)) == true)
        #expect(top.atTop(Self.place(rowsTop: 60)) == false)
        #expect(top.atTop(Self.place(rowsTop: 180)) == false)
        // a frame of a fast scroll whose rows have not caught up
        #expect(top.atTop(Self.place(rowsTop: -900)) == false)
        // back at the top of the screen, in one jump
        #expect(top.atTop(Self.place()) == true)
        // a row made ready below what shows
        #expect(top.atTop(Self.place(rowsTop: 700)) == true)
        #expect(top.atTop(Self.place(rowsTop: 150)) == false)
    }

    /// The list, the title and the rows report apart, in any order: the rows
    /// as the top of the first.
    @Test func thePartsOfThePlaceComeTogether() {
        let parts = [
            DnsLookupsPlace(rowsTop: 300),
            DnsLookupsPlace(listTop: 100, listBottom: 700),
            DnsLookupsPlace(rowsTop: 220),
            DnsLookupsPlace(titleBottom: 180),
            DnsLookupsPlace(),
        ]
        for order in [parts, parts.reversed()] {
            var place = DnsLookupsPlace()
            for part in order {
                place.merge(part)
            }
            #expect(place == Self.place(titleBottom: 180, rowsTop: 220))
        }
    }

    // MARK: what the controller hears

    /// A controller that holds its list while away, as the sdk's does. Safe
    /// for concurrent use.
    private final class FakeController: SdkDnsLookupViewController, @unchecked Sendable {
        private let stateLock = NSLock()
        private var reports: [Bool] = []
        private var pending = 0

        override init() {
            super.init(ref: NSObject())
        }

        var atTopReports: [Bool] {
            stateLock.withLock { reports }
        }

        func setPending(_ count: Int) {
            stateLock.withLock { pending = count }
        }

        override func add(_ listener: SdkDnsLookupsListenerProtocol?) -> SdkSubProtocol? {
            nil
        }

        override func getDnsLookups() -> SdkDnsLookupList? {
            nil
        }

        override func setAtTop(_ atTop: Bool) {
            stateLock.withLock {
                reports.append(atTop)
                if atTop {
                    pending = 0
                }
            }
        }

        override func pendingCount() -> Int {
            stateLock.withLock { pending }
        }

        override func close() {
        }
    }

    /// Opens a controller each time it is asked. Safe for concurrent use.
    private final class FakeDevice: SdkDeviceRemote, @unchecked Sendable {
        private let stateLock = NSLock()
        private var opened: [FakeController] = []
        private let pending: Int

        init(pending: Int) {
            self.pending = pending
            super.init(ref: NSObject())
        }

        var controllers: [FakeController] {
            stateLock.withLock { opened }
        }

        override func openDnsLookupViewController() -> SdkDnsLookupViewController? {
            let controller = FakeController()
            controller.setPending(pending)
            stateLock.withLock { opened.append(controller) }
            return controller
        }

        override func close(_ vc: SdkDnsLookupViewController?) {
        }
    }

    /// Returns once the work queued so far, and what it handed to the main
    /// queue, has run.
    private static func settle(_ queue: DispatchQueue) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                DispatchQueue.main.async {
                    continuation.resume()
                }
            }
        }
    }

    /// Each change goes to the controller once. The pill's tap reports the
    /// top and leaves the list's reports alone until its scroll is over.
    @MainActor
    @Test func theControllerHearsEachChange() async throws {
        let queue = DispatchQueue(label: "network.ur.test.dns-lookups")
        let device = FakeDevice(pending: 0)
        let store = DnsLookupsStore(deviceWorkQueue: queue)
        store.setup(device)
        store.setShown(true)
        await Self.settle(queue)
        let controller = try #require(device.controllers.first)
        #expect(store.atTop)
        #expect(controller.atTopReports == [])

        store.listScrolled(Self.place(titleBottom: 400))
        #expect(controller.atTopReports == [])
        store.listScrolled(Self.place(titleBottom: 80))
        store.listScrolled(Self.place(titleBottom: 20))
        #expect(!store.atTop)
        #expect(controller.atTopReports == [false])

        store.listScrolled(Self.place(titleBottom: 300))
        #expect(store.atTop)
        #expect(controller.atTopReports == [false, true])

        store.listScrolled(Self.place(rowsTop: 120))
        store.returnToTop()
        store.listScrolled(Self.place(rowsTop: 130))
        #expect(store.atTop)
        #expect(controller.atTopReports == [false, true, false, true])
        store.returned()
        store.listScrolled(Self.place(rowsTop: 130))
        #expect(!store.atTop)
        #expect(controller.atTopReports == [false, true, false, true, false])
        store.reset()
    }

    /// The pill's count is the controller's, none once the list is back at
    /// the top, and none without a controller.
    @MainActor
    @Test func thePillCountsWhatTheControllerHoldsBack() async throws {
        let queue = DispatchQueue(label: "network.ur.test.dns-lookups")
        let device = FakeDevice(pending: 3)
        let store = DnsLookupsStore(deviceWorkQueue: queue)
        store.setup(device)
        store.setShown(true)
        await Self.settle(queue)
        #expect(store.pendingCount == 3)

        store.listScrolled(Self.place(titleBottom: 80))
        store.returnToTop()
        #expect(store.pendingCount == 0)

        let controller = try #require(device.controllers.first)
        controller.setPending(2)
        store.returned()
        #expect(store.pendingCount == 2)
        store.reset()
        #expect(store.pendingCount == 0)
    }

    /// A controller starts at the top. One made while the screen is scrolled
    /// away hears it; a screen that opens anew is at the top.
    @MainActor
    @Test func aNewControllerHearsThatTheScreenIsAway() async throws {
        let queue = DispatchQueue(label: "network.ur.test.dns-lookups")
        let device = FakeDevice(pending: 0)
        let store = DnsLookupsStore(deviceWorkQueue: queue)
        store.setup(device)
        store.setShown(true)
        await Self.settle(queue)
        store.listScrolled(Self.place(titleBottom: 80))
        #expect(!store.atTop)

        // the device's stores are set up again under the screen
        store.setup(device)
        await Self.settle(queue)
        try #require(device.controllers.count == 2)
        #expect(device.controllers[1].atTopReports == [false])

        store.setShown(false)
        #expect(store.atTop)
        // a screen on its way out reports nothing more
        store.listScrolled(Self.place(titleBottom: 80))
        #expect(store.atTop)

        store.setShown(true)
        await Self.settle(queue)
        try #require(device.controllers.count == 3)
        #expect(device.controllers[2].atTopReports == [])
        store.reset()
    }
}
