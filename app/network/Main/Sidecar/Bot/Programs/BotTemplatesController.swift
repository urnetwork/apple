//
//  BotTemplatesController.swift
//  URnetwork
//
//  The templates of this release (DESIGN-UI T50), one's choices and all it
//  will do before it is installed (T51), and the same for a program's update
//  and its drafts, as the sdk's controller has them.
//

import Foundation
import URnetworkSdk

/// What the page is for.
enum BotTemplatesOf: Hashable {
    case install
    case update(programId: String)
    case drafts(programId: String)
}

struct BotTemplatesScreen: SidecarScreenValue {
    struct Template: Identifiable {
        let id: String
        let name: String
        let release: String
        let summary: String
        let languages: [String]
        /// the tools it installs
        let installs: [String]
        /// a model can draft for it beside its agents
        let canDraft: Bool
        /// it can write a library's first skill instead of measuring what is there
        let canTeach: Bool
    }

    /// Why there is no plan for the repository of the form, and the way out.
    struct RepositoryProblem: Equatable {
        /// an SdkSidecarTemplateRepository*
        let id: String
        /// an SdkSidecarTemplateRepositoryWay*, "" for another repository
        let wayId: String
        /// the connection, the enclave or the repository that it names, as somebody
        /// wrote it; "" for none
        var name = ""
        var other = ""
        /// the repository in Storage whose page is the way, "" for the list
        var repositoryKey = ""
    }

    /// One of the person's own repositories that the template can go into.
    struct OwnRepository: Identifiable, Equatable {
        /// what picks it, which nobody reads
        let id: String
        /// which tells it from every other
        let name: String
    }

    struct Form {
        /// nil while it is read
        let template: Template?
        /// SdkSidecarTemplateInstall, Update or Drafts
        let changeId: String
        let programName: String
        /// as it was typed, "" while one of their own is picked
        let repository: String
        /// of the one that is picked, or that a program is in; "" for none of theirs
        let repositoryName: String
        /// what can be picked, and how the reading of it stands
        let ownRepositories: [OwnRepository]
        let ownRepositoriesShown: KitShown
        /// nil for none, and again once the form changes
        let repositoryProblem: RepositoryProblem?
        let time: BotScheduleTime?
        let hourChoices: [Int64]
        /// "" for no drafts
        let draftModel: String
        /// it writes a first skill for this library, which needs a model
        let isTeaching: Bool
        let library: String
        let needsDraftModel: Bool
        /// SdkSidecarSchedule* values: what the time still needs
        let timeProblemIds: [String]
    }

    /// A command it runs, and the longest it may take.
    struct Check: Identifiable {
        let id: Int
        let tool: String
        let release: String
        let language: String
        let licence: String
        let command: String
        /// a new finding of it holds a branch back
        let isHolding: Bool
        let seconds: Int64
        let sha256: String
    }

    struct File: Identifiable {
        let id: String
        let path: String
        /// an SdkSidecarTemplateFile* value
        let actionId: String
    }

    struct Agent: Identifiable {
        let name: String
        let model: String
        let label: String
        let reviewer: BotProgramScreen.Reviewer

        var id: String { name }
    }

    /// Writing a library's first skill and measuring it.
    struct Teach {
        let library: String
        /// where a pull request would put it
        let skillPaths: [String]
        // its tasks: of merged pull requests, and the person's own
        let minedCount: Int
        let ownCount: Int
        // how they are divided, and how many it takes to measure on
        let draftedFromCount: Int
        let measuredOnCount: Int
        let neededCount: Int
        /// 0 where something stops it
        let runCount: Int
        let costNanoUsd: Int64
        /// it asks once before it spends more, 0 where it won't
        let asksOverNanoUsd: Int64
        /// the folder for tasks of the person's own
        let ownTasksPath: String
        /// files of it that can't be read as a task, so no count holds them
        var unreadTasks: [String] = []
    }

    /// All of what an approval will allow.
    struct Plan {
        let release: String
        let repository: String
        /// of one of the person's own, "" for one on a git host
        var repositoryName = ""
        /// the commit it was read at
        let base: String
        /// the version there is now, "" for a new one
        let previous: String
        /// why it can't be installed, "" where it can
        let blockedId: String
        let languages: [String]
        let unsupported: [String]
        let missingPins: [String]
        let checks: [Check]
        let files: [File]
        let changes: [File]
        let instructions: String
        /// characters in them that draw nothing
        let hiddenCount: Int
        /// it pushes only branches under this
        let prefix: String
        let time: BotScheduleTime?
        let runnerName: String
        /// of a new enclave, 0 for none
        let createNanoUsd: Int64
        let model: String
        let agents: [Agent]
        /// a model can draft for it beside its agents
        let canDraft: Bool
        let draftModel: String
        let draftLabel: String
        let draftNanoUsd: Int64
        let runBudgetNanoUsd: Int64
        let monthBudgetNanoUsd: Int64
        /// nil where it measures what the repository has
        let teach: Teach?
    }

