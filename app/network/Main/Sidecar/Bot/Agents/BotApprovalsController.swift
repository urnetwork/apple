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
        /// what is asked, as the decision signs it, nil for nothing to decide on
        let request: PendingApproval?
        /// its run read content from outside
        let isTainted: Bool
        /// the decision is on its way
        let isDeciding: Bool
        /// what came of the last one, an SdkSidecarApprovalsOutcome*, and the
        /// core's own line for one it refused
        let outcomeId: String
        let outcomeText: String
        /// why the person's storage can't take one that was refused, an
        /// SdkSidecarVault* or SdkSidecarStorage* value
        var outcomeReasonId = ""
        /// why the person's check did not pass, an SdkSidecarPresenceKey*
        var outcomePresenceId = ""
        /// why this Mac was not unlocked for it, an SdkSidecarUnlock*
        var outcomeUnlockId = ""
        /// the person's other devices that can decide it, and whether there are
        /// more. Nobody knows whether one of them is on
        var devices: [String] = []
        var hasMoreDevices = false

        /// Approve is there, though it may wait for something of the person's
        var offersApprove: Bool { request?.offersApprove ?? false }
        var canApprove: Bool { request?.canApprove ?? false }
        var mailSession: Bool { request?.mailSession ?? false }
        var canDeny: Bool { request?.canDeny ?? false }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// the agent they are of, "" for every agent
    var agentId = ""
    /// newest first. A result that didn't pass its review isn't among them:
    /// it is decided on its own card (T71)
    var approvals: [Approval] = []
    var waitingCount = 0
    /// some were not read yet, as while a device catches up: never that
    /// nothing waits
    var isUnread = false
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
            waitingCount: Int(snapshot.waitingCount),
            isUnread: snapshot.requestsUnread
        )
    }

    // MARK: what the person does. Each returns at once

    func setAgent(_ agentId: String) { approvals.setAgent(agentId) }
    func retry() { approvals.retry() }
    func approve(_ approval: BotApprovalsScreen.Approval) {
        approvals.decide(approval.id, version: approval.version, decision: SdkSidecarDecisionApprove)
    }
    func sendForSession(_ approval: BotApprovalsScreen.Approval) {
        guard approval.mailSession, approval.canApprove else { return }
        approvals.decide(approval.id, version: approval.version, decision: SdkSidecarDecisionMailSession)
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
        request = approval.detail.map(PendingApproval.init)
        isTainted = approval.tainted
        isDeciding = !approval.decidingId.isEmpty
        outcomeId = approval.outcomeId
        outcomeText = approval.outcomeText
        outcomeReasonId = approval.outcomeReasonId
        outcomePresenceId = approval.outcomePresenceId
        outcomeUnlockId = approval.outcomeUnlockId
        devices = approval.answerDevices.map(sidecarStrings) ?? []
        hasMoreDevices = approval.answerDevicesMore
    }
}
