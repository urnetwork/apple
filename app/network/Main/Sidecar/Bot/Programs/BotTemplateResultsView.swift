//
//  BotTemplateResultsView.swift
//  URnetwork
//
//  A template's checks: how each does, what it found and what waits on it
//  (DESIGN-UI T52), and the report on a rule or a skill for its agents, its
//  verdict first and then how it was measured (T53).
//

import SwiftUI
import URnetworkSdk

struct BotTemplateResultsView: View {
    let programId: String
    let isReport: Bool

    var body: some View {
        SidecarScreen(
            open: { BotTemplateResultsController($0, programId: programId, isReport: isReport) }
        ) { screen, controller in
            BotTemplateResultsPage(screen: screen, isReport: isReport, controller: controller)
        }
    }
}

private struct BotTemplateResultsPage: View {
    /// the draft whose change is open, or the new skill
    @State private var writtenId: String?

    let screen: BotTemplateResultsScreen?
    let isReport: Bool
    let controller: BotTemplateResultsController?

    var body: some View {
        KitScreen(title: isReport ? sidecarText("templates_evaluation") : sidecarText("templates_checks")) {
            KitRead(
                shown: screen?.shown ?? .loading,
                words: .page(
                    empty: isReport
                        ? sidecarText("templates_no_report") : sidecarText("templates_no_checks_yet"),
                    failed: BotReviewWords.loadFailed
                ),
                skeletonCount: 5,
                onRetry: { controller?.retry() }
            ) {
                KitPageNote(BotReviewWords.problem(screen?.problemId ?? ""))
                if let screen, let checks = screen.checks {
                    self.checks(checks, screen)
                }
                if let report = screen?.report {
                    BotTemplateReport(report: report) { writtenId = $0 }
                }
            }
            .padding(.top, screen?.shown.body == .content ? 0 : KitSpace.gap(.block))
        }
        .sidecarSheet(written, id: \.id, onClose: { writtenId = nil }) { written in
            BotTemplateWrittenSheet(written: written) { writtenId = nil }
        }
    }

    private var written: BotTemplateWritten? {
        guard let id = writtenId, let report = screen?.report else { return nil }
        return BotTemplateWritten(id: id, in: report)
    }

    @ViewBuilder
    private func checks(_ checks: BotTemplateResultsScreen.Checks, _ screen: BotTemplateResultsScreen) -> some View {
        if checks.open != nil || checks.changes != nil {
            KitSection {
                KitGroup {
                    if let open = checks.open {
                        BotPullRow(pull: open)
                    }
                    if let changes = checks.changes {
                        BotPullRow(pull: changes, supporting: sidecarText("templates_check_changes"))
                    }
                }
            }
        }
        if !checks.rows.isEmpty {
            KitSection {
                KitRows(rows: checks.rows) { check in
                    BotTemplateCheckRow(check: check, isSending: screen.sendingId == check.id) {
                        controller?.resume(screen, check)
                    }
                }
            }
            KitFolds(
                groups: checks.rows.filter { !$0.findings.isEmpty }.map {
                    KitFoldGroup(
                        id: $0.id, title: BotTemplateResultWords.name($0), rows: $0.findings,
                        isUrgent: $0.stateId != SdkSidecarTemplateCheckPassing
                    )
                },
                totalCount: checks.rows.reduce(0) { $0 + $1.findings.count }
            ) { finding in
                BotFindingRow(finding: finding, isSending: screen.sendingId == finding.id) {
                    controller?.mark(screen, finding)
                }
            }
        }
        if let fast = checks.fast {
            BotFastTests(fast: fast)
        }
    }
}

/// A pull request as the host names it: the sdk has no address for it, so
/// nothing here opens.
private struct BotPullRow: View {
    let pull: BotTemplateResultsScreen.Pull
    var supporting: String?

    var body: some View {
        KitRow(
            title: pull.name, supporting: KitRules.facts([supporting, BotProgramWords.ci(pull.ciId)]), isWhole: true
        )
    }
}

private struct BotTemplateCheckRow: View {
    let check: BotTemplateResultsScreen.Check
    let isSending: Bool
    let onResume: () -> Void

    var body: some View {
        KitRow(
            title: BotTemplateResultWords.name(check), supporting: BotTemplateResultWords.facts(check), end: end,
            isWhole: true
        )
    }

    private var end: KitEnd {
        let word = BotProgramWords.check(check.stateId)
        if isSending {
            return .busy
        }
        if check.canResume {
            return .act(KitAction(label: sidecarText("templates_resume"), run: onResume))
        }
        guard let word else { return .none }
        switch check.stateId {
        case SdkSidecarTemplateCheckPassing: return .status(.good, word)
        case SdkSidecarTemplateCheckFindings: return .status(.caution, word)
        default: return .value(word)
        }
    }
}

