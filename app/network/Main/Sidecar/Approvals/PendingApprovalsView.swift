//
//  PendingApprovalsView.swift
//  URnetwork
//
//  Settings > Pending approvals: what waits for this device's decision, and
//  one of them whole. What it does stands before its decisions, which stay in
//  view under it.
//

import SwiftUI

struct PendingApprovalsView: View {
    var body: some View {
        SidecarDetailScreen(
            open: PendingApprovalsController.init,
            detailId: { $0.detail?.key },
            onCloseDetail: { $0.closeDetail() }
        ) { screen, controller in
            PendingApprovalsList(screen: screen ?? PendingApprovalsScreen(), controller: controller)
        } detail: { screen, controller in
            if let approval = screen.detail {
                PendingApprovalPage(screen: screen, approval: approval, controller: controller)
            }
        }
    }
}

private struct PendingApprovalsList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: PendingApprovalsScreen
    let controller: PendingApprovalsController?

    var body: some View {
        let words = KitReadWords.page(
            empty: sidecarText("settings_approvals_empty"),
            failed: sidecarText("approvals_failed")
        )
        KitWindowList(
            rows: screen.rows,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) }
        ) { row in
            KitRow(
                title: PendingApprovalWords.title(kindId: row.kindId, actionId: row.actionId),
                supporting: KitRules.facts([
                    PendingApprovalWords.unnamedAct(kindId: row.kindId, actionId: row.actionId),
                    row.deviceName,
                    row.at.map { sidecarWhen($0) },
                    row.isRefused ? sidecarText("approval_refused_here") : nil,
                ]),
                end: .go(),
                isSelected: row.id == besideId,
                isWhole: true,
                action: { controller?.open(row.id) }
            )
        } head: {
            KitOutcome(PendingApprovalWords.outcome(
                id: screen.outcomeId, text: screen.outcomeText, closedId: screen.closedId
            ))
            ComputeRequests()
            KitRead(shown: screen.shown, words: words, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("settings_pending_approvals"))
    }
}

private struct PendingApprovalPage: View {
    let screen: PendingApprovalsScreen
    let approval: PendingApproval
    let controller: PendingApprovalsController?

    @State private var confirmation: KitConfirmation?

    private var isIdle: Bool { screen.decidingId.isEmpty && controller != nil }

