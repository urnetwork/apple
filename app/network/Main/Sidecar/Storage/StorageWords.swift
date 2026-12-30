//
//  StorageWords.swift
//  URnetwork
//
//  What the ids of the storage pages say. The storage page, its pairings and
//  its moves share the notices.
//

import Foundation
import URnetworkSdk

enum StorageWords {

    /// What an act that didn't simply succeed says; nil for nothing.
    static func notice(_ id: String, _ text: String) -> String? {
        switch id {
        case SdkSidecarStorageNoticeNone: return nil
        case SdkSidecarStorageNoticeNoUnlock: return sidecarText("approval_unlock_unsupported")
        case SdkSidecarStorageNoticeRefused: return text.isEmpty ? sidecarText("storage_act_refused") : text
        case SdkSidecarStorageNoticeOtherHolder: return sidecarText("storage_other_holder_kept")
        default: return sidecarText("storage_act_check")
        }
    }

    /// Why this device's storage stands apart from the network's, below where
    /// the data lives; nil for none and for a value that this build doesn't
    /// know. A device that keeps a storage of its own has the row that brings
    /// its files in, and no sentence that it can't (owner decision 1593).
    static func apart(_ id: String) -> String? {
        switch id {
        case SdkSidecarStorageApartSignedOut: return sidecarText("storage_apart_signed_out")
        case SdkSidecarStorageApartFurther: return sidecarText("storage_apart_further")
        case SdkSidecarStorageApartSomeLeft: return sidecarText("storage_apart_some_left")
        default: return nil
        }
    }

    /// Why the storage on this device isn't open; nil for one that is. It is
    /// tried again by itself.
    static func notOpen(_ id: String) -> String? {
        switch id {
        case SdkSidecarStorageNotOpenNone: return nil
        case SdkSidecarStorageNotOpenUnsupported: return sidecarText("storage_not_open_unsupported")
        case SdkSidecarStorageNotOpenHeld: return sidecarText("storage_not_open_held")
        case SdkSidecarStorageNotOpenDiskFull: return sidecarText("storage_not_open_disk_full")
        case SdkSidecarStorageNotOpenUnreachable: return sidecarText("storage_not_open_unreachable")
        default: return sidecarText("storage_not_open_failed")
        }
    }

    /// Why the person's storage can't be used now, for the reason of a read or
    /// a review; nil for any other. `deviceName` is the one that its move
    /// waits for.
    static func notReady(_ id: String, deviceName: String) -> String? {
        switch id {
        case SdkSidecarVaultNotReady: return sidecarText("storage_being_set_up")
        case SdkSidecarVaultOtherDevice: return sidecarText("storage_finish_first_device")
        case SdkSidecarVaultKeyWaiting: return sidecarText("storage_key_other_device")
        case SdkSidecarVaultKeyNoDevice: return sidecarText("storage_key_no_device")
        case SdkSidecarStorageSwitching: return sidecarText("storage_moving")
        case SdkSidecarStorageSwitchingWaits:
            return deviceName.isEmpty
                ? sidecarText("storage_moving_waits_unnamed") : sidecarText("storage_moving_waits", sidecarName(deviceName))
        default: return nil
        }
    }

    static func place(_ place: StorageScreen.Place) -> String {
        switch place.id {
        case SdkSidecarStorageWhereHosted: return sidecarText("storage_hosted")
        case SdkSidecarStorageWhereIsland: return sidecarText("storage_on_this_device")
        case SdkSidecarStorageWhereIndexer: return sidecarText("storage_on_indexer", sidecarName(place.holderName))
        case SdkSidecarStorageWhereCloudVm: return place.holderName
        default: return sidecarText("storage_on_enclave")
        }
    }

    /// Whose machine a cloud VM is, nil for another place.
    static func cloud(_ place: StorageScreen.Place) -> String? {
        guard place.id == SdkSidecarStorageWhereCloudVm else { return nil }
        let holder = sidecarName(place.holderName)
        let account = sidecarName(place.accountName)
        return place.cloudId == SdkSidecarStorageCloudAws
            ? sidecarText("storage_on_cloud_vm_aws", holder, account)
            : sidecarText("storage_on_cloud_vm_gcp", holder, account)
    }

