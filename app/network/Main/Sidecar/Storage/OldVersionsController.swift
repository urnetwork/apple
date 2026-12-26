//
//  OldVersionsController.swift
//  URnetwork
//
//  Old versions of files, and deleting them, as the sdk's controller has them
//  (sidecar_old_versions_view_controller.go). It decides what may be deleted,
//  and whether what the person typed is right.
//

import Foundation
import URnetworkSdk

struct OldVersionsScreen: Equatable, SidecarScreenValue {
    /// A repository of files.
    struct Place: Identifiable, Equatable {
        let id: String
        /// "" where nobody named it
        let name: String
        let shortId: String
        /// an admin keeps every version there
        let isLocked: Bool
    }

    /// A file with old versions, or a folder with such files.
    struct Row: Identifiable, Equatable {
        let path: String
        let name: String
        let isFolder: Bool
        /// each 0 where it wasn't counted
        let fileCount: Int64
        let versionCount: Int64
        let byteCount: Int64
        let isRemoved: Bool
        let isDropping: Bool

        /// a file that was deleted and a folder may have the same path
        var id: String { (isFolder ? "d " : "f ") + path }
    }

    /// The place that is open, in one of its folders.
    struct Folder: Equatable {
        let place: Place
        let shown: KitShown
        /// false: the rows are the files as they are now, with no counts
        let isCounted: Bool
        /// "" for the top
        let path: String
        let parentPath: String
        let byteCount: Int64
        let rows: [Row]
        let hasMore: Bool

        var id: String { "\(place.id) \(path)" }
    }

    struct CheckedFile: Identifiable, Equatable {
        let path: String
        let versionCount: Int64
        let isRemoved: Bool

        var id: String { path }
    }

    /// What the person chose, and what deleting its old versions would do.
    struct Choice: Equatable {
        let path: String
        let isFolder: Bool
        var isChecking = false
        var errorId = ""
        /// a part was deleted, or waits to be, before the error
        var isPartly = false
        /// "" until the check answered, and once it can't be used any more
        var checkKey = ""
        var files: [CheckedFile] = []
        var fileCount: Int64 = 0
        var versionCount: Int64 = 0
        /// nil where it isn't known
        var oldestAt: Date?
        var newestAt: Date?
        var freedByteCount: Int64 = 0
        var sharedByteCount: Int64 = 0
        var keptByteCount: Int64 = 0
        /// changes to deleted files that only this device has, and that are
        /// deleted too
        var unsentCount: Int64 = 0
        var stayIds: [String] = []
        /// an SdkSidecarOldVersionsWhen* value, "" until the person chose
        var whenId = ""
        /// what the person types
        var confirmName = ""
        /// and besides, for one that doesn't wait, "" else
        var confirmWord = ""
        var isDeleting = false
    }

    /// The last deletion, until the person puts it away.
    struct Done: Equatable {
        let path: String
        let isNow: Bool
        let runsAt: Date
        let doSmallFilesStay: Bool
    }

    /// A deletion of the open place, from any device of the person's.
    struct Deletion: Identifiable, Equatable {
        let id: String
        /// an SdkSidecarOldVersionsState* value
        let stateId: String
        let runsAt: Date
        let canStop: Bool
        let freedByteCount: Int64
        /// the first files it takes
        let paths: [String]
        let morePathCount: Int64
        let isStopping: Bool
        let errorId: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var places: [Place] = []
    /// a place may be missing
    var hasUnreadPlaces = false
    /// this device opens a git repository, whose old versions stay
    var hasGit = false
    /// nil while the places are shown
    var folder: Folder?
    var choice: Choice?
    var done: Done?
    var deletions: [Deletion] = []
    /// one that waits may be missing
    var hasUnreadDeletions = false
}

final class OldVersionsController: SidecarScreenController {
    private let old: SdkSidecarOldVersionsViewController

    init?(_ source: SidecarSource) {
        guard let old = source.sidecar.openOldVersionsViewController(source.api) else { return nil }
        self.old = old
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = old.add(OldVersionsChanges(changed))
        return { sub?.close() }
    }

    func start() { old.start() }
    func stop() { old.stop() }
    func close() { old.close() }

    func read(after held: OldVersionsScreen?) -> OldVersionsScreen? {
        old.getSnapshot().map(OldVersionsScreen.init)
    }

    // Each of these returns at once.

    func refresh() { old.refresh() }
    func open(_ place: OldVersionsScreen.Place) { old.openPlace(place.id) }
    func openFolder(_ path: String) { old.openFolder(path) }
    func closePlace() { old.closePlace() }
    func showMore() { old.showMore() }

    /// Asks what deleting its old versions would do. It deletes nothing.
    func check(_ path: String, isFolder: Bool) { old.choose(path, isFolder: isFolder) }
    func clearChoice() { old.clearChoice() }
    func setWhen(_ id: String) { old.setWhen(id) }