/// The rule, then what the check said of it whole, then where it is and what
/// would fix it.
private struct BotFindingRow: View {
    let finding: BotTemplateResultsScreen.Finding
    let isSending: Bool
    let onNotUseful: () -> Void

    var body: some View {
        let place = KitRules.facts([finding.place.isEmpty ? nil : sidecarAddress(finding.place), finding.fix])
        KitRow(
            title: finding.rule.isEmpty ? finding.message : finding.rule,
            supporting: finding.rule.isEmpty
                ? place : [finding.message, place ?? ""].filter { !$0.isEmpty }.joined(separator: "\n"),
            end: end,
            isWhole: true
        )
    }

    private var end: KitEnd {
        if isSending {
            return .busy
        }
        if finding.isNotUseful {
            return .value(sidecarText("templates_not_useful"))
        }
        return finding.canMark
            ? .act(KitAction(label: sidecarText("templates_not_useful"), run: onNotUseful)) : .none
    }
}

private struct BotFastTests: View {
    let fast: BotTemplateResultsScreen.FastTests

    var body: some View {
        KitSection(title: sidecarText("templates_fast_tests")) {
            KitGroup {
                KitRow(
                    title: sidecarText("templates_nine_in_ten", BotTemplateResultWords.seconds(millis: fast.p90Millis)),
                    supporting: sidecarText(
                        "templates_fast_budget", BotTemplateResultWords.seconds(millis: fast.budgetMillis)
                    ),
                    end: .status(
                        fast.isWithinBudget ? .good : .caution,
                        fast.isWithinBudget ? sidecarText("templates_within") : sidecarText("templates_over")
                    ),
                    isWhole: true
                )
                ForEach(Array(fast.slowest.enumerated()), id: \.offset) { _, slow in
                    KitRow(
                        title: slow.test, end: .value(BotTemplateResultWords.seconds(millis: slow.millis)),
                        isWhole: true
                    )
                }
            }
        }
    }
}

// MARK: the report on a rule or a skill

/// The verdict in words first, then with and without it, then how it was
/// measured.
private struct BotTemplateReport: View {
    let report: BotTemplateResultsScreen.Report
    let onWritten: (_ id: String) -> Void

    private var isSkill: Bool { !report.skill.isEmpty }

    var body: some View {
        verdict
        scores
        ForEach(report.drafts) { draft in
            KitSection(title: BotTemplateResultWords.draft(draft.kindId)) {
                KitGroup {
                    KitRow(
                        title: BotTemplateResultWords.verdict(draft.effect), supporting: draft.model, isWhole: true
                    )
                    KitRow(
                        title: sidecarText("templates_pass_rate"),
                        supporting: BotTemplateResultWords.opened(before: draft.before, after: draft.after),
                        end: .value(BotTemplateWords.change(
                            from: BotTemplateResultWords.percent(draft.before.pass),
                            to: BotTemplateResultWords.percent(draft.after.pass)
                        )),
                        isWhole: true
                    )
                    KitRow(title: sidecarText("templates_changed_rule"), end: .go()) { onWritten(draft.id) }
                    if let pull = draft.pull {
                        BotPullRow(pull: pull)
                    }
                }
            }
        }
        // where nothing was measured the verdict says it
        if report.droppedDraftCount > 0, report.effect != nil {
            KitPageNote(sidecarText("templates_draft_dropped"))
        }
        measured
    }

