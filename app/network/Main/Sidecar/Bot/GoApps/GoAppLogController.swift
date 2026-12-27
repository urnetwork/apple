//
//  GoAppLogController.swift
//  URnetwork
//
//  What a Go app printed (DESIGN-UI T76), over the sdk's
//  SidecarGoAppLogViewController: its last lines on its own page, and all of
//  them on a page of their own.
//

import Foundation
import URnetworkSdk

struct GoAppLogScreen: SidecarScreenValue {
    struct Line: SidecarRow {
        let id: String
        let version: Int64
        /// this app says it of the Go app, which printed none of it
        let isOurs: Bool
        /// what the Go app printed, someone else's words
        let text: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// how many of the last lines the Go app's own page shows
    var tailCount = 0
    /// there is more than that
    var hasMore = false
    var canSearch = false
    /// when the device whose log it is was last here, nil while it is
    var asOf: Date?
    var search = ""
    var lines = SidecarRows<Line>()

    var tail: [Line] { Array(lines.rows.suffix(tailCount)) }
}

final class GoAppLogController: SidecarScreenController {
    private let log: SdkSidecarGoAppLogViewController

    /// The log of the device that is given, "" for this one.
    init?(_ source: SidecarSource, key: String, deviceId: String = "") {
        guard let log = source.sidecar.openGoAppLogViewController(source.api, key: key) else { return nil }
        self.log = log
        if !deviceId.isEmpty {
            log.setDevice(deviceId)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = log.add(GoAppLogChanges(changed))
        return { sub?.close() }
    }

    func start() { log.start() }
    func stop() { log.stop() }
    func close() { log.close() }

    func read(after held: GoAppLogScreen?) -> GoAppLogScreen? {
        sidecarRead(after: held, from: GoAppLogScreen(), since: log.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.tailCount = snapshot.tailCount
            next.hasMore = snapshot.hasMore
            next.canSearch = snapshot.canSearch
            next.asOf = sidecarDate(millis: snapshot.asOfMillis)
            next.search = snapshot.search
            return next.lines.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map {
                    GoAppLogScreen.Line(
                        id: $0.key, version: $0.version, isOurs: $0.streamId == SdkSidecarGoAppLogApp, text: $0.text
                    )
                }
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { log.refresh() }
    func setDevice(_ deviceId: String) { log.setDevice(deviceId) }
    func setSearch(_ text: String) { log.setSearch(text) }
    func loadOlder() { log.loadOlder() }
    func loadNewer() { log.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { log.setAtNewest(isAtNewest) }
}

/// The controller's listener, on an sdk thread.
private final class GoAppLogChanges: NSObject, SdkSidecarGoAppLogChangeListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func goAppLogChanged() {
        changed()
    }
}
