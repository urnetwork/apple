//
//  BotProgramController.swift
//  URnetwork
//
//  One program (DESIGN-UI T14), and the sheet that is open over it, over the
//  sdk's SidecarProgramViewController.
//

import Foundation
import URnetworkSdk

struct BotProgramScreen: SidecarScreenValue {
    /// An agent of the program.
    struct Node: Identifiable {
        let name: String
        let role: String
        let model: String
        /// an SdkSidecarWorkActivity*
        let activityId: String
        let place: BotProgramPlace?

        var id: String { name }
    }

    /// One agent launches another, or sends it messages.
    struct Edge {
        let from: String
        let to: String
        let isLaunch: Bool
    }

    struct Times {
        /// of what was shown: an act names it
        let key: String
        var nextRunAt: Date?
        var isPaused: Bool
        /// what running at the cheapest time saved in a month, 0 for nothing
        let monthSavingNanoUsd: Int64
        let isOnThisDevice: Bool
        /// it is this device's, which starts none now, so nothing comes next
        var isNotStarting = false
        /// an SdkSidecarScheduleSkipped* value: why the time that was due last
        /// had no run, "" where it had one; and that time
        var skippedId = ""
        var skippedAt: Date?
        /// an SdkSidecarScheduleFailed* value: why the last run failed, "" where
        /// it didn't, and when it was due. The next one comes all the same
        var failedId = ""
        var failedAt: Date?
        /// the last run ended with its app, before it was done
        var isInterrupted = false
        /// an SdkSidecarSchedulePaused* value: what the person has to do before it
        /// runs again, "" where that isn't known
        var pausedId = ""
        /// the removed device that set it up, "" for none, and its name, "" for
        /// not known
        var offDeviceId = ""
        var offDeviceName = ""
    }

    struct Link: Identifiable {
        let id: String
        let host: String
        let hasHistory: Bool
        let createdAt: Date?
        // whom it was made for, and whom the network lets in now, "" for no one:
        // SdkSidecarShare* values
        let audienceId: String
        let audienceNowId: String
        /// whether a device answers it, an SdkSidecarShare* value; "" for one that does
        let warningId: String
        /// the removed device that changed it, which shut it; "" for none
        var offDeviceId = ""
        var offDeviceName = ""
    }

    struct Problem: Identifiable {
        let id: String
        let title: String
        let reason: String
        let runCount: Int
    }

    /// What its agents run on, of the version that is shown.
    struct Models {
        let versionId: String
        // for the picker: the type of task, and the whole choice there is now
        let taskId: String
        let pickId: String
        let worker: String
        let mentor: String
        let fallback: String
        /// nil where it has no such setting
        let isParallel: Bool?
    }

    struct Reviewer {
        /// SdkSidecarReviewerNone, SdkSidecarReviewerAuto or a model
        let reviewerId: String
        let model: String
        /// the reviewer is of the worker's own family
        let isSameFamily: Bool
        /// what two checks of a delivery reserve, 0 where it isn't known
        let holdNanoUsd: Int64
    }

    /// What refining each run costs, and what it shows its provider.
    struct Refine {
        let isOn: Bool
        let model: String
        let label: String
        let disclosure: String
        /// SdkSidecarRefineTermsEstimate for the ones this app has words for
        let termsId: String
        let cost: String
        let approval: String
    }

    /// Why a program doesn't run: a removed device wrote its newest text.
    struct NotChecked {
        struct Text: Identifiable {
            struct Plan: Equatable {
                let agent: String
                let model: String
            }

            /// its version
            let id: String
            var deviceName = ""
            var savedAt: Date?
            /// it has to be trusted again once it is kept
            var isNotChecked = false
            var name = ""
            var about = ""
            /// personal plans that are chosen again with it
            var plans: [Plan] = []
        }

        /// "" where none is known
        var deviceName = ""
        /// empty where the person can't choose here
        var texts: [Text] = []
    }

    struct Page {
        let program: BotProgram
        let about: String
        let isOwner: Bool
        let nodes: [Node]
        let edges: [Edge]
        /// its run that goes on on this device, "" for none
        let hereRunId: String
        let times: Times?
        let links: [Link]
        let problems: [Problem]
        let models: Models?
        let refine: Refine?
        let reviewer: Reviewer?
        let deadlineSeconds: Int64
        let itemDeadlineSeconds: Int64
        let canRun: Bool
        let canStop: Bool
        let canExport: Bool
        let canShare: Bool
        let canSchedule: Bool
        let canUnschedule: Bool
        let canTrust: Bool
        let canRefine: Bool
        /// the template's newer version, "" for none
        let updateVersion: String
        let isUpdateProposal: Bool
        let canSetDrafts: Bool
        let isPartial: Bool
        /// the skill's import that it is, which runs in a room of its own and is
        /// talked to on its own page; "" for every other program
        let importName: String
        /// nil for none
        var notChecked: NotChecked?
    }

