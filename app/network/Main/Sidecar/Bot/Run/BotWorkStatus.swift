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

/// The bar and its words, and the dot and its words. One that has no run, or
/// couldn't be read, says so in one line.
struct BotWorkLines: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let status: BotWorkStatus
    /// one line under the bar
    var isShort = false

    var body: some View {
        let words = BotWorkWords.progress(status)
        if let dot = BotWorkWords.dot(status.activityId), !status.isOver {
            KitProgressLines(
                progress: status.progress, dot: dot, words: words, activity: BotWorkWords.activity(status),
                isShort: isShort
            )
        } else {
            // how it ended, or an activity that isn't known: no dot says either
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                if let progress = status.progress {
                    KitProgressBar(progress: progress, spoken: words)
                        .padding(.vertical, KitSpace.xs)
                }
                Text(verbatim: words)
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .lineLimit(isShort ? 1 : nil)
                    .accessibilityHidden(status.progress != nil)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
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
    /// "Stopped at 9 of 20", "No runs yet".
    static func progress(_ status: BotWorkStatus) -> String {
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
            return outcome ?? KitRules.facts([
                sidecarText("program_status_no_goal"),
                status.agentsRunning.map { sidecarText("program_status_agents_running", Int($0)) },
            ]) ?? ""
        default:
            return outcome ?? sidecarText("program_status_progress_unavailable")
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
        // since when it does nothing, or isn't seen: at work, the last thing
        // it did is now
        var since: String?
        switch status.activityId {
        case SdkSidecarWorkActivityIdle:
            since = status.lastActiveAt.map { sidecarText("program_status_active_time", sidecarWhen($0)) }
        case SdkSidecarWorkActivityOffline:
            since = status.lastActiveAt.map { sidecarText("bot_work_seen_ago", sidecarWhen($0)) }
        default:
            break
        }
        return KitRules.facts([
            word,
            status.activityText.isEmpty ? nil : sidecarName(status.activityText),
            since,
            status.extraRuns == 0 ? nil : sidecarText("program_status_extra_runs", Int(status.extraRuns)),
        ])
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
