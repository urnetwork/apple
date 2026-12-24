//
//  BotApprovalsController.swift
//  URnetwork
//
//  What the agents ask the person to approve, over the sdk's
//  SidecarAgentApprovalsViewController: one agent's beside its run (DESIGN-UI
//  T1), and all of them at the head of the feed (T5).
//

import Foundation
import URnetworkSdk

struct BotApprovalsScreen: SidecarScreenValue {
    /// One request, whole: what the person decides on is every word of it.
    struct Approval: Identifiable {
        let id: String
        /// the request as it is shown, which a decision names
        let version: Int64
        let agentId: String
        let runId: String
        let at: Date?
        let text: String
        /// its run read content from outside
        let isTainted: Bool
        let canApprove: Bool
        let canDeny: Bool
        /// the decision is on its way
        let isDeciding: Bool
        /// what came of the last one, an SdkSidecarApprovalsOutcome*, and the
        /// core's own line for one it refused
        let outcomeId: String
        let outcomeText: String
        /// the person's other devices that can decide it, and whether there are
        /// more. Nobody knows whether one of them is on
        var devices: [String] = []
        var hasMoreDevices = false
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// the agent they are of, "" for every agent
    var agentId = ""
    /// newest first. A result that didn't pass its review isn't among them:
    /// it is decided on its own card (T71)
    var approvals: [Approval] = []
    var waitingCount = 0
}

final class BotApprovalsController: SidecarScreenController {
    private let approvals: SdkSidecarAgentApprovalsViewController

    init?(_ source: SidecarSource) {
        guard let approvals = source.sidecar.openAgentApprovalsViewController(source.api) else { return nil }
        self.approvals = approvals
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = approvals.add(BotApprovalsChanges(changed))
        return { sub?.close() }
    }

    func start() { approvals.start() }
    func stop() { approvals.stop() }
    func close() { approvals.close() }

    func read(after held: BotApprovalsScreen?) -> BotApprovalsScreen? {
        guard let snapshot = approvals.getSnapshot(), snapshot.version != held?.version else { return nil }
        return BotApprovalsScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            agentId: snapshot.agentId,
            approvals: sidecarValues(snapshot.approvals?.len(), { snapshot.approvals?.get($0) }) { approval in
                approval.reviewRunId.isEmpty ? BotApprovalsScreen.Approval(approval) : nil
            }.compactMap { $0 },
            waitingCount: Int(snapshot.waitingCount)
        )
    }

    // MARK: what the person does. Each returns at once

    func setAgent(_ agentId: String) { approvals.setAgent(agentId) }
    func retry() { approvals.retry() }
    func approve(_ approval: BotApprovalsScreen.Approval) {
        approvals.decide(approval.id, version: approval.version, decision: SdkSidecarDecisionApprove)
    }
    func deny(_ approval: BotApprovalsScreen.Approval) {
        approvals.decide(approval.id, version: approval.version, decision: SdkSidecarDecisionDeny)
    }
}

/// The controller's listener, on an sdk thread.
private final class BotApprovalsChanges: NSObject, SdkSidecarAgentApprovalsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func agentApprovalsChanged() {
        changed()
    }
}

private extension BotApprovalsScreen.Approval {
    init(_ approval: SdkSidecarAgentApproval) {
        id = approval.key
        version = approval.version
        agentId = approval.agentId
        runId = approval.runId
        at = sidecarDate(millis: approval.detail?.atMillis ?? 0)
        text = approval.detail?.text ?? ""
        isTainted = approval.tainted
        // a request without its text shows nothing to decide on
        canApprove = approval.detail?.canApprove ?? false
        canDeny = approval.detail?.canDeny ?? false
        isDeciding = !approval.decidingId.isEmpty
        outcomeId = approval.outcomeId
        outcomeText = approval.outcomeText
        devices = approval.answerDevices.map(sidecarStrings) ?? []
        hasMoreDevices = approval.answerDevicesMore
    }
}
