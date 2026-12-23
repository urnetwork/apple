//
//  StorageMoveWords.swift
//  URnetwork
//
//  What a move says at each of its steps.
//

import Foundation
import URnetworkSdk

enum StorageMoveWords {

    static func place(_ place: StorageMoveScreen.Place) -> String {
        if !place.name.isEmpty {
            return sidecarName(place.name)
        }
        switch place.storeId {
        case SdkSidecarStorageStoreHosted: return sidecarText("storage_hosted")
        case SdkSidecarStorageStoreIsland: return String(localized: "This device")
        case SdkSidecarStorageStoreExport: return sidecarText("storage_move_from_export")
        default: return sidecarText("storage_indexer")
        }
    }

    /// This device without a name of its own. A sentence says it in words of
    /// its own, since "This device" has a capital that belongs to a row.
    private static func isHere(_ place: StorageMoveScreen.Place) -> Bool {
        place.name.isEmpty && place.storeId == SdkSidecarStorageStoreIsland
    }

    static func ends(from: StorageMoveScreen.Place, to: StorageMoveScreen.Place?) -> String {
        guard let to else { return place(from) }
        if isHere(from) {
            return sidecarText("storage_move_from_here", place(to))
        }
        if isHere(to) {
            return sidecarText("storage_move_to_here", place(from))
        }
        return sidecarText("storage_move_from_to", place(from), place(to))
    }

    /// The end of a move, with how much went where.
    static func done(_ move: StorageMoveScreen.Move) -> String {
        let size = sidecarSize(move.movedByteCount)
        guard let to = move.to else { return sidecarText("storage_move_done", size, sidecarText("storage_hosted")) }
        return isHere(to) ? sidecarText("storage_move_done_here", size) : sidecarText("storage_move_done", size, place(to))
    }

    static func facts(_ move: StorageMoveScreen.Move) -> [KitFact] {
        var facts = [KitFact(label: sidecarText("bot_sessions_switch_from"), value: place(move.from))]
        if let to = move.to {
            facts.append(KitFact(label: sidecarText("bot_sessions_switch_to"), value: place(to)))
        }
        facts.append(KitFact(
            label: sidecarText("storage_move_size"),
            value: KitRules.facts([sidecarSize(move.byteCount), timeLeft(millis: move.remainingMillis)]) ?? ""
        ))
        if let room = move.roomByteCount {
            facts.append(KitFact(
                label: sidecarText("storage_move_room"), value: sidecarSize(room), tone: move.hasNoRoom ? .danger : nil
            ))
        }
        return facts
    }

    /// "1.2 GB of 4 GB · about 12 min left"
    static func moved(_ move: StorageMoveScreen.Move) -> String {
        KitRules.facts([
            sidecarText("program_status_progress_count", sidecarSize(move.movedByteCount), sidecarSize(move.byteCount)),
            timeLeft(millis: move.remainingMillis),
        ]) ?? ""
    }

    /// Nil while it isn't known.
    static func timeLeft(millis: Int64) -> String? {
        StorageTimeLeft(millis: millis).map { sidecarText("program_status_time_left", $0.words) }
    }

    /// What it does right now, nil for nothing to name.
    static func activity(_ move: StorageMoveScreen.Move) -> String? {
        if move.notHereId == SdkSidecarStorageMoveNotHerePhone { return nil }
        if move.isWaiting {
            return sidecarText("storage_export_waits", sidecarName(move.doneByName))
        }
        guard !move.nowRepoName.isEmpty else { return nil }
        let name = sidecarName(move.nowRepoName)
        guard move.isNowFreeing else { return sidecarText("storage_move_now", name) }
        return isHere(move.from)
            ? sidecarText("storage_move_freeing_here", name)
            : sidecarText("storage_move_freeing", name, place(move.from))
    }

    /// What the person is to know at this step, each in its own words.
    static func notes(_ move: StorageMoveScreen.Move) -> [String] {
        // nothing moves a phone's storage yet, so no step of it is said
        if move.notHereId == SdkSidecarStorageMoveNotHerePhone {
            return [sidecarText("storage_move_not_on_phone")]
        }
        return [
            step(move),
            move.hasNoRoom ? sidecarText("storage_move_no_room") : nil,
            whose(move),
            move.graceEndsAt.map { sidecarText("storage_ends_on", StorageWords.day($0)) },
            move.readmitCount == 0 ? nil : sidecarText("storage_move_readmit"),
        ].compactMap { $0 }
    }

    private static func step(_ move: StorageMoveScreen.Move) -> String? {
        switch move.stepId {
        case SdkSidecarStorageMoveStepNew where move.canStart: return sidecarText("storage_move_listed_first")
        case SdkSidecarStorageMoveStepReview: return sidecarText("storage_move_kept_until")
        case SdkSidecarStorageMoveStepSettings: return sidecarText("storage_move_settings")
        default: return nil
        }
    }

