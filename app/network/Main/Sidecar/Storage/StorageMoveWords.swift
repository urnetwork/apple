//
//  StorageMoveWords.swift
//  URnetwork
//
//  What a move says at each of its steps.
//

import Foundation
import URnetworkSdk

enum StorageMoveWords {

    /// The steps that have an act of their own here. One that this build
    /// doesn't know has none.
    static let knownStepIds: Set<String> = [
        SdkSidecarStorageMoveStepNew, SdkSidecarStorageMoveStepReview, SdkSidecarStorageMoveStepClash,
        SdkSidecarStorageMoveStepSettings, SdkSidecarStorageMoveStepAccount, SdkSidecarStorageMoveStepUnpaid,
        SdkSidecarStorageMoveStepMoving, SdkSidecarStorageMoveStepPaused, SdkSidecarStorageMoveStepFailed,
        SdkSidecarStorageMoveStepLost, SdkSidecarStorageMoveStepDone,
    ]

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

    /// The device that does the moving, inside a sentence.
    private static func doneBy(_ move: StorageMoveScreen.Move) -> String { device(move.doneByName) }

    private static func device(_ name: String) -> String {
        sidecarName(name.isEmpty ? sidecarText("remote_harnesses_unnamed") : name)
    }

    /// What it waits for, or else what it does right now; nil for nothing to
    /// name.
    static func activity(_ move: StorageMoveScreen.Move) -> String? {
        if move.isAway {
            return sidecarText("storage_export_waits", doneBy(move))
        }
        if let waits = waits(move) { return waits }
        guard !move.nowRepoName.isEmpty else { return nil }
        let name = sidecarName(move.nowRepoName)
        guard move.isNowFreeing else { return sidecarText("storage_move_now", name) }
        return isHere(move.from)
            ? sidecarText("storage_move_freeing_here", name)
            : sidecarText("storage_move_freeing", name, place(move.from))
    }

    /// What is lacking for the move to go on, nil for nothing. The device that
    /// does the moving being away is said apart.
    static func waits(_ move: StorageMoveScreen.Move) -> String? {
        switch move.waitsForId {
        case SdkSidecarStorageMoveWaitsForConnection where move.isElsewhere,
             SdkSidecarStorageMoveWaitsForRoom where move.isElsewhere:
            // the words for these are of "this device", which isn't the one
            return sidecarText("storage_export_waits", doneBy(move))
        case SdkSidecarStorageMoveWaitsForConnection: return sidecarText("storage_move_wait_connection")
        case SdkSidecarStorageMoveWaitsForUnmetered:
            return sidecarText("storage_move_wait_unmetered", sidecarSize(max(0, move.byteCount - move.movedByteCount)))
        case SdkSidecarStorageMoveWaitsForRoom: return sidecarText("storage_move_wait_room")
        case SdkSidecarStorageMoveWaitsForServer: return sidecarText("storage_move_wait_server")
        case SdkSidecarStorageMoveWaitsForCredit:
            return sidecarText("storage_move_wait_credit", KitMoney.text(nanoUsd: move.needNanoUsd, form: .balance))
        default: return nil
        }
    }

    /// Why it stopped. The core's own words are English, so a move to our
    /// servers says only what is written here.
    static func failed(_ move: StorageMoveScreen.Move) -> String {
        switch move.errorId {
        case "STORAGE_NO_ROOM": return sidecarText("storage_move_no_room")
        case "STORAGE_REFUSED" where move.reasonId == "upgrade": return sidecarText("storage_move_blocked_refused")
        default:
            return move.errorText.isEmpty || move.reasonId == "upgrade"
                ? sidecarText("storage_move_stopped") : move.errorText
        }
    }

    /// The settings and the devices are with us, and the rest waits for the
    /// payment.
    static func unpaid(_ move: StorageMoveScreen.Move) -> String {
        move.isElsewhere || !move.doneByName.isEmpty
            ? sidecarText("storage_move_unpaid_there", doneBy(move)) : sidecarText("storage_move_unpaid")
    }

    // MARK: the offer, before a Team is paid for

    /// Where the storage is now, and why it moves.
    static func whereItIs(_ move: StorageMoveScreen.Move) -> String {
        move.blockedId == SdkSidecarStorageMoveBlockedDevice
            ? sidecarText("storage_move_offer_there", device(move.blockedName))
            : sidecarText("storage_move_offer_here", sidecarSize(move.byteCount))
    }

