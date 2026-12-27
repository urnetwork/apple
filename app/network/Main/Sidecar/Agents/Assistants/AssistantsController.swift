//
//  AssistantsController.swift
//  URnetwork
//
//  Assistants from outside URnetwork, such as Claude, that use the person's
//  network through a computer of theirs (C15), over the sdk's
//  SidecarAssistantsViewController. It is off until the person turns it on,
//  and each assistant gets in by a request under Approvals.
//

import Foundation
import URnetworkSdk

struct AssistantsScreen: SidecarScreenValue {
    typealias Approval = LastingApprovalsScreen.Approval

    struct Here: Equatable {
        /// an SdkSidecarAssistants* state
        var stateId = ""
        /// an SdkSidecarAssistantsRefused*, "" where this computer can serve
        var refusalId = ""
        /// what the person gives the assistant, "" while it isn't known
        var address = ""
        var windowEndsAt: Date?
        /// requests that wait for an answer under Approvals
        var waitingCount: Int64 = 0
        var canTurnOn = false
        var canTurnOff = false
        var canConnect = false
    }

    struct Computer: Identifiable {
        let id: String
        let name: String
        let address: String
    }

    /// The question before the switch is changed or an assistant removed.
    struct Review: Identifiable {
        /// what the answer names
        let id: String
        /// an SdkSidecarAssistantsAct*
        let actId: String
        let assistantCount: Int64
        let assistant: Approval?
    }

    struct Notice {
        /// an SdkSidecarAssistantsNotice*
        let id: String
        /// an SdkSidecarStandingOutcome*, of a removal
        let outcomeId: String
        let assistant: Approval?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var here = Here()
    var computers: [Computer] = []
    var isComputersUnread = false
    /// those that are let in, on any computer
    var assistants: [Approval] = []
    var isAssistantsUnread = false
    /// what runs for the switch, an SdkSidecarAssistantsAct*, "" for nothing
    var actId = ""
    var review: Review?
    var notice: Notice?
}

final class AssistantsController: SidecarScreenController {
    private let assistants: SdkSidecarAssistantsViewController

    init?(_ source: SidecarSource) {
        guard let assistants = source.sidecar.openAssistantsViewController(source.api) else { return nil }
        self.assistants = assistants
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = assistants.add(AssistantsChanges(changed))
        return { sub?.close() }
    }

    func start() { assistants.start() }
    func stop() { assistants.stop() }
    func close() { assistants.close() }

    func read(after held: AssistantsScreen?) -> AssistantsScreen? {
        assistants.getSnapshot().map(AssistantsScreen.init)
    }

    // MARK: what the person does. Each returns at once

    func refresh() { assistants.refresh() }
    /// The three ask first: the question comes back in the screen's `review`.
    func askTurnOn() { assistants.askTurnOn() }
    func askTurnOff() { assistants.askTurnOff() }
    func askRemove(_ assistant: AssistantsScreen.Approval) { assistants.askRemove(assistant.id) }
    func confirm(_ review: AssistantsScreen.Review) { assistants.confirm(review.id) }
    func cancelReview() { assistants.cancelReview() }
    /// New assistants' requests are taken for a while.
    func connect() { assistants.connect() }
    func dismissNotice() { assistants.dismissNotice() }
}

/// The controller's listener, on an sdk thread.
private final class AssistantsChanges: NSObject, SdkSidecarAssistantsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func assistantsChanged() { changed() }
}

// MARK: from the sdk's values

private extension AssistantsScreen {
    init(_ snapshot: SdkSidecarAssistantsSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        here = snapshot.here.map {
            Here(
                stateId: $0.stateId, refusalId: $0.refusalId, address: $0.address,
                windowEndsAt: sidecarDate(millis: $0.windowEndMillis), waitingCount: $0.waitingCount,
                canTurnOn: $0.canTurnOn, canTurnOff: $0.canTurnOff, canConnect: $0.canConnect
            )
        } ?? Here()
        computers = sidecarValues(snapshot.computers?.len(), { snapshot.computers?.get($0) }) {
            Computer(id: $0.deviceId, name: $0.deviceName, address: $0.address)
        }
        isComputersUnread = snapshot.computersUnread
        assistants = sidecarValues(snapshot.assistants?.len(), { snapshot.assistants?.get($0) }) { Approval($0) }
        isAssistantsUnread = snapshot.assistantsUnread
        actId = snapshot.actId
        review = snapshot.review.map {
            Review(
                id: $0.revision, actId: $0.actId, assistantCount: $0.assistantCount,
                assistant: $0.assistant.map { Approval($0) }
            )
        }
        notice = snapshot.notice.map {
            Notice(id: $0.id_, outcomeId: $0.outcomeId, assistant: $0.assistant.map { Approval($0) })
        }
    }
}