    struct Run: SidecarRow {
        let id: String
        let version: Int64
        /// what started it: an agent's name
        let entry: String
        let startedAt: Date?
        let isRunning: Bool
        let status: BotWorkStatus
        /// nil where they aren't known
        let spendNanoUsd: Int64?
        let refinedNanoUsd: Int64?
        /// of the last run without refining, 0 for none
        let plainNanoUsd: Int64
    }

    /// The template's checks in one word, and its pull requests.
    struct Checks {
        struct Pull {
            let name: String
            /// an SdkSidecarTemplateCi*
            let ciId: String
        }

        /// an SdkSidecarTemplateCheck*: the one that needs a look first
        let worstId: String
        let pulls: [Pull]
    }

    struct Form {
        struct Input: Identifiable {
            let name: String
            let prompt: String
            /// an SdkSidecarProgramInput*
            let kindId: String
            let value: String
            let isFit: Bool

            var id: String { name }
        }

        let inputs: [Input]
        let dueAt: Date?
        let isDueFit: Bool
        /// it can be given a time that it must end by
        let hasDue: Bool
        /// where it can start, empty for no choice, and the chosen one's id
        let places: [Place]
        let placeId: String
        /// it has instructions nobody here has read
        let isUntrusted: Bool
        let canStart: Bool

        struct Place: Identifiable {
            /// "" for this device
            let id: String
            let name: String
            let isThisDevice: Bool
        }
    }

    /// Why a run didn't start, and what helps. The names are other people's and
    /// programs' words.
    struct Refusal: Equatable {
        /// an SdkSidecarProgramRunRefused*
        let reasonId: String
        var agent = ""
        var input = ""
        var model = ""
        var place = ""
        /// an SdkSidecarProgramRunWay*, "" for none but starting it again
        var wayId = ""
        var disclosureId = ""
    }

    /// What one agent is told, whole.
    struct Told: Identifiable {
        let name: String
        let role: String
        let model: String
        let instructions: String
        /// characters in it that draw nothing
        let hiddenCount: Int

        var id: String { name }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var page: Page?
    var graph: BotProgramGraph?
    var checks: Checks?
    var hasStatusFailed = false
    /// nil where it isn't known on this device
    var isNotifying: Bool?
    var runCount = 0
    var runs = SidecarRows<Run>()
    /// an SdkSidecarProgramAct* on its way and on what, and the last that failed
    var makingId = ""
    var makingKey = ""
    var failedId = ""
    /// an SdkSidecarProgramSheet*
    var sheetId = SdkSidecarProgramSheetNone
    var form: Form?
    /// of the last start, nil for none
    var refusal: Refusal?
    var review = BotReview()
    /// what each agent is told, nil until it is read
    var told: [Told]?
    /// the refining that is reviewed
    var refine: Refine?
    /// the run that was started here
    var startedRunId = ""
}

final class BotProgramController: SidecarScreenController {
    private let program: SdkSidecarProgramViewController

    init?(_ source: SidecarSource, programId: String) {
        guard let program = source.sidecar.openProgramViewController(source.api, programId: programId) else { return nil }
        self.program = program
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = program.add(BotProgramChanges(changed))
        return { sub?.close() }
    }

    func start() { program.start() }
    func stop() { program.stop() }
    func close() { program.close() }

