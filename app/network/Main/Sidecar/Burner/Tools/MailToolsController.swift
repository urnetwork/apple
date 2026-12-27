//
//  MailToolsController.swift
//  URnetwork
//
//  The mail tools as plain values (DESIGN-UI B18; sdk,
//  sidecar_mail_tools_view_controller.go).
//

import Foundation
import URnetworkSdk

struct MailToolsScreen: SidecarScreenValue {
    /// One to choose the tools of.
    struct Inbox: SidecarRow {
        let id: String
        let version: Int64
        let name: String
        let address: String
        let groupRepoId: String
    }

    struct LinkedCalendar: Identifiable {
        /// its repository
        let id: String
        let label: String
        let calendar: String
        let host: String
        let isWritable: Bool
        let isDefault: Bool
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var inboxes = SidecarRows<Inbox>()
    var canSearch = false
    /// an SdkSidecarMailTools* value, for the inbox that was chosen
    var target = ""
    var address = ""
    var name = ""
    var groupRepoId = ""
    var canClean = false
    var cleanupShown = KitShown.loading
    var cleanupCount = 0
    /// a model on the person's devices may do things here by itself, and how
    /// many of its rules are on
    var canRule = false
    var rulesOnCount = 0
    /// mail can go on to an address outside the network, and how that stands,
    /// an SdkSidecarMailForwarding* value, "" while it isn't known
    var canForward = false
    var forwardingId = ""
    var calendarShown = KitShown.loading
    var calendars: [LinkedCalendar] = []
    /// an SdkSidecarAutoApproval* value, "" while it isn't known
    var eventsMode = ""
}

final class MailToolsController: SidecarScreenController {
    private let sidecar: SdkSidecar
    private let tools: SdkSidecarMailToolsViewController

    /// `address` is "" for the inboxes to choose from.
    init?(_ source: SidecarSource, address: String, groupRepoId: String) {
        guard let tools = source.sidecar.openMailToolsViewController(source.api) else { return nil }
        sidecar = source.sidecar
        self.tools = tools
        tools.show(address, groupRepoId: groupRepoId)
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = tools.add(Changed(changed))
        return { sub?.close() }
    }

    /// On the holder's queue: the senders are counted without the people the
    /// person knows.
    func start() {
        CleanupContacts.handOver(to: sidecar)
        tools.start()
    }
    func stop() { tools.stop() }
    func close() { tools.close() }

    func read(after held: MailToolsScreen?) -> MailToolsScreen? {
        guard let snapshot = tools.getSnapshotSince(held?.version ?? 0) else { return nil }
        if let next = Self.next(held ?? MailToolsScreen(), snapshot) { return next }
        return tools.getSnapshotSince(0).flatMap { Self.next(MailToolsScreen(), $0) }
    }

    private static func next(_ held: MailToolsScreen, _ snapshot: SdkSidecarMailToolsSnapshot) -> MailToolsScreen? {
        var next = held
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.canSearch = snapshot.canSearch
        next.target = snapshot.target
        next.address = snapshot.address
        next.name = snapshot.name
        next.groupRepoId = snapshot.groupRepoId
        next.canClean = snapshot.canClean
        next.cleanupShown = KitShown(snapshot.cleanupRead)
        next.cleanupCount = snapshot.cleanupCount
        next.canRule = snapshot.canRule
        next.rulesOnCount = Int(snapshot.rulesOnCount)
        next.canForward = snapshot.canForward
        next.forwardingId = snapshot.forwardingId
        next.calendarShown = KitShown(snapshot.calendarRead)
        next.calendars = burnerValues(snapshot.calendars?.len()) { index in
            snapshot.calendars?.get(index).map {
                .init(
                    id: $0.repoId,
                    label: $0.label,
                    calendar: $0.calendar,
                    host: $0.host,
                    isWritable: $0.writable,
                    isDefault: $0.isDefault
                )
            }
        }
        next.eventsMode = snapshot.eventsModeId
        let fits = next.inboxes.apply(snapshot.list) { index in
            snapshot.inboxes?.get(index).map {
                .init(
                    id: $0.key,
                    version: $0.version,
                    name: $0.name,
                    address: $0.address,
                    groupRepoId: $0.groupRepoId
                )
            }
        }
        return fits ? next : nil
    }

    // MARK: what the person does. Each returns at once

    func retry() { tools.refresh() }
    func search(_ query: String) { tools.search(query) }
    func loadMore() { tools.loadMore() }
    /// Counts the senders to review again.
    func countCleanup() { tools.countCleanup() }
    /// Asks the person whether the app may read their contacts, then counts
    /// without them.
    func askContacts() async {
        await CleanupContacts.ask(for: sidecar)
        tools.countCleanup()
    }
    /// Counts the rules again: one was turned on or off on their page.
    func countRules() { tools.countRules() }
    /// How forwarding stands, back from its page.
    func readForwarding() { tools.readForwarding() }
}

/// On an sdk thread.
private final class Changed: NSObject, SdkSidecarMailToolsListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailToolsChanged() { changed() }
}
