//
//  BotPlanView.swift
//  URnetwork
//
//  The plan of a run (DESIGN-UI T25): what it does now, every step on one
//  list, and the goals before this one. A step with items opens them beside
//  the list or over it (T27).
//

import SwiftUI
import URnetworkSdk

struct BotPlanView: View {
    let of: BotPlanOf
    /// T1 with the run that asks for the person, by the name to say; nil where
    /// it can't be opened from here
    let onRun: ((_ name: String) -> Void)?

    var body: some View {
        SidecarDetailScreen(
            open: { BotPlanController($0, of: of) },
            detailId: { $0.items?.stepId },
            onCloseDetail: { $0.closeStep() }
        ) { screen, controller in
            BotPlanSteps(screen: screen, controller: controller, onRun: onRun)
        } detail: { screen, controller in
            if let items = screen.items {
                BotPlanItems(step: screen.openStep, items: items, controller: controller)
                    // what was looked for is of one step
                    .id(items.stepId)
            }
        }
        // two of these pages, for two runs, have nothing in common
        .environment(\.sidecarPages, nil)
    }
}

private struct BotPlanSteps: View {
    let screen: BotPlanScreen?
    let controller: BotPlanController?
    let onRun: ((_ name: String) -> Void)?

    var body: some View {
        let unavailable = BotPlanWords.unavailable(errorId: screen?.shown.errorId ?? "")
        TimelineView(.everyMinute) { clock in
            KitColumn {
                KitRead(
                    shown: screen?.shown ?? .loading,
                    words: .page(empty: unavailable, failed: unavailable, notAllowed: unavailable),
                    skeletonCount: 6,
                    onRetry: { controller?.retry() }
                ) {
                    if let screen, let status = screen.status {
                        BotPlanNow(screen: screen, status: status, now: clock.date, onRun: onRun)
                        // a run that has said nothing is not a plan of no steps
                        if !screen.hasPlan {
                            KitPageNote(sidecarText("bot_work_no_goal_reported"))
                        }
                        KitFolds(
                            groups: BotPlanWords.groups(screen),
                            totalCount: screen.steps.count,
                            selectedId: screen.items?.stepId
                        ) { step in
                            BotPlanStepRow(step: step, isSelected: step.id == screen.items?.stepId) {
                                controller?.openStep(step)
                            }
                        }
                        if 0 < screen.omittedCount {
                            KitPageNote(sidecarText("programs_plan_omitted"))
                        }
                        BotPlanEarlier(screen: screen) { controller?.loadEarlier() }
                    }
                }
                .padding(.top, screen?.status == nil ? KitSpace.gap(.block) : 0)
            }
        }
        .kitPage(title: sidecarText("programs_plan"))
    }
}

/// Its goal, how far it is, and what it waits for.
private struct BotPlanNow: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let screen: BotPlanScreen
    let status: BotWorkStatus
    let now: Date
    let onRun: ((_ name: String) -> Void)?

    var body: some View {
        KitSection {
            KitGroup {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: KitSpace.xs) {
                        if !status.goal.isEmpty {
                            Text(verbatim: status.goal)
                                .font(themeManager.currentTheme.kitBodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                                .fixedSize(horizontal: false, vertical: true)
                            line(sidecarText("bot_work_reported"))
                        }
                        BotWorkLines(status: status, isPage: true)
                        if screen.isEndUnknown {
                            line(sidecarText("bot_work_final_unknown"))
                        }
                        ForEach(status.waits) { line(BotWorkWords.wait($0, now: now)) }
                        ForEach(screen.holds) { line(BotPlanWords.hold($0)) }
                    }
                    .padding(.horizontal, KitSpace.edge)
                    .padding(.top, KitSpace.m)
                    .padding(.bottom, isAsking ? 0 : KitSpace.m)
                    if isAsking, let onRun {
                        BotNeedsYou(count: status.needsYouCount) { onRun(status.goal) }
                    }
                }
            }
        }
    }

    private var isAsking: Bool { 0 < status.needsYouCount && onRun != nil }

    private func line(_ text: String) -> some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// "3. Port the parser", then its count, what it waits for and what was last