    /// One file's change, opened from the plan.
    struct Change: Identifiable {
        let file: File
        let isLoading: Bool
        let lines: [BotDiffLine]
        let addedCount: Int
        let removedCount: Int

        var id: String { file.id }
    }

    struct Receipt {
        let programId: String
        let branch: String
        /// a pull request in draft is open for it
        let isDraft: Bool
        /// it waits to be read
        let isParked: Bool
        let findingCount: Int64
        /// it waits for an approval on another device
        let isWaiting: Bool
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var templates: [Template] = []
    /// nobody can install one yet: it can be read
    var isNotYet = false
    var form: Form?
    var review = BotReview()
    var plan: Plan?
    var change: Change?
    var receipt: Receipt?
}

final class BotTemplatesController: SidecarScreenController {
    private let templates: SdkSidecarTemplatesViewController

    init?(_ source: SidecarSource, of: BotTemplatesOf) {
        let sidecar = source.sidecar
        let templates: SdkSidecarTemplatesViewController?
        switch of {
        case .install: templates = sidecar.openTemplatesViewController(source.api)
        case .update(let programId):
            templates = sidecar.openTemplateUpdateViewController(source.api, programId: programId)
        case .drafts(let programId):
            templates = sidecar.openTemplateDraftsViewController(source.api, programId: programId)
        }
        guard let templates else { return nil }
        // "" is the enclave's own zone: a schedule here begins in the person's
        templates.setZone(TimeZone.current.identifier)
        self.templates = templates
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = templates.add(BotTemplatesChanges(changed))
        return { sub?.close() }
    }

    func start() { templates.start() }
    func stop() { templates.stop() }
    func close() { templates.close() }

    func read(after held: BotTemplatesScreen?) -> BotTemplatesScreen? {
        guard let snapshot = templates.getSnapshot() else { return nil }
        return BotTemplatesScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            templates: sidecarValues(
                snapshot.templates?.len(), { snapshot.templates?.get($0) }, BotTemplatesScreen.Template.init
            ),
            isNotYet: snapshot.installState == SdkSidecarInstallNotYet,
            form: snapshot.form.map { form in
                .init(
                    template: form.template.map(BotTemplatesScreen.Template.init),
                    changeId: form.change,
                    programName: form.programName,
                    repository: form.repository,
                    repositoryName: form.repositoryName,
                    ownRepositories: sidecarValues(form.repositories?.len(), { form.repositories?.get($0) }) {
                        .init(id: $0.key, name: $0.name)
                    },
                    ownRepositoriesShown: KitShown(form.repositoriesRead),
                    repositoryProblem: form.repositoryProblem.map {
                        .init(
                            id: $0.id_, wayId: $0.wayId, name: $0.name, other: $0.other,
                            repositoryKey: $0.repositoryKey
                        )
                    },
                    time: form.when.map { BotScheduleTime($0) },
                    hourChoices: sidecarNumbers(form.when?.hourChoices),
                    draftModel: form.draftModel,
                    isTeaching: form.teach,
                    library: form.library,
                    needsDraftModel: form.needsDraftModel,
                    timeProblemIds: form.whenProblem.isEmpty ? [] : [form.whenProblem]
                )
            },
            review: BotReview(snapshot.review),
            plan: snapshot.plan.map(BotTemplatesScreen.Plan.init),
            change: snapshot.file.flatMap { change in
                change.file.map {
                    .init(
                        file: BotTemplatesScreen.File($0), isLoading: change.loading,
                        lines: change.lines.map(BotDiffLine.all) ?? [], addedCount: change.addedCount,
                        removedCount: change.removedCount
                    )
                }
            },
            receipt: snapshot.receipt.map {
                .init(
                    programId: $0.programId, branch: $0.branch, isDraft: $0.draft, isParked: $0.parked,
                    findingCount: $0.findingCount, isWaiting: $0.waits
                )
            }
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { templates.refresh() }
    /// A template's choices, "" for the list.
    func choose(_ templateId: String) { templates.choose(templateId) }
    func setRepository(_ text: String) { templates.setRepository(text) }
    func pick(_ repository: BotTemplatesScreen.OwnRepository) { templates.setRepository(repository.id) }
    /// Writing a library's first skill, or measuring what the repository has.
    func setTeach(_ isOn: Bool) { templates.setTeach(isOn) }
    func setLibrary(_ text: String) { templates.setLibrary(text) }
    func setEvery(_ everyId: String) { templates.setEvery(everyId) }
    func setTime(hour: Int, minute: Int) { templates.setTime(hour, minute: minute) }
    func setDay(_ dayId: String, _ isOn: Bool) { templates.setDay(dayId, on: isOn) }
    func setHours(_ hours: Int) { templates.setHours(hours) }

    func review() { templates.review() }
    /// From the plan to the choices.
    func back() { templates.back() }
    // both make the plan again: the model is another recipient, at another price
    func setDraftModel(_ reviewVersion: Int64, _ model: String) { templates.setDraftModel(reviewVersion, model: model) }
    func setReviewer(_ reviewVersion: Int64, model: String, quote: String) {
        templates.setReviewer(reviewVersion, model: model, quote: quote)
    }
    func openFile(_ review: BotReview, _ id: String) { templates.openFile(review.version, key: id) }
    func closeFile() { templates.closeFile() }
    func accept(_ review: BotReview, _ ask: BotReview.Ask, _ isAccepted: Bool) {
        templates.accept(review.version, key: ask.id, accepted: isAccepted)
    }
    func install(_ reviewVersion: Int64) { templates.install(reviewVersion) }
}

private final class BotTemplatesChanges: NSObject, SdkSidecarTemplatesListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func templatesChanged() {
        changed()
    }
}

// MARK: the sdk's values as this app's

private extension BotTemplatesScreen.Template {
    init(_ template: SdkSidecarTemplate) {
        self.init(
            id: template.key, name: template.name, release: template.version, summary: template.summary,
            languages: template.languages.map(sidecarStrings) ?? [],
            installs: template.installs.map(sidecarStrings) ?? [],
            canDraft: template.canDraft,
            canTeach: template.canTeach
        )
    }
}

private extension BotTemplatesScreen.File {
    init(_ file: SdkSidecarTemplateFile) {
        self.init(id: file.key, path: file.path, actionId: file.action)
    }

