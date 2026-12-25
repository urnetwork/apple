//
//  CloudUnfinishedController.swift
//  URnetwork
//
//  That an enclave whose making was cut off is left in the person's own cloud
//  (owner decision 1260), for a page elsewhere, such as Bot's first. The sdk
//  reads it from the network's own record and asks no cloud
//  (sidecar_cloud_unfinished_view_controller.go). The machines' page deletes it.
//

import Foundation
import URnetworkSdk

struct CloudUnfinishedCount: SidecarScreenValue {
    var version: Int64 = 0
    /// 0 for none, and until it is read
    var count = 0
}

final class CloudUnfinishedController: SidecarScreenController {
    private let unfinished: SdkSidecarCloudUnfinishedViewController

    init?(_ source: SidecarSource) {
        guard let unfinished = source.sidecar.openCloudUnfinishedViewController(source.api) else { return nil }
        self.unfinished = unfinished
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = unfinished.add(CloudUnfinishedChanges(changed))
        return { sub?.close() }
    }

    /// Reads them again each time the page shows.
    func start() { unfinished.start() }
    func stop() { unfinished.stop() }
    func close() { unfinished.close() }

    func read(after held: CloudUnfinishedCount?) -> CloudUnfinishedCount? {
        unfinished.getSnapshot().map { CloudUnfinishedCount(version: $0.version, count: $0.unfinishedCount) }
    }
}

/// The controller's listener, on an sdk thread.
private final class CloudUnfinishedChanges: NSObject, SdkSidecarCloudUnfinishedViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func cloudUnfinishedViewChanged() {
        changed()
    }
}
