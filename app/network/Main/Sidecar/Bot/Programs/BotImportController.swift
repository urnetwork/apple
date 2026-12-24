//
//  BotImportController.swift
//  URnetwork
//
//  A program from a file (DESIGN-UI T17), and all of what the file holds, as
//  the sdk's controller has it: every word of it is someone else's.
//

import Foundation
import URnetworkSdk

struct BotImportScreen: SidecarScreenValue {
    /// The most an agent may spend, 0 for no limit of that kind.
    struct Budget {
        let runNanoUsd: Int64
        let dayNanoUsd: Int64
        let monthNanoUsd: Int64

        init(_ budget: SdkSidecarProgramBudget) {
            runNanoUsd = budget.runNanoUsd
            dayNanoUsd = budget.dayNanoUsd
            monthNanoUsd = budget.monthNanoUsd
        }
    }

    struct Agent: Identifiable {
        let name: String
        let role: String
        let model: String
        /// the file's model can't be used here: another is chosen
        let needsModel: Bool
        /// it would run on a personal plan
        let needsPlan: Bool
        let chosenModel: String
        /// what the core says of it
        let checkText: String
        let profile: String
        let tools: [String]
        let hasProfileTools: Bool
        /// the ones the file asks for, which it doesn't get
        let droppedTools: [String]
        let fileBudget: Budget?
        let budget: Budget?
        let isBudgetLowered: Bool

        var id: String { name }
    }

    struct File {
        let name: String
        let about: String
        let templateOrigin: String
        let sha256: String
        /// those that need a model first
        let agents: [Agent]
        let models: [String]
        /// the schedule it names, nil for none: it arrives off
        let trigger: String?
        /// the history it carries, nil for none: that stays in the file
        let historyByteCount: Int64?
    }

    var version: Int64 = 0
    var review = BotReview()
    var file: File?
    /// it is a skill or a pack of them, which T56 opens by this digest
    var packSha256 = ""
    /// the program that was added
    var programId = ""
}

final class BotImportController: SidecarScreenController {
    private let program: SdkSidecarProgramImportViewController

    init?(_ source: SidecarSource, path: String) {
        guard let program = source.sidecar.openProgramImportViewController(source.api, path: path) else { return nil }
        self.program = program
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = program.add(BotImportChanges(changed))
        return { sub?.close() }
    }

    func start() { program.start() }
    func stop() { program.stop() }
    func close() { program.close() }

    func read(after held: BotImportScreen?) -> BotImportScreen? {
        guard let snapshot = program.getSnapshot() else { return nil }
        return BotImportScreen(
            version: snapshot.version,
            review: BotReview(snapshot.review),
            file: snapshot.import.map(BotImportScreen.File.init),
            packSha256: snapshot.packSha256,
            programId: snapshot.programId
        )
    }

    // MARK: what the person does. Each returns at once

    /// Reads the file again.
    func review() { program.review() }
    func setModel(_ review: BotReview, agent: String, _ model: String) {
        program.setModel(review.version, agent: agent, model: model)
    }
    func add(_ reviewVersion: Int64) { program.add(reviewVersion) }
}

private final class BotImportChanges: NSObject, SdkSidecarProgramImportListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func programImportChanged() {
        changed()
    }
}

private extension BotImportScreen.File {
    init(_ file: SdkSidecarProgramImport) {
        self.init(
            name: file.name,
            about: file.description,
            templateOrigin: file.templateOrigin,
            sha256: file.sha256,
            agents: sidecarValues(file.agents?.len(), { file.agents?.get($0) }) {
                .init(
                    name: $0.name, role: $0.role, model: $0.model, needsModel: $0.needsModel, needsPlan: $0.needsPlan,
                    chosenModel: $0.chosenModel, checkText: $0.checkText, profile: $0.profile,
                    tools: $0.tools.map(sidecarStrings) ?? [], hasProfileTools: $0.profileTools,
                    droppedTools: $0.droppedTools.map(sidecarStrings) ?? [],
                    fileBudget: $0.fileBudget.map(BotImportScreen.Budget.init),
                    budget: $0.budget.map(BotImportScreen.Budget.init), isBudgetLowered: $0.budgetLowered
                )
            },
            models: file.models.map(sidecarStrings) ?? [],
            trigger: file.hasSchedule ? file.trigger : nil,
            historyByteCount: file.hasHistory ? file.historyByteCount : nil
        )
    }
}
