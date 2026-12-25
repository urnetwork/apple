//
//  BotTemplateResultsController.swift
//  URnetwork
//
//  What a template's program found: its checks (DESIGN-UI T52), and whether a
//  rule or a skill for its agents helps (T53), as the sdk's controller has them.
//

import Foundation
import URnetworkSdk

struct BotTemplateResultsScreen: SidecarScreenValue {
    /// Something a check found; its words are someone else's.
    struct Finding: Identifiable {
        let id: String
        let rule: String
        let place: String
        let message: String
        let fix: String
        let isNotUseful: Bool
        let canMark: Bool
    }

    struct Check: Identifiable {
        struct Counts {
            let fixed: Int
            let left: Int
            // 0 for none fixed
            let nanoUsdPerFix: Int64
            let millisPerFix: Int64
        }

        struct Record {
            let reported: Int
            let actedOn: Int
            let notUseful: Int
        }

        let id: String
        let tool: String
        let language: String
        /// an SdkSidecarTemplateCheck* value
        let stateId: String
        /// nil where the last run's findings did not reach this device
        let counts: Counts?
        /// nil until enough findings were reported to say
        let record: Record?
        /// a new finding of it holds a branch back
        let isHolding: Bool
        let canResume: Bool
        let findings: [Finding]
    }

    struct FastTests {
        let p90Millis: Int64
        let budgetMillis: Int64
        let isWithinBudget: Bool
        let slowest: [(test: String, millis: Int64)]
    }

    /// A pull request as the host names it.
    struct Pull {
        let name: String
        /// the host's own word for its checks
        let ciId: String
    }

    struct Checks {
        /// what needs a look first
        let rows: [Check]
        let fast: FastTests?
        /// open now
        let open: Pull?
        /// it changes the checks
        let changes: Pull?
    }

    /// The same tasks with a rule or a skill and without it.
    struct Effect {
        /// an SdkSidecarTemplate* verdict
        let verdictId: String
        let low: Double
        let high: Double
        // of a hundred
        let gainPoints: Int
        let upToPoints: Int
        let minimumPoints: Int
        let margin: Double
        let wordingSpread: Double
        /// it helps, though most of its runs never opened the skill
        let needsClearerDescription: Bool
    }

    /// How often the runs with a skill opened it.
    struct Openings {
        let opened: Int
        /// of so many that say whether they did
        let known: Int
        let notKnown: Int
        /// the runs that opened it beside the same tasks without it, in points:
        /// it decides nothing. Nil where there is none
        let gainPoints: Int?
    }

    struct Score {
        let text: String
        let pass: Double
        let passAll: Double
        /// nil where no run passed
        let perPass: (nanoUsd: Int64, minutes: Double)?
        /// nil for a rule, and for runs without the skill
        let openings: Openings?
    }

    /// A change to the rule or the skill that a model drafted.
    struct Draft: Identifiable {
        /// an SdkSidecarTemplateDraft* value: what it is for
        let kindId: String
        let model: String
        let effect: Effect
        let before: Score
        let after: Score
        let lines: [BotDiffLine]
        let draftedFrom: [String]
        let measuredOn: [String]
        let pull: Pull?

        var id: String { kindId }
    }

    /// A library's first skill.
    struct Taught {
        let library: String
        /// an SdkSidecarTemplateTeach* value: whether one was measured
        let stateId: String
        /// the tasks it was written from, none of which measured it
        let draftedFrom: [String]
        /// the skill as a new file, empty where none was measured
        let lines: [BotDiffLine]
        /// it adds a skill that helps
        let addition: Pull?
    }

