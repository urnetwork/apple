//
//  MemoryController.swift
//  URnetwork
//
//  Settings > Memory over the sdk's SidecarMemoryViewController.
//

import Foundation
import URnetworkSdk

struct MemoryScreen: SidecarScreenValue {
    /// One remembered thing. A model, a tool or a message wrote its words.
    struct Row: SidecarRow {
        let id: String
        let version: Int64
        /// an SdkSidecarMemory* kind
        let kindId: String
        let text: String
        /// why, how and what passed, those that are known
        let evidence: [String]
        let isAmbiguous: Bool
        let at: Date?
        let canChange: Bool
    }

    /// how many are of a kind
    struct Count {
        let kindId: String
        let count: Int
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var isOn = false
    /// nothing was recorded yet, so there is no place for it to be on or off
    var hasNoVault = false
    var counts: [Count] = []
    var kindId = ""
    var query = ""
    var hasNoMatch = false
    /// all of it as shown, for erasing all of it
    var revision = ""
    var canAct = false
    /// an SdkSidecarMemoryAct* on its way, and on what
    var actId = ""
    var actKey = ""
    /// why the last one failed
    var failedId = ""
    var rows = SidecarRows<Row>()

    /// Whether it is on isn't known where it could not be read.
    var hasSwitch: Bool { !hasNoVault && (shown.body == .content || shown.body == .empty) }
}

final class MemoryController: SidecarScreenController {
    private let memory: SdkSidecarMemoryViewController

    init?(_ source: SidecarSource) {
        guard let memory = source.sidecar.openMemoryViewController(source.api) else { return nil }
        self.memory = memory
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = memory.add(MemoryChanges(changed))
        return { sub?.close() }
    }

    func start() { memory.start() }
    func stop() { memory.stop() }
    func close() { memory.close() }

    func read(after held: MemoryScreen?) -> MemoryScreen? {
        sidecarRead(after: held, from: MemoryScreen(), since: memory.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.isOn = snapshot.enabled
            next.hasNoVault = snapshot.noVault
            next.counts = [
                (SdkSidecarMemoryPreference, snapshot.preferenceCount),
                (SdkSidecarMemorySuccess, snapshot.successCount),
                (SdkSidecarMemoryRepair, snapshot.repairCount),
            ].filter { 0 < $0.1 }.map { .init(kindId: $0.0, count: $0.1) }
            next.kindId = snapshot.kind
            next.query = snapshot.query
            next.hasNoMatch = snapshot.noMatch
            next.revision = snapshot.revision
            next.canAct = snapshot.canAct
            next.actId = snapshot.act
            next.actKey = snapshot.actKey
            next.failedId = snapshot.failedReason
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map {
                    .init(
                        id: $0.key,
                        version: $0.version,
                        kindId: $0.kind,
                        text: $0.text,
                        evidence: [$0.why, $0.how, $0.passedCheck].filter { !$0.isEmpty },
                        isAmbiguous: $0.ambiguous,
                        at: sidecarDate(millis: $0.timeMillis),
                        canChange: $0.canChange
                    )
                }
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { memory.refresh() }
    func loadOlder() { memory.loadOlder() }
    func loadNewer() { memory.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { memory.setAtNewest(isAtNewest) }
    func search(kindId: String, text: String) { memory.search(kindId, text: text) }
    func setOn(_ isOn: Bool) { memory.setEnabled(isOn) }
    func change(_ row: MemoryScreen.Row, to text: String) {
        memory.changePreference(row.id, version: row.version, text: text)
    }
    func erase(_ row: MemoryScreen.Row) { memory.erase(row.id, version: row.version) }
    /// What was shown is what is erased: the sdk refuses anything remembered
    /// since.
    func eraseAll(revision: String) { memory.eraseAll(revision) }
}

/// The controller's listener, on an sdk thread.
private final class MemoryChanges: NSObject, SdkSidecarMemoryListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func memoryChanged() {
        changed()
    }
}
