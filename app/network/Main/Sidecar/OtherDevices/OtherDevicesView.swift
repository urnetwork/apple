//
//  OtherDevicesView.swift
//  URnetwork
//
//  Settings > Other devices: those that wait to be let in, the person's others,
//  and taking one away in steps: whether they still have it, what goes with it,
//  and the signature.
//

import SwiftUI
import URnetworkSdk

struct OtherDevicesView: View {
    /// An alarm whose answer is a device's removal.
    struct Alarm: Equatable {
        let id: String
        let deviceKey: String
    }

    let open: SidecarAccountOpen
    /// the page begins at the plan that answers it
    var alarm: Alarm?

    @State private var isAlarmOpened = false

    var body: some View {
        SidecarDetailScreen(
            open: OtherDevicesController.init,
            detailId: { $0.revocation?.deviceKey },
            // while it is being signed there is no way back
            canClose: { $0.revocation?.stepId != SdkSidecarRevokeStepRevoking },
            // from the plan to the question, and from there to the devices
            onCloseDetail: {
                $0.back()
                $0.back()
            }
        ) { screen, controller in
            SidecarScreen(isPart: true, open: WaitingDevicesController.init) { waiting, waitingController in
                OtherDevicesList(
                    screen: screen ?? OtherDevicesScreen(),
                    controller: controller,
                    waiting: waiting ?? WaitingDevicesScreen(),
                    waitingController: waitingController,
                    onConnectedServices: { open(.connectedServices(.home)) },
                    onDeletions: { open(.otherDevices(.removedDeletions)) },
                    onHiddenTexts: { open(.otherDevices(.hiddenTexts)) }
                )
                .onAppear {
                    show(waiting, waitingController)
                    openAlarm(isRead: screen != nil, controller)
                }
                .kitOnChange(of: screen != nil) { openAlarm(isRead: $0, controller) }
                .kitOnChange(of: waiting?.approvalId) { _ in show(waiting, waitingController) }
            }
        } detail: { screen, controller in
            if let revocation = screen.revocation {
                RevocationPage(
                    revocation: revocation, controller: controller, onStorage: { open(.storage(.move)) }
                )
            }
        }
    }

    /// Once: whoever goes back from it is at the devices.
    private func openAlarm(isRead: Bool, _ controller: OtherDevicesController?) {
        guard let alarm, isRead, !isAlarmOpened, let controller else { return }
        isAlarmOpened = true
        controller.choose(alarmId: alarm.id, deviceKey: alarm.deviceKey)
    }

    /// The request that was opened, on a page of its own.
    private func show(_ waiting: WaitingDevicesScreen?, _ controller: WaitingDevicesController?) {
        guard let waiting, !waiting.approvalId.isEmpty, let controller else { return }
        // told before the page goes, so that coming back doesn't open it again
        controller.shown()
        open(.otherDevices(.approval(approvalId: waiting.approvalId, sidecarId: waiting.approvalKey)))
    }
}

