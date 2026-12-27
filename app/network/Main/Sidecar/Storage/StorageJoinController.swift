//
//  StorageJoinController.swift
//  URnetwork
//
//  Account > Storage > Bring this device's files in, as the sdk's controller
//  has it (sidecar_storage_join_view_controller.go).
//

import Foundation
import URnetworkSdk

struct StorageJoinScreen: SidecarScreenValue {
    /// A repository that people could read in the network's storage who can't
    /// now. It comes along once the person said yes to them.
    struct Reader: Identifiable, Equatable {
        let id: String
        let kindId: String
        /// "" for a kind that there is one of
        let name: String
        let peopleNames: [String]
        let moreCount: Int64
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarStorageJoin* value, "" for nothing to bring
    var stateId = ""
    /// what holds the network's storage, an SdkSidecarStorageHolder*
    var holderKindId = ""
    var holderName = ""
    /// what both devices show, "" for nothing to compare
    var numberText = ""
    /// what an answer names
    var numberVersion: Int64 = 0
    var canAnswer = false
    var parts: [StorageBrought.Part] = []
    var names: [StorageBrought.Name] = []
    var readers: [Reader] = []
    var stays: [StorageBrought.Stay] = []
    var progress = StorageBrought.Progress()
    /// an SdkSidecarStorageJoinAct*, and the reader or the stay it is for
    var actId = ""
    var actKey = ""
    /// an SdkSidecarStorageNotice*
    var noticeId = ""
    var noticeText = ""

    /// There is nothing to bring anywhere.
    var isOver: Bool { shown.body == .content && stateId == SdkSidecarStorageJoinNone }
}

final class StorageJoinController: SidecarScreenController {
    private let join: SdkSidecarStorageJoinViewController

    init?(_ source: SidecarSource) {
        guard let join = source.sidecar.openStorageJoinViewController(source.api) else { return nil }
        self.join = join
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = join.add(StorageJoinChanges(changed))
        return { sub?.close() }
    }

    func start() { join.start() }
    func stop() { join.stop() }
    func close() { join.close() }

    func read(after held: StorageJoinScreen?) -> StorageJoinScreen? {
        join.getSnapshot().map { snapshot in
            StorageJoinScreen(
                version: snapshot.version,
                shown: KitShown(snapshot.read),
                stateId: snapshot.stateId,
                holderKindId: snapshot.holderKindId,
                holderName: snapshot.holderName,
                numberText: snapshot.numberText,
                numberVersion: snapshot.numberVersion,
                canAnswer: snapshot.canAnswer,
                parts: StorageBrought.parts(snapshot.parts),
                names: StorageBrought.names(snapshot.names),
                readers: sidecarValues(snapshot.readers?.len(), { snapshot.readers?.get($0) }) { reader in
                    StorageJoinScreen.Reader(
                        id: reader.key,
                        kindId: reader.kindId,
                        name: reader.name,
                        peopleNames: sidecarValues(reader.peopleNames?.len(), { reader.peopleNames?.get($0) }) { $0 },
                        moreCount: reader.moreCount
                    )
                },
                stays: StorageBrought.stays(snapshot.stays),
                progress: StorageBrought.Progress(
                    doneByteCount: snapshot.doneByteCount, totalByteCount: snapshot.totalByteCount,
                    waitsId: snapshot.waitsId
                ),
                actId: snapshot.actId,
                actKey: snapshot.actKey,
                noticeId: snapshot.noticeId,
                noticeText: snapshot.noticeText
            )
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { join.refresh() }
    /// That the numbers match, or without a number that the files come along. A
    /// no brings nothing. It is for the number that the page showed.
    func answer(_ screen: StorageJoinScreen, _ isYes: Bool) { join.answer(screen.numberVersion, yes: isYes) }
    func askAgain() { join.askAgain() }
    /// Its people may read it there from then on.
    func allow(_ reader: StorageJoinScreen.Reader) { join.allowReaders(reader.id) }
    func leaveOut(_ reader: StorageJoinScreen.Reader) { join.leaveOut(reader.id) }
    /// Something that stayed comes along after all.
    func bring(_ stay: StorageBrought.Stay) { join.bringStayed(stay.key) }
    func done() { join.done() }
    func dismissNotice() { join.dismissNotice() }
}

/// The controller's listener, on an sdk thread.
private final class StorageJoinChanges: NSObject, SdkSidecarStorageJoinViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func storageJoinViewChanged() {
        changed()
    }
}
