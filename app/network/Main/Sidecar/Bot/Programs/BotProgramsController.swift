//
//  BotProgramsController.swift
//  URnetwork
//
//  Every program of the person (DESIGN-UI T13) over the sdk's
//  SidecarProgramsViewController.
//

import Foundation
import URnetworkSdk

/// Where agents of a program run. Its name is a device's, "" for one that is
/// known by its kind alone.
struct BotProgramPlace: Hashable {
    /// an SdkSidecarProgramPlace*
    let kindId: String
    let name: String

    init(kindId: String, name: String) {
        self.kindId = kindId
        self.name = name
    }

    init(_ place: SdkSidecarProgramPlace) {
        self.init(kindId: place.kind, name: place.name)
    }
}

/// One program, in the list and on its own page. Its name and its source are
/// someone's words.
struct BotProgram: SidecarRow {
    let id: String
    let version: Int64
    let groupId: String
    let name: String
    /// an SdkSidecarProgramKind*
    let kindId: String
    let source: String
    let isFavorite: Bool
    let agentsRunning: Int
    let agentsTotal: Int
    let places: [BotProgramPlace]
    /// nil where it isn't known
    let spendTodayNanoUsd: Int64?
    let nextRunAt: Date?
    /// its schedule waits on the person
    let isSchedulePaused: Bool
    let problemCount: Int
    let status: BotWorkStatus
    /// the run the status is of
    let runId: String
    let canSchedule: Bool
    let canStop: Bool
    /// an SdkSidecarProgramAct*: the one on its way, and the one that failed
    let makingId: String
    let failedId: String
    /// off on every device until the person keeps one of its texts
    var isNotChecked = false
}

struct BotProgramsScreen: SidecarScreenValue {
    struct Group: Identifiable {
        /// an SdkSidecarProgramSection*, or in a longer list what they do now
        let id: String
        let count: Int
        let isUrgent: Bool
    }

    /// An agent of no program, seen on one of the person's devices.
    struct External: Identifiable {
        let name: String
        let harness: String
        let model: String
        let isRunning: Bool
        let place: BotProgramPlace?

        var id: String { name }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var count = 0
    /// more than a hundred: they come in pages
    var isLarge = false
    var groups: [Group] = []
    var canSearch = false
    var query = ""
    // what it is narrowed to, "" for all
    var activityId = ""
    var kindId = ""
    var placeId = ""
    /// how many match
    var foundCount = 0
    var rows = SidecarRows<BotProgram>()
    var external: [External] = []
    /// some of what is shown could not be read
    var isPartial = false
}

final class BotProgramsController: SidecarScreenController {
    private let programs: SdkSidecarProgramsViewController

    init?(_ source: SidecarSource) {
        guard let programs = source.sidecar.openProgramsViewController(source.api) else { return nil }
        self.programs = programs
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = programs.add(BotProgramsChanges(changed))
        return { sub?.close() }
    }

    func start() { programs.start() }
    func stop() { programs.stop() }
    func close() { programs.close() }

    func read(after held: BotProgramsScreen?) -> BotProgramsScreen? {
        sidecarRead(after: held, from: BotProgramsScreen(), since: programs.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.count = snapshot.count
            next.isLarge = snapshot.size == SdkSidecarSizeLarge
            next.groups = sidecarValues(snapshot.groups?.len(), { snapshot.groups?.get($0) }) {
                .init(id: $0.id_, count: $0.count, isUrgent: $0.urgent)
            }
            next.canSearch = snapshot.canSearch
            next.query = snapshot.search
            next.activityId = snapshot.activityGroup
            next.kindId = snapshot.kind
            next.placeId = snapshot.place
            next.foundCount = snapshot.found
            next.external = sidecarValues(snapshot.external?.len(), { snapshot.external?.get($0) }) {
                .init(
                    name: $0.name, harness: $0.harness, model: $0.model, isRunning: $0.running,
                    place: $0.place.map(BotProgramPlace.init)
                )
            }
            next.isPartial = snapshot.partial || snapshot.statusFailed
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).flatMap(BotProgram.init)
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func retry() { programs.refresh() }
    func loadOlder() { programs.loadOlder() }
    func loadNewer() { programs.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { programs.setAtNewest(isAtNewest) }
    func search(_ words: String) { programs.setSearch(words) }
    func narrow(activityId: String, kindId: String, placeId: String) {
        programs.setFilter(activityId, kind: kindId, place: placeId)
    }
    func setFavorite(_ program: BotProgram, _ isFavorite: Bool) {
        programs.setFavorite(program.id, favorite: isFavorite)
    }
    /// Only its agents on this device.
    func stopProgram(_ program: BotProgram) { programs.stopProgram(program.id) }
}

/// The controller's listener, on an sdk thread.
private final class BotProgramsChanges: NSObject, SdkSidecarProgramsChangeListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func programsChanged() {
        changed()
    }
}

extension BotProgram {
    init?(_ row: SdkSidecarProgramRow) {
        guard let status = row.status else { return nil }
        self.init(
            id: row.key,
            version: row.version,
            groupId: row.group,
            name: row.name,
            kindId: row.kind,
            source: row.source,
            isFavorite: row.favorite,
            agentsRunning: Int(row.agentsRunning),
            agentsTotal: Int(row.agentsTotal),
            places: sidecarValues(row.places?.len(), { row.places?.get($0) }, BotProgramPlace.init),
            spendTodayNanoUsd: row.hasSpendToday ? row.spendTodayNanoUsd : nil,
            nextRunAt: sidecarDate(millis: row.nextRunAtMillis),
            isSchedulePaused: row.schedulePaused,
            problemCount: Int(row.problemCount),
            status: BotWorkStatus(status),
            runId: row.runId,
            canSchedule: row.canSchedule,
            canStop: row.canStop,
            makingId: row.making,
            failedId: row.failed,
            isNotChecked: row.notChecked
        )
    }
}
