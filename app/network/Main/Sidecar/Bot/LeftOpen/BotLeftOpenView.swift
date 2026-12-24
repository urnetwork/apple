//
//  BotLeftOpenView.swift
//  URnetwork
//
//  What the runs left open (DESIGN-UI T35), by what waits on the person and
//  then by repository, with an item beside the list where there is room. What
//  can be done with it is reviewed first (BotLeftOpenReviewSheet).
//

import SwiftUI
import URnetworkSdk

/// What T35 opens at, all of it "" for the list.
struct BotLeftOpenAt: Equatable {
    var agentId = ""
    var runId = ""
    /// a program's problem, rather than a run's item
    var programId = ""
    var itemId = ""
}

struct BotLeftOpenView: View {
    /// what the runs would send although their review failed waits here too
    @StateObject private var deliveries = BotHolder(BotDeliveriesController.init)
    @StateObject private var sessions = BotHolder(BotSessionsController.init)
    /// what this device keeps of sessions that ended (T85), and whether an
    /// agent waits for the name on the person's commits (T79)
    @StateObject private var kept = BotHolder(KeptController.init)
    @StateObject private var git = BotHolder(GitController.init)

    let at: BotLeftOpenAt
    /// where the secrets that were found are decided (T40)
    let onPrivacy: () -> Void
    /// the editor, at a draft of the person's that was never saved
    let onDraft: (FileEditorTarget) -> Void
    /// T1 with this session
    let onSession: (_ agentId: String) -> Void
    let onUnsaved: () -> Void
    let onGitName: () -> Void

    var body: some View {
        SidecarDetailScreen(
            open: BotLeftOpenController.init,
            detailId: { $0.openId },
            onCloseDetail: { $0.back() }
        ) { screen, controller in
            BotLeftOpenList(
                screen: screen, controller: controller, deliveries: deliveries, sessions: sessions, at: at,
                onSession: onSession
            ) {
                GitNameWaits(screen: git.screen, onOpen: onGitName)
                KeptWaits(screen: kept.screen, onOpen: onUnsaved)
            }
            .modifier(BotLeftOpenReviewing(
                review: screen?.openId == nil ? screen?.review : nil, controller: controller
            ))
        } detail: { screen, controller in
            BotLeftOpenItemPage(screen: screen, controller: controller, onPrivacy: onPrivacy, onDraft: onDraft)
                .modifier(BotLeftOpenReviewing(review: screen.review, controller: controller))
        }
        // two of these pages, for two runs, have nothing in common
        .environment(\.sidecarPages, nil)
        .modifier(BotPlaceFollowing { host, isShown, _ in
            let id = host.ready.map { AnyHashable($0.id) }
            deliveries.follow(host.source, id: id, isShown: isShown)
            sessions.follow(host.source, id: id, isShown: isShown)
            kept.follow(host.source, id: id, isShown: isShown)
            git.follow(host.source, id: id, isShown: isShown)
        })
    }
}

/// The review opens over what it is of, the list or an item.
private struct BotLeftOpenReviewing: ViewModifier {
    let review: BotLeftOpenReview?
    let controller: BotLeftOpenController?

    func body(content: Content) -> some View {
        content
            .sidecarSheet(review, id: \.id, onClose: { controller?.back() }) {
                BotLeftOpenReviewSheet(review: $0, controller: controller)
            }
    }
}

private struct BotLeftOpenList<Waits: View>: View {
    @Environment(\.sidecarBesideId) private var besideId
    @State private var query = ""
    /// the item of the link was asked for once: the person can go back from it
    @State private var hasOpened = false

