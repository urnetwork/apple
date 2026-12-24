//
//  BotRunPlanController.swift
//  URnetwork
//
//  What T1 shows of two other screens: how far along its session's run is
//  (DESIGN-UI T26, of the plan T25), and how much the Bot left open (T35).
//  Their own pages have the rest of their controllers.
//

import Foundation
import URnetworkSdk

struct BotRunPlanScreen: SidecarScreenValue {
    var version: Int64 = 0
    var status: BotWorkStatus?
}

/// The plan of one run that this device's harness holds.
final class BotRunPlanController: SidecarScreenController {
    private let plan: SdkSidecarPlanViewController

    init?(_ source: SidecarSource, agentId: String, runId: String) {
        guard let plan = source.sidecar.openRunPlanViewController(source.api, agentId: agentId, runId: runId)
        else { return nil }
        self.plan = plan
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = plan.add(BotRunPlanChanges(changed))
        return { sub?.close() }
    }

    func start() { plan.start() }
    func stop() { plan.stop() }
    func close() { plan.close() }

    func read(after held: BotRunPlanScreen?) -> BotRunPlanScreen? {
        guard let snapshot = plan.getSnapshot(), snapshot.version != held?.version else { return nil }
        return BotRunPlanScreen(version: snapshot.version, status: snapshot.status.map(BotWorkStatus.init))
    }
}

private final class BotRunPlanChanges: NSObject, SdkSidecarPlanListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func planChanged() {
        changed()
    }
}

struct BotLeftOpenCounts: SidecarScreenValue {
    var version: Int64 = 0
    var shown = KitShown.loading
    var openCount = 0
    var questionCount = 0
    var workCount = 0
    var problemCount = 0
    /// something waited on the person for over a week
    var isAmber = false
    /// an SdkSidecarLeftOpenKept* value: whether this device keeps folders with
    /// unsaved work. It holds whatever `shown` says
    var keptId = ""
    /// all of it was read and none of it is there: the one leave to say so,
    /// since the person may wipe the device on it (owner decision 1273)
    var isNothingLeft = false
}

final class BotLeftOpenCountController: SidecarScreenController {
    private let leftOpen: SdkSidecarLeftOpenViewController

    init?(_ source: SidecarSource) {
        guard let leftOpen = source.sidecar.openLeftOpenViewController(source.api) else { return nil }
        self.leftOpen = leftOpen
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = leftOpen.add(BotLeftOpenChanges(changed))
        return { sub?.close() }
    }

    func start() { leftOpen.start() }
    func stop() { leftOpen.stop() }
    func close() { leftOpen.close() }

    func read(after held: BotLeftOpenCounts?) -> BotLeftOpenCounts? {
        guard let snapshot = leftOpen.getSnapshotSince(held?.version ?? 0) else { return nil }
        return BotLeftOpenCounts(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            openCount: snapshot.openCount,
            questionCount: snapshot.questionCount,
            workCount: snapshot.workCount,
            problemCount: snapshot.problemCount,
            isAmber: snapshot.amber,
            keptId: snapshot.keptId,
            isNothingLeft: snapshot.nothingLeft
        )
    }
}

private final class BotLeftOpenChanges: NSObject, SdkSidecarLeftOpenListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func leftOpenChanged() {
        changed()
    }
}