private struct OtherDevicesList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: OtherDevicesScreen
    let controller: OtherDevicesController?
    let waiting: WaitingDevicesScreen
    let waitingController: WaitingDevicesController?
    /// where what removed devices may still open is seen to
    let onConnectedServices: () -> Void
    /// what they had deleted, for the person to say
    let onDeletions: () -> Void
    /// what they had erased of the conversations
    let onHiddenTexts: () -> Void

    var body: some View {
        let words = KitReadWords.page(
            empty: sidecarText("other_devices_none"),
            failed: String(localized: "Couldn't load your devices.")
        )
        KitWindowList(
            rows: screen.rows,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() }
        ) { device in
            KitRow(
                title: OtherDevicesWords.name(device.name),
                supporting: OtherDevicesWords.about(device),
                end: end(device),
                isSelected: device.id == besideId,
                // why its notes weren't kept is said whole
                isWhole: device.isKeepSaving || device.isNotKept,
                action: device.canRevoke ? { controller?.choose(device) } : nil
            )
        } head: {
            KitOutcome(OtherDevicesWords.outcome(
                screen.outcomeId, name: screen.outcomeName, keptId: screen.outcomeKeptId
            ))
            KitPageNote(screen.isOutcomeStillSignedIn ? sidecarText("other_device_still_signed_in") : nil)
            if !screen.outcomeSetAgain.isEmpty {
                KitPageNote(sidecarText("other_device_set_again"))
                KitSection {
                    KitGroup {
                        ForEach(screen.outcomeSetAgain, id: \.self) { key in
                            KitRow(title: SettingsToConfirmWords.label(key), isWhole: true)
                        }
                    }
                }
            }
            if let line = OtherDevicesWords.removedAccess(screen) {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("removed_access_title"),
                            supporting: line,
                            end: .go(screen.removedShown.body == .content ? screen.removedCount.formatted() : nil),
                            isWhole: true,
                            action: onConnectedServices
                        )
                    }
                }
            }
            RemovedDeletionsRow(tellsFailed: true, onOpen: onDeletions)
            HiddenTextsRow(tellsFailed: true, onOpen: onHiddenTexts)
            if waiting.isShown {
                waitingDevices
                // the others have a name of their own only beside these
                KitSection(title: sidecarText("other_device_title")) {}
            }
            if let words = screen.thisLetIn?.words {
                KitSection(title: sidecarText("bot_run_this_device")) {
                    KitGroup { KitCardText(text: words) }
                }
                .privacySensitive()
            }
            KitRead(shown: screen.shown, words: words, onRetry: refresh) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("other_device_title"))
    }

    private func refresh() {
        controller?.refresh()
        waitingController?.refresh()
    }

    /// Whose they are nobody has signed, so no row says it: the request's page
    /// does, with the number.
    private var waitingDevices: some View {
        KitSection(title: String(localized: "Waiting for approval"), note: OtherDevicesWords.waitingError(waiting)) {
            KitRows(rows: waiting.rows) { device in
                KitRow(
                    title: OtherDevicesWords.name(device.name),
                    supporting: OtherDevicesWords.waiting(device),
                    end: .go(device.id == waiting.openingId ? String(localized: "Loading...") : nil),
                    action: waiting.openingId.isEmpty ? { waitingController?.open(device) } : nil
                )
            }
        }
    }

    private func end(_ device: OtherDevicesScreen.Device) -> KitEnd {
        if device.stateId == SdkSidecarDeviceLive {
            return .go()
        }
        let state = OtherDevicesWords.state(device.stateId)
        return device.canRevoke ? .go(state) : .value(state)
    }
}

/// The step the device is at. The steps take each other's place on one page,
/// so its Back always leads to the devices.
private struct RevocationPage: View {
    let revocation: OtherDevicesScreen.Revocation
    let controller: OtherDevicesController?
    /// the page of the storage's move
    let onStorage: () -> Void

    var body: some View {
        let title = OtherDevicesWords.name(revocation.deviceName)
        switch revocation.stepId {
        case SdkSidecarRevokeStepReason:
            RevokeReasonStep(revocation: revocation, title: title, controller: controller)
        case SdkSidecarRevokeStepPlan, SdkSidecarRevokeStepRevoking:
            RevokePlanStep(revocation: revocation, title: title, controller: controller)
        case SdkSidecarRevokeStepRefused where revocation.isStorageMoving:
            KitScreen(title: title) {
                KitSection { KitPlainText(text: OtherDevicesWords.refusal(revocation)) }
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("storage_move_lost_go_on"),
                            end: .go(),
                            isWhole: true,
                            action: onStorage
                        )
                        KitRow(
                            title: sidecarText("other_device_gone"),
                            supporting: sidecarText("other_device_compromise_effect"),
                            end: .go(),
                            isEnabled: controller != nil,
                            isWhole: true,
                            action: { controller?.answerLostOrStolen() }
                        )
                    }
                }
            }
            .kitFoot { RevokeBack(controller: controller) }
        case SdkSidecarRevokeStepRefused:
            KitScreen(title: title) {
                KitMessage(
                    text: OtherDevicesWords.refusal(revocation),
                    action: revocation.refusalId == SdkSidecarCodeRevokeParksSelf
                        ? nil
                        : KitAction(label: String(localized: "Retry")) { controller?.previewAgain() }
                )
            }
            .kitFoot { RevokeBack(controller: controller) }
        default:
            KitScreen(title: title) {
                KitSection { KitSkeleton(count: 4) }
            }
        }
    }
}

