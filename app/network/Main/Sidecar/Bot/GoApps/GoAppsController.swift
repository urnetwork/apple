//
//  GoAppsController.swift
//  URnetwork
//
//  The person's Go apps on the Programs page (DESIGN-UI T13), over the sdk's
//  SidecarGoAppsViewController. A Go app is a small program written in Go and
//  run inside URnetwork, and no program of the Bot's: it has no agents.
//

import Foundation
import URnetworkSdk

struct GoAppsScreen: SidecarScreenValue {
    struct Row: SidecarRow {
        let id: String
        let version: Int64
        /// an SdkSidecarGoAppGroup*
        var groupId = ""
        /// someone else's words, as are the devices and the agent
        let name: String
        /// an SdkSidecarGoAppState*
        let stateId: String
        /// when a device that is off said so: the state is an old one
        var seenAt: Date?
        /// it asks whether it is still needed
        var isIdle = false
        var isBuilding = false
        var isOnThisDevice = false
        var deviceNames: [String] = []
        /// the first address it publishes, "" for none, and how many more
        var host = ""
        var moreHostCount = 0
        /// who built it, until the person allows more, "" for the person
        var agentName = ""
        /// its Go version has a security hole that is known
        var hasHole = false
    }

    /// One heading of a list of more than twelve.
    struct Group: Identifiable {
        /// an SdkSidecarGoAppGroup*
        let id: String
        let count: Int
        let isUrgent: Bool
    }

    /// How the last one that was asked for went.
    struct Make: Equatable {
        let name: String
        let isMaking: Bool
        /// why it wasn't made, "" for no reason
        let errorId: String
        /// the core's words, for the person here
        let errorText: String
        /// the one that was made, "" until then
        let key: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var count = 0
    var needsYouCount = 0
    var groups: [Group] = []
    var canSearch = false
    var search = ""
    var foundCount = 0
    var rows = SidecarRows<Row>()
    /// a new one can be made, also by a person who has none
    var canMake = false
    var make: Make?

    /// For a person who has none, or whose core can't have any, there is no
    /// heading.
    var isShown: Bool { shown.body == .content || shown.body == .failed }
}

final class GoAppsController: SidecarScreenController {
    private let apps: SdkSidecarGoAppsViewController

    init?(_ source: SidecarSource) {
        guard let apps = source.sidecar.openGoAppsViewController(source.api) else { return nil }
        self.apps = apps
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = apps.add(GoAppsChanges(changed))
        return { sub?.close() }
    }

    func start() { apps.start() }
    func stop() { apps.stop() }
    func close() { apps.close() }

    func read(after held: GoAppsScreen?) -> GoAppsScreen? {
        sidecarRead(after: held, from: GoAppsScreen(), since: apps.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.count = snapshot.count
            next.needsYouCount = snapshot.needsYouCount
            next.groups = sidecarValues(snapshot.groups?.len(), { snapshot.groups?.get($0) }) {
                .init(id: $0.id_, count: $0.count, isUrgent: $0.urgent)
            }
            next.canSearch = snapshot.canSearch
            next.search = snapshot.search
            next.foundCount = snapshot.found
            next.canMake = snapshot.canMake
            next.make = snapshot.make.map {
                GoAppsScreen.Make(
                    name: $0.name, isMaking: $0.making, errorId: $0.errorId, errorText: $0.errorText, key: $0.key
                )
            }
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(GoAppsScreen.Row.init)
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { apps.refresh() }
    func setSearch(_ text: String) { apps.setSearch(text) }
    func loadOlder() { apps.loadOlder() }
    /// `make` says how it goes. It goes on when the page closes.
    func make(_ name: String) { apps.makeGoApp(name) }
    /// The answer was seen.
    func dismissMake() { apps.dismissMake() }
}

/// The controller's listener, on an sdk thread.
private final class GoAppsChanges: NSObject, SdkSidecarGoAppsChangeListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func goAppsChanged() {
        changed()
    }
}

private extension GoAppsScreen.Row {
    init(_ row: SdkSidecarGoAppRow) {
        id = row.key
        version = row.version
        groupId = row.groupId
        name = row.name
        stateId = row.stateId
        seenAt = sidecarDate(millis: row.seenAtMillis)
        isIdle = row.idle
        isBuilding = row.building
        isOnThisDevice = row.onThisDevice
        deviceNames = row.deviceNames.map(sidecarStrings) ?? []
        host = row.host
        moreHostCount = row.moreHostCount
        agentName = row.agentName
        hasHole = row.hasHole
    }
}
