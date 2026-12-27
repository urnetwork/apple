//
//  StorageMoveWords.swift
//  URnetwork
//
//  What the lists of a move's page say: its ends, its places, the devices that
//  take part, a clash and a repo. The page's own sentences are the sdk's
//  (StorageLines).
//

import Foundation
import URnetworkSdk

enum StorageMoveWords {

    static func place(_ place: StorageMoveScreen.Place) -> String {
        if place.isThisDevice {
            return String(localized: "This device")
        }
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
        place.isThisDevice || place.name.isEmpty && place.storeId == SdkSidecarStorageStoreIsland
    }

    /// What is said of a device that the storage can go to: why it can't now, or
    /// when it was heard from last.
    static func about(_ place: StorageMoveScreen.Place) -> String? {
        switch place.blockedId {
        case SdkSidecarStorageMoveBlockedAway: return sidecarText("storage_device_blocked_away", device(place.name))
        case SdkSidecarStorageMoveBlockedUpdate: return sidecarText("storage_move_blocked_update", device(place.name))
        case SdkSidecarStorageMoveBlockedLetIn: return sidecarText("storage_move_blocked_let_in", device(place.name))
        default: return place.heardAt.map { sidecarText("storage_move_heard", sidecarWhen($0)) }
        }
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
    static func done(_ size: String, to: StorageMoveScreen.Place?) -> String {
        guard let to else { return sidecarText("storage_move_done", size, sidecarText("storage_hosted")) }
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

    /// Nil while it isn't known.
    private static func timeLeft(millis: Int64) -> String? {
        StorageTimeLeft(millis: millis).map { sidecarText("program_status_time_left", $0.words) }
    }

    /// The device that does the moving, inside a sentence.
    private static func doneBy(_ move: StorageMoveScreen.Move) -> String { device(move.doneByName) }

    /// A device by its name; one without is still a device.
    static func device(_ name: String) -> String {
        sidecarName(name.isEmpty ? sidecarText("remote_harnesses_unnamed") : name)
    }

    /// The message to Support that the person reads and sends.
    static func toSupport(_ move: StorageMoveScreen.Move) -> String {
        sidecarText(
            "storage_move_support_text",
            move.doneByName.isEmpty ? String(localized: "This device") : move.doneByName, move.supportId
        )
    }

    /// What the page says without being asked once it changes: what the move waits
    /// for, or that it is done.
    static func news(_ move: StorageMoveScreen.Move) -> String? {
        let tones = [SdkSidecarStorageLineToneWaiting, SdkSidecarStorageLineToneGood]
        return move.lines.first { tones.contains($0.toneId) }.flatMap { StorageLineWords.text($0, to: move.to) }
    }

    /// What the device's own lock asks: the question that the person answered, or
    /// else the page's title.
    static func prompt(_ button: StorageButton, of move: StorageMoveScreen.Move) -> String {
        let title = button.question.first ?? move.lines.first { $0.toneId == SdkSidecarStorageLineToneTitle }
        return title.flatMap { StorageLineWords.text($0, to: move.to) } ?? sidecarText("storage_move_title")
    }

    // MARK: the devices

    static func deviceName(_ device: StorageMoveScreen.Move.Device) -> String {
        device.isThisDevice ? String(localized: "This device") : self.device(device.name)
    }

    /// How far a device's part is, nil for one that has none.
    static func deviceState(_ device: StorageMoveScreen.Move.Device) -> String? {
        switch device.stateId {
        case SdkSidecarStorageMoveDeviceMoving:
            return sidecarText(
                "storage_move_device_progress", sidecarSize(device.movedByteCount), sidecarSize(device.byteCount)
            )
        case SdkSidecarStorageMoveDeviceWaiting:
            return device.waitsForId == SdkSidecarStorageMoveWaitsForDevice
                ? sidecarText("storage_move_device_waits") : sidecarText("storage_move_device_waits_payment")
        case SdkSidecarStorageMoveDevicePaused: return sidecarText("burner_paused")
        case SdkSidecarStorageMoveDeviceFailed: return sidecarText("storage_move_stopped")
        case SdkSidecarStorageMoveDeviceMoved: return sidecarText("storage_repo_moved")
        default: return nil
        }
    }

    static func list(_ names: [String]) -> String {
        names.map(sidecarName).formatted(.list(type: .and, width: .narrow))
    }

    // MARK: going on without the device that did the moving

    /// Over the folders that can't be kept.
    static func leftTitle(_ move: StorageMoveScreen.Move) -> String {
        sidecarText("storage_move_left_title", doneBy(move))
    }

    static func name(_ left: StorageMoveScreen.Move.Left) -> String {
        left.name.isEmpty ? sidecarAddress(left.id) : sidecarName(left.name)
    }

    /// Why it can't.
    static func reason(_ left: StorageMoveScreen.Move.Left, in move: StorageMoveScreen.Move) -> String {
        left.isKeyless ? sidecarText("storage_move_left_keyless", doneBy(move)) : sidecarText("storage_move_left_broken")
    }

    /// Why going on without the device did nothing yet, which no notice says;
    /// nil for no reason.
    static func lostStop(_ move: StorageMoveScreen.Move) -> String? {
        move.turnOn.isEmpty
            ? move.left.isEmpty ? nil : leftTitle(move)
            : sidecarText("storage_move_turn_on_first")
    }

    static func name(_ turnOn: StorageMoveScreen.Move.TurnOn) -> String { device(turnOn.name) }

    /// When our servers last heard from it, where that is known, and that a
    /// phone has to have the app open.
    static func facts(_ turnOn: StorageMoveScreen.Move.TurnOn) -> String? {
        KitRules.facts([
            turnOn.heardAt.map { sidecarText("storage_move_heard", sidecarWhen($0)) },
            turnOn.isPhone ? sidecarText("storage_move_turn_on_phone") : nil,
        ])
    }

    // MARK: notes

    /// The repos that can only be read while they move, said before the yes;
    /// nil for none.
    static func wholeArrivals(_ repos: [StorageMoveScreen.Repo], in move: StorageMoveScreen.Move) -> String? {
        let names = repos.filter(\.isWholeArrival).map {
            $0.name.isEmpty ? kind($0.kindId) ?? sidecarText("storage_kind_files") : $0.name
        }
        return move.canStart && !names.isEmpty ? sidecarText("storage_move_whole_arrival", list(names)) : nil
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