private struct RevokeBack: View {
    let controller: OtherDevicesController?

    var body: some View {
        KitButton(
            action: KitAction(label: String(localized: "Back")) { controller?.back() },
            weight: .secondary,
            isFullWidth: true
        )
    }
}

/// Whether the person still has the device, and for one that is lost or stolen,
/// since when. The controller holds the answer: none is chosen before.
private struct RevokeReasonStep: View {
    @EnvironmentObject private var fields: SidecarFields

    let revocation: OtherDevicesScreen.Revocation
    let title: String
    let controller: OtherDevicesController?

    var body: some View {
        let isPicking = fields.binding("picking", false)
        let picked = fields.binding("picked", Date())
        KitScreen(
            title: title,
            primary: KitAction(
                label: String(localized: "Continue"),
                isEnabled: controller != nil && revocation.canPreview
            ) { controller?.preview() }
        ) {
            if revocation.isRemoved {
                // it went the ordinary way: nothing to ask but since when
                KitSection { KitPlainText(text: sidecarText("other_device_was_gone")) }
                KitPageNote(sidecarText("other_device_compromise_effect"))
            } else {
                KitSection {
                    KitChoice(
                        label: sidecarText("other_device_question"),
                        options: [
                            KitOption(
                                id: SdkSidecarRevokeCompromise,
                                label: sidecarText("other_device_gone"),
                                detail: sidecarText("other_device_compromise_effect")
                            ),
                            KitOption(
                                id: SdkSidecarRevokeLost,
                                label: sidecarText("other_device_have"),
                                detail: sidecarText("other_device_lost_effect")
                            ),
                        ],
                        selected: revocation.reasonId,
                        onSelect: { controller?.answer($0) }
                    )
                }
            }
            if revocation.reasonId == SdkSidecarRevokeCompromise {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("other_device_last_held"),
                            end: .go(revocation.heldAt.map(OtherDevicesWords.time)),
                            action: {
                                picked.wrappedValue = revocation.heldAt
                                    ?? OtherDevicesWords.firstHeldTime(keepsFrom: revocation.keepsFrom)
                                isPicking.wrappedValue = true
                            }
                        )
                    }
                }
                KitPageNote(sidecarText("other_device_not_sure"))
                // a plan's sign-in was on that device alone
                KitPageNote(sidecarText("plans_lost_device"))
            }
        }
        .sheetOffTheFold(isPresented: isPicking) {
            HeldTimeSheet(date: picked) {
                controller?.setHeldAt(min(picked.wrappedValue, Date()))
                isPicking.wrappedValue = false
            } onCancel: {
                isPicking.wrappedValue = false
            }
        }
    }
}

/// When the person last had the device, never later than now.
private struct HeldTimeSheet: View {
    @Binding var date: Date
    let onPicked: () -> Void
    let onCancel: () -> Void

    var body: some View {
        let title = sidecarText("other_device_last_held")
        KitSheet(heading: title) {
            KitSection {
                DatePicker(selection: $date, in: ...Date(), displayedComponents: [.date, .hourAndMinute]) {
                    Text(verbatim: title)
                }
                .datePickerStyle(.graphical)
                .labelsHidden()
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onCancel),
                primary: KitAction(label: String(localized: "Done"), run: onPicked)
            )
        }
    }
}

