//
//  StorageLines.swift
//  URnetwork
//
//  What a page of the storage says and offers, as the sdk chose and ordered it:
//  sentences and buttons, each by the key of its words. Here a key gets its
//  text, and its places their values.
//

import Foundation
import URnetworkSdk

/// One sentence (SdkSidecarStorageLine), with what may stand in its places.
struct StorageLine: Hashable {
    let wordId: String
    /// an SdkSidecarStorageLineTone*
    var toneId = ""
    var byteCount: Int64 = 0
    var totalByteCount: Int64 = 0
    var count: Int64 = 0
    /// what a person wrote, "" for a device without a name
    var name = ""
    var names: [String] = []
    var millis: Int64 = 0
    var at: Date?
    var nanoUsd: Int64 = 0
    var buttonWordId = ""
}

/// One button (SdkSidecarStorageButton).
struct StorageButton: Hashable, Identifiable {
    var id: String { actionId }

    /// an SdkSidecarStorageAction*
    let actionId: String
    let wordId: String
    /// the one that the page is for
    var isPrimary = false
    var isEnabled = true
    var isDanger = false
    /// asked once more before it acts: the title, and what it means. Empty for
    /// a button that acts at once
    var question: [StorageLine] = []
    /// the question's no, "" for Cancel
    var stayWordId = ""
    /// the device's own lock comes first
    var asksPresence = false

    /// What it does, nil for one that this build doesn't know, which is no
    /// button here.
    var act: StorageAct? { StorageAct(actionId) }
}

/// What a button does: the sdk does it, or a page opens.
enum StorageAct: Equatable {
    case press
    case plan
    case payment
    case credit
    case home
    case takeout
    case export
    case support
    case leave
    /// the computer that the storage goes to restarted, and opens with the
    /// person's unlock
    case unlockEnclave
    /// the person's devices, where another one is added
    case devices
    /// the devices that keep everything
    case copies

    init?(_ actionId: String) {
        switch actionId {
        case SdkSidecarStorageActionStart, SdkSidecarStorageActionPause, SdkSidecarStorageActionResume,
             SdkSidecarStorageActionCancel, SdkSidecarStorageActionRefresh, SdkSidecarStorageActionMobileData,
             SdkSidecarStorageActionPauseSession, SdkSidecarStorageActionRemoveDevice,
             SdkSidecarStorageActionKeepDevice, SdkSidecarStorageActionGoOnWithout:
            self = .press
        case SdkSidecarStorageActionOpenPlan: self = .plan
        case SdkSidecarStorageActionOpenPayment: self = .payment
        case SdkSidecarStorageActionOpenCredit: self = .credit
        case SdkSidecarStorageActionOpenHome: self = .home
        case SdkSidecarStorageActionOpenTakeout: self = .takeout
        case SdkSidecarStorageActionOpenExport: self = .export
        case SdkSidecarStorageActionOpenSupport: self = .support
        case SdkSidecarStorageActionLeave: self = .leave
        case SdkSidecarStorageActionUnlockEnclave: self = .unlockEnclave
        case SdkSidecarStorageActionOpenDevices: self = .devices
        case SdkSidecarStorageActionOpenCopies: self = .copies
        default: return nil
        }
    }
}

/// The card of a plan that ended, whose files are with us (SdkSidecarStoragePlanEnd).
struct StoragePlanEnd: Equatable {
    let lines: [StorageLine]
    let buttons: [StorageButton]
}

extension StorageLine {
    init(_ line: SdkSidecarStorageLine) {
        self.init(
            wordId: line.wordId, toneId: line.toneId, byteCount: line.byteCount, totalByteCount: line.totalByteCount,
            count: line.count, name: line.name, names: line.names.map(sidecarStrings) ?? [], millis: line.millis,
            at: sidecarDate(millis: line.atMillis), nanoUsd: line.nanoUsd, buttonWordId: line.buttonWordId
        )
    }

    static func all(_ lines: SdkSidecarStorageLineList?) -> [StorageLine] {
        sidecarValues(lines?.len(), { lines?.get($0) }) { StorageLine($0) }
    }
}

