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
    let open: SidecarAccountOpen

    @StateObject private var notice: PendingApprovalNotice

    /// `approvalId` is the approval that the page opens at, "" for the list.
    init(open: SidecarAccountOpen, approvalId: String = "") {
        self.open = open
        _notice = StateObject(wrappedValue: PendingApprovalNotice(approvalId))
    }

    var body: some View {
        SidecarDetailScreen(
            open: { PendingApprovalsController($0, approvalId: notice.take()) },
            detailId: { $0.detail?.key },
            onCloseDetail: { $0.closeDetail() }
        ) { screen, controller in
            PendingApprovalsList(screen: screen ?? PendingApprovalsScreen(), controller: controller)
        } detail: { screen, controller in
            if let approval = screen.detail {
                PendingApprovalPage(
                    screen: screen, approval: approval, controller: controller,
                    openDevice: {
                        open(.otherDevices(.approval(approvalId: approval.approvalId, sidecarId: approval.deviceId)))
                    }
                )
                    // once for each such answer, and not again on the way back
                    .kitOnChange(of: screen.removal) { removal in
                        guard let removal else { return }
                        open(.otherDevices(.alarm(alarmId: removal.id, deviceKey: removal.deviceKey)))
                    }
            }
        }
    }
}

/// The approval that a tapped notice named, opened once: a page that opens on
/// another sidecar later doesn't bring back what the person left.
@MainActor
private final class PendingApprovalNotice: ObservableObject {
    private var approvalId: String

    init(_ approvalId: String) {
        self.approvalId = approvalId
    }

    func take() -> String {
        defer { approvalId = "" }
        return approvalId
    }
}

private struct PendingApprovalsList: View {
    @Environment(\.sidecarBesideId) private var besideId
    @Environment(\.computePlans) private var plans
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    let screen: PendingApprovalsScreen
    let controller: PendingApprovalsController?

    var body: some View {
        KitWindowList(
            rows: screen.rows,
            newest: .first,
            failed: sidecarText("approvals_failed"),
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) }
        ) { row in
            KitRow(
                title: PendingApprovalWords.title(kindId: row.kindId, actionId: row.actionId),
                supporting: KitRules.facts([
                    PendingApprovalWords.unnamedAct(kindId: row.kindId, actionId: row.actionId),
                    PendingApprovalWords.subject(row.subject),
                    row.deviceName,
                    row.at.map { sidecarWhen($0) },
                    row.isRetired ? sidecarText("approval_retired") : nil,
                    row.isRefused ? sidecarText("approval_refused_here") : nil,
                    row.isUnsent ? sidecarText("bot_run_approval_unsent") : nil,
                ]),
                end: .go(),
                isSelected: row.id == besideId,
                isWhole: true,
                action: { controller?.open(row.id) }
            )
        } head: {
            KitOutcome(PendingApprovalWords.outcome(
                id: screen.outcomeId, text: screen.outcomeText, closedId: screen.closedId,
                reasonId: screen.outcomeReasonId, presenceId: screen.outcomePresenceId, unlockId: screen.outcomeUnlockId
            ))
            UnlockWayRows(ways: screen.outcomeUnlockWays)
            ComputeRequests()
            answers
            Group {
                if let plans {
                    PendingApprovalsReadOverPlans(
                        plans: plans, shown: screen.shown, hasOthers: !screen.answers.isEmpty, onRetry: refresh
                    )
                } else {
                    PendingApprovalsRead(shown: screen.shown, hasOthers: !screen.answers.isEmpty, onRetry: refresh)
                }
            }
            .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("settings_pending_approvals"))
    }

    /// Each opens its session's page, where the whole answer stands: nothing is
    /// sent from here.
    @ViewBuilder
    private var answers: some View {
        if !screen.answers.isEmpty {
            KitSection {
                KitRows(rows: screen.answers) { answer in
                    KitRow(title: TeamSessionsWords.ready(answer), end: .go(), isWhole: true) {
                        deepLinkRouter.open(.place(.bot([.agent(name: answer.sessionName)])))
                    }
                }
            }
            .privacySensitive()
        }
    }

    private func refresh() {
        controller?.refresh()
    }
}

/// What the read of the approvals says over their rows. That nothing waits is
/// only said after a read that worked and found nothing, and not under a
/// request for a plan, which waits too.
private struct PendingApprovalsRead: View {
    let shown: KitShown
    var hasOthers = false
    let onRetry: () -> Void

    var body: some View {
        let isOffline = shown.stale == .offline
        let words = KitReadWords.page(
            empty: sidecarText("settings_approvals_empty"),
            failed: KitRules.facts([
                isOffline ? String(localized: "Offline") : nil, sidecarText("approvals_failed"),
            ]) ?? ""
        )
        if shown.body == .empty, shown.stale != .none {
            KitStaleLine(text: words.stale(shown), onRetry: onRetry)
        } else if shown.body == .empty, hasOthers {
            EmptyView()
        } else {
            KitRead(shown: shown, words: words, onRetry: onRetry) {}
        }
    }
}

