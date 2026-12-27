//
//  ApplicationsController.swift
//  URnetwork
//
//  Account > Connected apps > Applications you allowed over the sdk's
//  SidecarApplicationsViewController: what the person let use their account
//  or their network's Sidecar at ur.io's consent page, and the end of one.
//

import Foundation
import URnetworkSdk

struct ApplicationsScreen: SidecarScreenValue {
    /// One application as one person allowed it.
    struct Application: SidecarRow {
        let id: String
        let version: Int64
        /// what it calls itself, "" for no name
        let name: String
        /// URnetwork registered it. Any other gave itself its name
        let isRegistered: Bool
        /// what the server tied it to, "" for nothing
        let address: String
        /// an SdkSidecarApplicationAddress* value
        let addressTypeId: String
        let scopeIds: [String]
        let allowedAt: Date?
        /// nil for one that can't renew its access
        let renewedAt: Date?
        /// the person here allowed it, else `email` did, "" where that isn't known
        let isOwn: Bool
        let email: String
    }

    /// The end of one application's access, from the question on.
    struct End {
        /// Where a pass that it holds already works until it runs out.
        struct Remaining: Equatable {
            let address: String
            let until: Date?
        }

        let id: Int64
        /// its row's, which goes once it is done
        let key: String
        let name: String
        let address: String
        let isOwn: Bool
        let email: String
        /// an SdkSidecarApplicationEnd* value
        let stateId: String
        var remaining: [Remaining] = []
        /// it may have started the network's MCP enclave, which goes on
        var leavesEnclave = false

        var isWorking: Bool { stateId == SdkSidecarApplicationEndWorking }
        var isDone: Bool { stateId == SdkSidecarApplicationEndDone }
        var isRefused: Bool { stateId == SdkSidecarApplicationEndNotAllowed }
        /// done, with nothing left to say of it
        var isOver: Bool { isDone && remaining.isEmpty && !leavesEnclave }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var rows = SidecarRows<Application>()
    var hasSearch = false
    var query = ""
    /// the application whose page is open. Its key stays once it isn't listed any
    /// more, until the page lets go of it
    var key = ""
    var application: Application?
    var end: End?

    /// The page stays under what is said of an end, whose row went with it.
    var pageId: String? { application?.id ?? end?.key }

    /// it was ended, here or on another device, and all of it was said
    var isGone: Bool { !key.isEmpty && application == nil && end == nil && shown.body != .skeleton }
}

final class ApplicationsController: SidecarScreenController {
    private let applications: SdkSidecarApplicationsViewController

    /// They are the account's, so the sign-in is all that this needs.
    init?(_ api: SdkApi) {
        guard let applications = api.openSidecarApplicationsViewController() else { return nil }
        self.applications = applications
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = applications.add(ApplicationsChanges(changed))
        return { sub?.close() }
    }

    func start() { applications.start() }
    func stop() { applications.stop() }
    func close() { applications.close() }

    func read(after held: ApplicationsScreen?) -> ApplicationsScreen? {
        sidecarRead(after: held, from: ApplicationsScreen(), since: applications.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.hasSearch = snapshot.sizeId != SdkSidecarSizeSmall
            next.query = snapshot.query
            next.key = snapshot.applicationKey
            next.application = snapshot.application.map(ApplicationsScreen.Application.init)
            next.end = snapshot.end.map(ApplicationsScreen.End.init)
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map(ApplicationsScreen.Application.init)
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { applications.refresh() }
    func loadOlder() { applications.loadMore() }
    func loadNewer() { applications.loadEarlier() }
    func setAtNewest(_ isAtNewest: Bool) { applications.setAtStart(isAtNewest) }
    func search(_ query: String) { applications.setQuery(query) }
    func open(_ application: ApplicationsScreen.Application) { applications.openApplication(application.id) }
    func closeApplication() { applications.closeApplication() }
    func askEnd() { applications.openEnd() }
    func confirm(_ end: ApplicationsScreen.End) { applications.confirmEnd(end.id) }
    func close(_ end: ApplicationsScreen.End) { applications.closeEnd(end.id) }
}

/// The controller's listener, on an sdk thread.
private final class ApplicationsChanges: NSObject, SdkSidecarApplicationsViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func applicationsViewChanged() {
        changed()
    }
}

private extension ApplicationsScreen.Application {
    init(_ row: SdkSidecarApplicationRow) {
        self.init(
            id: row.key,
            version: row.version,
            name: row.name,
            isRegistered: row.verified,
            address: row.address,
            addressTypeId: row.addressTypeId,
            scopeIds: row.scopeIds.map(sidecarStrings) ?? [],
            allowedAt: sidecarDate(millis: row.allowedAtMillis),
            renewedAt: sidecarDate(millis: row.renewedAtMillis),
            isOwn: row.own,
            email: row.email
        )
    }
}

private extension ApplicationsScreen.End {
    init(_ end: SdkSidecarApplicationEnd) {
        self.init(
            id: end.id_,
            key: end.key,
            name: end.name,
            address: end.address,
            isOwn: end.own,
            email: end.email,
            stateId: end.stateId,
            remaining: sidecarValues(end.remaining?.len(), { end.remaining?.get($0) }) {
                Remaining(address: $0.address, until: sidecarDate(millis: $0.untilMillis))
            },
            leavesEnclave: end.mcpEnclaveRemains
        )
    }
}
