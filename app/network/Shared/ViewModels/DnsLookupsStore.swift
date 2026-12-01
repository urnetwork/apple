//
//  DnsLookupsStore.swift
//  URnetwork
//

import Foundation
import URnetworkSdk

/**
 * A recent dns lookup of an app on this device, as its row shows it: the
 * sdk's lookup and what the sdk says the row shows of it
 * (`DescribeDnsLookup`), copied out of the sdk once. A lookup never changes
 * once the device makes it. The name, addresses and server are only shown:
 * never logged, saved or sent.
 */
struct DnsLookupItem: Identifiable, Equatable {
    let id: String
    let time: Date
    // the question's name, without the trailing dot
    let name: String
    // the record type's mnemonic (A, AAAA, HTTPS, TYPE<n>), never translated
    let type: String
    // the sdk's DnsLookupResult*
    let result: String
    // the response code, empty when no response reached the app
    let rcode: String
    let addrs: [String]
    let cached: Bool
    let stale: Bool
    let latencyMillis: Int64
    // the host of the DoH server that answered, else empty
    let server: String
    // the sdk's summary: localization key ids, and the source key's arguments
    let resultKey: String
    let sourceKey: String
    let sourceNameProvider: String
    let sourceCountryCode: String

    /// The second line: the result key's message, else the answer's
    /// addresses, or its response code when it carried no address.
    var resultLine: DnsLookupResultLine {
        if !resultKey.isEmpty {
            return .key(resultKey)
        }
        if !addrs.isEmpty {
            return .answer(addrs.joined(separator: ", "))
        }
        return .answer(rcode)
    }

    /// The second line's color: a block in the local traffic list's blocked
    /// color, a failure muted.
    var resultTone: DnsLookupResultTone {
        switch result {
        case SdkDnsLookupResultBlocked:
            return .blocked
        case SdkDnsLookupResultFailed:
            return .failed
        default:
            return .normal
        }
    }

    /// The third line from its parts, in order, the empty ones left out.
    static func detailLine(_ parts: [String]) -> String {
        parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension DnsLookupItem {
    /// The row of `lookup`, under `id`.
    init(_ lookup: SdkDnsLookup, id: String) {
        let summary = SdkDescribeDnsLookup(lookup)
        self.init(
            id: id,
            time: Date(timeIntervalSince1970: TimeInterval(lookup.time) / 1000.0),
            name: lookup.name,
            type: lookup.type,
            result: lookup.result,
            rcode: lookup.rcode,
            addrs: Self.strings(lookup.addrs),
            cached: lookup.cached,
            stale: lookup.stale,
            latencyMillis: lookup.latencyMillis,
            server: lookup.server,
            resultKey: summary?.resultKey ?? "",
            sourceKey: summary?.sourceKey ?? "",
            sourceNameProvider: summary?.sourceNameProvider ?? "",
            sourceCountryCode: summary?.sourceCountryCode ?? ""
        )
    }

    private static func strings(_ list: SdkStringList?) -> [String] {
        guard let list else {
            return []
        }
        var values: [String] = []
        values.reserveCapacity(list.len())
        for i in 0..<list.len() {
            values.append(list.get(i))
        }
        return values
    }
}

/// The second line of a lookup row (DnsLookupItem.resultLine).
enum DnsLookupResultLine: Equatable {
    /// the answer as it is: its addresses, or its response code
    case answer(String)
    /// a result's localization key id (DnsLookupSummary.ResultKey)
    case key(String)
}

/// The color of a lookup row's second line (DnsLookupItem.resultTone).
enum DnsLookupResultTone {
    case normal
    case blocked
    case failed
}

/**
 * The rows of the recent lookups, newest first, from the view controller's
 * list, oldest first. A row already built is kept as it is, since a lookup
 * never changes: a report reads each lookup's id, and only the new lookups
 * whole. A lookup without an id, or with one the list already has, gets one
 * of its own, so no id repeats.
 */
struct DnsLookupsProjection {
    private(set) var rows: [DnsLookupItem] = []

    mutating func clear() {
        rows = []
    }

    /// The rows of `lookups`, oldest first: `id` reads a lookup's id, and
    /// `make` builds the row of a lookup there is no row for yet.
    mutating func refresh<Lookup>(
        _ lookups: [Lookup],
        id: (Lookup) -> String?,
        make: (Lookup, String) -> DnsLookupItem
    ) -> [DnsLookupItem] {
        let previous = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var listedIds = Set<String>()
        var next: [DnsLookupItem] = []
        next.reserveCapacity(lookups.count)
        for lookup in lookups.reversed() {
            var rowId = id(lookup) ?? ""
            if rowId.isEmpty || listedIds.contains(rowId) {
                rowId = UUID().uuidString
            }
            listedIds.insert(rowId)
            next.append(previous[rowId] ?? make(lookup, rowId))
        }
        rows = next
        return rows
    }
}

private class DnsLookupsListener: NSObject, SdkDnsLookupsListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func dnsLookupsChanged() {
        callback()
    }
}

/**
 * The dns screen's recent lookups (sdk DnsLookupViewController), newest
 * first, as BlockActionsStore publishes the local traffic list's routing
 * activity.
 *
 * The view controller is open only while the dns screen shows (`setShown`)
 * and the store has a device. DnsSettingsStore sets the store up with its
 * device and resets it, so the controller follows the device as the block
 * action one does (DeviceStores): while the window shows on macOS, while the
 * app is in the foreground on iOS. It keeps the block action controller's
 * window (5 minutes, the newest 200), and the device keeps the recent past,
 * so the list is full when the screen opens. Each report of the controller
 * is read on the main actor, as BlockActionsStore reads its own, and the
 * rows are published only when they change.
 *
 * Opening the controller adds its listener on the device and reads the
 * device's window, rpcs under the device's state lock, which a connect or
 * disconnect command holds through its own rpc: it opens on the device work
 * queue and is handed to the main actor, and it closes on that queue too.
 * Its own listener and list make no device call.
 *
 * Memory only: the rows go when the screen closes or the store resets.
 */
@MainActor
final class DnsLookupsStore: ObservableObject {

