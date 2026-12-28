//
//  RestoreScreen.swift
//  URnetwork
//
//  "Restore from an export" as its page draws it: for a person who has no other
//  device left, on a device that holds nothing yet. The sdk's controller decides
//  (sidecar_storage_restore_view_controller.go), and ur.io has the same page.
//
//  It says what is known: when the export was made and which devices it has. What
//  came after it is in no export, so nothing here says that it is complete.
//

import Foundation
import URnetworkSdk

struct RestoreScreen {
    /// One device the export knows. Its name is sealed until this one is let in.
    struct Device: Identifiable, Equatable {
        let id: String
        var admittedAt: Date?
    }

    /// What the picked export says of itself.
    struct Export: Equatable {
        var madeAt: Date?
        var devices: [Device] = []
        var memberCount: Int64 = 1
        var hasCode = true
        var byteCount: Int64 = 0
        /// what restoring it still writes, and what this device has free, -1
        /// where nobody knows
        var needByteCount: Int64 = 0
        var freeByteCount: Int64 = -1
        var hasRoom = true
        /// what its devices' apps go through as they lose their access, an
        /// SdkSidecarSignOutHint*
        var signOutHintId = ""
        /// if it is restored now
        var wait = RestoreWait()

        /// It is of the same devices at the same time and does the same to them,
        /// whatever room there is now.
        func isSame(as other: Export?) -> Bool {
            madeAt == other?.madeAt && devices == other?.devices && signOutHintId == other?.signOutHintId
        }

        /// Under the devices that lose their access, nil for nothing to say.
        var signOut: String? {
            signOutHintId == SdkSidecarSignOutHintEnds ? sidecarText("storage_restore_none_left_signs_out") : nil
        }

        /// Why it can't be restored here, an SdkSidecarStorageRestoreError id:
        /// known before anything is written. "" for nothing.
        var refusalId: String {
            if 1 < memberCount { return SdkSidecarStorageRestoreErrorMembers }
            if !hasCode { return SdkSidecarStorageRestoreErrorNoWords }
            return hasRoom ? "" : SdkSidecarStorageRestoreErrorNoRoom
        }

        /// How much room it takes, where that is why it can't be restored.
        var room: String? {
            guard refusalId == SdkSidecarStorageRestoreErrorNoRoom, 0 < needByteCount, 0 <= freeByteCount else {
                return nil
            }
            return sidecarText("storage_restore_room", sidecarSize(needByteCount), sidecarSize(freeByteCount))
        }
    }

    /// What the page is at.
    enum Step: Equatable {
        /// the folder is to be picked
        case pick
        /// the export is read, or restored
        case working(KitProgress, count: String, line: String)
        case offer(Export)
        /// the 12 words are entered again, and why
        case words(line: String)
        case waiting(RestoreWait)
        /// restored, and only a new recovery code is left to make: the words of
        /// the old one don't help any more
        case newCode
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarStorageRestore state
    var stateId = ""
    var export: Export?
    /// while this device waits to be let in
    var wait = RestoreWait()
    /// an SdkSidecarStorageRestoreAct id, "" for none
    var actId = ""
    /// an SdkSidecarStorageRestoreError id, "" for none
    var errorId = ""
    /// a device that the person is asked about after the words, nil for none
    var otherHolder: StorageOtherHolder?
    /// nothing else can be done with this device until it is over
    var hasBegun = false
    /// the set-up page has the way here
    var isOffered = false
    var doneByteCount: Int64 = 0
    /// 0 while nobody knows
    var totalByteCount: Int64 = 0
    var canCancel = false
    var canGiveUp = false
    /// of a restore that stopped: what it wrote here, and when its export was made
    var stoppedByteCount: Int64 = 0
    var stoppedExportAt: Date?

    /// There is nothing to restore into: this device is in its network, or it
    /// holds a storage already.
    var isOver: Bool { stateId == SdkSidecarStorageRestoreNone && errorId.isEmpty && actId.isEmpty }

    /// Something runs that takes a while, and stops with the app.
    var isBusy: Bool { !actId.isEmpty }
    var isRestoring: Bool { actId == SdkSidecarStorageRestoreActRestore }
    var isGoingOn: Bool { actId == SdkSidecarStorageRestoreActGoOn }

    /// A folder may be picked now.
    var takesExport: Bool {
        actId.isEmpty && [SdkSidecarStorageRestoreReady, SdkSidecarStorageRestoreStopped].contains(stateId)
    }

