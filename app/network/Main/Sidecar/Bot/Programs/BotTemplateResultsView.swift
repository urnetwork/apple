//
//  BotTemplateResultsView.swift
//  URnetwork
//
//  A template's checks: how each does, what it found and what waits on it
//  (DESIGN-UI T52), and the report on a rule for its agents, its verdict first
//  and then how it was measured (T53).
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
    /// the draft whose change is open
    @State private var draftId: Bool?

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
                    BotTemplateReport(report: report) { draftId = $0.id }
                }
            }
            .padding(.top, screen?.shown.body == .content ? 0 : KitSpace.gap(.block))
        }
        .sidecarSheet(draft, id: { "\($0.id)" }, onClose: { draftId = nil }) { draft in
            BotTemplateDraftSheet(draft: draft) { draftId = nil }
        }
    }

    private var draft: BotTemplateResultsScreen.Draft? {
        draftId.flatMap { id in screen?.report?.drafts.first { $0.id == id } }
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

// MARK: a rule's report

/// The verdict in words first, then with and without the rule, then how it was
/// measured.
private struct BotTemplateReport: View {
    let report: BotTemplateResultsScreen.Report
    let onDraft: (BotTemplateResultsScreen.Draft) -> Void

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: BotTemplateResultWords.verdict(report.effect), supporting: sidecarAddress(report.path),
                    isWhole: true
                )
                if let removal = report.removal {
                    BotPullRow(pull: removal, supporting: sidecarText("templates_removes_rule"))
                }
            }
        }
        KitSection(title: sidecarText("templates_wordings")) {
            KitGroup {
                ForEach(Array(report.scores.enumerated()), id: \.offset) { index, score in
                    // the rule's own words are a sentence or more: the figure is
                    // the title, and they stand whole under it
                    KitRow(
                        title: BotTemplateResultWords.percent(score.pass),
                        supporting: [
                            index == 0 ? sidecarText("templates_without_rule") : score.text,
                            BotTemplateResultWords.facts(score) ?? "",
                        ].filter { !$0.isEmpty }.joined(separator: "\n"),
                        isWhole: true
                    )
                }
            }
        }
        ForEach(report.drafts) { draft in
            KitSection(
                title: draft.isForAgents ? sidecarText("templates_agents") : sidecarText("templates_repo_draft")
            ) {
                KitGroup {
                    KitRow(
                        title: BotTemplateResultWords.verdict(draft.effect), supporting: draft.model, isWhole: true
                    )
                    KitRow(
                        title: sidecarText("templates_pass_rate"),
                        end: .value(BotTemplateWords.change(
                            from: BotTemplateResultWords.percent(draft.before.pass),
                            to: BotTemplateResultWords.percent(draft.after.pass)
                        ))
                    )
                    KitRow(title: sidecarText("templates_changed_rule"), end: .go()) { onDraft(draft) }
                    if let pull = draft.pull {
                        BotPullRow(pull: pull)
                    }
                }
            }
        }
        measured
    }

    private var measured: some View {
        let effect = report.effect
        return KitSection(title: sidecarText("templates_how_measured")) {
            KitGroup {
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
                KitRow(
                    title: sidecarText("templates_runs"), end: .value(report.totalRunCount.formatted()), isWhole: true
                )
                KitRow(
                    title: sidecarText("bot_run_models_title"),
                    supporting: report.cli.isEmpty ? nil : report.cli, end: .value(report.model), isWhole: true
                )
                KitRow(title: sidecarText("templates_tasks"), supporting: BotScheduleWords.list(report.tasks))
                VStack(alignment: .leading, spacing: 0) {
                    KitRow(title: sidecarText("programs_file_digest"))
                    KitCardText(text: report.sha256, isCode: true)
                }
            }
        }
    }
}

/// The change a model drafted, what it was drafted from and what it was
/// measured on.
private struct BotTemplateDraftSheet: View {
    let draft: BotTemplateResultsScreen.Draft
    let onDone: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("templates_changed_rule")) {
            KitSection {
                KitGroup {
                    BotDiffText(lines: draft.lines)
                        .padding(.top, KitSpace.m)
                }
            }
            KitPageNote(BotTemplateWords.named(sidecarText("templates_drafted"), draft.draftedFrom))
            KitPageNote(BotTemplateWords.named(sidecarText("templates_measured"), draft.measuredOn))
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Done"), run: onDone), isFullWidth: true)
        }
    }
}

enum BotTemplateResultWords {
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

    /// "Helps: +14 points", or how far it may help or hurt where nothing was
    /// found.
    static func verdict(_ effect: BotTemplateResultsScreen.Effect) -> String {
        switch effect.verdictId {
        case SdkSidecarTemplateHelps:
            return sidecarText("templates_verdict_points", sidecarText("templates_helps"), points(effect.gainPoints))
        case SdkSidecarTemplateHurts:
            return sidecarText("templates_verdict_points", sidecarText("templates_hurts"), points(effect.gainPoints))
        case SdkSidecarTemplateCostsMore: return sidecarText("templates_costs")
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