private struct PendingApprovalsReadOverPlans: View {
    @ObservedObject var plans: ComputePlans
    let shown: KitShown
    let hasOthers: Bool
    let onRetry: () -> Void

    var body: some View {
        PendingApprovalsRead(
            shown: shown, hasOthers: hasOthers || plans.screen?.requests.isEmpty == false, onRetry: onRetry
        )
    }
}

private struct PendingApprovalPage: View {
    let screen: PendingApprovalsScreen
    let approval: PendingApproval
    let controller: PendingApprovalsController?
    /// the request of the device that waits, on the page of its own
    let openDevice: () -> Void

    @State private var confirmation: KitConfirmation?
    var room = KitFootRoom()

    private var isIdle: Bool { screen.decidingId.isEmpty && controller != nil }
    /// Why it is decided on another device, unless what the person can do here
    /// says so already.
    private var elsewhere: String? {
        approval.instead.isEmpty ? PresenceWords.elsewhere(approval.elsewhereId) : nil
    }

    var body: some View {
        KitScreen(title: PendingApprovalWords.title(kindId: approval.kindId, actionId: approval.actionId)) {
            KitOutcome(PendingApprovalWords.outcome(
                id: screen.outcomeId, text: screen.outcomeText, reasonId: screen.outcomeReasonId,
                presenceId: screen.outcomePresenceId, unlockId: screen.outcomeUnlockId
            ))
            UnlockWayRows(ways: screen.outcomeUnlockWays)
            if let wants = approval.access.flatMap(ApprovalAccessWords.wants)
                ?? approval.session.flatMap(ApprovalSessionWords.wants) {
                KitSection { KitPlainText(text: wants) }
            }
            notes(approval.meanings)
            // before the lines, or they stand under all of what they are about
            if PendingApprovalWords.isTainted(approval) {
                KitNote(text: sidecarText("private_outside"), tone: .caution)
                    .padding(.top, KitSpace.gap(.block))
            }
            notes(approval.warnings, tone: .caution)
            KitSection {
                KitGroup {
                    KitFacts(
                        facts: [act] + PendingApprovalWords.about(approval)
                            + (approval.access.map(ApprovalAccessWords.facts) ?? [])
                            + (approval.session.map(ApprovalSessionWords.facts) ?? [])
                    )
                    ApprovalLines(lines: PendingApprovalWords.lines(approval))
                }
            }
            if approval.session?.isPrompt == true {
                KitNote(text: sidecarText("agent_access_limit_note_yours"))
                    .padding(.top, KitSpace.gap(.tight))
            }
            if let access = approval.access {
                ApprovalAccessTimes(access: access, offersChoice: approval.offersApprove, isEnabled: isIdle) {
                    controller?.setHours($0, of: approval)
                }
            }
            safety
            if !approval.text.isEmpty {
                KitSection {
                    KitGroup { KitCardText(text: approval.text, isExact: true) }
                }
            }
            if approval.files != nil {
                KitSection { ApprovalFileRows(approval: approval) }
            }
            ForEach(approval.events) { event in
                KitSection { card(event) }
            }
            if !approval.oldDevices.isEmpty {
                KitSection(title: sidecarText("approval_old_devices")) {
                    KitRows(rows: approval.oldDevices) { device in
                        KitRow(
                            title: sidecarAddress(device.id),
                            supporting: device.addedAt.map { sidecarText("approval_device_added", sidecarWhen($0)) },
                            isWhole: true
                        )
                    }
                }
            }
            if room.isTight, promises {
                VStack(alignment: .leading, spacing: KitSpace.s) { promise }
                    .padding(.top, KitSpace.gap(.block))
            }
            KitRequestEnd()
            if !ids.isEmpty {
                KitSection(title: sidecarText("approval_for_support")) {
                    KitGroup { KitFacts(facts: ids) }
                }
            }
        }
        .kitFoot(
            isShown: approval.offersApprove || approval.canDeny || approval.canRevoke
                || !(approval.reasons + approval.instead).isEmpty || elsewhere != nil,
            request: AnyHashable(approval.asked)
        ) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if approval.isRetired {
                    KitNote(text: sidecarText("approval_retired"), tone: .caution)
                }
                if approval.offersApprove {
                    PendingApprovalWarnings(warnings: PendingApprovalWords.warnings(approval))
                }
                ApprovalNotes(notes: approval.reasons, tone: .caution)
                // what helps where this device takes no yes
                ApprovalNotes(notes: approval.instead)
                if let elsewhere {
                    KitNote(text: elsewhere)
                }
                if approval.offersApprove, !approval.unlockCode.isEmpty {
                    KitNote(text: UnlockWords.code(approval.unlockCode))
                }
                if !room.isTight {
                    promise
                }
                decisions
            }
        }
        .kitConfirmation($confirmation)
    }

    private var promises: Bool {
        approval.offersApprove
            && (approval.access != nil || approval.session != nil || TeamWaitingWords.invited(approval.invited) != nil)
    }

    /// What a yes ends, whom it lets into the Team and what it doesn't give:
    /// directly over Approve or, where the foot has no room, the last that is
    /// read before it. Never folded away.
    @ViewBuilder
    private var promise: some View {
        if approval.offersApprove, let invited = TeamWaitingWords.invited(approval.invited) {
            KitPlainText(text: invited)
        }
        if approval.offersApprove, let access = approval.access {
            ApprovalAccessReplaces(access: access)
        }
        if approval.offersApprove, let session = approval.session {
            ApprovalSessionPromise(session: session)
        }
    }

    @ViewBuilder
    private var safety: some View {
        let claimed = PendingApprovalWords.claimed(approval.claimed)
        if !claimed.isEmpty {
            // over the number, which is what is compared
            KitPageNote(sidecarText("approval_claims_note"))
            KitSection {
                KitGroup { KitFacts(facts: claimed) }
            }
        }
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
                title: PendingApprovalWords.title(of: event),
                supporting: PendingApprovalWords.operation(event.operationId),
                end: approval.offersApprove && 1 < approval.events.count
                    ? .toggle(isOn: event.isOn) { controller?.setEvent(event, isOn: $0) }
                    : .none,
                isEnabled: isIdle,
                isWhole: true
            )
            if !event.warnings.isEmpty {
                VStack(alignment: .leading, spacing: KitSpace.s) { ApprovalNotes(notes: event.warnings, tone: .caution) }
                    .padding(.vertical, KitSpace.s)
            }
            ApprovalLines(lines: event.lines)
        }
    }

    @ViewBuilder
    private func notes(_ notes: [ApprovalNote], tone: KitTone? = nil) -> some View {
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: KitSpace.s) { ApprovalNotes(notes: notes, tone: tone) }
                .padding(.top, KitSpace.gap(.block))
        }
    }

    /// An iPhone's bar cuts a long title, and this one says what is asked.
    private var act: KitFact {
        KitFact(
            label: sidecarText("approval_field_act"),
            value: PendingApprovalWords.unnamedAct(kindId: approval.kindId, actionId: approval.actionId)
                ?? PendingApprovalWords.title(kindId: approval.kindId, actionId: approval.actionId)
        )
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
        return facts + (approval.lines.filter(PendingApprovalWords.isForSupport) + approval.supportLines)
            .map(PendingApprovalWords.fact)
    }

    // MARK: the decisions

    /// A no here would close the question on this device alone, so a device that
    /// waits is refused where every other one is: on its request's own page.
    private var deny: KitAction {
        if PendingApprovalWords.isRefusedOnItsPage(approval) {
            return KitAction(label: sidecarText("team_wait_refuse"), isEnabled: isIdle, run: openDevice)
        }
        return Press.deny(approval, isIdle: isIdle, acts: controller)
    }

    private var approve: KitAction {
        Press.approve(approval, isIdle: isIdle, acts: controller)
    }

    private var revoke: KitAction {
        let revoke = KitAction(label: sidecarText("agent_prefs_revoke"), isDanger: true) { controller?.revoke(approval) }
        return KitAction(label: revoke.label, isDanger: true, isEnabled: isIdle) {
            confirmation = KitConfirmation(
                title: sidecarText("approval_revoke_title"),
                message: PendingApprovalWords.revokeEffect(approval),
                action: revoke
            )
        }
    }

    @ViewBuilder
    private var decisions: some View {
        let isApproving = screen.decidingId == PendingApprovalWords.approving
        let isDenying = screen.decidingId == PendingApprovalWords.denying
        let isRevoking = screen.decidingId == PendingApprovalWords.revoking
        if approval.mailSession && approval.offersApprove {
            VStack(spacing: KitSpace.s) {
                KitButtonPair(
                    secondary: approve, primary: Press.sendForSession(approval, isIdle: isIdle, acts: controller),
                    isBusy: screen.decidingId == PendingApprovalWords.sendingForSession, isSecondaryBusy: isApproving
                )
                if approval.canDeny {
                    KitButton(action: deny, weight: .secondary, isFullWidth: true, isBusy: isDenying)
                }
            }
        } else if approval.canRevoke && approval.canDeny {
            KitButtonPair(secondary: deny, primary: revoke, isBusy: isRevoking, isSecondaryBusy: isDenying)
        } else if approval.canRevoke && approval.offersApprove {
            KitButtonPair(secondary: approve, primary: revoke, isBusy: isRevoking, isSecondaryBusy: isApproving)
        } else if approval.canRevoke {
            KitButton(action: revoke, weight: .primary, isFullWidth: true, isBusy: isRevoking)
        } else if approval.canDeny && approval.offersApprove {
            KitButtonPair(secondary: deny, primary: approve, isBusy: isApproving, isSecondaryBusy: isDenying)
        } else if approval.canDeny {
            KitButton(action: deny, weight: .secondary, isFullWidth: true, isBusy: isDenying)
        } else if approval.offersApprove {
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
