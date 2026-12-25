//
//  RecordsNeedController.swift
//  URnetwork
//
//  What of the mail records Burner's home shows: how many need a fix, and
//  whether this person can turn the mail on (sdk,
//  sidecar_mail_records_view_controller.go).
//

import Foundation
import URnetworkSdk

struct RecordsNeed: SidecarScreenValue {
    let version: Int64
    let needCount: Int
    let canTurnOn: Bool
    let isTurningOn: Bool
}

final class RecordsNeedController: SidecarScreenController {
    private let records: SdkSidecarMailRecordsViewController

    init?(_ source: SidecarSource) {
        guard let records = source.sidecar.openMailRecordsViewController(source.api) else { return nil }
        self.records = records
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = records.add(RecordsChanged(changed))
        return { sub?.close() }
    }

    func start() { records.start() }
    func stop() { records.stop() }
    func close() { records.close() }

    func read(after held: RecordsNeed?) -> RecordsNeed? {
        records.getSnapshotSince(held?.version ?? 0).map {
            RecordsNeed(
                version: $0.version,
                needCount: $0.needCount,
                canTurnOn: $0.canTurnOn,
                isTurningOn: $0.act == SdkSidecarMailRecordsActTurnOn && BurnerTask($0.task).isRunning
            )
        }
    }
}

/// On an sdk thread.
final class RecordsChanged: NSObject, SdkSidecarMailRecordsViewListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func mailRecordsChanged() { changed() }
}
