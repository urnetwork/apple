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

    /// One of the person's cloud computers that run now. It has no screen, so any
    /// device of theirs turns it on.
    struct Cloud: Identifiable {
        /// what its buttons name
        let id: String
        let name: String
        let status: Here
        /// what runs for its switch, an SdkSidecarAssistantsAct*, "" for nothing
        let actId: String
    }

    /// The question before the switch is changed or an assistant removed.
    struct Review: Identifiable {
        /// what the answer names
        let id: String
        /// an SdkSidecarAssistantsAct*
        let actId: String
        let assistantCount: Int64
        let assistant: Approval?
        /// the cloud computer that the switch is about, nil for this computer's
        var cloud: Cloud?
        /// an SdkSidecarAssistantsWarning*, "" for none
        var warningId = ""
    }

    struct Notice {
        /// an SdkSidecarAssistantsNotice*
        let id: String
        /// an SdkSidecarStandingOutcome*, of a removal
        let outcomeId: String
        let assistant: Approval?
        /// nil for this computer's
        var cloud: Cloud?
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var here = Here()
    var computers: [Computer] = []
    var isComputersUnread = false
    /// by name, on or off
    var clouds: [Cloud] = []
    var isCloudsUnread = false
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
    /// These ask first: the question comes back in the screen's `review`.
    func askTurnOn() { assistants.askTurnOn() }
    func askTurnOff() { assistants.askTurnOff() }
    func askTurnOn(_ cloud: AssistantsScreen.Cloud) { assistants.askTurn(onCloud: cloud.id) }
    func askTurnOff(_ cloud: AssistantsScreen.Cloud) { assistants.askTurnOffCloud(cloud.id) }
    func askRemove(_ assistant: AssistantsScreen.Approval) { assistants.askRemove(assistant.id) }
    func confirm(_ review: AssistantsScreen.Review) { assistants.confirm(review.id) }
    func cancelReview() { assistants.cancelReview() }
    /// New assistants' requests are taken for a while.
    func connect() { assistants.connect() }
    func connect(_ cloud: AssistantsScreen.Cloud) { assistants.connectCloud(cloud.id) }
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
        here = snapshot.here.map(Here.init) ?? Here()
        computers = sidecarValues(snapshot.computers?.len(), { snapshot.computers?.get($0) }) {
            Computer(id: $0.deviceId, name: $0.deviceName, address: $0.address)
        }
        isComputersUnread = snapshot.computersUnread
        clouds = sidecarValues(snapshot.clouds?.len(), { snapshot.clouds?.get($0) }) { Cloud($0) }
        isCloudsUnread = snapshot.cloudsUnread
        assistants = sidecarValues(snapshot.assistants?.len(), { snapshot.assistants?.get($0) }) { Approval($0) }
        isAssistantsUnread = snapshot.assistantsUnread
        actId = snapshot.actId
        review = snapshot.review.map {
            Review(
                id: $0.revision, actId: $0.actId, assistantCount: $0.assistantCount,
                assistant: $0.assistant.map { Approval($0) }, cloud: $0.cloud.map(Cloud.init), warningId: $0.warningId
            )
        }
        notice = snapshot.notice.map {
            Notice(
                id: $0.id_, outcomeId: $0.outcomeId, assistant: $0.assistant.map { Approval($0) },
                cloud: $0.cloud.map(Cloud.init)
            )
        }
    }
}

private extension AssistantsScreen.Here {
    init(_ here: SdkSidecarAssistantsHere) {
        self.init(
            stateId: here.stateId, refusalId: here.refusalId, address: here.address,
            windowEndsAt: sidecarDate(millis: here.windowEndMillis), waitingCount: here.waitingCount,
            canTurnOn: here.canTurnOn, canTurnOff: here.canTurnOff, canConnect: here.canConnect
        )
    }
}

private extension AssistantsScreen.Cloud {
    init(_ cloud: SdkSidecarAssistantsCloud) {
        self.init(
            id: cloud.key, name: cloud.name, status: cloud.status.map(AssistantsScreen.Here.init) ?? .init(),
            actId: cloud.actId
        )
    }
}