    /// newest first
    @Published private(set) var lookups: [DnsLookupItem] = []

    private var device: SdkDeviceRemote?
    private var viewController: SdkDnsLookupViewController?
    // the controller's own listener
    private var lookupsSub: SdkSubProtocol?
    private var projection = DnsLookupsProjection()
    // the dns screen shows the lookups
    private var shown = false
    // an open is queued on the device work queue
    private var opening = false
    // advanced by every close: a controller opened, or a report made, for a
    // screen or a device since retired changes nothing
    private var generation = 0
    // the controller opens and closes here, off the main actor (DeviceStores)
    private let deviceWorkQueue: DispatchQueue

    init(deviceWorkQueue: DispatchQueue = newDeviceWorkQueue()) {
        self.deviceWorkQueue = deviceWorkQueue
    }

    func setup(_ device: SdkDeviceRemote) {
        reset()

        self.device = device
        open()
    }

    /// Makes no call on the device: the controller closes on the device work
    /// queue. The screen's visibility stays, so the next setup opens again.
    func reset() {
        close()
        device = nil
    }

    /// The dns screen shows (`true`) or not. One caller drives it, the screen
    /// as a whole.
    func setShown(_ shown: Bool) {
        guard self.shown != shown else {
            return
        }
        self.shown = shown
        if shown {
            open()
        } else {
            close()
        }
    }

    private func open() {
        guard shown, let device, viewController == nil, !opening else {
            return
        }
        opening = true
        let generation = self.generation
        let deviceWorkQueue = self.deviceWorkQueue
        let work = DnsLookupViewControllerOpenWork(device: device)
        readOnDeviceWorkQueue(deviceWorkQueue, work.run) { [weak self] viewController in
            guard let self, self.generation == generation else {
                // the screen closed, or the device changed, while it opened
                if let viewController {
                    closeDnsLookupViewController(viewController, device: device, on: deviceWorkQueue)
                }
                return
            }
            self.opening = false
            if let viewController {
                self.adopt(viewController)
            }
        }
    }

    /// Listens to the opened controller and reads its list, as
    /// BlockActionsStore does its controller in setup.
    private func adopt(_ viewController: SdkDnsLookupViewController) {
        self.viewController = viewController
        let generation = self.generation
        self.lookupsSub = viewController.add(DnsLookupsListener { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else {
                    return
                }
                self.update()
            }
        })
        update()
    }

    /// Retires the controller and the rows. The controller's own listener
    /// closes at once; the controller, which removes its listener from the
    /// device, on the device work queue.
    private func close() {
        generation += 1
        opening = false
        lookupsSub?.close()
        lookupsSub = nil
        if let viewController {
            closeDnsLookupViewController(viewController, device: device, on: deviceWorkQueue)
        }
        viewController = nil
        projection.clear()
        if !lookups.isEmpty {
            lookups = []
        }
    }

    private func update() {
        guard let viewController else {
            return
        }
        var sdkLookups: [SdkDnsLookup] = []
        if let list = viewController.getDnsLookups() {
            sdkLookups.reserveCapacity(list.len())
            for i in 0..<list.len() {
                if let lookup = list.get(i) {
                    sdkLookups.append(lookup)
                }
            }
        }
        let rows = projection.refresh(
            sdkLookups,
            id: { $0.dnsLookupId?.idStr },
            make: { DnsLookupItem($0, id: $1) }
        )
        // the controller reports every window the device pushes and every
        // eviction, which often leave the rows as they were
        if rows != lookups {
            lookups = rows
        }
    }
}

/// Opens the lookup view controller on the device work queue. Unchecked: the
/// device is a gomobile proxy that may be called from any thread, and
/// nothing here changes after the hand off.
private struct DnsLookupViewControllerOpenWork: @unchecked Sendable {
    let device: SdkDeviceRemote

    func run() -> SdkDnsLookupViewController? {
        device.openDnsLookupViewController()
    }
}

/// Closes `viewController` on `queue`, through the device that opened it, as
/// BlockActionsStore closes its controller.
private func closeDnsLookupViewController(
    _ viewController: SdkDnsLookupViewController,
    device: SdkDeviceRemote?,
    on queue: DispatchQueue
) {
    closeOnDeviceWorkQueue(queue, []) {
        if let device {
            device.close(viewController)
        } else {
            viewController.close()
        }
    }
}