extension StorageButton {
    init(_ button: SdkSidecarStorageButton) {
        self.init(
            actionId: button.actionId, wordId: button.wordId, isPrimary: button.primary, isEnabled: button.enabled,
            isDanger: button.danger, question: StorageLine.all(button.confirmLines), stayWordId: button.stayWordId,
            asksPresence: button.asksPresence
        )
    }

    static func all(_ buttons: SdkSidecarStorageButtonList?) -> [StorageButton] {
        sidecarValues(buttons?.len(), { buttons?.get($0) }) { StorageButton($0) }
    }
}

extension StoragePlanEnd {
    init(_ planEnd: SdkSidecarStoragePlanEnd) {
        self.init(lines: StorageLine.all(planEnd.lines), buttons: StorageButton.all(planEnd.buttons))
    }
}

enum StorageLineWords {
    /// What a line says, nil for one that this build has no words for. `from` and
    /// `to` are where the move that it is of comes from and goes.
    static func text(
        _ line: StorageLine, from: StorageMoveScreen.Place? = nil, to: StorageMoveScreen.Place? = nil
    ) -> String? {
        if plain.contains(line.wordId) {
            return sidecarText(line.wordId)
        }
        if ofDevice.contains(line.wordId) {
            return sidecarText(line.wordId, StorageMoveWords.device(line.name))
        }
        if ofNames.contains(line.wordId) {
            return sidecarText(line.wordId, StorageMoveWords.list(line.names))
        }
        if ofSize.contains(line.wordId) {
            return sidecarText(line.wordId, sidecarSize(line.byteCount))
        }
        if ofTime.contains(line.wordId) {
            return sidecarText(line.wordId, StorageTimeLeft(millis: line.millis)?.words ?? "")
        }
        return ofMore(line, from: from, to: to)
    }

    private static func ofMore(
        _ line: StorageLine, from: StorageMoveScreen.Place?, to: StorageMoveScreen.Place?
    ) -> String? {
        let size = sidecarSize(line.byteCount)
        let total = sidecarSize(line.totalByteCount)
        let device = StorageMoveWords.device(line.name)
        let money = KitMoney.text(nanoUsd: line.nanoUsd, form: .balance)
        let at = line.at ?? Date(timeIntervalSince1970: 0)
        switch line.wordId {
        case "storage_device_offer_enclave_ends":
            return sidecarText("storage_device_offer_enclave_ends", device, StorageWords.day(at))
        case "storage_device_offer_enclave_ends_title":
            return sidecarText("storage_device_offer_enclave_ends_title", StorageWords.day(at))
        case "storage_device_offer_size": return sidecarText("storage_device_offer_size", device, size)
        case "storage_end_days": return sidecarText("storage_end_days", line.count)
        case "storage_end_kept": return sidecarText("storage_end_kept", StorageWords.day(at))
        case "storage_move_blocked_device_pro":
            return sidecarText("storage_move_blocked_device_pro", device, button(line.buttonWordId) ?? "")
        case "storage_move_closed": return sidecarText("storage_move_closed", sidecarName(line.name))
        case "storage_move_freeing":
            // a copy whose place isn't known goes all the same
            guard let from else { return sidecarText("storage_move_clearing") }
            return sidecarText("storage_move_freeing", sidecarName(line.name), StorageMoveWords.place(from))
        case "storage_move_freeing_here": return sidecarText("storage_move_freeing_here", sidecarName(line.name))
        case "storage_move_now": return sidecarText("storage_move_now", sidecarName(line.name))
        case "storage_move_device_progress": return sidecarText("storage_move_device_progress", size, total)
        case "storage_move_done": return StorageMoveWords.done(size, to: to)
        case "storage_move_heard": return sidecarText("storage_move_heard", sidecarWhen(at))
        case "storage_move_lost_body": return sidecarText("storage_move_lost_body", device, moment(at))
        case "storage_move_lost_changes": return sidecarText("storage_move_lost_changes", moment(at))
        case "storage_move_offer_cost": return sidecarText("storage_move_offer_cost", money)
        case "storage_move_offer_here_pro": return sidecarText("storage_move_offer_here_pro", total, size)
        case "storage_move_offer_there_pro": return sidecarText("storage_move_offer_there_pro", total, device)
        case "storage_move_offer_included": return sidecarText("storage_move_offer_included", total)
        case "storage_move_offer_no_charge":
            return sidecarText("storage_move_offer_no_charge", button(line.buttonWordId) ?? "")
        case "storage_move_offer_nothing_yet":
            return sidecarText("storage_move_offer_nothing_yet", button(line.buttonWordId) ?? "")
        case "storage_move_offer_paired": return sidecarText("storage_move_offer_paired", StorageWords.day(at))
        case "storage_move_wait_credit": return sidecarText("storage_move_wait_credit", money)
        case "storage_ready": return sidecarText("storage_ready", size, device)
        case "storage_stays_devices_device":
            return sidecarText("storage_stays_devices_device", device, StorageMoveWords.list(line.names))
        case "storage_stays_lost_device":
            return sidecarText("storage_stays_lost_device", device, StorageMoveWords.list(line.names))
        case "storage_stays_people_device":
            return sidecarText("storage_stays_people_device", device, StorageMoveWords.list(line.names))
        case "storage_stays_until": return sidecarText("storage_stays_until", StorageWords.day(at))
        case "storage_move_wait_session": return sidecarText("storage_move_wait_session", sidecarName(line.name))
        case "storage_move_wait_session_more":
            return sidecarText("storage_move_wait_session_more", sidecarName(line.name), line.count)
        default: return nil
        }
    }