    static func all(_ list: SdkSidecarTemplateFileList?) -> [Self] {
        sidecarValues(list?.len(), { list?.get($0) }) { Self($0) }
    }
}

private extension BotTemplatesScreen.Teach {
    init(_ teach: SdkSidecarTemplateTeachPlan) {
        self.init(
            library: teach.library, skillPaths: teach.skillPaths.map(sidecarStrings) ?? [],
            minedCount: teach.minedCount, ownCount: teach.ownCount, draftedFromCount: teach.draftedFromCount,
            measuredOnCount: teach.measuredOnCount, neededCount: teach.neededCount, runCount: teach.runCount,
            costNanoUsd: teach.costNanoUsd, asksOverNanoUsd: teach.asksOverNanoUsd,
            ownTasksPath: teach.ownTasksPath,
            unreadTasks: teach.unreadTasks.map(sidecarStrings) ?? []
        )
    }
}

private extension BotTemplatesScreen.Plan {
    init(_ plan: SdkSidecarTemplatePlan) {
        let checks = sidecarValues(plan.checks?.len(), { plan.checks?.get($0) }) { $0 }
        self.init(
            release: plan.template?.version ?? "",
            repository: plan.repository,
            repositoryName: plan.repositoryName,
            base: plan.base,
            previous: plan.previous,
            blockedId: plan.blocked,
            languages: plan.languages.map(sidecarStrings) ?? [],
            unsupported: plan.unsupported.map(sidecarStrings) ?? [],
            missingPins: plan.missingPins.map(sidecarStrings) ?? [],
            checks: checks.enumerated().map { index, check in
                .init(
                    id: index, tool: check.tool, release: check.version, language: check.language,
                    licence: check.licence, command: check.command, isHolding: check.holds, seconds: check.seconds,
                    sha256: check.sha256
                )
            },
            files: BotTemplatesScreen.File.all(plan.files),
            changes: BotTemplatesScreen.File.all(plan.changes),
            instructions: plan.instructions,
            hiddenCount: plan.hiddenCount,
            prefix: plan.prefix,
            time: plan.when.map { BotScheduleTime($0) },
            runnerName: plan.runnerName,
            createNanoUsd: plan.createNanoUsd,
            model: plan.model,
            agents: sidecarValues(plan.agents?.len(), { plan.agents?.get($0) }) {
                .init(
                    name: $0.name, model: $0.model, label: $0.label, reviewer: BotProgramScreen.Reviewer($0)
                )
            },
            canDraft: plan.template?.canDraft ?? false,
            draftModel: plan.draftModel,
            draftLabel: plan.draftLabel,
            draftNanoUsd: plan.draftNanoUsd,
            runBudgetNanoUsd: plan.runBudgetNanoUsd,
            monthBudgetNanoUsd: plan.monthBudgetNanoUsd,
            teach: plan.teach.map(BotTemplatesScreen.Teach.init)
        )
    }
}
