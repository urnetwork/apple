//
//  StorageBrought.swift
//  URnetwork
//
//  What comes into the network's storage and what stays out, as bringing this
//  device's files in and bringing files back say it alike
//  (sidecar_storage_brought.go).
//

import SwiftUI
import URnetworkSdk

enum StorageBrought {
    /// One kind of what a device holds, an SdkSidecarStorageBrought*.
    struct Part: Identifiable, Equatable {
        let id: String
        let count: Int64
        let byteCount: Int64
    }

    /// A thing that is called otherwise in the network's storage.
    struct Name: Equatable {
        let name: String
        let asName: String
    }

    struct Stay: Equatable {
        /// what bringing it names, "" where the page can't
        var key = ""
        let kindId: String
        /// "" for a kind that there is one of
        let name: String
        /// an SdkSidecarStorageStays*
        let reasonId: String
        /// it can come along after all
        var canBring = false
    }

    struct Progress: Equatable {
        var doneByteCount: Int64 = 0
        var totalByteCount: Int64 = 0
        /// an SdkSidecarStorageBringWaits*, "" while it goes on
        var waitsId = ""
    }
}

extension StorageBrought {
    static func parts(_ list: SdkSidecarStorageBroughtPartList?) -> [Part] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            Part(id: $0.kindId, count: $0.count, byteCount: $0.byteCount)
        }
    }

    static func names(_ list: SdkSidecarStorageBroughtNameList?) -> [Name] {
        sidecarValues(list?.len(), { list?.get($0) }) { Name(name: $0.name, asName: $0.asName) }
    }

    static func stays(_ list: SdkSidecarStorageStayedRowList?) -> [Stay] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            Stay(key: $0.key, kindId: $0.kindId, name: $0.name, reasonId: $0.reasonId, canBring: $0.canBring)
        }
    }
}

enum StorageBroughtWords {

    /// "3 repositories"; nil for a kind that this build doesn't know.
    static func part(_ part: StorageBrought.Part) -> String? {
        switch part.id {
        case SdkSidecarStorageBroughtRepositories: return sidecarText("storage_brought_repositories", part.count)
        case SdkSidecarStorageBroughtMail: return sidecarText("storage_brought_mail")
        case SdkSidecarStorageBroughtAddresses: return sidecarText("storage_brought_addresses")
        case SdkSidecarStorageBroughtVault: return sidecarText("storage_brought_vault")
        case SdkSidecarStorageBroughtAgents: return sidecarText("storage_brought_agents")
        case SdkSidecarStorageBroughtSettings: return sidecarText("storage_brought_settings")
        default: return nil
        }
    }

    /// What a row is called: by its name, or by its kind where it has none.
    static func title(_ name: String, kindId: String, count: Int64 = 1) -> String {
        name.isEmpty ? self.part(.init(id: kindId, count: count, byteCount: 0)) ?? kindId : name
    }

    /// Why an item stayed out. Omit the explanation when it has no reason.
    static func stays(_ reasonId: String) -> String? {
        switch reasonId {
        case SdkSidecarStorageStaysOtherMember: return sidecarText("storage_stays_other_member")
        case SdkSidecarStorageStaysNotAdmin: return sidecarText("storage_stays_not_admin")
        case SdkSidecarStorageStaysReaders: return sidecarText("storage_stays_readers")
        case SdkSidecarStorageStaysNewReaders: return sidecarText("storage_stays_new_readers")
        case SdkSidecarStorageStaysRules: return sidecarText("storage_stays_rules")
        case SdkSidecarStorageStaysDiffers: return sidecarText("storage_stays_differs")
        case SdkSidecarStorageStaysAccess: return sidecarText("storage_stays_access")
        case SdkSidecarStorageStaysLeftOut: return sidecarText("storage_stays_left_out")
        case SdkSidecarStorageStaysUnfinished: return sidecarText("storage_stays_unfinished")
        case SdkSidecarStorageStaysGit: return sidecarText("storage_stays_git")
        case SdkSidecarStorageStaysGitFile: return sidecarText("storage_stays_git_file")
        case "": return nil
        default: return sidecarText("storage_stays_unknown")
        }
    }

    /// What the bytes wait for; nil while they come, and for a reason that this
    /// build doesn't know.
    static func waits(_ id: String, holderName: String) -> String? {
        switch id {
        case SdkSidecarStorageBringWaitsHolder:
            return sidecarText("storage_brought_waits_holder", sidecarName(holderName))
        case SdkSidecarStorageBringWaitsRoom: return sidecarText("storage_brought_waits_room")
        case SdkSidecarStorageBringWaitsRoomHere: return sidecarText("storage_brought_waits_room_here")
        case SdkSidecarStorageBringWaitsApp: return sidecarText("storage_brought_waits_app")
        case SdkSidecarStorageBringWaitsUnmetered: return sidecarText("storage_brought_waits_unmetered")
        case SdkSidecarStorageBringWaitsReaders: return sidecarText("storage_brought_waits_readers")
        case SdkSidecarStorageBringWaitsRetry: return sidecarText("storage_brought_waits_retry")
        default: return nil
        }
    }

    /// "1.2 GB of 3 GB"; nil before the size is known.
    static func sizes(_ progress: StorageBrought.Progress) -> String? {
        progress.totalByteCount <= 0 ? nil : sidecarText(
            "storage_brought_progress", sidecarSize(progress.doneByteCount), sidecarSize(progress.totalByteCount)
        )
    }
}

/// The bar of bytes that come over, how far they are or what they wait for, and
/// what it is all about.
struct StorageBroughtBar: View {
    let progress: StorageBrought.Progress
    let holderName: String
    /// "Bringing your files in"
    let activity: String

    var body: some View {
        let waits = StorageBroughtWords.waits(progress.waitsId, holderName: holderName)
        let words = waits ?? StorageBroughtWords.sizes(progress)
        KitProgressLines(
            progress: KitRules.progress(done: progress.doneByteCount, failed: 0, total: progress.totalByteCount),
            dot: waits == nil ? .working : .waiting,
            words: words ?? activity,
            activity: words == nil ? nil : activity
        )
        .kitOnChange(of: waits) { waits in
            if let waits { KitAnnouncement.say(waits) }
        }
    }
}

/// What stays out, and why.
struct StorageBroughtStays: View {
    let stays: [StorageBrought.Stay]
    /// the one that is on its way, "" for none
    var busyKey = ""
    /// brings one of them after all, nil while nothing can be asked for
    var onBring: ((StorageBrought.Stay) -> Void)?

    var body: some View {
        if !stays.isEmpty {
            KitSection(title: sidecarText("storage_join_stays")) {
                KitGroup {
                    ForEach(Array(stays.enumerated()), id: \.offset) { _, stay in
                        KitRow(
                            title: StorageBroughtWords.title(stay.name, kindId: stay.kindId),
                            supporting: StorageBroughtWords.stays(stay.reasonId),
                            end: end(stay),
                            isWhole: true
                        )
                    }
                }
            }
        }
    }

    private func end(_ stay: StorageBrought.Stay) -> KitEnd {
        guard stay.canBring else { return .none }
        if stay.key == busyKey { return .busy }
        return .act(KitAction(label: sidecarText("storage_join_bring_stayed"), isEnabled: onBring != nil) {
            onBring?(stay)
        })
    }
}