    /// What the yes means, a line each. What isn't known isn't said.
    static func offer(_ move: StorageMoveScreen.Move) -> [String] {
        [
            sidecarText("storage_move_offer_settings"),
            StorageTimeLeft(millis: move.remainingMillis).map { sidecarText("storage_move_offer_files_time", $0.words) }
                ?? sidecarText("storage_move_offer_files"),
            move.keepsOpen ? sidecarText("storage_move_offer_keep_open") : sidecarText("storage_move_offer_keep_on"),
            move.monthNanoUsd <= 0 ? nil : sidecarText(
                "storage_move_offer_cost", KitMoney.text(nanoUsd: move.monthNanoUsd, form: .balance),
                sidecarSize(move.byteCount)
            ),
            sidecarText("storage_move_offer_no_way_back"),
        ].compactMap { $0 }
    }

    /// Why nothing can be moved now, nil for no reason.
    static func blocked(_ move: StorageMoveScreen.Move) -> String? {
        switch move.blockedId {
        case "": return nil
        case SdkSidecarStorageMoveBlockedDevice:
            return sidecarText("storage_move_blocked_device", device(move.blockedName))
        case SdkSidecarStorageMoveBlockedOwner: return sidecarText("storage_move_blocked_owner")
        case SdkSidecarStorageMoveBlockedUpdate:
            return sidecarText("storage_move_blocked_update", device(move.blockedName))
        case SdkSidecarStorageMoveBlockedBusy: return sidecarText("storage_move_blocked_busy")
        case SdkSidecarStorageMoveBlockedConnection: return sidecarText("storage_move_wait_connection")
        case SdkSidecarStorageMoveBlockedServer: return sidecarText("storage_move_wait_server")
        default: return sidecarText("storage_move_blocked_refused")
        }
    }

    // MARK: going on without the device that did the moving

    /// What the question says before its answer, of the device and of when it
    /// was heard last.
    struct Lost: Equatable {
        let title: String
        let body: String
        let gone: String
        /// nil where nothing else could be missing
        let changes: String?
    }

    static func lost(_ move: StorageMoveScreen.Move) -> Lost {
        let name = doneBy(move)
        let when = move.heardAt?.formatted(date: .long, time: .shortened) ?? ""
        return Lost(
            title: sidecarText("storage_move_lost_title", name),
            body: sidecarText("storage_move_lost_body", name, when),
            gone: sidecarText("storage_move_lost_gone", name),
            changes: move.hasLostChanges ? sidecarText("storage_move_lost_changes", when) : nil
        )
    }

    // MARK: notes

    /// What the person is to know at this step, each in its own words.
    static func notes(_ move: StorageMoveScreen.Move) -> [String] {
        let noRoom = sidecarText("storage_move_no_room")
        let isSaid = move.stepId == SdkSidecarStorageMoveStepFailed && failed(move) == noRoom
        return [
            step(move),
            move.hasNoRoom && !isSaid ? noRoom : nil,
            whose(move),
            move.isElsewhere ? move.heardAt.map { sidecarText("storage_move_heard", sidecarWhen($0)) } : nil,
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
        // one without a name is still a device, once it was heard from; before
        // a move begins there is none
        if !move.doneByName.isEmpty || move.isElsewhere && (move.isAway || move.heardAt != nil) {
            // the steps that it runs in no more say themselves whose they are
            guard ![SdkSidecarStorageMoveStepUnpaid, SdkSidecarStorageMoveStepDone].contains(move.stepId) else { return nil }
            let name = doneBy(move)
            if move.isAway {
                return move.isDoneByPhone
                    ? sidecarText("storage_move_open_there", name) : sidecarText("storage_moving_waits", name)
            }
            return move.isDoneByPhone
                ? sidecarText("storage_move_done_by_phone", name) : sidecarText("storage_move_done_by", name)
        }
        if move.isElsewhere {
            return sidecarText("storage_move_not_here")
        }
        return move.keepsOpen && [SdkSidecarStorageMoveStepAccount, SdkSidecarStorageMoveStepMoving].contains(move.stepId)
            ? sidecarText("storage_export_open_app") : nil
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
