//
//  UnsentChangesController.swift
//  URnetwork
//
//  Changes that aren't in the storage, as the sdk's controller has them
//  (sidecar_storage_conflicts_view_controller.go): what was changed here while
//  the storage was away and changed there too, and what the storage refused.
//  Each stays on this device until the person decides.
//

import Foundation
import URnetworkSdk

struct UnsentChangesScreen: Equatable, SidecarScreenValue {
    /// One of a file's two versions, or what was refused.
    struct Version: Equatable {
        /// this device's, else the one in the storage
        let isHere: Bool
        /// who wrote the one in the storage, "" where that isn't known
        var deviceName = ""
        var at: Date?
        /// of this device's alone
        var byteCount: Int64 = 0
        /// this version deletes the file
        var isRemoved = false
        var isByAgent = false
        /// an SdkSidecarStorageConflictText*
        var textStateId = ""
        /// what somebody wrote: text, and never markup or a link
        var text = ""
    }

    struct Change: Identifiable, Equatable {
        /// The sdk says what may be done, what is asked before it and what is
        /// lost by it.
        struct Choice: Identifiable, Equatable {
            /// an SdkSidecarStorageConflictTake*
            let id: String
            /// the same, or an SdkSidecarStorageConflictLabel*
            let labelId: String
            /// an SdkSidecarStorageConflictAsks*, "" for no question
            var asksId = ""
            var isDanger = false
            /// the version that it replaces is gone for good
            var keepsNoOldVersions = false
            /// the person can't see now what they would take
            var isTheirsUnseen = false
            /// it may be in the storage already
            var mayBeTwice = false
        }

        let id: String
        /// what the person sees of it: a choice that was made over an older
        /// one does nothing
        let versionKey: String
        /// an SdkSidecarStorageConflictKind*
        var kindId = SdkSidecarStorageConflictKindFile
        /// "" for all but a file
        var name = ""
        /// "" at the top
        var folderPath = ""
        /// an SdkSidecarStorageConflictReason*
        var reasonId = SdkSidecarStorageConflictReasonChanged
        var mine: Version?
        /// of a changed file alone, nil where it can't be read now
        var theirs: Version?
        var isTheirsOffline = false
        /// what is offered, and no more
        var choices: [Choice] = []
        var canSave = false
        /// an SdkSidecarStorageConflictTake*, being done, "" for nothing
        var takingId = ""
        var isSaving = false
        /// an SdkSidecarStorageConflictError*, "" for none
        var errorId = ""
        var savedPaths: [String] = []

        /// Nothing runs for it. A choice that was pressed while its save still
        /// runs would be done after it, also where the save had failed: the only
        /// copy would be gone.
        var isFree: Bool { takingId.isEmpty && !isSaving }
        /// Neither a newer version nor another row is the one that was asked
        /// about.
        var shownKey: String { id + " " + versionKey }
        /// What was written can still be read, and wasn't yet.
        var canCompare: Bool {
            [mine, theirs].compactMap { $0 }.contains {
                !$0.isRemoved
                    && [SdkSidecarStorageConflictTextNone, SdkSidecarStorageConflictTextFailed].contains($0.textStateId)
            }
        }
        var isComparing: Bool {
            [mine, theirs].contains { $0?.textStateId == SdkSidecarStorageConflictTextReading }
        }
    }

    /// What the last choice did, until the person puts it away.
    struct Done: Equatable {
        /// the copy's name, "" for none
        let copyName: String
        /// it is sent once the storage's device is back
        let isWaiting: Bool
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var changes: [Change] = []
    var done: Done?
}

final class UnsentChangesController: SidecarScreenController {
    private let conflicts: SdkSidecarStorageConflictsViewController

    init?(_ source: SidecarSource) {
        guard let conflicts = source.sidecar.openStorageConflictsViewController(source.api) else { return nil }
        self.conflicts = conflicts
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = conflicts.add(UnsentChangesChanges(changed))
        return { sub?.close() }
    }

    func start() { conflicts.start() }
    func stop() { conflicts.stop() }
    func close() { conflicts.close() }

    func read(after held: UnsentChangesScreen?) -> UnsentChangesScreen? {
        conflicts.getSnapshot().map(UnsentChangesScreen.init)
    }

    // Each of these returns at once.

    func refresh() { conflicts.refresh() }
    func compare(_ change: UnsentChangesScreen.Change) { conflicts.compareConflict(change.id) }

    /// Writes each version as a file. It settles nothing.
    func save(_ change: UnsentChangesScreen.Change, in folder: URL) {
        StorageFolderHold.versions.hold(folder)
        conflicts.saveVersions(change.id, directory: folder.path)
    }

    /// Only the person's own press on one of the choices leads here, for the
    /// versions that were on the screen as they were asked.
    func settle(_ change: UnsentChangesScreen.Change, _ takeId: String) {
        conflicts.settleConflict(change.id, versionKey: change.versionKey, takeId: takeId)
    }

    func clearDone() { conflicts.clearConflictDone() }
}

extension UnsentChangesScreen {
    init(_ snapshot: SdkSidecarStorageConflictsSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        changes = sidecarValues(snapshot.rows?.len(), { snapshot.rows?.get($0) }, Change.init)
        done = snapshot.done.map { Done(copyName: $0.copyName, isWaiting: $0.waits) }
    }
}

extension UnsentChangesScreen.Change {
    init(_ row: SdkSidecarStorageConflict) {
        self.init(
            id: row.key,
            versionKey: row.versionKey,
            kindId: row.kindId,
            name: row.name,
            folderPath: row.folderPath,
            reasonId: row.reasonId,
            mine: row.mine.map(UnsentChangesScreen.Version.init),
            theirs: row.theirs.map(UnsentChangesScreen.Version.init),
            isTheirsOffline: row.theirsOffline,
            choices: sidecarValues(row.choices?.len(), { row.choices?.get($0) }, Choice.init),
            canSave: row.canSave,
            takingId: row.takingId,
            isSaving: row.saving,
            errorId: row.errorId,
            savedPaths: row.savedPaths.map(sidecarStrings) ?? []
        )
    }
}

extension UnsentChangesScreen.Change.Choice {
    init(_ choice: SdkSidecarStorageConflictChoice) {
        self.init(
            id: choice.takeId,
            labelId: choice.labelId,
            asksId: choice.asksId,
            isDanger: choice.danger,
            keepsNoOldVersions: choice.keepsNoOldVersions,
            isTheirsUnseen: choice.theirsUnseen,
            mayBeTwice: choice.mayBeTwice
        )
    }
}

extension UnsentChangesScreen.Version {
    init(_ version: SdkSidecarStorageConflictVersion) {
        self.init(
            isHere: version.here,
            deviceName: version.deviceName,
            at: sidecarDate(millis: version.atMillis),
            byteCount: version.byteCount,
            isRemoved: version.removed,
            isByAgent: version.byAgent,
            textStateId: version.textStateId,
            text: version.text
        )
    }
}

/// The controller's listener, on an sdk thread.
private final class UnsentChangesChanges: NSObject, SdkSidecarStorageConflictsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func storageConflictsChanged() {
        changed()
    }
}