/// said of it.
struct BotPlanStepRow: View {
    let step: BotPlanScreen.Step
    let isSelected: Bool
    let onOpen: () -> Void

    var body: some View {
        KitRow(
            title: sidecarText(
                "programs_plan_step", step.number.formatted(), step.title.isEmpty ? "…" : sidecarName(step.title)
            ),
            supporting: BotPlanWords.step(step),
            end: step.items == nil ? BotPlanWords.end(step.stateId) : .go(BotPlanWords.state(step.stateId)),
            isSelected: isSelected,
            isWhole: true,
            action: step.items == nil ? nil : onOpen
        )
    }
}

/// The goals before this one: read as the person comes to the end of the
/// steps, and nothing is said of them before there is one or a read failed.
private struct BotPlanEarlier: View {
    let screen: BotPlanScreen
    let onMore: () -> Void

    var body: some View {
        if screen.hasEarlier || !screen.earlierGoals.isEmpty {
            // built only once the person is near it
            LazyVStack(alignment: .leading, spacing: 0) {
                if !screen.earlierGoals.isEmpty || screen.earlier == .failed {
                    KitSection(title: sidecarText("plan_earlier_goals")) {
                        KitRows(rows: screen.earlierGoals) { goal in
                            KitRow(
                                title: goal.goal,
                                supporting: KitRules.facts(
                                    goal.counts.map(BotPlanWords.count) + [goal.closedAt.map { sidecarWhen($0) }]
                                ),
                                isWhole: true
                            )
                        }
                    }
                }
                BotMoreRows(edge: screen.earlier, hasMore: screen.hasEarlier, onMore: onMore)
            }
        }
    }
}

// MARK: the items of a step (T27)

/// Every item of one step, by state and by name, read as it scrolls.
struct BotPlanItems: View {
    @State private var query: String

    let step: BotPlanScreen.Step?
    let items: BotPlanScreen.Items
    let controller: BotPlanController?

    init(step: BotPlanScreen.Step?, items: BotPlanScreen.Items, controller: BotPlanController?) {
        self.step = step
        self.items = items
        self.controller = controller
        _query = State(initialValue: items.search)
    }

    var body: some View {
        KitWindowList(
            rows: items.shown.body == .content ? items.rows : SidecarRows(),
            newest: .first,
            failed: String(localized: "Couldn't load. Check your connection and try again."),
            onOlder: { controller?.loadNextItems() },
            onNewer: { controller?.loadPreviousItems() },
            onAtNewest: { controller?.setItemsAtStart($0) }
        ) { item in
            KitRow(
                title: item.name,
                supporting: item.note.isEmpty ? nil : item.note,
                end: BotPlanWords.end(item.stateId),
                isWhole: true
            )
        } head: {
            head
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: step?.title ?? sidecarText("programs_plan"))
        .onChange(of: query) { controller?.searchItems($0) }
    }

    @ViewBuilder
    private var head: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            states
            if items.isElsewhere {
                KitNote(text: sidecarText("programs_plan_elsewhere"))
            } else {
                KitSearch(text: $query, label: sidecarText("programs_plan_search"))
                KitRead(
                    shown: items.shown,
                    words: .page(
                        empty: words.isEmpty
                            ? sidecarText("programs_plan_no_items")
                            : sidecarText("search_none_found", sidecarName(words)),
                        failed: String(localized: "Couldn't load. Check your connection and try again.")
                    ),
                    skeletonCount: 8,
                    onRetry: { controller?.retryItems() }
                ) {}
            }
        }
    }

    private var words: String { items.search.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Which part of the step it is, as cells where the names are here, and
    /// how many are in each state.
    @ViewBuilder
    private var states: some View {
        let counts = step?.items ?? []
        let selected: Set<String> = items.stateId.isEmpty ? [] : [items.stateId]
        let onState = { (stateId: String) in controller?.setItemsState(stateId == items.stateId ? "" : stateId) }
        if !items.isElsewhere, !items.cells.isEmpty || items.shown.body == .skeleton {
            BotPlanCells(items: items, onCount: { controller?.setItemsCellCount($0) }) {
                controller?.setItemsCell($0)
            }
            if 1 < counts.count {
                KitFilters(
                    options: counts.map {
                        KitOption(
                            id: $0.id,
                            label: [BotPlanWords.state($0.id), $0.count.formatted()].joined(separator: " ")
                        )
                    },
                    selected: selected,
                    onToggle: { onState($0) }
                )
            }
        } else if 1 < counts.count {
            KitCounts(
                counts: counts.map {
                    KitCount(
                        id: $0.id, label: BotPlanWords.state($0.id), count: Int($0.count),
                        tone: BotPlanWords.tone($0.id)
                    )
                },
                selected: selected,
                onToggle: { onState($0) }
            )
        }
    }
}

