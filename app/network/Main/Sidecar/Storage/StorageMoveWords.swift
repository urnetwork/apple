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
        switch move.phaseId {
        case SdkSidecarStorageMovePhaseWait: return sidecarText("storage_move_wait_first")
        case SdkSidecarStorageMovePhaseSwitch: return sidecarText("storage_move_switch")
        case SdkSidecarStorageMovePhaseTogether: return sidecarText("storage_move_together")
        default: break
        }
        guard !move.nowRepoName.isEmpty else { return nil }
        let name = sidecarName(move.nowRepoName)
        guard move.isNowFreeing else { return sidecarText("storage_move_now", name) }
        return isHere(move.from)
            ? sidecarText("storage_move_freeing_here", name)
            : sidecarText("storage_move_freeing", name, place(move.from))
    }

    /// What is lacking for the move to go on, nil for nothing. The device that
    /// does the moving being away is said apart, and a removed device is a
    /// question of its own.
    static func waits(_ move: StorageMoveScreen.Move) -> String? {
        switch move.waitsForId {
        case SdkSidecarStorageMoveWaitsForConnection: return sidecarText("storage_move_wait_connection")
        case SdkSidecarStorageMoveWaitsForUnmetered:
            return sidecarText("storage_move_wait_unmetered", sidecarSize(max(0, move.byteCount - move.movedByteCount)))
        case SdkSidecarStorageMoveWaitsForRoom:
            return move.isElsewhere
                ? sidecarText("storage_move_wait_room_there", doneBy(move)) : sidecarText("storage_move_wait_room")
        case SdkSidecarStorageMoveWaitsForServer: return sidecarText("storage_move_wait_server")
        case SdkSidecarStorageMoveWaitsForCredit:
            return sidecarText("storage_move_wait_credit", missing(nanoUsd: move.needNanoUsd))
        case SdkSidecarStorageMoveWaitsForPayment: return sidecarText("storage_move_wait_payment")
        case SdkSidecarStorageMoveWaitsForApproval: return sidecarText("storage_move_wait_approval")
        case SdkSidecarStorageMoveWaitsForSession:
            let name = sidecarName(move.waitsForName)
            return 1 < move.waitsForCount
                ? sidecarText("storage_move_wait_session_more", name, Int(move.waitsForCount - 1))
                : sidecarText("storage_move_wait_session", name)
        default: return nil
        }
    }

    /// Up to the next cent: with less than this it would go on waiting.
    static func missing(nanoUsd: Int64) -> String {
        let cent: Int64 = 10_000_000
        return KitMoney.text(nanoUsd: (nanoUsd + cent - 1) / cent * cent, form: .balance)
    }

    /// Why it stopped. The core's own words are English, so a move to our
    /// servers says only what is written here.
    static func failed(_ move: StorageMoveScreen.Move) -> String {
        guard move.isToPlan else {
            return move.errorId == "STORAGE_NO_ROOM"
                ? sidecarText("storage_move_no_room")
                : move.errorText.isEmpty ? sidecarText("storage_move_stopped") : move.errorText
        }
        if move.isElsewhere {
            return sidecarText("storage_move_stopped_there", doneBy(move))
        }
        switch move.errorId {
        case "STORAGE_NO_ROOM": return sidecarText("storage_move_no_room")
        case "STORAGE_REFUSED": return sidecarText("storage_move_blocked_refused")
        default: return sidecarText("storage_move_stopped")
        }
    }

    /// The message to Support that the person reads and sends.
    static func toSupport(_ move: StorageMoveScreen.Move) -> String {
        sidecarText(
            "storage_move_support_text",
            move.doneByName.isEmpty ? String(localized: "This device") : move.doneByName, move.supportId
        )
    }

    /// The settings and the devices are with us, and the rest waits for the
    /// payment.
    static func unpaid(_ move: StorageMoveScreen.Move) -> String {
        move.isElsewhere || !move.doneByName.isEmpty
            ? sidecarText("storage_move_unpaid_there", doneBy(move)) : sidecarText("storage_move_unpaid")
    }

    // MARK: the offer

    /// What the page is about: a Team needs the storage with us, and Pro has
    /// room for it there.
    static func offerTitle(_ move: StorageMoveScreen.Move) -> String {
        isForPro(move) ? sidecarText("storage_move_offer_title_pro") : sidecarText("storage_move_offer_title")
    }

    static func offerAction(_ move: StorageMoveScreen.Move) -> String {
        isForPro(move) ? sidecarText("storage_move_title") : sidecarText("storage_move_offer_action")
    }

    private static func isForPro(_ move: StorageMoveScreen.Move) -> Bool {
        move.planId == SdkSidecarStorageMovePlanPro
    }

    struct OfferLine: Hashable {
        let text: String
        var note: String?
    }

    /// What the yes means, a line each. What isn't known isn't said, but every
    /// device that it lets in is.
    static func offer(_ move: StorageMoveScreen.Move) -> [OfferLine] {
        let isPro = isForPro(move)
        let size = sidecarSize(move.byteCount)
        let included = 0 < move.includedByteCount ? sidecarSize(move.includedByteCount) : nil
        let time = StorageTimeLeft(millis: move.remainingMillis)?.words
        let files: String
        if isPro {
            files = time.map { sidecarText("storage_move_offer_files_time_pro", $0) }
                ?? sidecarText("storage_move_offer_files_pro")
        } else {
            files = time.map { sidecarText("storage_move_offer_files_time", $0) } ?? sidecarText("storage_move_offer_files")
        }
        let first: [String?] = [
            isPro
                ? included.map { sidecarText("storage_move_offer_here_pro", $0, size) }
                : sidecarText("storage_move_offer_here", size),
            sidecarText("storage_move_offer_settings"),
            files,
            keepOn(move),
            isPro ? nil : included.map { sidecarText("storage_move_offer_included", $0) },
            move.monthNanoUsd <= 0 ? nil : sidecarText(
                "storage_move_offer_cost", KitMoney.text(nanoUsd: move.monthNanoUsd, form: .balance)
            ),
            sidecarText("storage_move_offer_plan_end"),
        ]
        let follows = move.devices
            .filter { !$0.isThisDevice && $0.stateId == SdkSidecarStorageMoveDeviceWaiting }
            .map { OfferLine(text: sidecarText("storage_move_offer_follows", device($0.name))) }
        let letIn = move.devices.filter(\.isLetIn).map { device in
            OfferLine(
                text: sidecarText("storage_move_offer_let_in", self.device(device.name)),
                note: device.pairedAt.map { sidecarText("storage_move_offer_paired", day($0)) }
            )
        }
        let last = [
            move.needsSecond ? sidecarText("storage_move_offer_second") : nil,
            sidecarText("storage_move_offer_no_way_back"),
        ]
        return first.compactMap { $0 }.map { OfferLine(text: $0) } + follows + letIn
            + last.compactMap { $0 }.map { OfferLine(text: $0) }
    }

    /// That nothing goes out before the press, by the button's own name.
    static func offerEnd(_ move: StorageMoveScreen.Move) -> String {
        isForPro(move)
            ? sidecarText("storage_move_offer_nothing_yet", offerAction(move))
            : sidecarText("storage_move_offer_no_charge", offerAction(move))
    }

    /// Where the storage is, over a block that sends the person there.
    static func offerThere(_ move: StorageMoveScreen.Move) -> String? {
        guard move.blockedId == SdkSidecarStorageMoveBlockedDevice else { return nil }
        let name = device(move.blockedName)
        guard isForPro(move) else { return sidecarText("storage_move_offer_there", name) }
        return move.includedByteCount <= 0
            ? nil : sidecarText("storage_move_offer_there_pro", sidecarSize(move.includedByteCount), name)
    }

    /// Why nothing can be moved now, nil for no reason.
    static func blocked(_ move: StorageMoveScreen.Move) -> String? {
        let name = device(move.blockedName)
        switch move.blockedId {
        case "": return nil
        case SdkSidecarStorageMoveBlockedDevice:
            return isForPro(move)
                ? sidecarText("storage_move_blocked_device_pro", name, sidecarText("storage_move_to_urnetwork"))
                : sidecarText("storage_move_blocked_device", name)
        case SdkSidecarStorageMoveBlockedOwner: return sidecarText("storage_move_blocked_owner")
        case SdkSidecarStorageMoveBlockedUpdate: return sidecarText("storage_move_blocked_update", name)
        case SdkSidecarStorageMoveBlockedLetIn: return sidecarText("storage_move_blocked_let_in", name)
        case SdkSidecarStorageMoveBlockedRepoAdmin: return sidecarText("storage_move_blocked_repo_admin", name)
        case SdkSidecarStorageMoveBlockedRoom:
            return move.needByteCount <= 0
                ? sidecarText("storage_move_wait_room")
                : sidecarText("storage_move_blocked_room", sidecarSize(move.needByteCount))
        case SdkSidecarStorageMoveBlockedBusy: return sidecarText("storage_move_blocked_busy")
        case SdkSidecarStorageMoveBlockedConnection: return sidecarText("storage_move_wait_connection")
        case SdkSidecarStorageMoveBlockedServer: return sidecarText("storage_move_wait_server")
        default: return sidecarText("storage_move_blocked_refused")
        }
    }

    // MARK: the second device's own yes

    struct Ask: Hashable {
        let title: String
        /// nil while its size isn't known
        let joins: String?
        /// what the person loses with the yes, or does again after it
        let costs: [String]
        let stays: String
    }

    static func ask(_ move: StorageMoveScreen.Move) -> Ask {
        Ask(
            title: sidecarText("storage_move_ask_title"),
            joins: move.byteCount <= 0 ? nil : sidecarText("storage_move_ask_body", sidecarSize(move.byteCount)),
            costs: [
                trashed(move), reconnected(move), deposits(move),
                move.readerNames.isEmpty ? nil : sidecarText("storage_move_readers", list(move.readerNames)),
            ].compactMap { $0 },
            stays: keepOn(move)
        )
    }

    /// The app that does the moving stays open for it, and a computer that has it
    /// done beside the app stays on.
    private static func keepOn(_ move: StorageMoveScreen.Move) -> String {
        move.keepsOpen ? sidecarText("storage_move_offer_keep_open") : sidecarText("storage_move_offer_keep_on")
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

    /// What can't be restored once this device has changed over, while it still
    /// can be.
    static func trash(_ move: StorageMoveScreen.Move) -> String? {
        let phases = [SdkSidecarStorageMovePhaseWait, SdkSidecarStorageMovePhaseFiles]
        guard move.stepId == SdkSidecarStorageMoveStepMoving, phases.contains(move.phaseId) else { return nil }
        return trashed(move)
    }

    private static func trashed(_ move: StorageMoveScreen.Move) -> String? {
        move.trashNames.isEmpty ? nil : sidecarText("storage_move_trash", list(move.trashNames))
    }

    private static func reconnected(_ move: StorageMoveScreen.Move) -> String? {
        move.reconnectNames.isEmpty ? nil : sidecarText("storage_move_reconnect", list(move.reconnectNames))
    }

    private static func deposits(_ move: StorageMoveScreen.Move) -> String? {
        move.depositingNames.isEmpty ? nil : sidecarText("storage_move_depositing", list(move.depositingNames))
    }

    private static func reconnect(_ move: StorageMoveScreen.Move) -> [String?] {
        let steps = [SdkSidecarStorageMoveStepMoving, SdkSidecarStorageMoveStepDone]
        return steps.contains(move.stepId) ? [reconnected(move), deposits(move)] : []
    }

    private static func list(_ names: [String]) -> String {
        names.map(sidecarName).formatted(.list(type: .and, width: .narrow))
    }

    private static func day(_ at: Date) -> String { at.formatted(date: .abbreviated, time: .omitted) }

    // MARK: going on without the device that did the moving

    /// What the question says before its answer, of the device and of when it
    /// was heard last.
    struct Lost: Hashable {
        let title: String
        let body: String
        /// nil for the second question, which the list of what can't be kept
        /// stands before
        let gone: String?
        /// nil where nothing else could be missing
        let changes: String?
        /// what can't be kept, named in the second question
        var left: [StorageMoveScreen.Move.Left] = []
    }

    static func lost(_ move: StorageMoveScreen.Move) -> Lost {
        let name = doneBy(move)
        guard move.left.isEmpty else {
            return Lost(
                title: sidecarText("storage_move_left_ask"), body: sidecarText("storage_move_left_body", name),
                gone: nil, changes: nil, left: move.left
            )
        }
        let when = move.heardAt?.formatted(date: .long, time: .shortened) ?? ""
        return Lost(
            title: sidecarText("storage_move_lost_title", name),
            body: sidecarText("storage_move_lost_body", name, when),
            gone: sidecarText("storage_move_lost_gone", name),
            changes: move.hasLostChanges ? sidecarText("storage_move_lost_changes", when) : nil
        )
    }

    /// What the device's own lock asks: with folders to give up, how many.
    static func lostPrompt(_ move: StorageMoveScreen.Move) -> String {
        move.left.isEmpty ? lost(move).title : sidecarText("storage_move_left_prompt", Int64(move.left.count))
    }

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

    /// What the person is to know at this step, each in its own words.
    static func notes(_ move: StorageMoveScreen.Move) -> [String] {
        let isFailed = move.stepId == SdkSidecarStorageMoveStepFailed
        let noRoom = sidecarText("storage_move_no_room")
        let notes = [
            move.closedName.isEmpty ? nil : sidecarText("storage_move_closed", sidecarName(move.closedName)),
            step(move),
            move.hasNoRoom && !(isFailed && failed(move) == noRoom) ? noRoom : nil,
            isFailed && move.isToPlan ? stillWorks(move) : nil,
            whose(move),
            move.isElsewhere ? move.heardAt.map { sidecarText("storage_move_heard", sidecarWhen($0)) } : nil,
            move.graceEndsAt.map { sidecarText("storage_ends_on", StorageWords.day($0)) },
            move.readmitCount == 0 ? nil : sidecarText("storage_move_readmit"),
            move.stepId == SdkSidecarStorageMoveStepDone && 0 < move.keptByteCount
                ? sidecarText("storage_move_kept", sidecarSize(move.keptByteCount)) : nil,
        ]
        return (notes + reconnect(move)).compactMap { $0 }
    }

    /// The repos that can only be read while they move, said before the yes;
    /// nil for none.
    static func wholeArrivals(_ repos: [StorageMoveScreen.Repo], in move: StorageMoveScreen.Move) -> String? {
        let names = repos.filter(\.isWholeArrival).map {
            $0.name.isEmpty ? kind($0.kindId) ?? sidecarText("storage_kind_files") : $0.name
        }
        return move.canStart && !names.isEmpty ? sidecarText("storage_move_whole_arrival", list(names)) : nil
    }

    private static func stillWorks(_ move: StorageMoveScreen.Move) -> String {
        move.isElsewhere
            ? sidecarText("storage_move_still_works_there", doneBy(move)) : sidecarText("storage_move_still_works")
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
            let isSaid = [SdkSidecarStorageMoveStepUnpaid, SdkSidecarStorageMoveStepDone].contains(move.stepId)
                || move.stepId == SdkSidecarStorageMoveStepFailed && move.isToPlan
            guard !isSaid else { return nil }
            let name = doneBy(move)
            if move.isToPlan, move.isElsewhere, move.stepId == SdkSidecarStorageMoveStepPaused {
                return sidecarText("storage_move_open_there", name)
            }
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