/// What taking the device away does, whole, over the button that does it.
private struct RevokePlanStep: View {
    let revocation: OtherDevicesScreen.Revocation
    let title: String
    let controller: OtherDevicesController?

    @State private var confirmation: KitConfirmation?

    private var isRevoking: Bool { revocation.stepId == SdkSidecarRevokeStepRevoking }
    private var canAnswer: Bool { !isRevoking && controller != nil }

    var body: some View {
        KitWindowList(
            rows: revocation.plan,
            newest: .first,
            failed: sidecarText("other_device_plan_failed"),
            group: group,
            onOlder: { controller?.loadMorePlan() },
            onNewer: { controller?.loadPlanBefore() }
        ) { row in
            KitRow(
                title: OtherDevicesWords.title(row),
                supporting: OtherDevicesWords.detail(row),
                end: row.canChoose ? .toggle(isOn: row.isOn) { controller?.setKey(row, isOn: $0) } : .none,
                isEnabled: !isRevoking,
                isWhole: true
            )
        } head: {
            KitPageNote(revocation.hasNoPresence ? sidecarText("other_device_no_key_here") : nil)
            // over everything else that it does
            if let lost = revocation.lost {
                RevokeLostFiles(lost: lost, keepsFrom: revocation.keepsFrom, isEnabled: canAnswer) {
                    controller?.back()
                }
            }
            if revocation.asksKeep {
                RevokeKeepQuestion(revocation: revocation, isEnabled: canAnswer, controller: controller)
            }
            KitSection {
                KitGroup { KitFacts(facts: facts) }
            }
            KitPageNote(1 < revocation.signatureCount ? sidecarText("other_device_admin_approval") : nil)
            KitPageNote(revocation.reasonId == SdkSidecarRevokeLost ? sidecarText("other_device_lost_effect") : nil)
            KitPageNote(OtherDevicesWords.signOut(revocation.signOutHintId))
        }
        .kitPage(title: title)
        .kitFoot {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Back"), isEnabled: !isRevoking) { controller?.back() },
                primary: revoke,
                isBusy: isRevoking
            )
        }
        .kitConfirmation($confirmation)
    }

    private func group(_ row: OtherDevicesScreen.PlanRow) -> String {
        KitRules.facts([
            OtherDevicesWords.effect(row.effectId),
            revocation.counts[row.effectId].map { $0.formatted() },
        ]) ?? ""
    }

    private var revoke: KitAction {
        let revocation = self.revocation
        let label = sidecarText(revocation.lost == nil ? "agent_prefs_revoke" : "other_device_files_confirm")
        let revoke = KitAction(label: label, isDanger: true) { controller?.revoke(revocation) }
        return KitAction(label: revoke.label, isDanger: true, isEnabled: revocation.canRevoke && controller != nil) {
            confirmation = KitConfirmation(
                title: revocation.isRemoved
                    ? sidecarText("other_device_was_gone") : sidecarText("other_device_confirm", sidecarName(title)),
                message: OtherDevicesWords.confirmation(revocation),
                action: revoke
            )
        }
    }

    private var facts: [KitFact] {
        let isGone = revocation.reasonId == SdkSidecarRevokeCompromise
        var facts = [KitFact(
            label: sidecarText("approval_field_reason"),
            value: isGone ? sidecarText("other_device_gone") : sidecarText("other_device_removal_ordinary")
        )]
        if isGone, let heldAt = revocation.heldAt {
            facts.append(KitFact(label: sidecarText("other_device_last_held"), value: OtherDevicesWords.time(heldAt)))
        }
        if let from = revocation.undoneFrom {
            facts.append(KitFact(label: sidecarText("other_device_undone_from"), value: OtherDevicesWords.time(from)))
        }
        if 1 < revocation.signatureCount {
            facts.append(KitFact(
                label: sidecarText("other_device_signatures"), value: revocation.signatureCount.formatted()
            ))
        }
        if revocation.asksPresence {
            facts.append(KitFact(
                label: sidecarText("approval_field_confirm"),
                value: sidecarText("other_device_presence_required"),
                tone: revocation.hasNoPresence ? .caution : nil
            ))
        }
        return facts
    }
}