    /// Whether Delete is on for what was typed, as it was typed.
    func canDelete(_ choice: OldVersionsScreen.Choice, name: String, word: String) -> Bool {
        old.canDelete(choice.checkKey, typedName: name, typedWord: word)
    }

    /// The person's own press on Delete, and nothing else, calls this. It is
    /// sent once, and the list of deletions says what came of it.
    func delete(_ choice: OldVersionsScreen.Choice, name: String, word: String) {
        old.delete(choice.checkKey, typedName: name, typedWord: word)
    }

    func clearDone() { old.clearDone() }

    /// Once the person said yes to it. It is sent once too.
    func stopDeletion(_ id: String) { old.stopDeletion(id) }
}

extension OldVersionsScreen {
    init(_ snapshot: SdkSidecarOldVersionsSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        places = sidecarValues(snapshot.places?.len(), { snapshot.places?.get($0) }, Place.init)
        hasUnreadPlaces = snapshot.placesUnread
        hasGit = snapshot.hasGit
        folder = snapshot.folder.flatMap(Folder.init)
        choice = snapshot.choice.map(Choice.init)
        done = snapshot.done.map(Done.init)
        deletions = sidecarValues(snapshot.deletions?.len(), { snapshot.deletions?.get($0) }, Deletion.init)
        hasUnreadDeletions = snapshot.deletionsUnread
    }
}

extension OldVersionsScreen.Place {
    init(_ place: SdkSidecarOldVersionsPlace) {
        self.init(id: place.key, name: place.name, shortId: place.shortId, isLocked: place.locked)
    }
}

extension OldVersionsScreen.Folder {
    init?(_ folder: SdkSidecarOldVersionsFolder) {
        guard let place = folder.place else { return nil }
        self.init(
            place: OldVersionsScreen.Place(place),
            shown: KitShown(folder.read),
            isCounted: folder.counted,
            path: folder.path,
            parentPath: folder.parentPath,
            byteCount: folder.byteCount,
            rows: sidecarValues(folder.rows?.len(), { folder.rows?.get($0) }) {
                OldVersionsScreen.Row(
                    path: $0.path, name: $0.name, isFolder: $0.isFolder, fileCount: $0.fileCount,
                    versionCount: $0.versionCount, byteCount: $0.byteCount, isRemoved: $0.removed,
                    isDropping: $0.dropping
                )
            },
            hasMore: folder.hasMore
        )
    }
}

extension OldVersionsScreen.Choice {
    init(_ choice: SdkSidecarOldVersionsChoice) {
        self.init(
            path: choice.path,
            isFolder: choice.isFolder,
            isChecking: choice.checking,
            errorId: choice.errorId,
            isPartly: choice.partly,
            checkKey: choice.checkKey,
            files: sidecarValues(choice.files?.len(), { choice.files?.get($0) }) {
                OldVersionsScreen.CheckedFile(path: $0.path, versionCount: $0.versionCount, isRemoved: $0.removed)
            },
            fileCount: choice.fileCount,
            versionCount: choice.versionCount,
            oldestAt: sidecarDate(millis: choice.oldestAtMillis),
            newestAt: sidecarDate(millis: choice.newestAtMillis),
            freedByteCount: choice.freedByteCount,
            sharedByteCount: choice.sharedByteCount,
            keptByteCount: choice.keptByteCount,
            unsentCount: choice.unsentCount,
            stayIds: sidecarValues(choice.stayIds?.len(), { choice.stayIds?.get($0) }) { $0 },
            whenId: choice.whenId,
            confirmName: choice.confirmName,
            confirmWord: choice.confirmWord,
            isDeleting: choice.deleting
        )
    }
}

extension OldVersionsScreen.Done {
    init(_ done: SdkSidecarOldVersionsDone) {
        self.init(
            path: done.path, isNow: done.now,
            runsAt: Date(timeIntervalSince1970: Double(done.runsAtMillis) / 1000),
            doSmallFilesStay: done.smallFilesStay
        )
    }
}

extension OldVersionsScreen.Deletion {
    init(_ deletion: SdkSidecarOldVersionsDeletion) {
        self.init(
            id: deletion.key,
            stateId: deletion.stateId,
            runsAt: Date(timeIntervalSince1970: Double(deletion.runsAtMillis) / 1000),
            canStop: deletion.canStop,
            freedByteCount: deletion.freedByteCount,
            paths: sidecarValues(deletion.paths?.len(), { deletion.paths?.get($0) }) { $0 },
            morePathCount: deletion.morePathCount,
            isStopping: deletion.stopping,
            errorId: deletion.errorId
        )
    }
}

/// The controller's listener, on an sdk thread.
private final class OldVersionsChanges: NSObject, SdkSidecarOldVersionsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func oldVersionsChanged() {
        changed()
    }
}