    func read(after held: BotProgramScreen?) -> BotProgramScreen? {
        sidecarRead(after: held, from: BotProgramScreen(), since: program.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.page = snapshot.page.flatMap(BotProgramScreen.Page.init)
            // a drawing is laid out once for each version of it
            if next.graph?.version != snapshot.graph?.version {
                next.graph = snapshot.graph.flatMap(BotProgramGraph.init)
            }
            next.checks = snapshot.checks.map(BotProgramScreen.Checks.init)
            next.hasStatusFailed = snapshot.statusFailed
            next.isNotifying = snapshot.canNotify ? snapshot.notifies : nil
            next.runCount = snapshot.runCount
            next.makingId = snapshot.making
            next.makingKey = snapshot.makingKey
            next.failedId = snapshot.failed
            next.sheetId = snapshot.sheet
            next.form = snapshot.form.map(BotProgramScreen.Form.init)
            next.refusal = snapshot.refusal.map {
                .init(
                    reasonId: $0.reasonId, agent: $0.agent, input: $0.input, model: $0.model, place: $0.place,
                    wayId: $0.wayId, disclosureId: $0.disclosureId
                )
            }
            next.review = BotReview(snapshot.review)
            next.told = snapshot.trust.map { list in
                sidecarValues(list.len(), list.get) {
                    .init(
                        name: $0.name, role: $0.role, model: $0.model, instructions: $0.instructions,
                        hiddenCount: $0.hiddenCount
                    )
                }
            }
            next.refine = snapshot.refine.map(BotProgramScreen.Refine.init)
            next.startedRunId = snapshot.startedRunId
            return next.runs.apply(snapshot.runsList) { index in
                snapshot.runs?.get(index).flatMap(BotProgramScreen.Run.init)
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func retry() { program.refresh() }
    func loadOlderRuns() { program.loadOlderRuns() }
    /// How many agents fit side by side in the drawing, 0 for no drawing.
    func setGraphColumns(_ count: Int) { program.setGraphColumns(Int64(count)) }
    /// Draws more of the agents that are folded under one.
    func openGraphFold(_ name: String) { program.openGraphFold(name) }

    func setFavorite(_ isFavorite: Bool) { program.setFavorite(isFavorite) }
    /// Only its agents on this device.
    func stopProgram() { program.stopProgram() }
    func unschedule(_ times: BotProgramScreen.Times) { program.unschedule(times.key) }
    func revoke(_ link: BotProgramScreen.Link) { program.revoke(link.id) }
    /// Leaves a link that is for any account to the network's own members, for good.
    func narrow(_ link: BotProgramScreen.Link) { program.narrow(link.id) }
    func setParallel(_ models: BotProgramScreen.Models, _ isParallel: Bool) {
        program.setParallelAttempts(models.versionId, parallel: isParallel)
    }
    func setNotifying(_ isNotifying: Bool) { program.setNotifies(isNotifying) }

    // of the sheets
    func openRun() { program.openRun() }
    func setInput(_ name: String, _ value: String) { program.setInput(name, value: value) }
    /// Nil for the program's own deadline.
    func setDue(_ at: Date?) { program.setDueAtMillis(at.map { Int64($0.timeIntervalSince1970 * 1000) } ?? 0) }
    /// Where it starts, "" for this device.
    func pickPlace(_ place: BotProgramScreen.Form.Place) { program.pickPlace(place.id) }
    func startRun() { program.startRun() }
    func reviewTrust() { program.reviewTrust() }
    func keepText(_ version: String) { program.keepText(version) }
    func reviewRefine(_ isOn: Bool, model: String) { program.reviewRefine(isOn, model: model) }
    /// Does what the review of this version shows.
    func confirm(_ reviewVersion: Int64) { program.confirm(reviewVersion) }
    func closeSheet() { program.closeSheet() }
}

/// The controller's listener, on an sdk thread.
private final class BotProgramChanges: NSObject, SdkSidecarProgramChangeListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func programChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension BotProgramScreen.Page {
    init?(_ page: SdkSidecarProgramPage) {
        guard let program = page.row.flatMap(BotProgram.init) else { return nil }
        self.init(
            program: program,
            about: page.description,
            isOwner: page.isOwner,
            nodes: sidecarValues(page.nodes?.len(), { page.nodes?.get($0) }) {
                .init(
                    name: $0.name, role: $0.role, model: $0.model, activityId: $0.activity,
                    place: $0.place.map(BotProgramPlace.init)
                )
            },
            edges: sidecarValues(page.edges?.len(), { page.edges?.get($0) }) {
                .init(from: $0.from, to: $0.to, isLaunch: $0.launches)
            },
            hereRunId: page.hereRunId,
            times: page.times.map {
                .init(
                    key: $0.key, nextRunAt: sidecarDate(millis: $0.nextRunAtMillis), isPaused: $0.paused,
                    monthSavingNanoUsd: $0.monthSavingNanoUsd, isOnThisDevice: $0.onThisDevice,
                    isNotStarting: $0.notStarting, skippedId: $0.skipped,
                    skippedAt: sidecarDate(millis: $0.skippedAtMillis),
                    failedId: $0.failed, failedAt: sidecarDate(millis: $0.failedAtMillis),
                    isInterrupted: $0.interrupted, pausedId: $0.pausedFor,
                    offDeviceId: $0.offDeviceId, offDeviceName: $0.offDeviceName
                )
            },
            links: sidecarValues(page.links?.len(), { page.links?.get($0) }) {
                .init(
                    id: $0.key, host: $0.host, hasHistory: $0.history,
                    createdAt: sidecarDate(millis: $0.createdAtMillis), audienceId: $0.audience,
                    audienceNowId: $0.audienceNow, warningId: $0.warning,
                    offDeviceId: $0.offDeviceId, offDeviceName: $0.offDeviceName
                )
            },
            problems: sidecarValues(page.problems?.len(), { page.problems?.get($0) }) {
                .init(id: $0.key, title: $0.title, reason: $0.reason, runCount: $0.runCount)
            },
            models: page.models.map {
                .init(
                    versionId: $0.version, taskId: $0.task, pickId: $0.pick, worker: $0.worker, mentor: $0.mentor,
                    fallback: $0.fallback,
                    isParallel: $0.hasAttempts ? $0.parallelAttempts : nil
                )
            },
            refine: page.refine.map(BotProgramScreen.Refine.init),
            reviewer: page.reviewer.map(BotProgramScreen.Reviewer.init),
            deadlineSeconds: page.deadlineSeconds,
            itemDeadlineSeconds: page.itemDeadlineSeconds,
            canRun: page.canRun,
            canStop: page.canStop,
            canExport: page.canExport,
            canShare: page.canShare,
            canSchedule: page.canSchedule,
            canUnschedule: page.canUnschedule,
            canTrust: page.canTrust,
            canRefine: page.canRefine,
            updateVersion: page.updateVersion,
            isUpdateProposal: page.updateIsProposal,
            canSetDrafts: page.canSetDrafts,
            isPartial: page.partial,
            importName: page.importName,
            notChecked: page.notChecked.map(BotProgramScreen.NotChecked.init)
        )
    }
}

private extension BotProgramScreen.NotChecked {
    init(_ notChecked: SdkSidecarProgramNotChecked) {
        self.init(
            deviceName: notChecked.deviceName,
            texts: sidecarValues(notChecked.texts?.len(), { notChecked.texts?.get($0) }) { text in
                Text(
                    id: text.version, deviceName: text.deviceName, savedAt: sidecarDate(millis: text.savedAtMillis),
                    isNotChecked: text.notChecked, name: text.name, about: text.description,
                    plans: sidecarValues(text.plans?.len(), { text.plans?.get($0) }) {
                        .init(agent: $0.agent, model: $0.model)
                    }
                )
            }
        )
    }
}

extension BotProgramScreen.Reviewer {
    init(_ agent: SdkSidecarProgramReviewAgent) {
        self.init(
            reviewerId: agent.reviewer, model: agent.reviewerModel, isSameFamily: agent.sameFamily,
            holdNanoUsd: agent.holdNanoUsd
        )
    }
}

private extension BotProgramScreen.Refine {
    init(_ refine: SdkSidecarProgramRefine) {
        self.init(
            isOn: refine.on, model: refine.model, label: refine.label, disclosure: refine.disclosure,
            termsId: refine.terms, cost: refine.cost, approval: refine.approval
        )
    }
}

private extension BotProgramScreen.Run {
    init?(_ run: SdkSidecarProgramRun) {
        guard let status = run.status else { return nil }
        self.init(
            id: run.key, version: run.version, entry: run.entry, startedAt: sidecarDate(millis: run.startedAtMillis),
            isRunning: run.running, status: BotWorkStatus(status),
            spendNanoUsd: run.hasSpend ? run.spendNanoUsd : nil,
            refinedNanoUsd: run.hasRefined ? run.refinedNanoUsd : nil, plainNanoUsd: run.plainNanoUsd
        )
    }
}

private extension BotProgramScreen.Form {
    init(_ form: SdkSidecarProgramRunForm) {
        self.init(
            inputs: sidecarValues(form.inputs?.len(), { form.inputs?.get($0) }) {
                .init(name: $0.name, prompt: $0.prompt, kindId: $0.kind, value: $0.value, isFit: $0.fits)
            },
            dueAt: sidecarDate(millis: form.dueAtMillis),
            isDueFit: form.dueFits,
            hasDue: form.canRunBy,
            places: sidecarValues(form.places?.len(), { form.places?.get($0) }) {
                .init(id: $0.key, name: $0.name, isThisDevice: $0.this)
            },
            placeId: form.placeKey,
            isUntrusted: form.untrusted,
            canStart: form.canStart
        )
    }
}

private extension BotProgramScreen.Checks {
    init(_ checks: SdkSidecarTemplateChecks) {
        self.init(
            // the sdk puts what needs a look the most first
            worstId: checks.rows.flatMap { 0 < $0.len() ? $0.get(0)?.state : nil } ?? "",
            pulls: [checks.open, checks.changes].compactMap { $0.map { .init(name: $0.name, ciId: $0.ci) } }
        )
    }
}