    private var verdict: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: BotTemplateResultWords.verdict(report),
                    // where nothing was measured no file was written
                    supporting: sidecarAddress(report.effect == nil ? report.taught?.library ?? "" : report.path),
                    isWhole: true
                )
                if report.effect?.needsClearerDescription == true {
                    KitRow(title: sidecarText("templates_opened_clearer"), isWhole: true)
                }
                if let removal = report.removal {
                    BotPullRow(
                        pull: removal,
                        supporting: isSkill
                            ? sidecarText("templates_removes_skill") : sidecarText("templates_removes_rule")
                    )
                }
                if report.effect != nil, let taught = report.taught {
                    self.taught(taught)
                }
            }
        }
    }

    /// The skill that was written for a library: its text whole, how many tasks
    /// it learned from, and the pull request that adds it.
    @ViewBuilder
    private func taught(_ taught: BotTemplateResultsScreen.Taught) -> some View {
        KitRow(
            title: report.skill,
            supporting: [
                sidecarAddress(taught.library),
                sidecarText("templates_teach_split", taught.draftedFrom.count, report.tasks.count),
            ].joined(separator: "\n"),
            end: .go(),
            isWhole: true
        ) { onWritten(BotTemplateWritten.skillId) }
        if let addition = taught.addition {
            BotPullRow(
                pull: addition,
                supporting: KitRules.facts([
                    sidecarText("templates_adds_skill"), sidecarText("templates_draft_pull"),
                ])
            )
        }
    }

    private var scores: some View {
        KitSection(
            title: isSkill ? sidecarText("templates_skill_wordings") : sidecarText("templates_wordings")
        ) {
            KitGroup {
                ForEach(Array(report.scores.enumerated()), id: \.offset) { index, score in
                    // the rule's own words are a sentence or more: the figure is
                    // the title, and they stand whole under it
                    KitRow(
                        title: BotTemplateResultWords.percent(score.pass),
                        supporting: [
                            BotTemplateResultWords.wording(index, score, isSkill: isSkill),
                            BotTemplateResultWords.facts(score),
                            index == 1 && report.isAlwaysRead ? sidecarText("templates_always_read") : nil,
                            BotTemplateResultWords.opened(score),
                        ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n"),
                        isWhole: true
                    )
                }
            }
        }
    }

    private var measured: some View {
        KitSection(title: sidecarText("templates_how_measured")) {
            KitGroup {
                if let effect = report.effect {
                    figures(effect)
                }
                KitRow(
                    title: sidecarText("templates_runs"), end: .value(report.totalRunCount.formatted()), isWhole: true
                )
                KitRow(
                    title: sidecarText("bot_run_models_title"),
                    supporting: report.cli.isEmpty ? nil : report.cli, end: .value(report.model), isWhole: true
                )
                KitRow(title: sidecarText("templates_tasks"), supporting: BotScheduleWords.list(report.tasks))
                if !report.sha256.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        KitRow(title: sidecarText("programs_file_digest"))
                        KitCardText(text: report.sha256, isCode: true)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func figures(_ effect: BotTemplateResultsScreen.Effect) -> some View {
        KitRow(
            title: sidecarText("templates_interval"),
            end: .value([effect.low, effect.high].map(BotTemplateResultWords.percent).joined(separator: " – ")),
            isWhole: true
        )
        KitRow(
            title: sidecarText("templates_margin"),
            end: .value(BotTemplateResultWords.percent(effect.margin)), isWhole: true
        )
        KitRow(
            title: sidecarText("templates_minimum"),
            end: .value(BotTemplateResultWords.percent(Double(effect.minimumPoints) / 100)), isWhole: true
        )
        KitRow(
            title: sidecarText("templates_spread"),
            end: .value(BotTemplateResultWords.percent(effect.wordingSpread)), isWhole: true
        )
    }
}

/// What a model wrote, opened from the report: a draft's change, or the whole of
/// a library's new skill.
private struct BotTemplateWritten: Identifiable {
    /// beside the kinds of drafts
    static let skillId = "skill"

    let id: String
    let heading: String
    let lines: [BotDiffLine]
    let draftedFrom: [String]
    let measuredOn: [String]

    /// Nil once the report no longer has it.
    init?(id: String, in report: BotTemplateResultsScreen.Report) {
        self.id = id
        if id == Self.skillId {
            guard let taught = report.taught else { return nil }
            heading = report.skill
            lines = taught.lines
            draftedFrom = taught.draftedFrom
            measuredOn = report.tasks
        } else {
            guard let draft = report.drafts.first(where: { $0.id == id }) else { return nil }
            heading = sidecarText("templates_changed_rule")
            lines = draft.lines
            draftedFrom = draft.draftedFrom
            measuredOn = draft.measuredOn
        }
    }
}

/// Its lines, what it was drafted from and what it was measured on.
private struct BotTemplateWrittenSheet: View {
    let written: BotTemplateWritten
    let onDone: () -> Void

    var body: some View {
        KitSheet(heading: written.heading) {
            KitSection {
                KitGroup {
                    BotDiffText(lines: written.lines)
                        .padding(.top, KitSpace.m)
                }
            }
            KitPageNote(BotTemplateWords.named(sidecarText("templates_drafted"), written.draftedFrom))
            KitPageNote(BotTemplateWords.named(sidecarText("templates_measured"), written.measuredOn))
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Done"), run: onDone), isFullWidth: true)
        }
    }
}

enum BotTemplateResultWords {
    /// What the runs of a score had. The first are always those without it. A
    /// rule goes by its own words. A skill's are its whole file, so it goes by
    /// its place: as it is written, and then in other words.
    static func wording(_ index: Int, _ score: BotTemplateResultsScreen.Score, isSkill: Bool) -> String {
        guard isSkill else { return index == 0 ? sidecarText("templates_without_rule") : score.text }
        switch index {
        case 0: return sidecarText("templates_without_skill")
        case 1: return sidecarText("templates_with_skill")
        default: return sidecarText("templates_skill_reworded")
        }
    }

    static func name(_ check: BotTemplateResultsScreen.Check) -> String {
        KitRules.facts([check.tool, check.language]) ?? check.tool
    }

    /// What it fixed and at what cost, how its findings were taken, and that
    /// it holds a branch back.
    static func facts(_ check: BotTemplateResultsScreen.Check) -> String? {
        KitRules.facts([
            check.counts.map {
                sidecarText("templates_fixed_left", $0.fixed.formatted(), $0.left.formatted())
            },
            check.counts.flatMap {
                $0.nanoUsdPerFix == 0 ? nil : [
                    sidecarText("templates_per_fix"), KitMoney.text(nanoUsd: $0.nanoUsdPerFix, form: .price),
                ].joined(separator: " ")
            },
            check.counts.flatMap { $0.millisPerFix == 0 ? nil : seconds(millis: $0.millisPerFix) },
            check.record.map {
                sidecarText(
                    "templates_record", $0.actedOn.formatted(), $0.reported.formatted(), $0.notUseful.formatted()
                )
            },
            check.isHolding ? sidecarText("templates_holds") : nil,
        ])
    }

    static func facts(_ score: BotTemplateResultsScreen.Score) -> String? {
        KitRules.facts([
            sidecarText("templates_pass_all", percent(score.passAll)),
            score.perPass.map {
                [sidecarText("templates_per_pass"), KitMoney.text(nanoUsd: $0.nanoUsd, form: .price)]
                    .joined(separator: " ")
            },
            score.perPass.map { seconds(millis: Int64($0.minutes * 60_000)) },
        ])
    }

    /// "Opened in 31 of 36 runs", the runs that left no record beside it, and how
    /// the ones that opened it did, which decides nothing. Nil for a rule.
    static func opened(_ score: BotTemplateResultsScreen.Score) -> String? {
        guard let openings = score.openings else { return nil }
        let lines = [
            opened(openings),
            openings.gainPoints.map { sidecarText("templates_opened_gain", points($0)) },
            openings.gainPoints.map { _ in sidecarText("templates_opened_gain_note") },
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// How often a skill was opened before a draft of it, and after.
    static func opened(
        before: BotTemplateResultsScreen.Score, after: BotTemplateResultsScreen.Score
    ) -> String? {
        let sides = [before, after].compactMap { $0.openings.flatMap { opened($0) } }
        return sides.isEmpty ? nil : sides.joined(separator: KitRules.isRightToLeft ? " ← " : " → ")
    }

    private static func opened(_ openings: BotTemplateResultsScreen.Openings) -> String? {
        KitRules.facts([
            openings.known == 0 ? nil : sidecarText("templates_opened", openings.opened, openings.known),
            openings.notKnown == 0 ? nil : sidecarText("templates_opened_not_known", openings.notKnown),
        ])
    }

    /// What a draft is for.
    static func draft(_ kindId: String) -> String {
        switch kindId {
        case SdkSidecarTemplateDraftAgents: return sidecarText("templates_agents")
        case SdkSidecarTemplateDraftDescription: return sidecarText("templates_draft_description")
        default: return sidecarText("templates_repo_draft")
        }
    }

    /// The verdict, or why a library's first skill has none.
    static func verdict(_ report: BotTemplateResultsScreen.Report) -> String {
        if let effect = report.effect {
            return verdict(effect)
        }
        return report.taught?.stateId == SdkSidecarTemplateTeachNotNeeded
            ? sidecarText("templates_teach_not_needed") : sidecarText("templates_draft_dropped")
    }

    /// "Helps: +14 points", or how far it may help or hurt where nothing was
    /// found.
    static func verdict(_ effect: BotTemplateResultsScreen.Effect) -> String {
        switch effect.verdictId {
        case SdkSidecarTemplateHelps:
            return sidecarText("templates_verdict_points", sidecarText("templates_helps"), points(effect.gainPoints))
        case SdkSidecarTemplateHurts:
            return sidecarText("templates_verdict_points", sidecarText("templates_hurts"), points(effect.gainPoints))
        case SdkSidecarTemplateCostsMore: return sidecarText("templates_costs")
        case SdkSidecarTemplateRarelyOpened: return sidecarText("templates_rarely_opened")
        default: return sidecarText("templates_verdict_none", effect.upToPoints)
        }
    }

    private static func points(_ points: Int) -> String {
        points.formatted(.number.sign(strategy: .always()))
    }

    static func percent(_ share: Double) -> String {
        share.formatted(.percent.precision(.fractionLength(0)))
    }

    /// "1.8 sec": a measured time, no finer than a tenth of a second.
    static func seconds(millis: Int64) -> String {
        Measurement(value: Double(millis) / 1000, unit: UnitDuration.seconds).formatted(
            .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1)))
        )
    }
}