    let screen: BotLeftOpenScreen?
    let controller: BotLeftOpenController?
    @ObservedObject var deliveries: BotHolder<BotDeliveriesController>
    @ObservedObject var sessions: BotHolder<BotSessionsController>
    let at: BotLeftOpenAt
    let onSession: (_ agentId: String) -> Void
    /// what else waits, which the count of open things leaves out
    @ViewBuilder let waits: Waits

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        // a batch takes a whole group, so it is offered only while all of it
        // is listed
        let finishAllCount = screen.map { $0.isNarrowed ? 0 : $0.finishCount } ?? 0
        KitWindowList(
            rows: shown.body == .content ? screen?.rows ?? SidecarRows() : SidecarRows(),
            newest: .first,
            failed: sidecarText("something_went_wrong"),
            group: { row in
                screen?.groups.first { $0.id == row.groupId }.map(BotLeftOpenWords.group) ?? ""
            },
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) }
        ) { row in
            KitRow(
                title: row.title,
                supporting: BotLeftOpenWords.row(row),
                end: BotLeftOpenWords.end(row),
                isSelected: row.id == besideId,
                titleLines: BotLeftOpenWords.titleLines(row)
            ) { controller?.openItem(row.id) }
        } head: {
            head
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("bot_thr_title"))
        .kitFoot(isShown: 1 < finishAllCount) {
            KitButton(
                action: KitAction(
                    label: sidecarText("bot_sessions_group_count", sidecarText("bot_thr_all"), finishAllCount)
                ) { controller?.finishAll(groupId: "") },
                isFullWidth: true
            )
        }
        .modifier(BotSessionOpening(screen: sessions.screen, controller: sessions.controller, onOpen: onSession))
        .onChange(of: query) { controller?.search(groupId: screen?.groupId ?? "", words: $0) }
        .task(id: controller.map(ObjectIdentifier.init)) {
            guard let controller else { return }
            if !hasOpened, !at.itemId.isEmpty {
                hasOpened = true
                if at.programId.isEmpty {
                    controller.openWork(runId: at.runId, agentId: at.agentId, itemId: at.itemId)
                } else {
                    controller.openProblem(programId: at.programId, itemId: at.itemId)
                }
            }
            if !query.isEmpty {
                controller.search(groupId: "", words: query)
            }
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            if let screen {
                KitOutcome(screen.outcome.map(BotLeftOpenWords.outcome))
                if !screen.isNarrowed {
                    ForEach(deliveries.screen?.deliveries ?? []) { delivery in
                        BotDeliveryCard(delivery: delivery, controller: deliveries.controller) {
                            sessions.controller?.openRun($0, label: sidecarText("delivery_review_failed"))
                        }
                    }
                }
                if shown.body == .content {
                    narrow(screen)
                }
            }
            if screen?.isNarrowed != true {
                // what members ask those who may buy for
                ComputeRequests()
                waits
            }
            let empty = screen.flatMap(BotLeftOpenWords.empty)
            if shown.body != .empty || empty != nil {
                KitRead(
                    shown: shown,
                    words: .page(
                        empty: empty ?? "",
                        failed: sidecarText("something_went_wrong"),
                        notAllowed: sidecarText("sidecar_state_unavailable")
                    ),
                    skeletonCount: 5,
                    onRetry: { controller?.retry() }
                ) {}
            }
        }
    }

    @ViewBuilder
    private func narrow(_ screen: BotLeftOpenScreen) -> some View {
        if screen.canSearch {
            KitSearch(text: $query, label: sidecarText("bot_thr_search"))
            KitFilters(
                options: screen.groups.map { KitOption(id: $0.id, label: BotLeftOpenWords.group($0)) },
                selected: [screen.groupId],
                onToggle: { controller?.search(groupId: $0 == screen.groupId ? "" : $0, words: query) }
            )
        }
        if screen.isNoMatch {
            KitMessage(text: sidecarText("bot_agents_no_match"))
        }
        // where one group's is all there is, the page's own button does it
        let batches = screen.isNarrowed ? [] : screen.groups.filter {
            $0.canDropAll || 1 < $0.finishCount && $0.finishCount < screen.finishCount
        }
        if !batches.isEmpty {
            KitGroup {
                ForEach(batches) { batch($0) }
            }
        }
    }

    /// What can be done with a whole group at once.
    private func batch(_ group: BotLeftOpenScreen.Group) -> some View {
        KitRow(
            title: BotLeftOpenWords.group(group, count: group.canDropAll ? group.count : group.finishCount),
            end: .act(group.canDropAll
                ? KitAction(label: sidecarText("bot_thr_drop")) { controller?.dropAll(groupId: group.id) }
                : KitAction(label: sidecarText("bot_thr_all")) { controller?.finishAll(groupId: group.id) })
        )
    }
}