    var body: some View {
        KitScreen(title: PendingApprovalWords.title(kindId: approval.kindId, actionId: approval.actionId)) {
            KitOutcome(PendingApprovalWords.outcome(id: screen.outcomeId, text: screen.outcomeText))
            KitPageNote(approval.refusedText)
            // first, or they stand under all of what they are about
            ForEach(PendingApprovalWords.warnings(approval, ofEvents: false), id: \.self) { warning in
                KitNote(text: warning, tone: .caution)
                    .padding(.top, KitSpace.gap(.block))
            }
            facts(about)
            safety
            if !approval.text.isEmpty {
                KitSection {
                    KitGroup { KitCardText(text: approval.text, isExact: true) }
                }
            }
            ForEach(approval.events) { event in
                KitSection { card(event) }
            }
            if !approval.oldDevices.isEmpty {
                KitSection(title: sidecarText("approval_old_devices")) {
                    KitRows(rows: approval.oldDevices) { device in
                        KitRow(
                            title: sidecarAddress(device.id),
                            supporting: KitRules.facts([
                                device.addedAt.map { sidecarText("approval_device_added", sidecarWhen($0)) },
                                device.changedAt.map { sidecarText("bot_sessions_last_active", sidecarWhen($0)) },
                            ]),
                            isWhole: true
                        )
                    }
                }
            }
            KitRequestEnd()
            facts(ids, title: sidecarText("approval_for_support"))
        }
        .kitFoot(
            isShown: approval.offersApprove || approval.canDeny || approval.canRevoke,
            request: AnyHashable(approval.asked)
        ) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if approval.offersApprove {
                    PendingApprovalWarnings(warnings: PendingApprovalWords.warnings(approval, ofEvents: true))
                }
                decisions
            }
        }
        .kitConfirmation($confirmation)
    }

    @ViewBuilder
    private func facts(_ facts: [KitFact], title: String? = nil) -> some View {
        if !facts.isEmpty {
            KitSection(title: title) {
                KitGroup { KitFacts(facts: facts) }
            }
        }
    }

    @ViewBuilder
    private var safety: some View {
        if !approval.safetyNumber.isEmpty {
            KitSection(title: sidecarText("team_wait_number")) {
                KitGroup {
                    KitCardText(text: approval.safetyNumber, isCode: true)
                    if approval.asksCompare {
                        KitRow(
                            title: sidecarText("team_wait_compare"),
                            end: .toggle(isOn: approval.isCompared) { controller?.setCompared(approval, $0) },
                            isEnabled: isIdle,
                            isWhole: true
                        )
                    }
                }
            }
        }
    }

    /// One event of a calendar write, with the switch that says whether it
    /// goes.
    private func card(_ event: PendingApproval.Event) -> some View {
        KitGroup {
            KitRow(
                title: event.title.isEmpty ? String(localized: "None") : event.title,
                supporting: PendingApprovalWords.operation(event.operationId),
                end: approval.offersApprove && 1 < approval.events.count
                    ? .toggle(isOn: event.isOn) { controller?.setEvent(event, isOn: $0) }
                    : .none,
                isEnabled: isIdle,
                isWhole: true
            )
            ForEach(Array(event.flags.enumerated()), id: \.offset) { _, flag in
                KitNote(text: flag, tone: .caution)
                    .padding(.vertical, KitSpace.s)
            }
            KitFacts(facts: event.fields.map(PendingApprovalWords.fact))
        }
    }

    private var about: [KitFact] {
        var facts: [KitFact] = []
        // an iPhone's bar cuts a long title, and this one says what is asked
        facts.append(KitFact(
            label: sidecarText("approval_field_act"),
            value: PendingApprovalWords.unnamedAct(kindId: approval.kindId, actionId: approval.actionId)
                ?? PendingApprovalWords.title(kindId: approval.kindId, actionId: approval.actionId)
        ))
        if !approval.deviceName.isEmpty {
            facts.append(KitFact(label: String(localized: "Device"), value: approval.deviceName))
        }
        if let at = approval.at {
            facts.append(KitFact(label: sidecarText("approval_field_raised"), value: sidecarWhen(at)))
        }
        if approval.isTemplate || 1 < approval.useCount {
            facts.append(KitFact(label: sidecarText("settings_approval_uses"), value: approval.useCount.formatted()))
        }
        if approval.asksPresence {
            facts.append(KitFact(
                label: sidecarText("approval_field_confirm"), value: sidecarText("other_device_presence_required")
            ))
        }
        return facts + approval.fields.filter { !PendingApprovalWords.isForSupport($0) }.map(PendingApprovalWords.fact)
    }

    /// An id tells a person nothing, and says to support which item it was.
    private var ids: [KitFact] {
        var facts: [KitFact] = []
        if !approval.approvalId.isEmpty {
            facts.append(KitFact(label: sidecarText("settings_approval_id"), value: sidecarAddress(approval.approvalId)))
        }
        if !approval.deviceId.isEmpty {
            facts.append(KitFact(label: sidecarText("approval_field_device_id"), value: sidecarAddress(approval.deviceId)))
        }
        if !approval.memberId.isEmpty {
            facts.append(KitFact(label: sidecarText("team_people_member_id"), value: sidecarAddress(approval.memberId)))
        }
        return facts + approval.fields.filter(PendingApprovalWords.isForSupport).map(PendingApprovalWords.fact)
    }

    // MARK: the decisions

    private var deny: KitAction {
        KitAction(label: sidecarText("bot_run_deny"), isEnabled: approval.canDeny && isIdle) {
            controller?.deny(approval)
        }
    }

    private var approve: KitAction {
        KitAction(label: sidecarText("bot_run_approve"), isEnabled: approval.canApprove && isIdle, needsAll: true) {
            controller?.approve(approval)
        }
    }

    private var revoke: KitAction {
        let revoke = KitAction(label: sidecarText("agent_prefs_revoke"), isDanger: true) { controller?.revoke(approval) }
        return KitAction(label: revoke.label, isDanger: true, isEnabled: isIdle) {
            confirmation = KitConfirmation(
                title: sidecarText("approval_revoke_title"),
                message: sidecarText("other_device_lost_effect"),
                action: revoke
            )
        }
    }

    @ViewBuilder
    private var decisions: some View {
        let isApproving = screen.decidingId == PendingApprovalWords.approving
        let isDenying = screen.decidingId == PendingApprovalWords.denying
        let isRevoking = screen.decidingId == PendingApprovalWords.revoking
        if approval.canRevoke && approval.canDeny {
            KitButtonPair(secondary: deny, primary: revoke, isBusy: isRevoking, isSecondaryBusy: isDenying)
        } else if approval.canRevoke && approval.offersApprove {
            KitButtonPair(secondary: approve, primary: revoke, isBusy: isRevoking, isSecondaryBusy: isApproving)
        } else if approval.canRevoke {
            KitButton(action: revoke, weight: .primary, isFullWidth: true, isBusy: isRevoking)
        } else if approval.canDeny && approval.offersApprove {
            KitButtonPair(secondary: deny, primary: approve, isBusy: isApproving, isSecondaryBusy: isDenying)
        } else if approval.canDeny {
            KitButton(action: deny, weight: .secondary, isFullWidth: true, isBusy: isDenying)
        } else {
            KitButton(action: approve, weight: .primary, isFullWidth: true, isBusy: isApproving)
        }
    }
}

/// Over the buttons of a request that is longer than the page: nobody comes to
/// Approve without a sign that it warns of something.
private struct PendingApprovalWarnings: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.kitIsRequestLong) private var isLong

    let warnings: [String]

    var body: some View {
        if isLong, !warnings.isEmpty {
            Text(verbatim: warnings.joined(separator: "\n"))
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(KitTone.caution.textColor)
                // all of them stand at the top of the page
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
