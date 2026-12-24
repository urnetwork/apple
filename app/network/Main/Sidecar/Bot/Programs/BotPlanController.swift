//
//  BotPlanController.swift
//  URnetwork
//
//  The plan of a run (DESIGN-UI T25) and the items of one of its steps (T27),
//  as the sdk's plan controller has them: the steps in their groups, the goals
//  before this one, and of a long step only the items that show.
//

import Foundation
import URnetworkSdk

struct BotPlanScreen: SidecarScreenValue {
    struct Step: Identifiable {
        struct Count {
            let finished: Int64
            let total: Int64
            let unit: String
        }

        let id: String
        /// an SdkSidecarPlan* group
        let groupId: String
        let number: Int
        /// an SdkSidecarWorkStep*
        let stateId: String
        let title: String
        /// the last thing the agent said of it
        let note: String
        let afterNumbers: [Int]
        let isCritical: Bool
        let blockedBy: String
        /// for after the first pass
        let isLater: Bool
        let isSkeleton: Bool
        let estimateMinutes: Int64
        let count: Count?
        /// how many of its items are in each state, nil for no items to open
        let items: [StateCount]?
    }

    struct StateCount: Identifiable {
        /// an SdkSidecarWorkStep*
        let id: String
        let count: Int64
    }

    struct Group: Identifiable {
        /// an SdkSidecarPlan* group
        let id: String
        let steps: [Step]
    }

    /// Something an agent of it holds or waits for.
    struct Hold: Identifiable {
        let id: String
        let isParked: Bool
        let tool: String
        let on: String
    }

    struct EarlierGoal: Identifiable {
        let id: String
        let goal: String
        let closedAt: Date?
        let counts: [StateCount]
    }

    /// The items of the step that is open.
    struct Items {
        struct Item: SidecarRow {
            let id: String
            let version: Int64
            let stateId: String
            let name: String
            let note: String
        }

        /// A run of items, in the state of the one that needs a look first.
        struct Cell {
            let stateId: String
            let count: Int64
        }

        let stepId: String
        var shown: KitShown
        var stateId: String
        var search: String
        var cells: [Cell]
        /// the one whose items are shown, -1 for all
        var cell: Int
        /// they are on another device, which only says how many there are
        var isElsewhere: Bool
        var rows = SidecarRows<Item>()
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var status: BotWorkStatus?
    /// the run told of a plan: one that has said nothing isn't a plan of no
    /// steps
    var hasPlan = false
    var steps: [Step] = []
    var groups: [Group] = []
    /// steps of a very long plan that aren't here
    var omittedCount: Int64 = 0
    var holds: [Hold] = []
    var isEndUnknown = false
    var earlierGoals: [EarlierGoal] = []
    var hasEarlier = false
    var earlier = SidecarEdgeState.idle
    var items: Items?

    var openStep: Step? { items.flatMap { items in steps.first { $0.id == items.stepId } } }
    /// it has something to open beside it
    var hasItems: Bool { steps.contains { $0.items != nil } }
}

/// Whose plan it is.
enum BotPlanOf: Hashable {
    case program(programId: String, runId: String)
    /// a run that this device's harness holds
    case run(agentId: String, runId: String)
}

final class BotPlanController: SidecarScreenController {
    private let plan: SdkSidecarPlanViewController

    init?(_ source: SidecarSource, of: BotPlanOf) {
        let plan: SdkSidecarPlanViewController?
        switch of {
        case .program(let programId, let runId):
            plan = source.sidecar.openProgramPlanViewController(source.api, programId: programId, runId: runId)
        case .run(let agentId, let runId):
            plan = source.sidecar.openRunPlanViewController(source.api, agentId: agentId, runId: runId)
        }
        guard let plan else { return nil }
        self.plan = plan
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = plan.add(BotPlanChanges(changed))
        return { sub?.close() }
    }

    func start() { plan.start() }
    func stop() { plan.stop() }
    func close() { plan.close() }

    func read(after held: BotPlanScreen?) -> BotPlanScreen? {
        sidecarRead(after: held, from: BotPlanScreen(), since: plan.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.status = snapshot.status.map(BotWorkStatus.init)
            next.hasPlan = snapshot.hasPlan
            next.steps = sidecarValues(snapshot.steps?.len(), { snapshot.steps?.get($0) }, BotPlanScreen.Step.init)
            next.groups = Self.groups(of: next.steps, snapshot.groups)
            next.omittedCount = snapshot.omittedCount
            next.holds = sidecarValues(snapshot.holds?.len(), { snapshot.holds?.get($0) }) {
                .init(id: $0.key, isParked: $0.parked, tool: $0.tool, on: $0.on)
            }
            next.isEndUnknown = snapshot.endUnknown
            next.earlierGoals = sidecarValues(snapshot.earlierGoals?.len(), { snapshot.earlierGoals?.get($0) }) {
                .init(
                    id: $0.key, goal: $0.goal, closedAt: sidecarDate(millis: $0.closedAtMillis),
                    counts: BotPlanScreen.StateCount.all($0.counts)
                )
            }
            next.hasEarlier = snapshot.hasEarlier
            next.earlier = SidecarEdgeState(name: snapshot.earlierRead)
            return Self.apply(snapshot.items, to: &next)
        }
    }