// MARK: an item

/// One item whole, and what can be done with it.
private struct BotLeftOpenItemPage: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let screen: BotLeftOpenScreen
    let controller: BotLeftOpenController?
    let onPrivacy: () -> Void
    let onDraft: (FileEditorTarget) -> Void

    var body: some View {
        KitScreen(title: sidecarText("bot_thr_title")) {
            if let item = screen.item {
                KitSection {
                    VStack(alignment: .leading, spacing: KitSpace.s) {
                        if item.row.isUntrusted {
                            KitChip(text: sidecarText("bot_thr_untrusted"), tone: .caution)
                        }
                        Text(verbatim: item.row.title)
                            .font(themeManager.currentTheme.kitHeadingFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                            .textSelection(.enabled)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .padding(.horizontal, KitSpace.edge)
                }
                KitSection {
                    KitGroup { KitFacts(facts: BotLeftOpenWords.facts(item)) }
                }
                if !hasActions(item), item.row.closedAt == nil {
                    KitSection {
                        KitMessage(text: sidecarText("sidecar_state_unavailable"), isInCard: true)
                    }
                }
                if item.row.kindId == SdkSidecarLeftOpenProblem {
                    list(item.runIds, title: sidecarText("bot_thr_run_reports", item.row.runCount))
                }
                list(item.paths, title: sidecarText("bot_thr_files"))
            } else {
                KitSection {
                    if screen.isOpening, screen.shown.body == .failed {
                        KitMessage(
                            text: sidecarText("something_went_wrong"),
                            action: KitAction(label: String(localized: "Retry")) { controller?.retry() }
                        )
                    } else if screen.isOpening {
                        KitSkeleton(count: 4)
                    } else {
                        KitMessage(text: sidecarText("bot_thr_gone"))
                    }
                }
            }
        }
        .kitFoot(isShown: screen.item.map(hasActions) ?? false) {
            if let item = screen.item {
                foot(item)
            }
        }
    }

    @ViewBuilder
    private func list(_ lines: [String], title: String) -> some View {
        if !lines.isEmpty {
            KitSection(title: title) {
                LazyVStack(spacing: 0) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        KitCodeRow(text: line)
                            .kitSegment(KitRules.place(index: index, count: lines.count))
                    }
                }
            }
        }
    }

    /// Only what the sdk says: the kind of an item decides nothing.
    private func hasActions(_ item: BotLeftOpenScreen.Item) -> Bool {
        let row = item.row
        return draft(item) != nil || row.canFinish || row.canDrop || row.canRestore || row.pageId == SdkSidecarLeftOpenPagePrivacy
    }

    /// The sdk opens it only while the path still names one file with this
    /// draft, and shows the file otherwise.
    private func draft(_ item: BotLeftOpenScreen.Item) -> FileEditorTarget? {
        guard item.row.pageId == SdkSidecarLeftOpenPageEditor, !item.row.isUntrusted, item.paths.count == 1,
              let path = item.paths.first, !path.isEmpty else { return nil }
        return FileEditorTarget(
            words: path, agentId: path.hasPrefix("ur://") ? "" : item.row.agentId, draftId: item.row.id
        )
    }

    private func foot(_ item: BotLeftOpenScreen.Item) -> some View {
        let row = item.row
        return VStack(spacing: KitSpace.s) {
            if row.canRecommend {
                KitButton(
                    action: KitAction(label: sidecarText("bot_thr_recommended")) { controller?.finishRecommended(row) },
                    isFullWidth: true
                )
            }
            let drop = KitAction(label: sidecarText("bot_thr_drop")) { controller?.drop(row) }
            if let act = act(item), row.canDrop {
                KitButtonPair(secondary: drop, primary: act)
            } else if let act = act(item) {
                KitButton(action: act, weight: .primary, isFullWidth: true)
            } else if row.canDrop {
                KitButton(action: drop, isFullWidth: true)
            }
        }
    }

    private func act(_ item: BotLeftOpenScreen.Item) -> KitAction? {
        let row = item.row
        if let draft = draft(item) {
            return KitAction(label: sidecarText("bot_thr_editor")) { onDraft(draft) }
        }
        if row.pageId == SdkSidecarLeftOpenPagePrivacy {
            return KitAction(label: sidecarText("bot_thr_privacy"), run: onPrivacy)
        }
        if row.canRestore {
            return KitAction(label: sidecarText("bot_thr_restore")) { controller?.restore(row) }
        }
        if row.canFinish {
            return KitAction(label: BotLeftOpenWords.finish(row.kindId)) { controller?.finish(row) }
        }
        return nil
    }
}

