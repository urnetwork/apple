//
//  StorageController.swift
//  URnetwork
//
//  Account > Storage over the sdk's SidecarStorageViewController.
//

import Foundation
import URnetworkSdk

struct StorageScreen: SidecarScreenValue {
    /// where the network's data lives
    struct Place {
        /// an SdkSidecarStorageWhere*
        let id: String
        let holderName: String
        let providerName: String
        let cloudId: String
        let accountName: String
        /// when a grace or a provider's disk ends, nil for none
        let endsAt: Date?
    }

    /// what of it this device holds
    struct Part {
        /// an SdkSidecarStoragePart*
        let id: String
        let usedByteCount: Int64
        /// 0 for no cap
        let capByteCount: Int64
        /// what the cap can be, smallest first; 0 is no cap
        let capChoices: [Int64]
        /// a cache's, whose usual size can be had back
        var hasUsualCap = false
        /// 0 when not known
        let diskByteCount: Int64
        let diskFreeByteCount: Int64

        /// what the page offers, the usual size first
        var choices: [Int64] { (hasUsualCap ? [SdkSidecarStorageCapUsual] : []) + capChoices }
    }

    struct Sync {
        let isOffline: Bool
        let holderName: String
        let queuedCount: Int64
        /// why the changes wait although the holder answers, an
        /// SdkSidecarStorageWaits*, "" for no such reason
        var waitsId = ""
    }

    struct Backup {
        let isOn: Bool
        /// this device's backup has the store in it
        let isApplied: Bool
    }

    /// the export this app runs, or the last it ran
    struct Export {
        /// an SdkSidecarStorageExport*
        let stateId: String
        let byteCount: Int64
        let errorText: String
        /// not 0: some of it couldn't be read and is missing from the export
        var leftOutCount: Int64 = 0
    }

    /// Until it uses that store its reads and saves fail, and none is lost.
    struct Moving {
        /// an SdkSidecarStorageMoving*
        let stateId: String
        let holderName: String
    }

    /// This device's own files on their way into the network's storage.
    struct Join: Equatable {
        /// an SdkSidecarStorageJoin* and an SdkSidecarStorageHolder*
        let stateId: String
        let holderKindId: String
        let holderName: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarStorageApart*, "" for none, and with "some_left" the names
    /// of what stayed here and how many more there are
    var apartId = ""
    var apartNames: [String] = []
    var apartMoreCount: Int64 = 0
    /// nil when the storage doesn't say enough of it
    var place: Place?
    /// there is no `place` because the network's plan isn't known yet, which
    /// isn't a failed read and goes by itself
    var isPlaceNotKnown = false
    /// this device lost its keys and started over, and the network's storage was
    /// on another of the person's devices all along
    var isJoinedAfterStartOver = false
    var part: Part?
    var sync: Sync?
    /// this device changes over to the network's store
    var moving: Moving?
    var fullHolderName = ""
    /// nil where this device's store goes into no backup, which is then not
    /// spoken of
    var backup: Backup?
    var isMissingKeys = false
    /// this device has a storage of its own beside its network's: where bringing
    /// it in stands, nil for none
    var join: Join?
    /// why the storage on this device isn't open, an SdkSidecarStorageNotOpen*,
    /// "" for one that is. It is tried again by itself
    var notOpenId = ""
    /// changes made here that aren't in the storage, and that the person decides
    /// about
    var unsentCount: Int64 = 0
    var canPair = false
    var pairedCount: Int64 = 0
    var canExport = false
    /// files of an export or a takeout can come back
    var canBringBack = false
    /// further devices may keep everything, and how many do
    var canKeepCopies = false
    var copyCount: Int64 = 0
    /// the plan keeps the storage with us too, and it isn't there yet
    var canMoveToHosted = false
    /// it can come from our servers to this device, or go to another device
    var canMoveHome = false
    var canMoveToDevice = false
    /// what our servers do with it now that the plan has ended, nil for a plan
    /// that runs
    var planEnd: StoragePlanEnd?
    /// what is with us, and what of it the plan includes, 0 for not known
    var hostedByteCount: Int64 = 0
    var includedByteCount: Int64 = 0
    var exportWaitsForName = ""
    var export: Export?
    /// some of it couldn't be read
    var hasUnreadParts = false
    /// an SdkSidecarStorageAct*, being saved
    var actId = ""
    /// an SdkSidecarStorageNotice*, with the core's words
    var noticeId = ""
    var noticeText = ""
    /// nil where there are none to speak of
    var repositories: StorageRepositories?

    /// One of them by its id, nil for one that is no longer there.
    func repository(_ id: String) -> StorageRepositories.Repository? {
        repositories?.rows.first { $0.id == id }
    }
}

final class StorageController: SidecarScreenController {
    private let storage: SdkSidecarStorageViewController

    init?(_ source: SidecarSource) {
        guard let storage = source.sidecar.openStorageViewController(source.api) else { return nil }
        self.storage = storage
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = storage.add(StorageChanges(changed))
        return { sub?.close() }
    }

    func start() { storage.start() }
    func stop() { storage.stop() }
    func close() { storage.close() }

