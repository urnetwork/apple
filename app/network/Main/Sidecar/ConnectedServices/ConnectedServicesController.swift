//
//  ConnectedServicesController.swift
//  URnetwork
//
//  Settings > Connected services over the sdk's
//  SidecarConnectionsViewController. No token is ever in a snapshot.
//

import Foundation
import URnetworkSdk

struct ConnectedServicesScreen: SidecarScreenValue {
    /// one thing a connection may be used for, in the policy's words
    struct Feature: Identifiable {
        let id: String
        let words: String
        let isOn: Bool
        let canAdd: Bool
    }

    struct Connection: SidecarRow {
        let id: String
        let version: Int64
        let label: String
        let serviceName: String
        let accountName: String
        /// an SdkSidecarConnection* state
        let stateId: String
        let features: [Feature]
        /// it goes past the network, so the service sees where the person is
        let isDirect: Bool
        let connectedAt: Date?
    }

    struct Service: Identifiable {
        let id: String
        let name: String
        let summary: String
        let features: [Feature]
    }

    /// what ending a connection does
    struct Ending {
        /// what Disconnect names, 0 while it is read
        let version: Int64
        let key: String
        let label: String
        let calendarNames: [String]
        let isFailed: Bool
        /// the service didn't take back what it gave
        let isNotRevoked: Bool
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var rows = SidecarRows<Connection>()
    /// this app can run a sign-in
    var canConnect = false
    var servicesShown = KitShown.loading
    var services: [Service] = []
    /// the one being connected, with what the person chose of it
    var service: Service?
    /// what is being asked, an SdkSidecarConnectionAct*, and of which
    /// connection
    var actId = ""
    var actKey = ""
    /// to read before the sign-in goes on, "" for none
    var disclosureId = ""
    var ending: Ending?
    /// an SdkSidecarSignInPage*: whether the person's own browser has the page
    /// of the sign-in that runs
    var signInPageId = ""
    /// what removed devices may still open
    var removedShown = KitShown.loading
    var removed: [RemovedAccess] = []
    /// an SdkSidecarConnectionNotice*, with whose it is
    var noticeId = ""
    var noticeName = ""
    var noticeErrorId = ""
    var noticeText = ""
    var pageUrl = ""
}

final class ConnectedServicesController: SidecarScreenController {
    private let connections: SdkSidecarConnectionsViewController

    init?(_ source: SidecarSource, asked: AskedService? = nil) {
        guard let connections = source.sidecar.openConnectionsViewController(source.api) else { return nil }
        self.connections = connections
        // it chooses, and the person connects
        if let asked, asked.connection.isEmpty {
            connections.chooseAsked(asked.serviceId, featureIds: asked.featureIds)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = connections.add(ConnectedServicesChanges(changed))
        return { sub?.close() }
    }

    func start() { connections.start() }
    func stop() { connections.stop() }
    func close() { connections.close() }

    func read(after held: ConnectedServicesScreen?) -> ConnectedServicesScreen? {
        sidecarRead(
            after: held, from: ConnectedServicesScreen(), since: connections.getSnapshotSince
        ) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.canConnect = snapshot.canConnect
            next.servicesShown = KitShown(snapshot.servicesRead)
            next.services = sidecarValues(
                snapshot.services?.len(), { snapshot.services?.get($0) }, ConnectedServicesScreen.Service.init
            )
            next.service = snapshot.service.map(ConnectedServicesScreen.Service.init)
            next.actId = snapshot.actId
            next.actKey = snapshot.actKey
            next.disclosureId = snapshot.disclosureId
            next.ending = snapshot.ending.map {
                .init(
                    version: $0.version,
                    key: $0.key,
                    label: $0.label,
                    calendarNames: $0.calendarNames.map(sidecarStrings) ?? [],
                    isFailed: $0.failed,
                    isNotRevoked: $0.notRevoked
                )
            }
            next.signInPageId = snapshot.signInPageId
            next.removedShown = KitShown(snapshot.replacesRead)
            next.removed = RemovedAccess.all(snapshot.replaces)
            next.noticeId = snapshot.noticeId
            next.noticeName = snapshot.noticeName
            next.noticeErrorId = snapshot.noticeErrorId
            next.noticeText = snapshot.noticeText
            next.pageUrl = snapshot.pageUrl
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map {
                    .init(
                        id: $0.key,
                        version: $0.version,
                        label: $0.label,
                        serviceName: $0.serviceName.isEmpty ? $0.serviceId : $0.serviceName,
                        accountName: $0.accountName,
                        stateId: $0.stateId,
                        features: ConnectedServicesScreen.features($0.features),
                        isDirect: $0.direct,
                        connectedAt: sidecarDate(millis: $0.connectedAtMillis)
                    )
                }
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { connections.refresh() }
    func loadOlder() { connections.loadOlder() }
    func loadNewer() { connections.loadNewer() }
    func chooseService(_ service: ConnectedServicesScreen.Service) { connections.chooseService(service.id) }
    func closeService() { connections.closeService() }
    func setFeature(_ feature: ConnectedServicesScreen.Feature, isOn: Bool) { connections.setFeatureOn(feature.id, on: isOn) }
    func connect(_ service: ConnectedServicesScreen.Service) { connections.connect(service.id) }
    func addFeature(_ feature: ConnectedServicesScreen.Feature, to connection: ConnectedServicesScreen.Connection) {
        connections.addFeature(connection.id, featureId: feature.id)
    }
    func useHere(_ connection: ConnectedServicesScreen.Connection) { connections.useHere(connection.id) }
    func reconnect(_ connection: ConnectedServicesScreen.Connection) { connections.reconnect(connection.id) }
    func continueSignIn() { connections.continueSignIn() }
    func cancelSignIn() { connections.cancelSignIn() }
    func openSignInPageAgain() { connections.openSignInPageAgain() }
    /// Ends the old sign-ins at the service and signs in again, once the person
    /// said yes.
    func replace(_ entry: RemovedAccess) { connections.replace(entry.id) }
    /// The person's word that they saw to it, by their own press alone.
    func dismiss(_ entry: RemovedAccess) { connections.dismissReplace(entry.id) }
    func askDisconnect(_ connection: ConnectedServicesScreen.Connection) { connections.askDisconnect(connection.id) }
    func keepConnection() { connections.keepConnection() }
    func disconnect(_ ending: ConnectedServicesScreen.Ending) {
        connections.disconnect(ending.version, anyway: ending.isNotRevoked)
    }
}

/// The controller's listener, on an sdk thread.
private final class ConnectedServicesChanges: NSObject, SdkSidecarConnectionsViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func connectionsViewChanged() {
        changed()
    }
}

extension ConnectedServicesScreen {
    /// the person's connection of that label, which an agent named
    func connection(askedAs label: String) -> Connection? {
        label.isEmpty ? nil : rows.rows.first { $0.label == label }
    }

    static func features(_ list: SdkSidecarConnectionFeatureList?) -> [Feature] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            Feature(id: $0.id_, words: $0.words.isEmpty ? $0.id_ : $0.words, isOn: $0.on, canAdd: $0.canAdd)
        }
    }
}

private extension ConnectedServicesScreen.Service {
    init(_ service: SdkSidecarConnectService) {
        self.init(
            id: service.id_,
            name: service.name,
            summary: service.summary,
            features: ConnectedServicesScreen.features(service.features)
        )
    }
}