/// The whole list as cells, each a run of its items in the color of the one
/// that needs a look first. A tap shows one cell's items alone, and another
/// tap all of them. It keeps its height until the cells are read.
private struct BotPlanCells: View {
    let items: BotPlanScreen.Items
    let onCount: (Int) -> Void
    /// -1 for all
    let onCell: (Int) -> Void

    var body: some View {
        GeometryReader { strip in
            HStack(spacing: 0) {
                ForEach(Array(BotPlanWords.cells(items).enumerated()), id: \.offset) { index, cell in
                    let isSelected = index == items.cell
                    Button { onCell(isSelected ? -1 : index) } label: {
                        RoundedRectangle(cornerRadius: KitRadius.small)
                            .fill(BotPlanWords.color(cell.stateId))
                            // the one that is open stands out by its height,
                            // not by its color alone
                            .frame(height: isSelected ? KitSpace.xxl : KitSpace.l)
                            .padding(.horizontal, KitSpace.hairline)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: cell.spoken))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            // each wide enough to touch
            .onAppear { onCount(count(strip.size.width)) }
            .onChange(of: count(strip.size.width), perform: onCount)
        }
        .frame(height: KitSpace.target)
    }

    private func count(_ width: CGFloat) -> Int { max(1, Int(width / KitSpace.target)) }
}

// MARK: its words

enum BotPlanWords {
    /// A cell with what it says: "120–180 · Failed".
    struct Cell {
        let stateId: String
        let spoken: String
    }

    /// The sdk's groups. With a deadline, what belongs to the first pass and
    /// what is for after it, in the order of the plan.
    static func groups(_ screen: BotPlanScreen) -> [KitFoldGroup<BotPlanScreen.Step>] {
        if screen.steps.contains(where: \.isLater) {
            let steps = screen.steps.sorted { $0.number < $1.number }
            return [
                KitFoldGroup(
                    id: "first", title: sidecarText("bot_deadline_first"), rows: steps.filter { !$0.isLater },
                    isUrgent: true
                ),
                KitFoldGroup(id: "later", title: sidecarText("bot_deadline_later"), rows: steps.filter(\.isLater)),
            ]
        }
        return screen.groups.map {
            KitFoldGroup(id: $0.id, title: group($0.id), rows: $0.steps, isUrgent: urgent.contains($0.id))
        }
    }

    private static let urgent = [SdkSidecarPlanAll, SdkSidecarPlanNow, SdkSidecarPlanNext, SdkSidecarPlanFailed]

    private static func group(_ groupId: String) -> String {
        switch groupId {
        case SdkSidecarPlanAll: return sidecarText("programs_plan_steps")
        case SdkSidecarPlanNow: return sidecarText("programs_plan_now")
        case SdkSidecarPlanNext: return sidecarText("programs_plan_next")
        case SdkSidecarPlanTodo: return state(SdkSidecarWorkStepTodo)
        case SdkSidecarPlanFailed: return state(SdkSidecarWorkStepFailed)
        case SdkSidecarPlanDone: return state(SdkSidecarWorkStepDone)
        case SdkSidecarPlanSkipped: return state(SdkSidecarWorkStepSkipped)
        default: return sidecarText("plan_other")
        }
    }

