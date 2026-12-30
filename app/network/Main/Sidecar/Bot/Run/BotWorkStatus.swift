//
//  BotWorkStatus.swift
//  URnetwork
//
//  How far along a run is, and whether anything works on it now (DESIGN-UI
//  "Program progress and activity"), as the sdk worked it out, and its words.
//  T1 shows its session's (T26), and a program's pages theirs.
//

import SwiftUI
import URnetworkSdk

struct BotWorkStatus {
    /// Something the run has waited for a minute or more.
    struct Wait: Identifiable {
        let id: String
        /// the core's name for why
        let causeId: String
        let since: Date?
    }

    /// an SdkSidecarWork* state; nothing else is set but for a run
    let stateId: String
    /// the run's own words for what it does, "" for none
    let goal: String
    /// an SdkSidecarWorkKind*
    let kindId: String
    let finished: Int64
    let total: Int64
    let failed: Int64
    /// the program's own word for what it counts
    let unit: String
    let added: Int64
    let open: Int64?
    let doneInDay: Int64?
    let agentsRunning: Int64?
    /// what the run did so far; nil where its device doesn't say
    let counts: BotWorkCounts?
    let timeLeftSeconds: Int64
    /// nil for no bar
    let progress: KitProgress?
    /// an SdkSidecarWorkOutcome*: the run is over
    let outcomeId: String
    /// an SdkSidecarWorkActivity*
    let activityId: String
    let activityText: String
    let lastActiveAt: Date?
    let waits: [Wait]
    /// how many things of it wait for the person
    let needsYouCount: Int64
    let devicesOfflineCount: Int64
    let extraRuns: Int64

    var isRun: Bool { stateId == SdkSidecarWorkRun }
    var isOver: Bool { outcomeId != SdkSidecarWorkOutcomeNone }
    /// It reports no plan: what it did stands in the place of the plan's words.
    var hasNoPlan: Bool { isRun && kindId == SdkSidecarWorkKindNoGoal }
    /// The line over it says something: a plan, or without one that it works
    /// or waits, or what it did.
    var isShownOverRun: Bool {
        guard hasNoPlan else { return isRun }
        return [SdkSidecarWorkActivityWorking, SdkSidecarWorkActivityWaiting].contains(activityId)
            || counts?.parts().isEmpty == false
    }

    init(_ status: SdkSidecarWorkStatus) {
        stateId = status.state
        goal = status.goal
        kindId = status.kind
        finished = status.finished
        total = status.total
        failed = status.failed
        unit = status.unit
        added = status.added
        open = status.hasOpen ? status.open : nil
        doneInDay = status.hasDone24h ? status.done24h : nil
        agentsRunning = status.hasAgentsRunning ? status.agentsRunning : nil
        counts = status.counts.map(BotWorkCounts.init)
        timeLeftSeconds = status.timeLeftSeconds
        progress = Self.progress(status)
        outcomeId = status.outcome
        activityId = status.activity
        activityText = status.activityText
        lastActiveAt = sidecarDate(millis: status.lastActiveAtMillis)
        waits = sidecarValues(status.waits?.len(), { status.waits?.get($0) }) {
            Wait(id: $0.key, causeId: $0.cause, since: sidecarDate(millis: $0.startedAtMillis))
        }
        needsYouCount = status.needsYou
        devicesOfflineCount = status.devicesOffline
        extraRuns = status.extraRuns
    }

    private static func progress(_ status: SdkSidecarWorkStatus) -> KitProgress? {
        switch status.bar {
        case SdkSidecarWorkBarFilled:
            return .filled(KitPart(filled: status.fraction, failed: status.failedFraction))
        case SdkSidecarWorkBarSegments:
            return .segments(sidecarValues(status.segments?.len(), { status.segments?.get($0) }) {
                KitPart(filled: $0.fraction, failed: $0.state == SdkSidecarWorkStepFailed ? $0.fraction : 0)
            })
        case SdkSidecarWorkBarStriped:
            return .indefinite
        default:
            return nil
        }
    }
}

extension BotWorkCounts {
    init(_ counts: SdkSidecarWorkCounts) {
        self.init(
            hasFiles: counts.hasFiles, filesRead: counts.filesRead, filesWritten: counts.filesWritten,
            filesOpen: counts.filesOpen, toolCalls: counts.toolCalls, approvalsWaiting: counts.approvalsWaiting,
            approvalsGiven: counts.approvalsGiven, approvalsRefused: counts.approvalsRefused
        )
    }
}