    /// What a button says, nil for one that this build has no words for.
    static func button(_ wordId: String) -> String? {
        switch wordId {
        case "done": return String(localized: "Done")
        case "not_now": return String(localized: "Not now")
        case "retry": return String(localized: "Retry")
        case "try_again": return String(localized: "Try again")
        case "account_compute_balance": return sidecarText("account_compute_balance")
        case "enclave_reopen_unlock": return sidecarText("enclave_reopen_unlock")
        case "storage_copy_title": return sidecarText("storage_copy_title")
        case "storage_device_offer_enclave_add_device":
            return sidecarText("storage_device_offer_enclave_add_device")
        case "storage_end_renew": return sidecarText("storage_end_renew")
        case "storage_home_row": return sidecarText("storage_home_row")
        case "storage_home_second_export": return sidecarText("storage_home_second_export")
        case "storage_move_ask_action": return sidecarText("storage_move_ask_action")
        case "storage_move_cancel": return sidecarText("storage_move_cancel")
        case "storage_move_lost_go_on": return sidecarText("storage_move_lost_go_on")
        case "storage_move_lost_wait": return sidecarText("storage_move_lost_wait")
        case "storage_move_offer_action": return sidecarText("storage_move_offer_action")
        case "storage_move_pause": return sidecarText("storage_move_pause")
        case "storage_move_pause_session": return sidecarText("storage_move_pause_session")
        case "storage_move_removed_keep": return sidecarText("storage_move_removed_keep")
        case "storage_move_removed_remove": return sidecarText("storage_move_removed_remove")
        case "storage_move_support": return sidecarText("storage_move_support")
        case "storage_move_title": return sidecarText("storage_move_title")
        case "storage_move_to_urnetwork": return sidecarText("storage_move_to_urnetwork")
        case "storage_move_unpaid_action": return sidecarText("storage_move_unpaid_action")
        case "storage_move_use_mobile_data": return sidecarText("storage_move_use_mobile_data")
        case "takeout_title": return sidecarText("takeout_title")
        case "templates_resume": return sidecarText("templates_resume")
        default: return nil
        }
    }

    /// A time inside a sentence, on which a decision hangs: whole, and not
    /// "2 days ago".
    private static func moment(_ at: Date) -> String { at.formatted(date: .long, time: .shortened) }