    static func state(_ stateId: String) -> String {
        switch stateId {
        case SdkSidecarWorkStepTodo, SdkSidecarWorkStepDoing, SdkSidecarWorkStepBlocked, SdkSidecarWorkStepDone,
             SdkSidecarWorkStepFailed, SdkSidecarWorkStepSkipped:
            return BotRunWords.step(stateId)
        default: return sidecarText("plan_other")
        }
    }

    /// A state's word, and a mark where the state has one.
    static func end(_ stateId: String) -> KitEnd {
        let word = state(stateId)
        switch stateId {
        case SdkSidecarWorkStepDoing: return .status(.working, word)
        case SdkSidecarWorkStepBlocked: return .status(.waiting, word)
        case SdkSidecarWorkStepDone: return .status(.good, word)
        case SdkSidecarWorkStepFailed: return .status(.failed, word)
        default: return .value(word)
        }
    }

    static func tone(_ stateId: String) -> KitTone {
        switch stateId {
        case SdkSidecarWorkStepFailed: return .danger
        case SdkSidecarWorkStepBlocked: return .caution
        case SdkSidecarWorkStepDoing: return .info
        case SdkSidecarWorkStepDone: return .good
        default: return .neutral
        }
    }

    static func color(_ stateId: String) -> Color {
        stateId == SdkSidecarWorkStepSkipped ? ThemePalette.borderEmphasisColor : tone(stateId).markColor
    }

    /// The facts of a step under its title.
    static func step(_ step: BotPlanScreen.Step) -> String? {
        KitRules.facts([
            step.count.map(count),
            step.blockedBy.isEmpty
                ? nil : "\(sidecarText("bot_work_step_blocked")): \(sidecarName(step.blockedBy))",
            step.afterNumbers.isEmpty
                ? nil : [
                    sidecarText("plan_after"),
                    step.afterNumbers.map { $0.formatted() }.formatted(.list(type: .and, width: .narrow)),
                ].joined(separator: " "),
            step.isCritical ? sidecarText("plan_critical_path") : nil,
            step.isSkeleton ? sidecarText("programs_plan_skeleton") : nil,
            step.estimateMinutes == 0 ? nil : BotWorkWords.duration(seconds: step.estimateMinutes * 60),
            step.note,
        ])
    }

    /// "112 of 400 files".
    private static func count(_ count: BotPlanScreen.Step.Count) -> String {
        let counted = sidecarText("program_status_progress_count", count.finished.formatted(), count.total.formatted())
        return count.unit.isEmpty
            ? counted : sidecarText("program_status_count_with_unit", counted, sidecarName(count.unit))
    }

    /// Why there is no plan to show, and what brings it where something does.
    static func unavailable(errorId: String) -> String {
        switch errorId {
        case SdkSidecarPlanRunNotHere: return sidecarText("bot_work_not_here")
        // the sdk has no constant for it yet: an older device that sends no plan
        // before the agent changes it
        case "not_known": return sidecarText("bot_work_not_known")
        default: return sidecarText("bot_work_unavailable")
        }
    }

    /// "Done (12)".
    static func count(_ count: BotPlanScreen.StateCount) -> String {
        sidecarText("bot_sessions_group_count", state(count.id), Int(count.count))
    }

    /// Something set aside until an approval, or a job that runs on.
    static func hold(_ hold: BotPlanScreen.Hold) -> String {
        KitRules.facts([
            hold.isParked ? sidecarText("bot_wait_parked") : sidecarText("bot_wait_job"), hold.tool, hold.on,
        ]) ?? ""
    }

    static func cells(_ items: BotPlanScreen.Items) -> [Cell] {
        var before: Int64 = 0
        return items.cells.map { cell in
            let first = (before + 1).formatted()
            before += cell.count
            let range = cell.count == 1 ? first : "\(first)–\(before.formatted())"
            return Cell(stateId: cell.stateId, spoken: KitRules.facts([range, state(cell.stateId)]) ?? range)
        }
    }
}
