//
//  KeptController.swift
//  URnetwork
//
//  The folders of sessions whose work is saved nowhere else, which this device
//  keeps until it is (DESIGN-UI T85), over the sdk's
//  SidecarKeptViewController. Only the person deletes one.
//

import Foundation
import URnetworkSdk

struct KeptScreen: SidecarScreenValue {
    struct Repository: Identifiable {
        /// its place in the folder, "." for the folder itself
        let id: String
        /// what it is a clone of, "" for one that was made there
        var name = ""
        var commitCount: Int64 = 0
        var fileCount: Int64 = 0
        /// what becomes of its work, an SdkSidecarKept*
        var wayId = ""

        var canPush: Bool { wayId == SdkSidecarKeptPushes }
    }

    struct Folder: Identifiable {
        let id: String
        var path = ""
        /// its session's, "" where it isn't known
        var name = ""
        var keptAt: Date?
        /// of a network this device is no longer in
        var isFormer = false
        /// there may be more in it than the list says
        var isUnread = false
        var isBusy = false
        var repositories: [Repository] = []
    }

    /// What a push would change at its host. Nothing is sent before the yes.
    struct Push {
        /// what the yes is of
        let digest: String
        /// drawn as an agent's push is
        let detail: PendingApproval
    }

    struct Notice {
        /// an SdkSidecarKeptNotice*
        var id = ""
        var name = ""
        /// all in its folder is saved now, so that went too
        var isFolderGone = false
        /// an SdkSidecarKeptRefused* or an SdkSidecarGitRefused*
        var refusalId = ""
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// why the folders can't be read, "" for no reason that is known
    var unreadId = ""
    var count: Int64 = 0
    var folders: [Folder] = []
    var isDiskLow = false
    /// what is on its way, an SdkSidecarKeptAct*, and the folder it is about
    var actId = ""
    var actKey = ""
    var push: Push?
    var notice = Notice()

    var isActing: Bool { !actId.isEmpty }

    /// Whether Left open has a row for them: there is one, or nobody could
    /// tell. A service that has no such folders at all has no row.
    var isWaiting: Bool { 0 < count || shown.body == .failed }
}

final class KeptController: SidecarScreenController {
    private let kept: SdkSidecarKeptViewController

    init?(_ source: SidecarSource) {
        guard let kept = source.sidecar.openKeptViewController(source.api) else { return nil }
        self.kept = kept
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = kept.add(KeptChanges(changed))
        return { sub?.close() }
    }

    func start() { kept.start() }
    func stop() { kept.stop() }
    func close() { kept.close() }

    func read(after held: KeptScreen?) -> KeptScreen? {
        sidecarRead(after: held, from: KeptScreen(), since: kept.getSnapshotSince) { next, snapshot in
            // its list is short, so it comes whole each time
            next = KeptScreen(snapshot)
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { kept.refresh() }
    func delete(_ folder: KeptScreen.Folder) { kept.deleteFolder(folder.id) }
    /// Asks the host what a push would change there, and sends nothing.
    func review(_ repository: KeptScreen.Repository, in folder: KeptScreen.Folder) {
        kept.reviewPush(folder.id, directory: repository.id)
    }
    func send(_ push: KeptScreen.Push) { kept.sendPush(push.digest) }
    func closePush() { kept.closePush() }
    func dismissNotice() { kept.dismissNotice() }
}

/// The controller's listener, on an sdk thread.
private final class KeptChanges: NSObject, SdkSidecarKeptViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func keptViewChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension KeptScreen {
    init(_ snapshot: SdkSidecarKeptSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        unreadId = snapshot.read?.errorId ?? ""
        count = snapshot.count
        folders = sidecarValues(snapshot.folders?.len(), { snapshot.folders?.get($0) }) { folder in
            Folder(
                id: folder.key, path: folder.path, name: folder.name, keptAt: sidecarDate(millis: folder.keptAtMillis),
                isFormer: folder.former, isUnread: folder.unread, isBusy: folder.busy,
                repositories: sidecarValues(folder.repositories?.len(), { folder.repositories?.get($0) }) {
                    Repository(
                        id: $0.directory, name: $0.name, commitCount: $0.commitCount, fileCount: $0.fileCount,
                        wayId: $0.wayId
                    )
                }
            )
        }
        isDiskLow = snapshot.diskLow
        actId = snapshot.actId
        actKey = snapshot.actKey
        push = snapshot.push.flatMap { push in
            push.detail.map { Push(digest: push.digest, detail: PendingApproval($0)) }
        }
        notice = Notice(
            id: snapshot.noticeId, name: snapshot.noticeName, isFolderGone: snapshot.noticeFolderGone,
            refusalId: snapshot.refusalId
        )
    }
}