/// The bar and its words, and the dot and its words. One that has no run, or
/// couldn't be read, says so in one line. One without a plan has what it did so
/// far in place of the plan's words.
struct BotWorkLines: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let status: BotWorkStatus
    /// one line under the bar
    var isShort = false
    /// the run's own page, which says all that it did, also beside a plan
    var isPage = false

    var body: some View {
        let words = BotWorkWords.progress(status, isPage: isPage)
        // a bar beside no words is called what it stands for
        let spoken = words.isEmpty ? sidecarText("bot_work_no_goal_reported") : words
        // in a list one line, which keeps what matters most where there is no
        // room for all
        let facts = status.hasNoPlan && !isPage ? BotWorkWords.noPlanLine(status) : nil
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            if let dot = BotWorkWords.dot(status.activityId), !status.isOver {
                KitProgressLines(
                    progress: status.progress, dot: dot, words: words, activity: BotWorkWords.activity(status),
                    isShort: isShort, spoken: spoken, facts: facts
                )
            } else {
                // how it ended, or an activity that isn't known: no dot says either
                if let progress = status.progress {
                    KitProgressBar(progress: progress, spoken: spoken)
                        .padding(.vertical, KitSpace.xs)
                }
                if let facts, !words.isEmpty {
                    KitFactsLine(facts: facts)
                        .accessibilityHidden(status.progress != nil)
                } else if !words.isEmpty {
                    detail(words)
                        .lineLimit(isShort ? 1 : nil)
                        .accessibilityHidden(status.progress != nil)
                }
            }
            if isPage, !status.hasNoPlan, let did = KitRules.facts(BotWorkWords.counts(status.counts, isPage: true)) {
                detail(did)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func detail(_ words: String) -> some View {
        Text(verbatim: words)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Over a run without a plan (T1), one line alone and no bar: "Working · 12
/// files read · 3 written · 41 tool calls". VoiceOver hears it whole and as one
/// sentence, and isn't told each time that it changes.
struct BotWorkNoPlanLine: View {
    let status: BotWorkStatus

    var body: some View {
        HStack(spacing: KitSpace.s) {
            if !status.isOver, let dot = BotWorkWords.dot(status.activityId) {
                KitDotMark(dot: dot)
            }
            KitFactsLine(facts: BotWorkWords.noPlanLine(status, hasState: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

enum BotWorkWords {
    /// The mark of what it does now; nil where that isn't known, which is
    /// neither idle nor offline.
    static func dot(_ activityId: String) -> KitDot? {
        switch activityId {
        case SdkSidecarWorkActivityWorking: return .working
        case SdkSidecarWorkActivityWaiting: return .waiting
        case SdkSidecarWorkActivityIdle: return .idle
        case SdkSidecarWorkActivityOffline: return .offline
        default: return nil
        }
    }

    /// The same in one word.
    static func state(_ activityId: String) -> String? {
        switch activityId {
        case SdkSidecarWorkActivityWorking: return sidecarText("program_status_working")
        case SdkSidecarWorkActivityWaiting: return sidecarText("program_status_waiting")
        case SdkSidecarWorkActivityIdle: return sidecarText("program_status_idle")
        case SdkSidecarWorkActivityOffline: return sidecarText("program_status_offline")
        default: return nil
        }
    }

    /// The end of a row that has such an activity and opens a page: its dot
    /// and its word, or the way alone where it isn't known.
    static func end(_ activityId: String) -> KitEnd {
        guard let dot = dot(activityId), let word = state(activityId) else { return .go() }
        return .status(dot, word)
    }

    /// "Waited 4 min for an approval".
    static func wait(_ wait: BotWorkStatus.Wait, now: Date) -> String {
        let minutes = wait.since.map { max(1, Int(now.timeIntervalSince($0) / 60)) } ?? 1
        return BotRunWords.waited(causeId: wait.causeId, time: BotRunWords.wait(minutes: minutes))
    }

    /// "12 of 20 · 1 failed · about 10 min left", "5 open · 14 done in 24 h",
    /// "Stopped at 9 of 20", "No runs yet", and without a plan "12 files read ·
    /// 3 written", empty before it did anything. `isPage` is the run's own page.
    static func progress(_ status: BotWorkStatus, isPage: Bool = false) -> String {
        switch status.stateId {
        case SdkSidecarWorkRun: break
        case SdkSidecarWorkLoading: return sidecarText("program_status_loading")
        case SdkSidecarWorkNoRuns: return sidecarText("program_status_no_runs")
        default: return sidecarText("program_status_unavailable")
        }
        let outcome = outcome(status.outcomeId)
        switch status.kindId {
        case SdkSidecarWorkKindSteps, SdkSidecarWorkKindCount:
            return counted(status, outcome: outcome)
        case SdkSidecarWorkKindOpenEnded:
            return outcome ?? KitRules.facts([
                status.open.map { sidecarText("program_status_open_steps", $0.formatted()) },
                status.doneInDay.map { sidecarText("program_status_recent_steps", $0.formatted(), 24.formatted()) },
            ]) ?? sidecarText("program_status_no_end")
        case SdkSidecarWorkKindNoGoal:
            return KitRules.facts(noPlan(status, isPage: isPage)) ?? ""
        default:
            return outcome ?? sidecarText("program_status_progress_unavailable")
        }
    }

    /// What stands for a run without a plan: how it ended once it is over,
    /// what it did, and its agents at work.
    private static func noPlan(_ status: BotWorkStatus, isPage: Bool = false, isNarrow: Bool = false) -> [String] {
        var facts = [outcome(status.outcomeId)].compactMap { $0 }
        facts += counts(status.counts, isPage: isPage, isNarrow: isNarrow)
        if let agentCount = status.agentsRunning, 0 < agentCount, !status.isOver {
            facts.append(sidecarText("program_status_agents_running", Int(agentCount)))
        }
        return facts
    }

    /// The same on one line, after what the run does now where it `hasState`.
    static func noPlanLine(_ status: BotWorkStatus, hasState: Bool = false) -> KitCutFacts {
        let word = hasState && !status.isOver ? state(status.activityId) : nil
        return KitCutFacts(
            whole: [word, word == nil ? nil : since(status)].compactMap { $0 } + noPlan(status),
            narrow: [word].compactMap { $0 } + noPlan(status, isNarrow: true)
        )
    }

    /// "12 files read", "3 written", "41 tool calls", "1 approval waiting":
    /// none where the run's device says nothing.
    static func counts(_ counts: BotWorkCounts?, isPage: Bool = false, isNarrow: Bool = false) -> [String] {
        (counts?.parts(isPage: isPage, isNarrow: isNarrow) ?? []).map { part in
            let count = Int(part.count)
            switch part.part {
            case .filesRead: return sidecarText("run_counts_files_read", count)
            case .filesWritten: return sidecarText("run_counts_files_written", count)
            case .written: return sidecarText("run_counts_written", count)
            case .filesOpen: return sidecarText("run_counts_files_open", count)
            case .open: return sidecarText("run_counts_open", count)
            case .toolCalls: return sidecarText("run_counts_tool_calls", count)
            case .approvalsWaiting: return sidecarText("run_counts_approvals_waiting", count)
            case .approvalsGiven: return sidecarText("run_counts_approvals_given", count)
            case .approvalsRefused: return sidecarText("run_counts_approvals_refused", count)
            }
        }
    }

    private static func counted(_ status: BotWorkStatus, outcome: String?) -> String {
        var count = sidecarText("program_status_progress_count", status.finished.formatted(), status.total.formatted())
        if !status.unit.isEmpty {
            count = sidecarText("program_status_count_with_unit", count, sidecarName(status.unit))
        }
        if let outcome {
            count = status.outcomeId == SdkSidecarWorkOutcomeDone
                ? outcome : sidecarText("program_status_outcome_at_count", outcome, count)
        }
        return KitRules.facts([
            count,
            status.failed == 0 ? nil : sidecarText("program_status_failed_count", status.failed.formatted()),
            status.added == 0 ? nil : sidecarText("bot_work_added", Int(status.added)),
            status.isOver || status.timeLeftSeconds <= 0
                ? nil : sidecarText("program_status_time_left", duration(seconds: status.timeLeftSeconds)),
        ]) ?? ""
    }

    /// "Working · running go test", "Offline · last seen 9 min. ago"; nil
    /// where it isn't known.
    static func activity(_ status: BotWorkStatus) -> String? {
        guard let word = state(status.activityId) else { return nil }
        return KitRules.facts([
            word,
            status.activityText.isEmpty ? nil : sidecarName(status.activityText),
            since(status),
            status.extraRuns == 0 ? nil : sidecarText("program_status_extra_runs", Int(status.extraRuns)),
        ])
    }

    /// Since when it does nothing, or isn't seen: at work, the last thing it
    /// did is now.
    private static func since(_ status: BotWorkStatus) -> String? {
        switch status.activityId {
        case SdkSidecarWorkActivityIdle:
            return status.lastActiveAt.map { sidecarText("program_status_active_time", sidecarWhen($0)) }
        case SdkSidecarWorkActivityOffline:
            return status.lastActiveAt.map { sidecarText("bot_work_seen_ago", sidecarWhen($0)) }
        default:
            return nil
        }
    }

    static func outcome(_ outcomeId: String) -> String? {
        switch outcomeId {
        case SdkSidecarWorkOutcomeDone: return sidecarText("program_status_completed")
        case SdkSidecarWorkOutcomeStopped: return sidecarText("program_status_stopped")
        case SdkSidecarWorkOutcomeFailed: return sidecarText("program_status_failed")
        case SdkSidecarWorkOutcomeEnded: return sidecarText("program_status_ended")
        default: return nil
        }
    }

    /// "10 min", "2 hr": a length of time in the largest unit it is a whole
    /// number of.
    static func duration(seconds: Int64) -> String {
        let units: Set<Duration.UnitsFormatStyle.Unit>
        if seconds % 86_400 == 0 {
            units = [.days]
        } else if seconds % 3_600 == 0 {
            units = [.hours]
        } else if seconds % 60 == 0 {
            units = [.minutes]
        } else {
            units = [.seconds]
        }
        return Duration.seconds(seconds).formatted(.units(allowed: units, width: .abbreviated))
    }
}
