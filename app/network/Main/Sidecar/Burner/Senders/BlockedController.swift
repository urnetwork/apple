//
//  BlockedController.swift
//  URnetwork
//
//  Every sender the person decided on, as plain values (DESIGN-UI B25; sdk,
//  sidecar_mail_blocked_view_controller.go).
//

import Foundation
import URnetworkSdk

struct BlockedScreen: SidecarScreenValue {
    /// It is about someone's mail, so it is never printed.
    struct Sender: SidecarRow, CustomStringConvertible, CustomReflectable {
        let id: String
        let version: Int64
        let name: String
        let kind: String
        /// an SdkSidecarMailBlocked* value
        let state: String
        let failureId: String
        let decidedAt: Date?
        let unsubscribeUrl: String
        let subscribeUrl: String
        let canUnblock: Bool
        /// an SdkSidecarMailCleanup* value, "" where it can't change
        let changeTo: String
        let task: BurnerTask
        /// the rule that left the list, an SdkSidecarMailRule* name, "" for the
        /// person's own decision
        let ruleId: String
        /// the list's own page joins it again
        let canSubscribe: Bool
        /// the rules can be told to keep it from now on, and were
        let canKeep: Bool
        let isKept: Bool

        var description: String { "BlockedScreen.Sender" }
        var customMirror: Mirror { Mirror(self, children: [:]) }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var canChange = false
    var blockedCount = 0
    var keptCount = 0
    var unblockedCount = 0
    /// what the person's rules decided
    var ruleCount = 0
    /// no more can be blocked: `oldest` is what to unblock first
    var isFull = false
    var oldest: [Sender] = []
    var rows = SidecarRows<Sender>()
    var canSearch = false
    /// an SdkSidecarMailBlockedFilter* value
    var filter = ""

    func sender(_ id: String) -> Sender? {
        rows.rows.first { $0.id == id } ?? oldest.first { $0.id == id }
    }
}

final class BlockedController: SidecarScreenController {
    private let blocked: SdkSidecarMailBlockedViewController

    /// `filter` is the one it opens at, "" for everything.
    init?(_ source: SidecarSource, filter: String) {
        guard let blocked = source.sidecar.openMailBlockedViewController(source.api) else { return nil }
        self.blocked = blocked
        if !filter.isEmpty {
            blocked.show(filter)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = blocked.add(Changed(changed))
        return { sub?.close() }
    }

    func start() { blocked.start() }
    func stop() { blocked.stop() }
    func close() { blocked.close() }

    func read(after held: BlockedScreen?) -> BlockedScreen? {
        guard let snapshot = blocked.getSnapshotSince(held?.version ?? 0) else { return nil }
        if let next = Self.next(held ?? BlockedScreen(), snapshot) { return next }
        return blocked.getSnapshotSince(0).flatMap { Self.next(BlockedScreen(), $0) }
    }

    private static func next(_ held: BlockedScreen, _ snapshot: SdkSidecarMailBlockedSnapshot) -> BlockedScreen? {
        var next = held
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.canChange = snapshot.canChange
        next.blockedCount = snapshot.blockedCount
        next.keptCount = snapshot.keptCount
        next.unblockedCount = snapshot.unblockedCount
        next.ruleCount = Int(snapshot.ruleCount)
        next.isFull = snapshot.full
        next.oldest = burnerValues(snapshot.oldest?.len()) { snapshot.oldest?.get($0).map(sender) }
        next.canSearch = snapshot.canSearch
        next.filter = snapshot.filter
        let fits = next.rows.apply(snapshot.list) { snapshot.rows?.get($0).map(sender) }
        return fits ? next : nil
    }

    private static func sender(_ sender: SdkSidecarMailBlocked) -> BlockedScreen.Sender {
        .init(
            id: sender.key,
            version: sender.version,
            name: sender.name,
            kind: sender.kind,
            state: sender.state,
            failureId: sender.failureId,
            decidedAt: sidecarDate(millis: sender.timeMillis),
            unsubscribeUrl: sender.unsubscribeUrl,
            subscribeUrl: sender.subscribeUrl,
            canUnblock: sender.canUnblock,
            changeTo: sender.changeTo,
            task: BurnerTask(sender.task),
            ruleId: sender.ruleId,
            canSubscribe: sender.canSubscribe,
            canKeep: sender.canKeep,
            isKept: sender.kept
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { blocked.refresh() }
    func search(_ query: String) { blocked.search(query) }
    func setFilter(_ filter: String) { blocked.setFilter(filter) }
    func loadMore() { blocked.loadMore() }
    func unblock(_ key: String) { blocked.unblock(key) }
    /// Keeps a list that a rule left from every rule, or gives it back to them.
    func setKept(_ key: String, _ isKept: Bool) { blocked.keep(key, keep: isKept) }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailBlockedListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailBlockedChanged() { changed() }
}