    /// The steps lie in the order of the groups, so each group is the next
    /// ones of them.
    private static func groups(
        of steps: [BotPlanScreen.Step], _ groups: SdkSidecarPlanGroupList?
    ) -> [BotPlanScreen.Group] {
        var start = 0
        return sidecarValues(groups?.len(), { groups?.get($0) }) { group in
            let end = min(start + group.count, steps.count)
            defer { start = end }
            return .init(id: group.id_, steps: Array(steps[start..<end]))
        }
    }

    /// The items keep their rows from one read to the next while the same step
    /// is open.
    private static func apply(_ items: SdkSidecarPlanItems?, to next: inout BotPlanScreen) -> Bool {
        guard let items else {
            next.items = nil
            return true
        }
        var rows = SidecarRows<BotPlanScreen.Items.Item>()
        if let held = next.items, held.stepId == items.stepKey {
            rows = held.rows
        }
        let applies = rows.apply(items.list) { index in
            items.rows?.get(index).map {
                .init(id: $0.key, version: $0.version, stateId: $0.state, name: $0.name, note: $0.note)
            }
        }
        next.items = .init(
            stepId: items.stepKey,
            shown: KitShown(items.read),
            stateId: items.state,
            search: items.search,
            cells: sidecarValues(items.cells?.len(), { items.cells?.get($0) }) {
                .init(stateId: $0.state, count: $0.count)
            },
            cell: Int(items.cell),
            isElsewhere: items.elsewhere,
            rows: rows
        )
        return applies
    }

    // MARK: what the person does. Each returns at once

    func retry() { plan.refresh() }
    func loadEarlier() { plan.loadEarlier() }
    func openStep(_ step: BotPlanScreen.Step) { plan.openStep(step.id) }
    func closeStep() { plan.closeStep() }
    func retryItems() { plan.refreshItems() }
    /// "" for every state
    func setItemsState(_ stateId: String) { plan.setItemsState(stateId) }
    func searchItems(_ words: String) { plan.setItemsSearch(words) }
    /// One cell's items alone, -1 for all.
    func setItemsCell(_ index: Int) { plan.setItemsCell(Int64(index)) }
    /// How many cells fit beside each other.
    func setItemsCellCount(_ count: Int) { plan.setItemsCellCount(Int64(count)) }
    func loadNextItems() { plan.loadNextItems() }
    func loadPreviousItems() { plan.loadPreviousItems() }
    func setItemsAtStart(_ isAtStart: Bool) { plan.setItemsAtStart(isAtStart) }
}

private final class BotPlanChanges: NSObject, SdkSidecarPlanListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func planChanged() {
        changed()
    }
}

// MARK: the sdk's values as this app's

private extension BotPlanScreen.Step {
    init(_ step: SdkSidecarPlanStep) {
        self.init(
            id: step.key,
            groupId: step.group,
            number: step.number,
            stateId: step.state,
            title: step.title,
            note: step.note,
            afterNumbers: step.after.map { list in (0..<list.len()).map { Int(list.get($0)) } } ?? [],
            isCritical: step.critical,
            blockedBy: step.blockedBy,
            isLater: step.later,
            isSkeleton: step.skeleton,
            estimateMinutes: step.estimateMinutes,
            count: step.hasCount ? .init(finished: step.finished, total: step.total, unit: step.unit) : nil,
            items: step.hasItems ? BotPlanScreen.StateCount.all(step.items) : nil
        )
    }
}

private extension BotPlanScreen.StateCount {
    /// What needs a look first, then what goes on, and what is over last.
    static func all(_ counts: SdkSidecarPlanCounts?) -> [Self] {
        guard let counts else { return [] }
        return [
            Self(id: SdkSidecarWorkStepFailed, count: counts.failed),
            Self(id: SdkSidecarWorkStepBlocked, count: counts.blocked),
            Self(id: SdkSidecarWorkStepDoing, count: counts.doing),
            Self(id: SdkSidecarWorkStepTodo, count: counts.todo),
            Self(id: SdkSidecarWorkStepDone, count: counts.done),
            Self(id: SdkSidecarWorkStepSkipped, count: counts.skipped),
        ].filter { 0 < $0.count }
    }
}