    struct Report {
        /// of the rule or the skill
        let path: String
        /// "" where nothing was measured
        let sha256: String
        /// the skill's name, "" for a rule
        let skill: String
        /// a rule file, which every run reads
        let isAlwaysRead: Bool
        /// nil for a report on what the repository has
        let taught: Taught?
        /// nil where nothing was measured
        let effect: Effect?
        /// without the rule first, then with it, then with its other wordings
        let scores: [Score]
        let model: String
        let cli: String
        let tasks: [String]
        let totalRunCount: Int64
        /// it removes a rule or a skill that hurts
        let removal: Pull?
        let drafts: [Draft]
        /// drafts given up before they were measured
        let droppedDraftCount: Int
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// goes with every word on a finding or a check
    var checksVersion: Int64 = 0
    var checks: Checks?
    var report: Report?
    /// the row or the finding a word is on its way for
    var sendingId = ""
    /// an SdkSidecarReviewProblem*
    var problemId = ""
}

final class BotTemplateResultsController: SidecarScreenController {
    private let results: SdkSidecarTemplateResultsViewController

    init?(_ source: SidecarSource, programId: String, isReport: Bool) {
        let results = isReport
            ? source.sidecar.openTemplateReportViewController(source.api, programId: programId)
            : source.sidecar.openTemplateChecksViewController(source.api, programId: programId)
        guard let results else { return nil }
        self.results = results
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = results.add(BotTemplateResultsChanges(changed))
        return { sub?.close() }
    }

    func start() { results.start() }
    func stop() { results.stop() }
    func close() { results.close() }

    func read(after held: BotTemplateResultsScreen?) -> BotTemplateResultsScreen? {
        guard let snapshot = results.getSnapshot() else { return nil }
        return BotTemplateResultsScreen(
            version: snapshot.version,
            shown: KitShown(snapshot.read),
            checksVersion: snapshot.checksVersion,
            checks: snapshot.checks.map(BotTemplateResultsScreen.Checks.init),
            report: snapshot.report.map(BotTemplateResultsScreen.Report.init),
            sendingId: snapshot.sendingKey,
            problemId: snapshot.problem
        )
    }

    // MARK: what the person does. Each returns at once

    func retry() { results.refresh() }
    /// Says that a finding is not useful, to the check that made it.
    func mark(_ screen: BotTemplateResultsScreen, _ finding: BotTemplateResultsScreen.Finding) {
        results.mark(screen.checksVersion, findingKey: finding.id)
    }
    func resume(_ screen: BotTemplateResultsScreen, _ check: BotTemplateResultsScreen.Check) {
        results.resume(screen.checksVersion, rowKey: check.id)
    }
}

private final class BotTemplateResultsChanges: NSObject, SdkSidecarTemplateResultsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func templateResultsChanged() {
        changed()
    }
}

// MARK: the sdk's values as this app's

private extension BotTemplateResultsScreen.Pull {
    init(_ pull: SdkSidecarTemplatePull) {
        self.init(name: pull.name, ciId: pull.ci)
    }
}

private extension BotTemplateResultsScreen.Checks {
    init(_ checks: SdkSidecarTemplateChecks) {
        self.init(
            rows: sidecarValues(checks.rows?.len(), { checks.rows?.get($0) }, BotTemplateResultsScreen.Check.init),
            fast: checks.fast.map { fast in
                .init(
                    p90Millis: fast.p90Millis, budgetMillis: fast.budgetMillis, isWithinBudget: fast.withinBudget,
                    slowest: sidecarValues(fast.slowest?.len(), { fast.slowest?.get($0) }) {
                        (test: $0.test, millis: $0.millis)
                    }
                )
            },
            open: checks.open.map(BotTemplateResultsScreen.Pull.init),
            changes: checks.changes.map(BotTemplateResultsScreen.Pull.init)
        )
    }
}