    private static func whose(_ move: StorageMoveScreen.Move) -> String? {
        if !move.doneByName.isEmpty {
            let name = sidecarName(move.doneByName)
            return move.isWaiting ? sidecarText("storage_export_waits", name) : sidecarText("storage_move_done_by", name)
        }
        if !move.notHereId.isEmpty {
            return sidecarText("storage_move_not_here")
        }
        return move.canPause ? sidecarText("storage_export_open_app") : nil
    }

    // MARK: a clash

    static func clash(_ clash: StorageMoveScreen.Clash, in move: StorageMoveScreen.Move) -> [KitFact] {
        [
            KitFact(
                label: sidecarText("storage_clash_choice"),
                value: sidecarText("program_status_progress_count", clash.number.formatted(), clash.count.formatted())
            ),
            KitFact(label: kind(clash.kindId) ?? sidecarText("storage_kind_files"), value: clash.repoName),
            KitFact(label: place(move.from), value: sidecarSize(clash.byteCount)),
            KitFact(label: sidecarText("approval_field_reason"), value: reason(clash.reasonId)),
        ]
    }

    private static func reason(_ id: String) -> String {
        switch id {
        case "singleton": return sidecarText("storage_clash_singleton")
        case "name": return sidecarText("storage_clash_name")
        case "no_admin": return sidecarText("storage_clash_no_admin")
        case "mismatch": return sidecarText("storage_clash_mismatch")
        case "no_room": return sidecarText("storage_move_no_room")
        default: return sidecarText("storage_clash_changed")
        }
    }

    static func choice(_ id: String) -> String {
        switch id {
        case SdkSidecarMigrationKeepBoth: return sidecarText("storage_clash_keep_both")
        case SdkSidecarMigrationMerge: return sidecarText("agent_prefs_merge")
        case SdkSidecarMigrationSkip: return String(localized: "Skip")
        case SdkSidecarMigrationRetry: return String(localized: "Try again")
        default: return id
        }
    }

    static func meaning(
        of id: String, clash: StorageMoveScreen.Clash, in move: StorageMoveScreen.Move
    ) -> String? {
        switch id {
        case SdkSidecarMigrationKeepBoth: return sidecarText("storage_clash_keep_both_as", sidecarName(clash.keepBothName))
        case SdkSidecarMigrationMerge: return merge(clash.kindId)
        case SdkSidecarMigrationSkip:
            return isHere(move.from)
                ? sidecarText("storage_clash_skip_means_here")
                : sidecarText("storage_clash_skip_means", place(move.from))
        default: return nil
        }
    }

    private static func merge(_ kindId: String) -> String {
        switch kindId {
        case "general": return sidecarText("storage_merge_files")
        case "mailbox": return sidecarText("storage_merge_mail")
        case "listeners": return sidecarText("storage_merge_lists")
        case "config": return sidecarText("storage_merge_settings")
        case "mailcfg": return sidecarText("storage_merge_addresses")
        default: return sidecarText("storage_merge_entries")
        }
    }

    // MARK: a repo

    /// What a repo is, where the person has a word for it.
    static func kind(_ id: String) -> String? {
        switch id {
        case "general": return sidecarText("storage_kind_files")
        case "record", "team_record", "vault": return sidecarText("storage_kind_record")
        case "config": return String(localized: "Settings")
        case "directory": return sidecarText("storage_kind_directory")
        case "mailcfg": return sidecarText("bot_agent_addresses")
        case "mailbox": return sidecarText("storage_kind_mail")
        case "secret": return sidecarText("storage_kind_secret")
        case "agents", "agent": return sidecarText("bot_agents_title")
        case "listeners": return sidecarText("storage_kind_listeners")
        default: return nil
        }
    }

    static func state(_ id: String) -> String? {
        switch id {
        case SdkSidecarStorageMoveRepoMoving: return sidecarText("storage_repo_moving")
        case SdkSidecarStorageMoveRepoFreeing: return sidecarText("storage_repo_checked")
        case SdkSidecarStorageMoveRepoMoved: return sidecarText("storage_repo_moved")
        case SdkSidecarStorageMoveRepoSkipped: return sidecarText("storage_repo_stays")
        case SdkSidecarStorageMoveRepoClash: return sidecarText("other_device_review")
        case SdkSidecarStorageMoveRepoReview: return sidecarText("bot_work_waiting")
        case SdkSidecarStorageMoveRepoElsewhere: return sidecarText("storage_repo_elsewhere")
        default: return nil
        }
    }
}