// MARK: words

enum BotLeftOpenWords {
    /// In the place of a list with nothing in it. That nothing is left behind
    /// only where the sdk says so, never for want of a row; nil for nothing to
    /// say: unsaved work has a row of its own over it (KeptWaits), and what
    /// isn't known yet is told by nothing.
    static func empty(_ screen: BotLeftOpenScreen) -> String? {
        if screen.isNothingLeft {
            return sidecarText("bot_thr_zero")
        }
        return screen.keptId == SdkSidecarLeftOpenKeptUnread ? sidecarText("bot_thr_kept_unread") : nil
    }

    static func group(_ group: BotLeftOpenScreen.Group) -> String {
        self.group(group, count: group.count)
    }

    static func group(_ group: BotLeftOpenScreen.Group, count: Int) -> String {
        let name: String
        switch group.kindId {
        case SdkSidecarLeftOpenWaiting: name = sidecarText("bot_thr_waiting")
        case SdkSidecarLeftOpenOthers: name = sidecarText("bot_thr_others")
        case SdkSidecarLeftOpenClosed: name = sidecarText("bot_thr_closed")
        case SdkSidecarLeftOpenDropped: name = sidecarText("bot_thr_dropped")
        case SdkSidecarLeftOpenBacklog: name = sidecarText("bot_thr_backlog", sidecarName(group.repository))
        default: name = group.repository.isEmpty ? sidecarText("plan_other") : group.repository
        }
        return sidecarText("bot_sessions_group_count", name, count)
    }

    /// What it is besides open.
    static func state(_ stateId: String) -> String? {
        switch stateId {
        case SdkSidecarLeftOpenStateFinishing: return sidecarText("bot_thr_finishing")
        case SdkSidecarLeftOpenStateGone: return sidecarText("bot_thr_lost")
        default: return nil
        }
    }

    /// What became of a waiting action that the person dropped, by the core's
    /// name for it. One that had begun by then was not taken back, and one of
    /// a device that is away may have begun.
    static func closed(_ row: BotLeftOpenScreen.Row) -> String? {
        if row.isDropUnconfirmed { return sidecarText("bot_thr_drop_unconfirmed") }
        switch row.closedById {
        case "taken_back": return sidecarText("bot_thr_drop_taken")
        case "started": return sidecarText("bot_thr_drop_late")
        default: return nil
        }
    }

    static func row(_ row: BotLeftOpenScreen.Row) -> String? {
        KitRules.facts([
            row.isUntrusted ? sidecarText("bot_thr_untrusted") : nil,
            state(row.stateId),
            closed(row),
            row.kindId == SdkSidecarLeftOpenProblem ? sidecarText("bot_thr_run_reports", row.runCount) : nil,
            row.branch, row.deviceName, row.fromName,
        ])
    }

