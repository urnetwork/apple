//
//  CloudWords.swift
//  URnetwork
//
//  The words of the person's own cloud machines (DESIGN-UI CL1 to CL10).
//

import Foundation
import URnetworkSdk

enum CloudWords {
    /// The way on from a making that failed.
    static func tryAgain(_ screen: CloudSetupScreen) -> String {
        screen.signsInFirst ? sidecarText("cloud_step_account") : String(localized: "Try again")
    }

    static func isAws(_ cloudId: String) -> Bool { cloudId == SdkSidecarCloudAmazon }

    static func name(_ cloudId: String) -> String {
        isAws(cloudId) ? sidecarText("cloud_aws") : sidecarText("cloud_google")
    }

    static func kind(_ kindId: String) -> String {
        switch kindId {
        case SdkSidecarCloudKindAgentsEnclave: return sidecarText("cloud_kind_agents_enclave")
        case SdkSidecarCloudKindIndexerEnclave: return sidecarText("cloud_kind_indexer_enclave")
        default: return sidecarText("cloud_kind_indexer")
        }
    }

    /// What its cloud can see of a kind.
    static func sees(_ kindId: String, cloudId: String) -> String {
        kindId == SdkSidecarCloudKindIndexer
            ? sidecarText("cloud_sees_vm", name(cloudId)) : sidecarText("cloud_sees_enclave")
    }

    /// An enclave's label, its holder, and what that holder could do; nil for
    /// a plain machine.
    static func label(_ kindId: String, cloudId: String, confidentialId: String) -> String? {
        if kindId.isEmpty || kindId == SdkSidecarCloudKindIndexer { return nil }
        if isAws(cloudId) { return sidecarText("cloud_region_holder") }
        switch confidentialId {
        case "tdx": return sidecarText("cloud_label_tdx")
        case "sev-snp": return sidecarText("cloud_label_sev_google")
        default: return nil
        }
    }

    /// Who bills for it: every step that signs in or prices keeps this line.
    static func bills(_ cloudId: String) -> String {
        isAws(cloudId) ? sidecarText("cloud_aws_bills") : sidecarText("cloud_google_bills")
    }

    /// Where the person signs in to it, and who sees that.
    static func signIn(_ cloudId: String) -> String {
        isAws(cloudId) ? sidecarText("cloud_aws_sign_in_console") : sidecarText("cloud_google_sign_in_stays")
    }

    /// What it is to use a cloud: who bills, where the sign-in stays, and
    /// where AWS runs enclaves.
    static func about(_ offer: CloudSetupScreen.Offer) -> String {
        let hasEnclaves = isAws(offer.id) && offer.kindIds.contains { $0 != SdkSidecarCloudKindIndexer }
        return [
            hasEnclaves ? sidecarText("cloud_aws_enclave_regions") : nil, bills(offer.id), signIn(offer.id),
        ].compactMap { $0 }.joined(separator: " ")
    }

    /// "2 vCPU" of the size "cpu-2"; a size of another form as the cloud names
    /// it.
    static func size(_ sizeId: String) -> String {
        guard sizeId.hasPrefix("cpu-"), let count = Int(sizeId.dropFirst(4)) else { return sizeId }
        return sidecarText("cloud_size_cpus", count)
    }