/// The files that no device opens any more after the removal, before it asks.
private struct RevokeLostFiles: View {
    let lost: OtherDevicesScreen.LostFiles
    let keepsFrom: Date?
    let isEnabled: Bool
    /// back to the question since when the device was gone
    let onChooseTime: () -> Void

    var body: some View {
        KitSection(title: sidecarText("other_device_files_title")) {
            KitGroup { KitFacts(facts: OtherDevicesWords.lostFiles(lost)) }
        }
        KitNote(text: sidecarText("other_device_files_body"), tone: .caution)
            .padding(.top, KitSpace.gap(.block))
        KitPageNote(OtherDevicesWords.lossHint(lost, keepsFrom: keepsFrom))
        if lost.hintId == SdkSidecarRevokeLossHintLater {
            KitButton(
                action: KitAction(
                    label: sidecarText("other_device_files_choose"), isEnabled: isEnabled, run: onChooseTime
                ),
                weight: .secondary
            )
            .padding(.horizontal, KitSpace.edge)
            .padding(.top, KitSpace.gap(.block))
        }
    }
}

/// Whether to keep the notes and settings that the device wrote last. Neither
/// answer is chosen for the person, and the button that removes waits for one.
private struct RevokeKeepQuestion: View {
    let revocation: OtherDevicesScreen.Revocation
    let isEnabled: Bool
    let controller: OtherDevicesController?

    var body: some View {
        let device = sidecarName(OtherDevicesWords.name(revocation.deviceName))
        let question = sidecarText("other_device_keep_question", device)
        KitSection(title: question) {
            // what it means stands before the answers
            VStack(alignment: .leading, spacing: KitSpace.m) {
                KitNote(text: revocation.isKeepUnread
                    ? sidecarText("other_device_keep_unread", device)
                    : sidecarText("other_device_keep_line", revocation.keepAt.map(OtherDevicesWords.day) ?? ""))
                if revocation.isKeepUnread {
                    KitButton(
                        action: KitAction(label: String(localized: "Try again"), isEnabled: isEnabled) {
                            controller?.previewAgain()
                        },
                        weight: .secondary
                    )
                    .padding(.horizontal, KitSpace.edge)
                }
                KitChoice(
                    label: question,
                    options: OtherDevicesWords.keepOptions(isUnread: revocation.isKeepUnread, isEnabled: isEnabled),
                    selected: revocation.keepId,
                    onSelect: { controller?.keep($0) }
                )
            }
        }
    }
}

enum OtherDevicesWords {
    /// Under the row that leads to what removed devices may still open; nil for
    /// no row. It is there too where that couldn't be read.
    static func removedAccess(_ screen: OtherDevicesScreen) -> String? {
        screen.removedShown.body == .content
            ? sidecarText("removed_access_intro") : RemovedAccessWords.missing(screen.removedShown)
    }

