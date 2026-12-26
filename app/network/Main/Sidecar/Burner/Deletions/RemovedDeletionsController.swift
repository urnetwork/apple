//
//  RemovedDeletionsController.swift
//  URnetwork
//
//  What devices that the person removed had deleted of their logins and mail
//  (sidecar_mail_unchecked_view_controller.go). No device can tell whether the
//  person wanted it, so all of it is still there, and they are asked once for
//  each of those devices.
//

import Foundation
import URnetworkSdk

struct RemovedDeletionsScreen: SidecarScreenValue {
    /// What one removed device had deleted.
    struct Deletion: Identifiable, Equatable {
        let id: String
        /// names what the person is shown of it, and goes with their answer
        let review: String
        /// "" for a device without one, which its short id tells apart
        var deviceName = ""
        var shortId = ""
        var loginCount: Int64 = 0
        var messageCount: Int64 = 0
        /// what the first of the logins are called, and how many more there are
        var loginNames: [String] = []
        var loginMoreCount: Int64 = 0
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var rows: [Deletion] = []
    /// the answer being done, an SdkSidecarRemovedDeletionsAct*, and its row's
    var actId = ""
    var actKey = ""
    /// this app unlocks the device now, once for this number; 0 for none
    var unlockNumber: Int64 = 0
    /// what came of the last answer, an SdkSidecarRemovedDeletionsNotice*, and
    /// why nothing was done
    var noticeId = ""
    var noticeErrorId = ""

    /// One answer at a time.
    var canAnswer: Bool { actId.isEmpty && unlockNumber == 0 }

    func isBusy(_ row: Deletion, with actId: String) -> Bool {
        self.actId == actId && actKey == row.id
    }
}

final class RemovedDeletionsController: SidecarScreenController {
    private let deletions: SdkSidecarRemovedDeletionsViewController

    init?(_ source: SidecarSource) {
        guard let deletions = source.sidecar.openRemovedDeletionsViewController(source.api) else { return nil }
        self.deletions = deletions
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = deletions.add(RemovedDeletionsChanges(changed))
        return { sub?.close() }
    }

    func start() { deletions.start() }
    func stop() { deletions.stop() }
    func close() { deletions.close() }

    func read(after held: RemovedDeletionsScreen?) -> RemovedDeletionsScreen? {
        deletions.getSnapshot().map(RemovedDeletionsScreen.init)
    }

    // MARK: what the person does. Each returns at once

    func refresh() { deletions.refresh() }

    /// Deletes all of it for good, once the person said so of the row as they
    /// were shown it. The unlock comes after that.
    func delete(_ row: RemovedDeletionsScreen.Deletion) { deletions.delete(row.id, review: row.review) }

    /// Deletes nothing, and this device asks about it no more.
    func keep(_ row: RemovedDeletionsScreen.Deletion) { deletions.keep(row.id, review: row.review) }

    /// What came of the system's prompt for the unlock with this number.
    func unlocked(_ number: Int64, _ isUnlocked: Bool) { deletions.unlocked(number, ok: isUnlocked) }
    func dismissNotice() { deletions.dismissNotice() }
}

extension RemovedDeletionsScreen {
    init(_ snapshot: SdkSidecarRemovedDeletionsSnapshot) {
        self.init(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            rows: sidecarValues(snapshot.rows?.len(), { snapshot.rows?.get($0) }) { row in
                Deletion(
                    id: row.key,
                    review: row.review,
                    deviceName: row.deviceName,
                    shortId: row.shortId,
                    loginCount: row.loginCount,
                    messageCount: row.messageCount,
                    loginNames: row.loginNames.map(sidecarStrings) ?? [],
                    loginMoreCount: row.loginMoreCount
                )
            },
            actId: snapshot.actId,
            actKey: snapshot.actKey,
            unlockNumber: snapshot.unlockNumber,
            noticeId: snapshot.noticeId,
            noticeErrorId: snapshot.noticeErrorId
        )
    }
}

/// The controller's listener, on an sdk thread.
private final class RemovedDeletionsChanges: NSObject, SdkSidecarRemovedDeletionsViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func removedDeletionsViewChanged() { changed() }
}
