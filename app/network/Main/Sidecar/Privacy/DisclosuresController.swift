//
//  DisclosuresController.swift
//  URnetwork
//
//  Settings > Disclosures over the sdk's SidecarDisclosuresViewController.
//

import Foundation
import URnetworkSdk

struct DisclosuresScreen: SidecarScreenValue {
    struct Row: SidecarRow {
        let id: String
        let version: Int64
        /// an SdkSidecarDisclosureGroup*
        let groupId: String
        let label: String
        let summary: String
        /// an SdkSidecarDisclosure*
        let standingId: String
        let isChanged: Bool
    }

    struct Detail {
        /// what an acknowledgment names, so it is of the words that were read
        let version: Int64
        let key: String
        let groupId: String
        let standingId: String
        let text: DisclosureText
        let canAcknowledge: Bool
        let isAcknowledging: Bool
        let acknowledgedAt: Date?
        let acknowledgedDeviceName: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// the network's group failed while the person's own came
    var isNetworkFailed = false
    var rows = SidecarRows<Row>()
    var detail: Detail?
    /// an SdkSidecarDisclosuresNotice*
    var noticeId = ""
}

final class DisclosuresController: SidecarScreenController {
    private let disclosures: SdkSidecarDisclosuresViewController

    init?(_ source: SidecarSource, disclosureId: String = "") {
        guard let disclosures = source.sidecar.openDisclosuresViewController(source.api) else { return nil }
        self.disclosures = disclosures
        if !disclosureId.isEmpty {
            disclosures.openDisclosure(disclosureId)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = disclosures.add(DisclosuresChanges(changed))
        return { sub?.close() }
    }

    func start() { disclosures.start() }
    func stop() { disclosures.stop() }
    func close() { disclosures.close() }

    func read(after held: DisclosuresScreen?) -> DisclosuresScreen? {
        sidecarRead(after: held, from: DisclosuresScreen(), since: disclosures.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.isNetworkFailed = KitShown(snapshot.networkRead).body == .failed
            next.detail = snapshot.detail.flatMap { detail in
                detail.text.map {
                    .init(
                        version: detail.version,
                        key: detail.key,
                        groupId: detail.groupId,
                        standingId: detail.standingId,
                        text: DisclosureText($0),
                        canAcknowledge: detail.canAcknowledge,
                        isAcknowledging: detail.acknowledging,
                        acknowledgedAt: sidecarDate(millis: detail.acknowledgedAtMillis),
                        acknowledgedDeviceName: detail.acknowledgedDeviceName
                    )
                }
            }
            next.noticeId = snapshot.noticeId
            return next.rows.apply(snapshot.list) { index in
                snapshot.rows?.get(index).map {
                    .init(
                        id: $0.key,
                        version: $0.version,
                        groupId: $0.groupId,
                        label: $0.labelText,
                        summary: $0.summary,
                        standingId: $0.standingId,
                        isChanged: $0.changed
                    )
                }
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { disclosures.refresh() }
    func loadOlder() { disclosures.loadOlder() }
    func loadNewer() { disclosures.loadNewer() }
    func open(_ key: String) { disclosures.open(key) }
    func closeDetail() { disclosures.closeDetail() }
    func acknowledge(_ detail: DisclosuresScreen.Detail) { disclosures.acknowledge(detail.version) }
}

/// The controller's listener, on an sdk thread.
private final class DisclosuresChanges: NSObject, SdkSidecarDisclosuresViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func disclosuresViewChanged() {
        changed()
    }
}
