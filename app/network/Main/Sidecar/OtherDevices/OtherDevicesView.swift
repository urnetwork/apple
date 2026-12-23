//
//  OtherDevicesView.swift
//  URnetwork
//
//  Settings > Other devices: the network's devices, and taking one away in
//  steps: why, what goes with it, and the signature.
//

import SwiftUI
import URnetworkSdk

struct OtherDevicesView: View {
    var body: some View {
        SidecarDetailScreen(
            open: OtherDevicesController.init,
            detailId: { $0.revocation?.deviceKey },
            // while it is being signed there is no way back
            canClose: { $0.revocation?.stepId != SdkSidecarRevokeStepRevoking },
            // from the plan to the reason, and from the reason to the devices
            onCloseDetail: {
                $0.back()
                $0.back()
            }
        ) { screen, controller in
            OtherDevicesList(screen: screen ?? OtherDevicesScreen(), controller: controller)
        } detail: { screen, controller in
            if let revocation = screen.revocation {
                RevocationPage(revocation: revocation, controller: controller)
            }
        }
    }
}

private struct OtherDevicesList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: OtherDevicesScreen
    let controller: OtherDevicesController?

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
                supporting: device.changedAt.map { sidecarText("bot_sessions_last_active", sidecarWhen($0)) },
                end: end(device),
                isSelected: device.id == besideId,
                action: device.canRevoke ? { controller?.choose(device) } : nil
            )
        } head: {
            KitOutcome(OtherDevicesWords.outcome(screen.outcomeId, name: screen.outcomeName))
            KitRead(shown: screen.shown, words: words, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("other_device_title"))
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

    var body: some View {
        let title = OtherDevicesWords.name(revocation.deviceName)
        switch revocation.stepId {
        case SdkSidecarRevokeStepReason:
            RevokeReasonStep(revocation: revocation, title: title, controller: controller)
        case SdkSidecarRevokeStepPlan, SdkSidecarRevokeStepRevoking:
            RevokePlanStep(revocation: revocation, title: title, controller: controller)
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

/// Why the device goes, and for one that someone may have used, since when.
private struct RevokeReasonStep: View {
    /// the person's choice here, which the controller hears with Continue
    @EnvironmentObject private var fields: SidecarFields

    let revocation: OtherDevicesScreen.Revocation
    let title: String
    let controller: OtherDevicesController?

    var body: some View {
        let reason = fields.binding(
            "reason", revocation.reasonId.isEmpty ? SdkSidecarRevokeLost : revocation.reasonId
        )
        let held = fields.binding("held", revocation.heldAt)
        let isPicking = fields.binding("picking", false)
        let picked = fields.binding("picked", Date())
        let reasonId = reason.wrappedValue
        let heldAt = held.wrappedValue
        let isUsed = reasonId == SdkSidecarRevokeCompromise
        KitScreen(
            title: title,
            primary: KitAction(
                label: String(localized: "Continue"),
                isEnabled: controller != nil && (!isUsed || heldAt != nil)
            ) {
                controller?.preview(reasonId: reasonId, heldAt: isUsed ? heldAt : nil)
            }
        ) {
            KitSection {
                KitChoice(
                    label: sidecarText("approval_field_reason"),
                    options: [
                        KitOption(
                            id: SdkSidecarRevokeLost,
                            label: sidecarText("other_device_lost"),
                            detail: sidecarText("other_device_lost_effect")
                        ),
                        KitOption(
                            id: SdkSidecarRevokeCompromise,
                            label: sidecarText("other_device_compromise"),
                            detail: sidecarText("other_device_compromise_effect")
                        ),
                    ],
                    selected: reasonId,
                    onSelect: { reason.wrappedValue = $0 }
                )
            }
            if isUsed {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("other_device_last_held"),
                            end: .go(heldAt.map(OtherDevicesWords.time)),
                            action: {
                                picked.wrappedValue = heldAt ?? Date()
                                isPicking.wrappedValue = true
                            }
                        )
                    }
                }
            }
        }
        .sheetOffTheFold(isPresented: isPicking) {
            HeldTimeSheet(date: picked) {
                held.wrappedValue = min(picked.wrappedValue, Date())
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
                title: sidecarText("other_device_confirm", sidecarName(title)),
                message: sidecarText("other_device_confirm_body"),
                action: revoke
            )
        }
    }

    private var facts: [KitFact] {
        let isUsed = revocation.reasonId == SdkSidecarRevokeCompromise
        var facts = [KitFact(
            label: sidecarText("approval_field_reason"),
            value: isUsed ? sidecarText("other_device_compromise") : sidecarText("other_device_lost")
        )]
        if isUsed, let heldAt = revocation.heldAt {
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
        case SdkSidecarCodeRevokeParksSelf: return sidecarText("other_device_parks_self")
        case SdkSidecarCodeRevokeStale: return sidecarText("other_device_stale_plan")
        case SdkSidecarCodeUnavailable: return sidecarText("other_device_unreachable")
        default: return revocation.refusalText.isEmpty ? sidecarText("other_device_refused") : revocation.refusalText
        }
    }
}
