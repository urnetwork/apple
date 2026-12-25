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
    let open: SidecarAccountOpen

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
                    waitingController: waitingController
                )
                .onAppear { show(waiting, waitingController) }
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
                supporting: device.addedAt.map {
                    sidecarText("approval_device_added", $0.formatted(date: .abbreviated, time: .omitted))
                },
                end: end(device),
                isSelected: device.id == besideId,
                action: device.canRevoke ? { controller?.choose(device) } : nil
            )
        } head: {
            KitOutcome(OtherDevicesWords.outcome(screen.outcomeId, name: screen.outcomeName))
            if waiting.isShown {
                waitingDevices
                // the others have a name of their own only beside these
                KitSection(title: sidecarText("other_device_title")) {}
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
                    supporting: device.addedAt.map { sidecarText("approval_device_added", sidecarWhen($0)) },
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
                                picked.wrappedValue = revocation.heldAt ?? OtherDevicesWords.firstHeldTime()
                                isPicking.wrappedValue = true
                            }
                        )
                    }
                }
                KitPageNote(sidecarText("other_device_not_sure"))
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
                title: row.name.isEmpty ? OtherDevicesWords.kind(row.kindId) : row.name,
                supporting: row.name.isEmpty ? sidecarAddress(row.idText) : OtherDevicesWords.kind(row.kindId),
                end: row.canChoose ? .toggle(isOn: row.isOn) { controller?.setKey(row, isOn: $0) } : .none,
                isEnabled: !isRevoking,
                isWhole: true
            )
        } head: {
            KitPageNote(revocation.hasNoPresence ? sidecarText("other_device_no_key_here") : nil)
            KitSection {
                KitGroup { KitFacts(facts: facts) }
            }
            KitPageNote(1 < revocation.signatureCount ? sidecarText("other_device_admin_approval") : nil)
            KitPageNote(revocation.reasonId == SdkSidecarRevokeLost ? sidecarText("other_device_lost_effect") : nil)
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
        let revoke = KitAction(label: sidecarText("agent_prefs_revoke"), isDanger: true) { controller?.revoke(revocation) }
        return KitAction(label: revoke.label, isDanger: true, isEnabled: revocation.canRevoke && controller != nil) {
            confirmation = KitConfirmation(
                title: revocation.isRemoved
                    ? sidecarText("other_device_was_gone") : sidecarText("other_device_confirm", sidecarName(title)),
                message: revocation.isRemoved
                    ? sidecarText("other_device_compromise_effect") : sidecarText("other_device_confirm_body"),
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

private enum OtherDevicesWords {
    static func name(_ name: String) -> String {
        name.isEmpty ? sidecarText("remote_harnesses_unnamed") : name
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    /// Where the time starts: the day's first minute, so that someone who only
    /// knows the day doesn't let what the device did on it count.
    static func firstHeldTime(now: Date = Date()) -> Date {
        Calendar.current.startOfDay(for: now)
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

    static func outcome(_ id: String, name: String) -> String? {
        let name = sidecarName(Self.name(name))
        switch id {
        case SdkSidecarRevokeOutcomeNone: return nil
        case SdkSidecarRevokeOutcomeDone: return sidecarText("other_device_done", name)
        case SdkSidecarRevokeOutcomeCosign: return sidecarText("other_device_cosign", name)
        case SdkSidecarRevokeOutcomeSending: return sidecarText("other_device_sending", name)
        default: return sidecarText("other_device_unknown")
        }
    }

    static func effect(_ id: String) -> String {
        switch id {
        case SdkSidecarRevokeEffectVoid: return sidecarText("other_device_void")
        case SdkSidecarRevokeEffectPark: return sidecarText("other_device_park")
        case SdkSidecarRevokeEffectReseal: return sidecarText("other_device_reseal")
        case SdkSidecarRevokeEffectKey: return sidecarText("other_device_keys_removed")
        default: return sidecarText("other_device_stands")
        }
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
        case OtherDevicesScreen.Revocation.storageMovingId:
            return sidecarText("other_device_moving", sidecarName(name(revocation.deviceName)))
        case SdkSidecarCodeRevokeParksSelf:
            return revocation.canAnotherRevoke
                ? sidecarText("other_device_parks_self_another") : sidecarText("other_device_parks_self")
        case SdkSidecarCodeRevokeStale: return sidecarText("other_device_stale_plan")
        case SdkSidecarCodeUnavailable: return sidecarText("other_device_unreachable")
        default: return revocation.refusalText.isEmpty ? sidecarText("other_device_refused") : revocation.refusalText
        }
    }
}