    /// A question and a problem are sentences, and work has a name.
    static func titleLines(_ row: BotLeftOpenScreen.Row) -> Int {
        [SdkSidecarLeftOpenQuestion, SdkSidecarLeftOpenProblem].contains(row.kindId) ? 2 : 1
    }

    /// Since when it waits on the person, or when it closed. The dot says that
    /// it has waited too long, so it stands with the time.
    static func end(_ row: BotLeftOpenScreen.Row) -> KitEnd {
        if row.isLate, let since = row.waitsSince {
            return .goStatus(.caution, sidecarWhen(since))
        }
        return .go((row.closedAt ?? row.waitsSince).map { sidecarWhen($0) })
    }

    static func facts(_ item: BotLeftOpenScreen.Item) -> [KitFact] {
        let row = item.row
        let facts: [(String, String?)] = [
            (sidecarText("bot_thr_why"), item.why),
            (String(localized: "Next"), KitRules.facts([state(row.stateId), item.next])),
            (sidecarText("bot_thr_goes_on"), item.standing),
            (sidecarText("bot_agents_closed"), row.closedAt.flatMap {
                KitRules.facts([closed(row) ?? item.closed, sidecarWhen($0)])
            }),
            (sidecarText("bot_thr_restore"), row.canRestore ? row.restoreUntil.map(until) : nil),
            (sidecarText("programs_repository"), row.repository),
            (sidecarText("templates_branch"), row.branch),
            (sidecarText("bot_thr_folder"), item.folder),
            (String(localized: "Device"), row.deviceName),
            (sidecarText("bot_sessions_switch_from"), row.fromName),
        ]
        return facts.compactMap { label, value in
            guard let value, !value.isEmpty else { return nil }
            return KitFact(label: label, value: value)
        } + (row.waitsSince.map {
            [KitFact(label: sidecarText("bot_thr_waiting"), value: sidecarWhen($0), tone: row.isLate ? .caution : .neutral)]
        } ?? [])
    }

    static func until(_ date: Date) -> String {
        sidecarText("bot_thr_until", date.formatted(.dateTime.day().month(.abbreviated)))
    }

    /// The name of its Finish: a question is answered, a problem is fixed.
    static func finish(_ kindId: String) -> String {
        switch kindId {
        case SdkSidecarLeftOpenProblem: return sidecarText("bot_thr_fixed")
        case SdkSidecarLeftOpenQuestion: return sidecarText("bot_thr_reply")
        default: return sidecarText("bot_thr_finish")
        }
    }

    static func verb(_ review: BotLeftOpenReview) -> String {
        switch review.verbId {
        case SdkSidecarLeftOpenDrop: return sidecarText("bot_thr_drop")
        case SdkSidecarLeftOpenRestore: return sidecarText("bot_thr_restore")
        default: return finish(review.kindId)
        }
    }

    /// What came of a decision whose review closed.
    static func outcome(_ outcome: BotLeftOpenScreen.Outcome) -> String {
        guard outcome.id == SdkSidecarLeftOpenOutcomeDone else {
            return KitRules.facts([outcome.title, failure(outcome.id)]) ?? ""
        }
        switch outcome.verbId {
        case SdkSidecarLeftOpenDrop: return sidecarText("bot_thr_done_drop", outcome.title)
        case SdkSidecarLeftOpenRestore: return sidecarText("bot_thr_done_restore", outcome.title)
        default: return sidecarText("bot_thr_done_finish", outcome.title)
        }
    }

    /// Why a decision wasn't made.
    static func failure(_ outcomeId: String) -> String {
        switch outcomeId {
        case SdkSidecarLeftOpenOutcomeChanged: return sidecarText("bot_thr_changed")
        case SdkSidecarLeftOpenOutcomeOffline: return sidecarText("bot_thr_offline")
        case SdkSidecarLeftOpenOutcomeUnknown: return sidecarText("bot_thr_unsure")
        default: return sidecarText("bot_thr_refused")
        }
    }
}
