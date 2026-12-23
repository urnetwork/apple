//
//  AgentInstructionsController.swift
//  URnetwork
//
//  The person's own instructions, which every run of theirs starts with, over
//  the sdk's SidecarAgentInstructionsViewController (DESIGN-UI T34).
//

import Foundation
import URnetworkSdk

struct AgentInstructionsScreen: SidecarScreenValue {
    struct Instructions {
        /// what is in force
        let text: String
        /// names it in a save
        let revision: String
        let changedAt: Date?
        /// what the person writes, the text itself until they do
        let draft: String
        let hasDraft: Bool
        let byteCount: Int
        let mostByteCount: Int
        /// the text is newer than what the draft began from
        let hasNewer: Bool
        let canEdit: Bool
        let canSave: Bool
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// nil until they are read
    var instructions: Instructions?
    var isSaving = false
    /// why the last save was not taken, an SdkSidecarAgentInstructions*
    var failedId = ""
}

final class AgentInstructionsController: SidecarScreenController {
    private let instructions: SdkSidecarAgentInstructionsViewController

    init?(_ source: SidecarSource) {
        guard let instructions = source.sidecar.openAgentInstructionsViewController(source.api) else { return nil }
        self.instructions = instructions
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = instructions.add(AgentInstructionsChanges(changed))
        return { sub?.close() }
    }

    func start() { instructions.start() }
    func stop() { instructions.stop() }
    func close() { instructions.close() }

    func read(after held: AgentInstructionsScreen?) -> AgentInstructionsScreen? {
        sidecarRead(after: held, from: AgentInstructionsScreen(), since: instructions.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.instructions = snapshot.instructions.map {
                .init(
                    text: $0.text,
                    revision: $0.revision,
                    changedAt: sidecarDate(millis: $0.changedMillis),
                    draft: $0.draft,
                    hasDraft: $0.hasDraft,
                    byteCount: $0.byteCount,
                    mostByteCount: $0.maxByteCount,
                    hasNewer: $0.hasNewer,
                    canEdit: $0.canEdit,
                    canSave: $0.canSave
                )
            }
            next.isSaving = snapshot.isSaving
            next.failedId = snapshot.failedReason
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func retry() { instructions.retry() }
    func setDraft(_ text: String) { instructions.setDraft(text) }
    func discardDraft() { instructions.discardDraft() }
    /// Replaces the text that was shown, and no newer one.
    func save(_ shown: AgentInstructionsScreen.Instructions) { instructions.save(shown.revision) }
}

/// The controller's listener, on an sdk thread.
private final class AgentInstructionsChanges: NSObject, SdkSidecarAgentInstructionsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func agentInstructionsChanged() {
        changed()
    }
}
