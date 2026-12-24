//
//  TuningController.swift
//  URnetwork
//
//  The models that can be tuned (Settings › Models › Tuning), over the sdk's
//  SidecarTuningViewController: by what pays for them, the tuning under way
//  first.
//

import Foundation
import URnetworkSdk

struct TuningScreen: SidecarScreenValue {
    struct Row: SidecarRow {
        /// the model's name, which opens its page
        let id: String
        let version: Int64
        let groupId: String
        let name: String
        let providerName: String
        /// how its tuning stands, an SdkSidecarTuning*
        let stateId: String
        let pays: String
        let pauseId: String
        let until: Date?
        let runs: Int
        let likelyRuns: Int
        let whyNot: ModelTuningScreen.WhyNot?
        /// the day of the person's own settings, "" for the release's
        let inUseDay: String
        let staleId: String
    }

    struct Group: Identifiable {
        let id: String
        /// an SdkSidecarTuningGroup*
        let kindId: String
        let planName: String
        let count: Int
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// a tuning runs here: in this app, or in this computer's ur
    var isRunHere = true
    var query = ""
    var groups: [Group] = []
    var rows = SidecarRows<Row>()
    var isNoMatch = false

    /// From how many models on a search helps.
    static let searchFrom = 13

    /// Nil while the list doesn't say: it isn't read, or shows what was looked
    /// for alone.
    var isAnyRunning: Bool? {
        guard shown.body == .content, query.isEmpty else { return nil }
        return isRunHere && rows.rows.contains { $0.stateId == SdkSidecarTuningRunning }
    }

    var canSearch: Bool { !query.isEmpty || Self.searchFrom <= groups.reduce(0) { $0 + $1.count } }
}

final class TuningController: SidecarScreenController {
    private let tuning: SdkSidecarTuningViewController

    init?(_ source: SidecarSource) {
        guard let tuning = source.sidecar.openTuningViewController(source.api) else { return nil }
        self.tuning = tuning
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = tuning.add(TuningChanges(changed))
        return { sub?.close() }
    }

    func start() { tuning.start() }
    func stop() { tuning.stop() }
    func close() { tuning.close() }

    func read(after held: TuningScreen?) -> TuningScreen? {
        sidecarRead(after: held, from: TuningScreen(), since: tuning.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.isRunHere = snapshot.runsHere
            next.query = snapshot.query
            next.groups = sidecarValues(snapshot.groups?.len(), { snapshot.groups?.get($0) }) {
                .init(id: $0.key, kindId: $0.groupId, planName: $0.planName, count: $0.count)
            }
            next.isNoMatch = snapshot.noMatch
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(TuningScreen.Row.init)
            }
        }
    }

    func refresh() { tuning.refresh() }
    func search(_ words: String) { tuning.setQuery(words) }
    func loadOlder() { tuning.loadOlder() }
}

/// The controller's listener, on an sdk thread.
private final class TuningChanges: NSObject, SdkSidecarTuningViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func tuningViewChanged() {
        changed()
    }
}

private extension TuningScreen.Row {
    init(_ row: SdkSidecarTuningRow) {
        id = row.key
        version = row.version
        groupId = row.groupKey
        name = row.name
        providerName = row.providerName
        stateId = row.state
        pays = row.pays
        pauseId = row.pauseId
        until = sidecarDate(millis: row.untilMillis)
        runs = row.runs
        likelyRuns = row.likelyAll
        whyNot = .init(id: row.whyNotId, text: row.whyNot, pays: row.pays)
        inUseDay = row.inUseDay
        staleId = row.staleId
    }
}