    /// Nothing to fill in.
    static let plain: Set<String> = [
        "other_device_signs_out", "other_device_signs_out_unless",
        "storage_device_blocked_none", "storage_device_choose", "storage_device_offer_enclave_keep_on",
        "storage_device_offer_enclave_two_devices", "storage_device_offer_servers",
        "storage_device_row", "storage_end_deleted",
        "storage_end_held", "storage_end_moving", "storage_end_read_only", "storage_end_title", "storage_end_today",
        "storage_end_what",
        "storage_export_open_app", "storage_home_blocked_device", "storage_home_blocked_plan", "storage_home_done",
        "storage_home_offer_admin",
        "storage_home_offer_one_copy", "storage_home_offer_proof", "storage_home_offer_reach",
        "storage_home_offer_reach_phone", "storage_home_row", "storage_home_second_copy", "storage_home_second_title",
        "storage_move_account", "storage_move_ask_title", "storage_move_blocked_busy", "storage_move_blocked_owner",
        "storage_move_blocked_refused", "storage_move_cancel_body", "storage_move_cancel_title",
        "storage_move_changing_over", "storage_move_checking", "storage_move_clearing", "storage_move_copying",
        "storage_move_enclave_back",
        "storage_move_kept_until", "storage_move_left_ask", "storage_move_listed_first", "storage_move_no_room",
        "storage_move_offer_files", "storage_move_offer_files_pro", "storage_move_offer_keep_on",
        "storage_move_offer_keep_open", "storage_move_offer_plan_end", "storage_move_offer_second",
        "storage_move_offer_settings", "storage_move_offer_title", "storage_move_offer_title_pro",
        "storage_move_offer_way_back", "storage_move_paused", "storage_move_readmit", "storage_move_still_works",
        "storage_move_stopped", "storage_move_switch", "storage_move_then_servers", "storage_move_title",
        "storage_move_together",
        "storage_move_unpaid", "storage_move_wait_approval", "storage_move_wait_connection", "storage_move_wait_first",
        "storage_move_wait_payment", "storage_move_wait_room", "storage_move_wait_server",
        "storage_part_done_urnetwork", "storage_part_moving_urnetwork", "storage_stays_devices_unnamed",
        "storage_stays_lost_unnamed", "storage_stays_people_unnamed",
    ]

    /// With a device alone.
    static let ofDevice: Set<String> = [
        "storage_device_offer_admin",
        "storage_device_blocked_away", "storage_device_offer_enclave", "storage_device_offer_enclave_locks",
        "storage_device_offer_enclave_restart", "storage_device_offer_one_copy",
        "storage_device_offer_reach", "storage_device_offer_reach_phone", "storage_device_wait",
        "storage_home_done_there", "storage_move_blocked_device", "storage_move_blocked_let_in",
        "storage_move_blocked_update", "storage_move_done_by", "storage_move_enclave_gone",
        "storage_move_enclave_unconfirmed",
        "storage_move_done_by_phone", "storage_move_left_body", "storage_move_lost_gone", "storage_move_lost_title",
        "storage_move_offer_follows", "storage_move_offer_let_in", "storage_move_offer_there",
        "storage_move_open_there", "storage_move_place_lost", "storage_move_removed_body", "storage_move_removed_title",
        "storage_move_still_works_there", "storage_move_stopped_there", "storage_move_unpaid_there",
        "storage_move_wait_enclave", "storage_move_wait_room_there", "storage_part_done", "storage_part_moving",
        "storage_stays_devices_unnamed_device", "storage_stays_keep_on", "storage_stays_lost_unnamed_device",
        "storage_stays_people_unnamed_device",
    ]

    /// With a list of names.
    static let ofNames: Set<String> = [
        "storage_move_depositing", "storage_move_readers", "storage_move_reconnect", "storage_move_trash",
        "storage_move_whole_arrival", "storage_stays_devices", "storage_stays_lost", "storage_stays_people",
    ]

    /// With one size.
    static let ofSize: Set<String> = [
        "storage_home_offer_size", "storage_move_ask_body", "storage_move_blocked_room", "storage_move_kept",
        "storage_move_offer_here", "storage_move_wait_unmetered",
    ]

    /// With how long it takes.
    static let ofTime: Set<String> = [
        "storage_home_offer_time", "storage_move_offer_files_time", "storage_move_offer_files_time_pro",
        "storage_move_time_left",
    ]
}