private extension BotTemplateResultsScreen.Check {
    init(_ row: SdkSidecarTemplateCheckRow) {
        self.init(
            id: row.key,
            tool: row.tool,
            language: row.language,
            stateId: row.state,
            counts: row.hasCounts
                ? .init(
                    fixed: row.fixedCount, left: row.leftCount, nanoUsdPerFix: row.nanoUsdPerFix,
                    millisPerFix: row.millisPerFix
                ) : nil,
            record: row.reportedCount == 0
                ? nil : .init(reported: row.reportedCount, actedOn: row.actedOnCount, notUseful: row.notUsefulCount),
            isHolding: row.holds,
            canResume: row.canResume,
            findings: sidecarValues(row.findings?.len(), { row.findings?.get($0) }) {
                .init(
                    id: $0.key, rule: $0.rule, place: $0.place, message: $0.message, fix: $0.fix,
                    isNotUseful: $0.notUseful, canMark: $0.canMark
                )
            }
        )
    }
}

private extension BotTemplateResultsScreen.Effect {
    init(_ effect: SdkSidecarTemplateEffect) {
        self.init(
            verdictId: effect.verdict, low: effect.low, high: effect.high, gainPoints: effect.gainPoints,
            upToPoints: effect.upToPoints, minimumPoints: effect.minimumPoints, margin: effect.margin,
            wordingSpread: effect.wordingSpread, needsClearerDescription: effect.clearerDescription
        )
    }
}

private extension BotTemplateResultsScreen.Openings {
    init(_ openings: SdkSidecarTemplateOpenings) {
        self.init(
            opened: openings.openedCount, known: openings.knownCount, notKnown: openings.notKnownCount,
            gainPoints: openings.hasGain ? openings.gainPoints : nil
        )
    }
}

private extension BotTemplateResultsScreen.Score {
    init(_ score: SdkSidecarTemplateScore) {
        self.init(
            text: score.text, pass: score.pass, passAll: score.passAll,
            perPass: score.hasPerPass ? (nanoUsd: score.nanoUsdPerPass, minutes: score.minutesPerPass) : nil,
            openings: score.openings.map(BotTemplateResultsScreen.Openings.init)
        )
    }
}

private extension BotTemplateResultsScreen.Draft {
    init?(_ draft: SdkSidecarTemplateDraft) {
        guard let effect = draft.effect, let before = draft.before, let after = draft.after else { return nil }
        self.init(
            kindId: draft.kindId,
            model: draft.model,
            effect: .init(effect),
            before: .init(before),
            after: .init(after),
            lines: draft.lines.map(BotDiffLine.all) ?? [],
            draftedFrom: draft.draftedFrom.map(sidecarStrings) ?? [],
            measuredOn: draft.measuredOn.map(sidecarStrings) ?? [],
            pull: draft.pull.map(BotTemplateResultsScreen.Pull.init)
        )
    }
}

private extension BotTemplateResultsScreen.Report {
    init(_ report: SdkSidecarTemplateReport) {
        self.init(
            path: report.path,
            sha256: report.sha256,
            skill: report.skill,
            isAlwaysRead: report.alwaysRead,
            taught: report.library.isEmpty
                ? nil
                : .init(
                    library: report.library, stateId: report.teachStateId,
                    draftedFrom: report.draftedFrom.map(sidecarStrings) ?? [],
                    lines: report.skillLines.map(BotDiffLine.all) ?? [],
                    addition: report.addition.map(BotTemplateResultsScreen.Pull.init)
                ),
            effect: report.effect.map(BotTemplateResultsScreen.Effect.init),
            scores: sidecarValues(
                report.scores?.len(), { report.scores?.get($0) }, BotTemplateResultsScreen.Score.init
            ),
            model: report.model,
            cli: report.cli,
            tasks: report.tasks.map(sidecarStrings) ?? [],
            totalRunCount: report.totalRunCount,
            removal: report.removal.map(BotTemplateResultsScreen.Pull.init),
            drafts: sidecarValues(report.drafts?.len(), { report.drafts?.get($0) }) { $0 }
                .compactMap(BotTemplateResultsScreen.Draft.init),
            droppedDraftCount: report.droppedDraftCount
        )
    }
}
