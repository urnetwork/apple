//
//  ConnectedAppsController.swift
//  URnetwork
//
//  Account > Connected apps over the sdk's
//  SidecarConnectedAppsViewController.
//

import Foundation
import URnetworkSdk

struct ConnectedAppsScreen: SidecarScreenValue {
    struct Site: SidecarRow {
        /// what the site used of the person's balance in a month of the
        /// Gregorian calendar, as the server counts them
        struct Usage {
            let byteCount: Int64
            let year: Int
            let month: Int
        }

        let id: String
        let version: Int64
        /// SdkSidecarConnectedAppsPaying or SignIns
        let sectionId: String
        let address: String
        let signedInAt: Date?
        /// "" where it isn't known
        let deviceName: String
        /// the person's balance pays for it while they are connected
        let isPaying: Bool
        /// what it may charge is being read again
        let isRefreshing: Bool
        let usage: Usage?
        let canRevoke: Bool
        let canForget: Bool
    }

    /// taking a payment or a sign-in back
    struct Change {
        let id: Int64
        let address: String
        let isRevoke: Bool
        /// an SdkSidecarConnectedApps* state, from Confirm to Unconfirmed
        let stateId: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var rows = SidecarRows<Site>()
    var hasSearch = false
    var query = ""
    /// the site whose page is open. Its key stays when the site is no longer
    /// listed, until the page lets go of it
    var siteKey = ""
    var site: Site?
    var change: Change?

    /// the open site was forgotten, here or on another device
    var isSiteGone: Bool { !siteKey.isEmpty && site == nil && shown.body != .skeleton }
}

final class ConnectedAppsController: SidecarScreenController {
    private let apps: SdkSidecarConnectedAppsViewController

    /// The sites are the server's, so the sign-in is all that this needs.
    init?(_ api: SdkApi) {
        guard let apps = SdkNewSidecarConnectedAppsViewController(api) else { return nil }
        self.apps = apps
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = apps.add(ConnectedAppsChanges(changed))
        return { sub?.close() }
    }

    func start() { apps.start() }
    func stop() { apps.stop() }
    func close() { apps.close() }

    func read(after held: ConnectedAppsScreen?) -> ConnectedAppsScreen? {
        sidecarRead(after: held, from: ConnectedAppsScreen(), since: apps.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.hasSearch = snapshot.sizeId != SdkSidecarSizeSmall
            next.query = snapshot.query
            next.siteKey = snapshot.siteKey
            next.site = snapshot.site.map(ConnectedAppsScreen.Site.init)
            next.change = snapshot.change.map {
                .init(
                    id: $0.id_,
                    address: $0.address,
                    isRevoke: $0.actId == SdkSidecarConnectedAppsRevoke,
                    stateId: $0.stateId
                )
            }
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(ConnectedAppsScreen.Site.init)
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { apps.refresh() }
    func loadOlder() { apps.loadMore() }
    func loadNewer() { apps.loadEarlier() }
    func setAtNewest(_ isAtNewest: Bool) { apps.setAtStart(isAtNewest) }
    func search(_ query: String) { apps.setQuery(query) }
    func open(_ site: ConnectedAppsScreen.Site) { apps.openSite(site.id) }
    func closeSite() { apps.closeSite() }
    func askRevoke() { apps.openChange(SdkSidecarConnectedAppsRevoke) }
    func askForget() { apps.openChange(SdkSidecarConnectedAppsForget) }
    func confirm(_ change: ConnectedAppsScreen.Change) { apps.confirmChange(change.id) }
    func close(_ change: ConnectedAppsScreen.Change) { apps.closeChange(change.id) }
}

/// The controller's listener, on an sdk thread.
private final class ConnectedAppsChanges: NSObject, SdkSidecarConnectedAppsViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func connectedAppsViewChanged() {
        changed()
    }
}

private extension ConnectedAppsScreen.Site {
    init(_ row: SdkSidecarConnectedAppRow) {
        self.init(
            id: row.key,
            version: row.version,
            sectionId: row.sectionId,
            address: row.address,
            signedInAt: sidecarDate(millis: row.signedInMillis),
            deviceName: row.deviceName,
            isPaying: row.paying,
            isRefreshing: row.refreshing,
            usage: row.hasUsage
                ? Usage(byteCount: row.byteCount, year: Int(row.usageYear), month: Int(row.usageMonth))
                : nil,
            canRevoke: row.canRevoke,
            canForget: row.canForget
        )
    }
}