    var step: Step {
        switch actId {
        case SdkSidecarStorageRestoreActRestore:
            return working(sidecarText("storage_restore_running"))
        case SdkSidecarStorageRestoreActCheck:
            return working(sidecarText("storage_restore_checking"))
        case SdkSidecarStorageRestoreActGiveUp:
            return .working(.indefinite, count: "", line: sidecarText("storage_restore_giving_up"))
        default:
            break
        }
        switch stateId {
        case SdkSidecarStorageRestoreUnfiled:
            return .words(line: sidecarText("storage_restore_unfiled"))
        case SdkSidecarStorageRestoreLapsed:
            return .words(line: sidecarText("storage_restore_lapsed"))
        case SdkSidecarStorageRestoreAdmitted:
            return .words(line: sidecarText("storage_restore_admitted_app"))
        case SdkSidecarStorageRestoreWaiting:
            return .waiting(wait)
        case SdkSidecarStorageRestoreNewCode:
            return .newCode
        default:
            return export.map(Step.offer) ?? .pick
        }
    }

    private func working(_ line: String) -> Step {
        guard 0 < totalByteCount else {
            return .working(.indefinite, count: "", line: line)
        }
        return .working(
            .filled(KitPart(filled: Double(doneByteCount) / Double(totalByteCount)).clean),
            count: sidecarText("takeout_progress", sidecarSize(doneByteCount), sidecarSize(totalByteCount)),
            line: line
        )
    }
}

/// The two days of a storage that waits to let this device in.
struct RestoreWait: Equatable {
    /// from when it may be let in
    var admitsAt: Date?
    /// the app has to have been opened once by then
    var lapsesAt: Date?

    /// The last whole day. The request ends at an hour of the day after it,
    /// which a date alone would promise until midnight.
    func lastDay(in calendar: Calendar = .current) -> Date? {
        lapsesAt.flatMap { calendar.date(byAdding: .day, value: -1, to: $0) }
    }

    /// Nil while the store doesn't say when.
    var line: String? {
        guard let admitsAt, let lastDay = lastDay() else { return nil }
        return sidecarText(
            "storage_restore_dates_app",
            admitsAt.formatted(.dateTime.month(.wide).day().hour().minute()),
            lastDay.formatted(.dateTime.month(.wide).day())
        )
    }
}

// MARK: what it says

extension RestoreScreen {
    /// Why the last act did nothing, nil for nothing to say. An id of a later
    /// sdk is one that may be tried again.
    var error: String? {
        errorId.isEmpty || (errorId == SdkSidecarStorageRestoreErrorOtherHolder && otherHolder != nil)
            ? nil : Self.words(errorId)
    }

    static func words(_ errorId: String) -> String {
        switch errorId {
        case SdkSidecarStorageRestoreErrorOtherHolder:
            return sidecarText("storage_other_holder_kept")
        case SdkSidecarStorageRestoreErrorWordsOther:
            return sidecarText("storage_restore_words_other")
        case SdkSidecarStorageRestoreErrorWordsReplaced:
            return sidecarText("storage_restore_words_replaced")
        case SdkSidecarStorageRestoreErrorNoWords:
            return sidecarText("storage_restore_no_words")
        case SdkSidecarStorageRestoreErrorMembers:
            return sidecarText("storage_restore_members_app")
        case SdkSidecarStorageRestoreErrorIndexer:
            return sidecarText("storage_restore_indexer_app")
        case SdkSidecarStorageRestoreErrorElsewhere:
            return sidecarText("storage_restore_elsewhere_app")
        case SdkSidecarStorageRestoreErrorSignedIn:
            return sidecarText("storage_restore_signed_in_app")
        case SdkSidecarStorageRestoreErrorKnown:
            return sidecarText("storage_restore_known_app")
        case SdkSidecarStorageRestoreErrorInUse:
            return sidecarText("storage_restore_in_use_app")
        case SdkSidecarStorageRestoreErrorOtherExport:
            return sidecarText("storage_restore_other_export")
        case SdkSidecarStorageRestoreErrorFiles:
            return sidecarText("storage_restore_files_app")
        case SdkSidecarStorageRestoreErrorFolder:
            return sidecarText("storage_restore_folder_unread")
        case SdkSidecarStorageRestoreErrorNoRoom:
            return sidecarText("storage_restore_no_room_app")
        default:
            return sidecarText("storage_restore_retry")
        }
    }
}