    /// How much of what the plan includes is used, nil while it isn't known.
    static func included(_ screen: StorageScreen) -> String? {
        screen.includedByteCount <= 0 ? nil : sidecarText(
            "storage_included", sidecarSize(screen.hostedByteCount), sidecarSize(screen.includedByteCount)
        )
    }

    /// ST2: "12 changes waiting for nas", or that nas is away.
    static func sync(_ sync: StorageScreen.Sync) -> String {
        let count = Int(sync.queuedCount)
        let holder = sidecarName(sync.holderName)
        if !sync.isOffline {
            switch sync.waitsId {
            case SdkSidecarStorageWaitsFull: return sidecarText("unsaved_waits_full", count)
            case SdkSidecarStorageWaitsLocked: return sidecarText("unsaved_waits_locked", count)
            default: return sidecarText("storage_sync_waiting_for_holder", count, holder)
            }
        }
        return count == 0
            ? sidecarText("storage_sync_offline", holder)
            : sidecarText("storage_sync_offline_waiting", holder, count)
    }

    static func moving(_ moving: StorageScreen.Moving) -> String {
        switch moving.stateId {
        case SdkSidecarStorageMovingFinishes: return sidecarText("storage_finishing_writes")
        case SdkSidecarStorageMovingWaits: return sidecarText("storage_moving_waits", sidecarName(moving.holderName))
        case SdkSidecarStorageMovingWaitsUnnamed: return sidecarText("storage_moving_waits_unnamed")
        default: return sidecarText("storage_moving")
        }
    }

    /// What the place means for the person's data: who else sees what of it,
    /// and until when it is there.
    static func about(_ screen: StorageScreen) -> [String] {
        guard let place = screen.place else { return [] }
        return [
            screen.isJoinedAfterStartOver ? sidecarText("storage_start_joined", sidecarName(place.holderName)) : nil,
            meaning(of: place, backup: screen.backup),
            place.endsAt.map { sidecarText("storage_ends_on", day($0)) },
            screen.canPair ? sidecarText("storage_devices_own") : nil,
        ].compactMap { $0 }
    }

    private static func meaning(of place: StorageScreen.Place, backup: StorageScreen.Backup?) -> String? {
        let isAws = place.cloudId == SdkSidecarStorageCloudAws
        switch place.id {
        case SdkSidecarStorageWhereHosted:
            return sidecarText("storage_hosted_line")
        case SdkSidecarStorageWhereIsland:
            // it is spoken of as backed up only once the backup has it
            let isBackedUp = backup.map { $0.isOn && $0.isApplied } ?? false
            return isBackedUp ? sidecarText("storage_where_devices") : sidecarText("storage_where_devices_only")
        case SdkSidecarStorageWhereCloudVm:
            return isAws ? sidecarText("storage_cloud_vm_memory_aws") : sidecarText("storage_cloud_vm_memory_gcp")
        case SdkSidecarStorageWhereProviderEnclave:
            return sidecarText("storage_enclave_provider", sidecarName(place.providerName))
        case SdkSidecarStorageWhereCloudEnclave:
            let account = sidecarName(place.accountName)
            return isAws
                ? sidecarText("storage_enclave_cloud_aws", account)
                : sidecarText("storage_enclave_cloud_gcp", account)
        default:
            return nil
        }
    }

    static func cap(_ byteCount: Int64) -> String {
        byteCount <= 0 ? capChoice(byteCount) : sidecarText("storage_cap_of", sidecarSize(byteCount))
    }

    /// A cap to choose. The usual size is an id, and no size.
    static func capChoice(_ byteCount: Int64) -> String {
        switch byteCount {
        case SdkSidecarStorageCapUsual: return sidecarText("storage_cache_default")
        case 0: return sidecarText("storage_cap_none")
        default: return sidecarSize(byteCount)
        }
    }

    /// The day a grace or a provider's disk ends.
    static func day(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }
}