    static func name(_ name: String) -> String {
        name.isEmpty ? sidecarText("remote_harnesses_unnamed") : name
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    static func day(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    /// Where the time starts: the day's first minute, so that someone who only
    /// knows the day doesn't let what the device did on it count. Never before
    /// `keepsFrom`: files would be lost by a time that nobody chose.
    static func firstHeldTime(now: Date = Date(), keepsFrom: Date? = nil) -> Date {
        let day = Calendar.current.startOfDay(for: now)
        return max(day, keepsFrom.map(wholeMinute) ?? day)
    }

    /// The minute that the time's words name from then on: they leave out its
    /// seconds, and the minute before would be too early.
    static func wholeMinute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.up) * 60)
    }

    /// When the device was added, and what became of the notes and settings of
    /// one that was removed.
    static func about(_ device: OtherDevicesScreen.Device) -> String? {
        let lines = [
            device.addedAt.map { sidecarText("approval_device_added", day($0)) },
            device.letIn?.words,
            device.isKeepSaving ? sidecarText("other_device_keep_saving") : nil,
            device.isNotKept ? sidecarText("other_device_keep_not", sidecarName(name(device.name))) : nil,
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    // MARK: what the device leaves

    /// What couldn't be read can't be kept.
    static func keepOptions(isUnread: Bool, isEnabled: Bool = true) -> [KitOption<String>] {
        let keep = KitOption(
            id: SdkSidecarRevokeKeepAll, label: sidecarText("other_device_keep_yes"), isEnabled: isEnabled
        )
        let leave = KitOption(
            id: SdkSidecarRevokeKeepLeave, label: sidecarText("other_device_keep_no"),
            detail: sidecarText("other_device_keep_no_line"), isEnabled: isEnabled
        )
        return isUnread ? [leave] : [keep, leave]
    }

    /// What came of keeping them, nil for nothing to say.
    static func kept(_ id: String) -> String? {
        switch id {
        case SdkSidecarRevokeKeptAll: return sidecarText("other_device_keep_done")
        case SdkSidecarRevokeKeptSaving: return sidecarText("other_device_keep_saving")
        case SdkSidecarRevokeKeptNot: return sidecarText("other_device_keep_not_now")
        default: return nil
        }
    }

    /// Only of what there is.
    static func lostFiles(_ lost: OtherDevicesScreen.LostFiles) -> [KitFact] {
        [
            ("other_device_files_projects", lost.projectCount),
            ("other_device_files_vaults", lost.vaultCount),
            ("other_device_files_other", lost.otherCount),
        ].filter { 0 < $0.1 }.map { wordsId, count in
            KitFact(label: sidecarText(wordsId), value: count.formatted())
        }
    }

    static func lossHint(_ lost: OtherDevicesScreen.LostFiles, keepsFrom: Date?) -> String? {
        switch lost.hintId {
        case SdkSidecarRevokeLossHintLater:
            return keepsFrom.map { sidecarText("other_device_files_keep", time(wholeMinute($0))) }
        case SdkSidecarRevokeLossHintForeign: return sidecarText("other_device_files_foreign")
        default: return nil
        }
    }

    /// The last question's words, with the files that it loses.
    static func confirmation(_ revocation: OtherDevicesScreen.Revocation) -> String {
        let effect = sidecarText(revocation.isRemoved ? "other_device_compromise_effect" : "other_device_confirm_body")
        guard let lost = revocation.lost else { return effect }
        let files = [sidecarText("other_device_files_title")]
            + lostFiles(lost).compactMap { KitRules.facts([$0.label, $0.value]) }
        return effect + "\n\n" + files.joined(separator: "\n")
    }

    /// What a device that waits is, and since when. Nobody has signed the rest.
    static func waiting(_ device: WaitingDevicesScreen.Device) -> String? {
        KitRules.facts([
            device.isBrowser ? sidecarText("waiting_device_browser") : nil,
            device.addedAt.map { sidecarText("approval_device_added", sidecarWhen($0)) },
        ])
    }

    /// Why the last press led to no request, with the name of its device.
    static func waitingError(_ waiting: WaitingDevicesScreen) -> String? {
        let words: String
        switch waiting.errorId {
        case "": return nil
        case SdkSidecarWaitingDeviceApproved: words = sidecarText("team_wait_admitted")
        case SdkSidecarWaitingDeviceGone: words = sidecarText("team_wait_gone")
        case SdkSidecarWaitingDeviceOther: words = sidecarText("team_wait_other")
        case SdkSidecarWaitingDeviceUnproven: words = sidecarText("waiting_device_not_provable")
        case SdkSidecarWaitingDeviceOffline:
            words = String(localized: "Couldn't load. Check your connection and try again.")
        default: words = String(localized: "Something went wrong. Please try again later.")
        }
        return sidecarText("waiting_device_says", sidecarName(name(waiting.errorName)), words)
    }

    static func state(_ id: String) -> String {
        switch id {
        case SdkSidecarDevicePending: return sidecarText("other_device_pending")
        case SdkSidecarDeviceParked: return sidecarText("other_device_park")
        case SdkSidecarDeviceRevoked: return sidecarText("other_device_revoked")
        case SdkSidecarDeviceLive: return sidecarText("other_device_live")
        default: return sidecarText("other_device_inactive")
        }
    }

    /// With what came of its notes and settings.
    static func outcome(_ id: String, name: String, keptId: String = "") -> String? {
        let name = sidecarName(Self.name(name))
        let outcome: String
        switch id {
        case SdkSidecarRevokeOutcomeNone: return nil
        case SdkSidecarRevokeOutcomeDone: outcome = sidecarText("other_device_done", name)
        case SdkSidecarRevokeOutcomeCosign: outcome = sidecarText("other_device_cosign", name)
        case SdkSidecarRevokeOutcomeSending: outcome = sidecarText("other_device_sending", name)
        default: outcome = sidecarText("other_device_unknown")
        }
        return [outcome, kept(keptId)].compactMap { $0 }.joined(separator: "\n")
    }

    static func effect(_ id: String) -> String {
        switch id {
        case SdkSidecarRevokeEffectVoid: return sidecarText("other_device_void")
        case SdkSidecarRevokeEffectPark: return sidecarText("other_device_park")
        case SdkSidecarRevokeEffectReseal: return sidecarText("other_device_reseal")
        case SdkSidecarRevokeEffectKey: return sidecarText("other_device_keys_removed")
        case SdkSidecarRevokeEffectLose: return sidecarText("other_device_lose")
        default: return sidecarText("other_device_stands")
        }
    }

    /// What a removal does to the device's app, nil for nothing and for what
    /// this build doesn't know.
    static func signOut(_ hintId: String) -> String? {
        switch hintId {
        case SdkSidecarSignOutHintEnds: return sidecarText("other_device_signs_out")
        case SdkSidecarSignOutHintUnless: return sidecarText("other_device_signs_out_unless")
        default: return nil
        }
    }

    /// A line of the plan. What may lose its keys says what becomes of it.
    static func title(_ row: OtherDevicesScreen.PlanRow) -> String {
        if let loss = row.loss { return InboxKeysWords.title(loss) }
        return row.name.isEmpty ? kind(row.kindId) : row.name
    }

    static func detail(_ row: OtherDevicesScreen.PlanRow) -> String {
        if let loss = row.loss { return InboxKeysWords.effect(loss) }
        return row.name.isEmpty ? sidecarAddress(row.idText) : kind(row.kindId)
    }

    /// A kind this build has no words for shows its own name.
    static func kind(_ id: String) -> String {
        switch id {
        case "device": return String(localized: "Device")
        case "key": return sidecarText("other_device_key")
        case "recovery_binding": return sidecarText("other_device_kind_recovery")
        case "evs_share": return sidecarText("other_device_kind_share")
        case "delegation": return sidecarText("other_device_kind_delegation")
        default: return id
        }
    }

    static func refusal(_ revocation: OtherDevicesScreen.Revocation) -> String {
        switch revocation.refusalId {
        case SdkSidecarCodeRevokeMoving:
            return sidecarText("other_device_moving", sidecarName(name(revocation.deviceName)))
        case SdkSidecarCodeRevokeParksSelf:
            return revocation.canAnotherRevoke
                ? sidecarText("other_device_parks_self_another") : sidecarText("other_device_parks_self")
        case SdkSidecarCodeRevokeStale, SdkSidecarCodeRevokeLosesFiles: return sidecarText("other_device_stale_plan")
        case SdkSidecarCodeUnavailable: return sidecarText("other_device_unreachable")
        default: return revocation.refusalText.isEmpty ? sidecarText("other_device_refused") : revocation.refusalText
        }
    }
}