    func read(after held: StorageScreen?) -> StorageScreen? {
        sidecarRead(after: held, from: StorageScreen(), since: storage.getSnapshotSince) { next, snapshot in
            next = StorageScreen(
                version: snapshot.version,
                shown: KitShown(snapshot.read),
                apartId: snapshot.apartId,
                apartNames: snapshot.apartNames.map(sidecarStrings) ?? [],
                apartMoreCount: snapshot.apartMoreCount,
                place: snapshot.where.map {
                    .init(
                        id: $0.id_,
                        holderName: $0.holderName,
                        providerName: $0.providerName,
                        cloudId: $0.cloudId,
                        accountName: $0.accountName,
                        endsAt: sidecarDate(millis: $0.endsAtMillis) ?? sidecarDate(millis: $0.graceEndsAtMillis)
                    )
                },
                isPlaceNotKnown: snapshot.whereNotKnown,
                isJoinedAfterStartOver: snapshot.joinedAfterStartOver,
                part: snapshot.part.map { part in
                    .init(
                        id: part.id_,
                        usedByteCount: part.usedByteCount,
                        capByteCount: part.capByteCount,
                        capChoices: (0..<(part.capChoices?.len() ?? 0)).compactMap { part.capChoices?.get($0) },
                        hasUsualCap: part.hasUsualCap,
                        diskByteCount: part.diskByteCount,
                        diskFreeByteCount: part.diskFreeByteCount
                    )
                },
                sync: snapshot.sync.map {
                    .init(
                        isOffline: $0.stateId == SdkSidecarStorageSyncOffline,
                        holderName: $0.holderName,
                        queuedCount: $0.queuedCount,
                        waitsId: $0.waitsId
                    )
                },
                moving: snapshot.moving.map { .init(stateId: $0.stateId, holderName: $0.holderName) },
                fullHolderName: snapshot.fullHolderName,
                backup: snapshot.backup.map { .init(isOn: $0.on, isApplied: $0.applied) },
                isMissingKeys: snapshot.keysMissing,
                join: snapshot.joinStateId.isEmpty ? nil : .init(
                    stateId: snapshot.joinStateId, holderKindId: snapshot.joinHolderKindId,
                    holderName: snapshot.joinHolderName
                ),
                notOpenId: snapshot.notOpenId,
                unsentCount: snapshot.conflictCount,
                canPair: snapshot.canPair,
                pairedCount: snapshot.pairedCount,
                canExport: snapshot.canExport,
                canBringBack: snapshot.canBringBack,
                canKeepCopies: snapshot.canKeepCopies,
                copyCount: snapshot.copyCount,
                canMoveToHosted: snapshot.canMoveToHosted,
                canMoveHome: snapshot.canMoveHome,
                canMoveToDevice: snapshot.canMoveToDevice,
                planEnd: snapshot.planEnd.map { StoragePlanEnd($0) },
                hostedByteCount: snapshot.hostedByteCount,
                includedByteCount: snapshot.includedByteCount,
                exportWaitsForName: snapshot.exportWaitsForName,
                export: snapshot.export.map {
                    .init(
                        stateId: $0.stateId, byteCount: $0.byteCount, errorText: $0.errorText,
                        leftOutCount: $0.leftOutCount
                    )
                },
                hasUnreadParts: 0 < (snapshot.unreadPartIds?.len() ?? 0),
                actId: snapshot.actId,
                noticeId: snapshot.noticeId,
                noticeText: snapshot.noticeText,
                repositories: snapshot.repositories.map(StorageRepositories.init)
            )
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { storage.refresh() }
    /// What follows from a cap, an SdkSidecarStorageCap*.
    func capEffect(_ byteCount: Int64) -> String { storage.getCapEffect(byteCount) }
    func saveCap(_ byteCount: Int64, of part: StorageScreen.Part) { storage.saveCap(part.id, byteCount: byteCount) }
    func setBackup(isOn: Bool) { storage.setBackupOn(isOn) }
    func startExport(in folder: URL) {
        StorageFolderHold.export.hold(folder)
        storage.startExport(folder.path)
    }
    func resumeExport() { storage.resumeExport() }
    func dismissNotice() { storage.dismissNotice() }

    /// Only the person's own tap leads here. One of this name that this device
    /// began is finished.
    func makeRepository(_ name: String, isForTeam: Bool) { storage.makeRepository(name, forTeam: isForTeam) }
    func dismissRepositoryAnswer() { storage.dismissRepositoryAnswer() }
    /// What this device opens of it stays here, also without a net.
    func setKeptOffline(_ repository: StorageRepositories.Repository, _ isKept: Bool) {
        storage.setRepositoryKeptOffline(repository.id, keep: isKept)
    }
}

/// The folder that files are written to. The system lets this app into a folder
/// of the person's only while it says that it uses it, and the writing goes on
/// after its page closes: the last folder stays in use until another is chosen
/// for the same.
final class StorageFolderHold {
    /// an export's
    static let export = StorageFolderHold()
    /// the versions of a change that isn't in the storage
    static let versions = StorageFolderHold()

    private let lock = NSLock()
    private var held: URL?

    func hold(_ folder: URL) {
        let isHeld = folder.startAccessingSecurityScopedResource()
        lock.withLock {
            held?.stopAccessingSecurityScopedResource()
            held = isHeld ? folder : nil
        }
    }
}

/// The controller's listener, on an sdk thread.
private final class StorageChanges: NSObject, SdkSidecarStorageViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func storageViewChanged() {
        changed()
    }
}
