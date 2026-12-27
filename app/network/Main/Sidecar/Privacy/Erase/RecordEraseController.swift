//
//  RecordEraseController.swift
//  URnetwork
//
//  Settings > Privacy > Erase from the record, as the sdk's controller has it
//  (sidecar_record_erase_view_controller.go): it finds, counts, erases and
//  checks, and says what came of it.
//

import Foundation
import URnetworkSdk

/// What the page opens with. Only a person's tap leads to one: no link, notice
/// or agent does.
enum RecordEraseTarget: Hashable {
    /// the search for it
    case find
    case session(runId: String)
    /// one message, by its row's run and entries
    case message(runId: String, entryIds: String)
    /// an entry that Privacy flags in the Team's record
    case teamEntry(logId: String, entryId: String)
}

struct RecordEraseScreen: SidecarScreenValue {
    struct Row: Identifiable, Equatable {
        /// what chooses it: a session's run, or an entry's id
        let id: String
        /// an SdkSidecarRecordErase* subject
        let kindId: String
        let label: String
        let deviceName: String
        let lastAt: Date?
        let byteCount: Int64
        let isInUse: Bool
        let isHelper: Bool
    }

    struct Line: Equatable {
        let id: String
        let count: Int
    }

    /// What goes and what stays, as it was counted.
    struct Plan: Equatable {
        /// what a yes to it names
        var revision: Int64 = 0
        /// an SdkSidecarRecordErase* subject
        var subjectId = ""
        var label = ""
        var deviceName = ""
        var lastAt: Date?
        var isTeam = false
        /// an SdkSidecarRecordEraseScope*
        var scopeId = ""
        var canChooseScope = false
        var helperCount = 0
        var isWithHelpers = false
        /// of those that go: what other people wrote, and what was erased before
        var othersCount = 0
        var beforeCount = 0
        var goes: [Line] = []
        var stays: [Line] = []
        var canTakeSession = false
        var canTakeTeam = false
    }

    var version: Int64 = 0
    /// an SdkSidecarRecordEraseStep*
    var stepId = SdkSidecarRecordEraseStepFind
    var shown = KitShown.loading
    var query = ""
    /// an SdkSidecarSessionSearch*
    var searchId = ""
    var rows: [Row] = []
    var moreCount = 0
    /// while it is counted anew, the one before
    var plan: Plan?
    var erasedCount = 0
    var pendingCount = 0
    var leftCount = 0
    /// an SdkSidecarRecordEraseError*, or why a vault or a storage can't be used
    var errorId = ""
    var canErase = false
    var canRetry = false

    /// What the red button says yes to: the plan that is drawn, and only once it
    /// is counted.
    var asked: Plan? { stepId == SdkSidecarRecordEraseStepReview && canErase ? plan : nil }

    /// Back goes to the search, where the page began with it. An erasure under
    /// way isn't gone back from: the page may be left, and it goes on.
    func canGoBack(from target: RecordEraseTarget) -> Bool {
        guard target == .find else { return false }
        switch stepId {
        case SdkSidecarRecordEraseStepFind, SdkSidecarRecordEraseStepErasing, SdkSidecarRecordEraseStepChecking:
            return false
        default:
            return true
        }
    }
}

final class RecordEraseController: SidecarScreenController {
    private let erasing: SdkSidecarRecordEraseViewController

    init?(_ source: SidecarSource, target: RecordEraseTarget) {
        guard let erasing = source.sidecar.openRecordEraseViewController(source.api) else { return nil }
        self.erasing = erasing
        // each only counts what would go
        switch target {
        case .find: break
        case .session(let runId): erasing.openSession(runId)
        case .message(let runId, let entryIds): erasing.openMessage(runId, entryIds: entryIds)
        case .teamEntry(let logId, let entryId): erasing.openTeamEntry(logId, entryId: entryId)
        }
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = erasing.add(RecordEraseChanges(changed))
        return { sub?.close() }
    }

    func start() { erasing.start() }
    func stop() { erasing.stop() }
    func close() { erasing.close() }

    func read(after held: RecordEraseScreen?) -> RecordEraseScreen? {
        guard let snapshot = erasing.getSnapshot(), snapshot.version != held?.version else { return nil }
        let rows: [RecordEraseScreen.Row] = sidecarValues(snapshot.rows?.len(), { snapshot.rows?.get($0) }) {
            .init(
                id: $0.key, kindId: $0.kind, label: $0.label, deviceName: $0.deviceName,
                lastAt: sidecarDate(millis: $0.lastMillis), byteCount: $0.byteCount, isInUse: $0.inUse,
                isHelper: $0.helper
            )
        }
        return RecordEraseScreen(
            version: snapshot.version,
            stepId: snapshot.step,
            shown: KitShown(snapshot.read),
            query: snapshot.query,
            searchId: snapshot.search,
            rows: rows,
            moreCount: snapshot.moreCount,
            plan: snapshot.plan.map { RecordEraseScreen.Plan($0) },
            erasedCount: snapshot.erasedCount,
            pendingCount: snapshot.pendingCount,
            leftCount: snapshot.leftCount,
            errorId: snapshot.errorId,
            canErase: snapshot.canErase,
            canRetry: snapshot.canRetry
        )
    }

    // MARK: what the person does. Each returns at once

    func refresh() { erasing.refresh() }
    func setQuery(_ query: String) { erasing.setQuery(query) }
    func searchAgain() { erasing.searchAgain() }
    func choose(_ row: RecordEraseScreen.Row) { erasing.choose(row.id) }
    func choose(scopeId: String) { erasing.chooseScope(scopeId) }
    func setHelpers(_ isOn: Bool) { erasing.setHelpers(isOn) }
    func takeSession() { erasing.takeSession() }
    func takeTeam() { erasing.takeTeam() }
    func back() { erasing.back() }
    /// The person's yes, to what was drawn. One to an older count does nothing.
    func erase(_ plan: RecordEraseScreen.Plan) { erasing.erase(plan.revision) }
    /// Counts or looks again. It erases nothing.
    func retry() { erasing.retry() }
}

private extension RecordEraseScreen.Plan {
    init(_ plan: SdkSidecarRecordErasePlan) {
        self.init(
            revision: plan.revision,
            subjectId: plan.subject,
            label: plan.label,
            deviceName: plan.deviceName,
            lastAt: sidecarDate(millis: plan.lastMillis),
            isTeam: plan.team,
            scopeId: plan.scopeId,
            canChooseScope: plan.canChooseScope,
            helperCount: plan.helperCount,
            isWithHelpers: plan.withHelpers,
            othersCount: plan.othersCount,
            beforeCount: plan.beforeCount,
            goes: Self.lines(plan.goes),
            stays: Self.lines(plan.stays),
            canTakeSession: plan.canTakeSession,
            canTakeTeam: plan.canTakeTeam
        )
    }

    private static func lines(_ list: SdkSidecarRecordEraseLineList?) -> [RecordEraseScreen.Line] {
        sidecarValues(list?.len(), { list?.get($0) }) { .init(id: $0.id_, count: $0.count) }
    }
}

/// The controller's listener, on an sdk thread.
private final class RecordEraseChanges: NSObject, SdkSidecarRecordEraseListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func recordEraseChanged() {
        changed()
    }
}