    /// As the cloud sells and bills it: 100 GiB are its "100 GB".
    static func disk(_ gib: Int64) -> String {
        Measurement(value: Double(gib), unit: UnitInformationStorage.gigabytes)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number))
    }

    static func money(micros: Int64) -> String {
        let (nanoUsd, isOver) = micros.multipliedReportingOverflow(by: 1_000)
        return KitMoney.text(nanoUsd: isOver ? .max : nanoUsd, form: .balance)
    }

    static func month(micros: Int64) -> String {
        sidecarText("cloud_cost_month", money(micros: micros))
    }

    /// "$0.12 an hour · 23 ms", nil for a region that nobody compared.
    static func facts(_ region: CloudSetupScreen.Region) -> String? {
        guard region.hourNanoUsd != 0 else { return nil }
        let roundTrip = Duration.milliseconds((region.roundTripMicros + 500) / 1000)
        return KitRules.facts([
            sidecarText("cloud_region_hour", KitMoney.text(nanoUsd: region.hourNanoUsd, form: .price)),
            roundTrip.formatted(.units(allowed: [.milliseconds], width: .abbreviated)),
        ])
    }

    /// Where a machine is, how big, and about what it costs. A page whose
    /// title says the kind leaves it out.
    static func facts(_ machine: CloudMachine, hasKind: Bool = true) -> [KitFact] {
        // an emptied machine has neither a size nor a price
        let isThere = !machine.isEmptied
        return [
            hasKind ? KitFact(label: name(machine.cloudId), value: kind(machine.kindId)) : nil,
            machine.accountName.isEmpty ? nil : KitFact(
                label: isAws(machine.cloudId) ? String(localized: "Account") : sidecarText("cloud_project"),
                value: sidecarAddress(machine.accountName)
            ),
            machine.regionId.isEmpty ? nil : KitFact(
                label: sidecarText("cloud_region"), value: sidecarAddress(machine.regionId)
            ),
            machine.sizeId.isEmpty || !isThere ? nil : KitFact(
                label: sidecarText("storage_move_size"),
                value: KitRules.facts([
                    size(machine.sizeId), machine.diskGib == 0 ? nil : disk(machine.diskGib),
                ]) ?? ""
            ),
            machine.monthlyMicros == 0 || !isThere ? nil : KitFact(
                label: sidecarText("cloud_cost"), value: month(micros: machine.monthlyMicros)
            ),
        ].compactMap { $0 }
    }

    /// Who wrote a machine down that nobody has checked, and what it may cost.
    static func unchecked(_ unchecked: CloudMachine.Unchecked) -> String {
        sidecarText(
            unchecked.isOffItsList ? "cloud_unchecked_removed_line" : "cloud_unchecked_line",
            unchecked.deviceName.isEmpty
                ? sidecarText("settings_confirm_no_device") : sidecarName(unchecked.deviceName)
        )
    }

    /// Under a machine's title in the list: where it is, after what is not
    /// known of it.
    static func about(_ machine: CloudMachine) -> String? {
        let place = KitRules.facts([
            name(machine.cloudId),
            machine.regionId.isEmpty ? nil : sidecarAddress(machine.regionId),
            machine.accountName.isEmpty ? nil : sidecarAddress(machine.accountName),
        ])
        guard let unchecked = machine.unchecked else { return place }
        return [sidecarText("cloud_unchecked_title"), Self.unchecked(unchecked), place]
            .compactMap { $0 }.joined(separator: "\n")
    }

    static func state(_ stateId: String) -> KitEnd {
        switch stateId {
        case SdkSidecarCloudMachineRunning: return .status(.good, sidecarText("bot_run_tool_running"))
        case SdkSidecarCloudMachineCreating: return .status(.working, sidecarText("cloud_state_creating"))
        case SdkSidecarCloudMachineStarting: return .status(.working, sidecarText("cloud_state_starting"))
        case SdkSidecarCloudMachineStopping: return .status(.working, sidecarText("cloud_state_stopping"))
        case SdkSidecarCloudMachineFailed: return .status(.failed, sidecarText("bot_work_step_failed"))
        case SdkSidecarCloudMachineEmptied: return .status(.idle, sidecarText("cloud_state_emptied"))
        case SdkSidecarCloudMachineDeleted: return .status(.idle, sidecarText("cloud_state_deleted"))
        default: return .status(.idle, sidecarText("bot_run_stopped"))
        }
    }

    /// Why an act or a machine failed: the app's words for what it knows, else
    /// the cloud's own.
    static func error(_ errorId: String, text: String, cloudId: String) -> String {
        switch errorId {
        case SdkSidecarCloudErrorNotReleased: return sidecarText("cloud_setup_test_version")
        case SdkSidecarCloudErrorNotOffered: return sidecarText("cloud_error_not_offered")
        case SdkSidecarCloudErrorSignIn: return sidecarText("cloud_error_sign_in")
        case SdkSidecarCloudErrorSignInEnded: return sidecarText("cloud_error_sign_in_ended")
        case SdkSidecarCloudErrorDeviceLimit: return sidecarText("cloud_error_device_limit")
        case SdkSidecarCloudErrorHoldsStore: return sidecarText("cloud_error_holds_store")
        case SdkSidecarCloudErrorEnroll: return sidecarText("cloud_error_enroll")
        case SdkSidecarCloudErrorConsole: return sidecarText("cloud_error_console")
        case SdkSidecarCloudErrorRevokeFirst: return sidecarText("cloud_error_revoke_first")
        case SdkSidecarCloudErrorEvidence: return sidecarText("cloud_error_evidence")
        case SdkSidecarCloudErrorDenied: return sidecarText("cloud_error_denied")
        case SdkSidecarCloudErrorNoBrowser: return sidecarText("cloud_error_no_browser")
        case SdkSidecarCloudErrorUnchecked: return sidecarText("cloud_unchecked_title")
        case SdkSidecarCloudErrorOtherAccount: return sidecarText("cloud_error_other_account")
        case SdkSidecarCloudErrorOtherMember: return sidecarText("sidecar_state_other_sign_in")
        case SdkSidecarCloudErrorReplaced: return sidecarText("sign_in_replaced")
        case SdkSidecarCloudErrorTierOff: return sidecarText("model_tiers_enclave_off")
        case SdkSidecarCloudErrorAccessRemoved: return sidecarText("cloud_error_access_removed", name(cloudId))
        case SdkSidecarCloudErrorLeft: return sidecarText("cloud_error_left", name(cloudId))
        case SdkSidecarCloudErrorConsoleLink: return sidecarText("cloud_error_console_link")
        case SdkSidecarSaveNotConfirmed: return sidecarText("cloud_error_not_confirmed")
        default: return text.isEmpty ? sidecarText("storage_act_refused") : text
        }
    }

    // MARK: what a machine consists of

    /// A kind that this build doesn't know goes by its name in the cloud.
    static func part(_ part: CloudPart) -> String {
        switch part.kindId {
        case SdkSidecarCloudPartVm: return sidecarText("cloud_part_vm")
        case SdkSidecarCloudPartDisk: return sidecarText("cloud_part_disk")
        case SdkSidecarCloudPartBootDisk: return sidecarText("cloud_part_boot_disk")
        case SdkSidecarCloudPartAddress: return sidecarText("cloud_part_address")
        case SdkSidecarCloudPartAccess: return sidecarText("cloud_part_access")
        case SdkSidecarCloudPartStack: return sidecarText("cloud_part_stack")
        case SdkSidecarCloudPartNetwork: return sidecarText("cloud_part_network")
        default: return sidecarAddress(part.name)
        }
    }

    /// Nil for a part that is free or gone.
    static func costs(_ part: CloudPart) -> String? {
        part.costs && part.stateId != SdkSidecarCloudPartGone ? sidecarText("cloud_part_costs") : nil
    }

    /// What a part that a delete left there may cost.
    static func left(_ part: CloudPart) -> String {
        if part.costs { return sidecarText("cloud_left_costs") }
        return part.stateId == SdkSidecarCloudPartMaybe
            ? sidecarText("cloud_left_maybe") : sidecarText("cloud_left_free")
    }

    /// Under a part's title: its name, and what it may cost where that is no
    /// warning, which stands on its own.
    static func leftFacts(_ part: CloudPart) -> String? {
        let facts = [part.name.isEmpty ? nil : sidecarAddress(part.name), part.costs ? nil : left(part)]
            .compactMap { $0 }
        return facts.isEmpty ? nil : facts.joined(separator: "\n")
    }

    // MARK: the setup

    /// Why no cloud can be chosen here.
    static func missing(_ missingId: String) -> String {
        missingId == SdkSidecarCloudMissingTestVersion
            ? sidecarText("cloud_setup_test_version") : sidecarText("cloud_setup_not_here")
    }

    static func title(step stepId: String) -> String {
        switch stepId {
        case SdkSidecarCloudSetupAccount: return sidecarText("cloud_step_account")
        case SdkSidecarCloudSetupKind: return sidecarText("cloud_step_kind")
        case SdkSidecarCloudSetupPlace: return sidecarText("cloud_step_place")
        case SdkSidecarCloudSetupMaking: return sidecarText("cloud_state_creating")
        case SdkSidecarCloudSetupDone: return String(localized: "Done")
        default: return sidecarText("cloud_setup_title")
        }
    }

    static func setupNotice(_ notice: CloudNotice, cloudId: String) -> String {
        switch notice.id {
        case SdkSidecarCloudSetupNoticeDeleted: return sidecarText("cloud_notice_deleted")
        case SdkSidecarCloudSetupNoticeCheck: return sidecarText("storage_act_check")
        default: return error(notice.errorId, text: notice.text, cloudId: cloudId)
        }
    }

    /// The system may close an app that isn't in front, and only the app that
    /// makes an enclave can finish it. A Mac's asks before it quits.
    private static func keepOpen(_ kindId: String) -> String? {
        #if os(iOS)
        return kindId.isEmpty || kindId == SdkSidecarCloudKindIndexer ? nil : sidecarText("cloud_making_keep_open")
        #else
        return nil
        #endif
    }

    /// What stays said at a step: what the cloud is asked and may see, what is
    /// kept, and who bills.
    static func notes(_ screen: CloudSetupScreen) -> [String] {
        let cloudId = screen.choice.cloudId
        switch screen.stepId {
        case SdkSidecarCloudSetupAccount:
            return [signIn(cloudId), bills(cloudId)]
        case SdkSidecarCloudSetupPlace:
            return [
                label(screen.choice.kindId, cloudId: cloudId, confidentialId: screen.price?.confidentialId ?? ""),
                bills(cloudId),
                isAws(cloudId) ? signIn(cloudId) : nil,
            ].compactMap { $0 }
        case SdkSidecarCloudSetupMaking:
            return screen.actId.isEmpty ? [] : [
                sidecarText("cloud_making_goes_on"), keepOpen(screen.machine?.kindId ?? screen.choice.kindId),
            ].compactMap { $0 }
        case SdkSidecarCloudSetupDone:
            return [sidecarText("cloud_key_keeps"), bills(screen.machine?.cloudId ?? cloudId)]
        default:
            return []
        }
    }

    /// The price that the button under it agrees to, whole, or why there is
    /// none.
    static func price(_ screen: CloudSetupScreen) -> String {
        let cloud = name(screen.choice.cloudId)
        if let price = screen.price {
            // never "about $0": the cloud gave none
            if price.monthlyMicros == 0 { return sidecarText("cloud_price_unread") }
            let month = money(micros: price.monthlyMicros)
            return screen.accountName.isEmpty
                ? sidecarText("cloud_price_about", month, cloud)
                : sidecarText("cloud_price_billed_to", month, cloud, sidecarName(screen.accountName))
        }
        if !screen.priceShown.errorId.isEmpty {
            return error(screen.priceShown.errorId, text: "", cloudId: screen.choice.cloudId)
        }
        if screen.priceShown.canRetry { return sidecarText("cloud_price_unread") }
        return screen.choice.regionId.isEmpty
            ? sidecarText("cloud_price_needs_region") : sidecarText("cloud_price_reading")
    }

    /// What the whole price is the sum of.
    static func prices(_ price: CloudPrice) -> [KitFact] {
        [
            (sidecarText("cloud_part_vm"), price.machineMicros), (sidecarText("cloud_disk"), price.diskMicros),
            (sidecarText("cloud_price_boot_disk"), price.bootDiskMicros),
            (sidecarText("cloud_price_address"), price.addressMicros),
        ].filter { 0 < $0.1 }.map { KitFact(label: $0.0, value: month(micros: $0.1)) }
    }

    /// How old the cloud's prices are, nil where it was asked now.
    static func priceDay(_ price: CloudPrice, cloudId: String) -> String? {
        price.pricesDay.map {
            // a day of the calendar is the same one everywhere
            sidecarText("cloud_price_date", name(cloudId), $0.formatted(
                Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: .gmt)
            ))
        }
    }

    static func make(_ makeId: String) -> String {
        switch makeId {
        case SdkSidecarCloudMakeInvite: return sidecarText("cloud_make_invite")
        case SdkSidecarCloudMakeCreate: return sidecarText("cloud_make_create")
        case SdkSidecarCloudMakeBoot: return sidecarText("cloud_make_boot")
        case SdkSidecarCloudMakeEnroll: return sidecarText("cloud_make_enroll")
        case SdkSidecarCloudMakeEvidence: return sidecarText("cloud_make_evidence")
        case SdkSidecarCloudMakeAdmit: return sidecarText("cloud_make_admit")
        default: return sidecarText("cloud_make_designate")
        }
    }

    static func makeState(_ stateId: String) -> KitEnd {
        switch stateId {
        case SdkSidecarCloudMakeDone: return .status(.good, String(localized: "Done"))
        case SdkSidecarCloudMakeCurrent: return .busy
        case SdkSidecarCloudMakeFailed: return .status(.failed, sidecarText("bot_work_step_failed"))
        default: return .none
        }
    }

    // MARK: the machines

    static func machineNotice(_ notice: CloudNotice, cloudId: String) -> String {
        switch notice.id {
        case SdkSidecarCloudMachineNoticeSignedIn: return sidecarText("cloud_notice_signed_in")
        case SdkSidecarCloudMachineNoticeResized: return sidecarText("cloud_notice_resized")
        case SdkSidecarCloudMachineNoticeDeleted: return sidecarText("cloud_notice_deleted")
        case SdkSidecarCloudMachineNoticeForgotten: return sidecarText("cloud_forget_done")
        case SdkSidecarCloudMachineNoticeCheck: return sidecarText("storage_act_check")
        default: return error(notice.errorId, text: notice.text, cloudId: cloudId)
        }
    }

    /// The disks to choose from, with the one that is set, none smaller than
    /// `least`.
    static func disks(set: Int64, least: Int64 = SdkSidecarCloudDiskMinGib) -> [Int64] {
        Set([10, 20, 50, 100, 200, 500, 1024, 2048, 4096, set])
            .filter { least <= $0 && $0 <= SdkSidecarCloudDiskMaxGib }
            .sorted()
    }

    /// What the setup is opened for with a machine that is being made.
    static func purpose(ofKind kindId: String) -> String {
        kindId == SdkSidecarCloudKindAgentsEnclave ? SdkSidecarCloudForAgents : SdkSidecarCloudForIndexer
    }
}
