//
//  BotRunWords.swift
//  URnetwork
//
//  The words of a run's states (DESIGN-UI T1). An id that this build doesn't
//  know has none, or says that nothing more is known here.
//

import Foundation
import URnetworkSdk

enum BotRunWords {
    /// The events that no calendar took, as the agent named them: the first
    /// few, then how many more there were.
    static func notAdded(_ events: BotThreadTool.NotAdded) -> [String] {
        let titles = events.titles.prefix(3)
        guard !titles.isEmpty else { return [] }
        let more = events.count - titles.count
        return titles.map { sidecarName($0) } + (0 < more ? [sidecarText("bridge_holds_more", Int64(more))] : [])
    }

    // MARK: amounts and times

    static func price(_ nanoUsd: Int64) -> String {
        KitMoney.text(nanoUsd: nanoUsd, form: .price)
    }

    /// "20 sec", "4 min".
    static func wait(millis: Int64) -> String {
        let units: Set<Duration.UnitsFormatStyle.Unit> = millis < 60_000 ? [.seconds] : [.minutes]
        return Duration.milliseconds(millis)
            .formatted(.units(allowed: units, width: .abbreviated, fractionalPart: .hide(rounded: .down)))
    }

    static func wait(minutes: Int) -> String {
        wait(millis: Int64(minutes) * 60_000)
    }

    /// "+15 min", "+1 hr".
    static func more(minutes: Int) -> String {
        "+" + BotWorkWords.duration(seconds: Int64(minutes) * 60)
    }

    /// "3:40 PM", with its day where that is not today.
    static func clock(_ at: Date) -> String {
        at.formatted(date: Calendar.current.isDateInToday(at) ? .omitted : .abbreviated, time: .shortened)
    }

    /// "83%", as the language writes it.
    static func share(percent: Int64) -> String {
        (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    /// "1.4 s".
    static func seconds(millis: Int64) -> String {
        let seconds = (Double(millis) / 1000).formatted(.number.precision(.fractionLength(0...1)))
        return sidecarText("bot_run_duration", seconds)
    }

    // MARK: a model

    /// How what a model or a machine is given is protected, from its
    /// evidence's label. One this build doesn't know shows as it is, so that
    /// it isn't missed; nil for none. With `isAlone` nothing behind the words
    /// says more, so they also say that a TEE's holder is known.
    static func seen(label: String, isAlone: Bool = false) -> String? {
        switch label {
        case "": return nil
        case "local": return sidecarText("bot_run_badge_local")
        case "A1": return sidecarText("bot_run_badge_tee")
        case "A2": return isAlone ? sidecarText("bot_run_badge_tee_holder") : sidecarText("bot_run_badge_tee")
        case "AP": return sidecarText("bot_run_badge_provider")
        case "none": return sidecarText("bot_run_badge_none")
        default: return label
        }
    }

    /// The same of the model a session runs on, for its pill.
    static func seen(_ model: BotRunScreen.Model) -> String? {
        switch model.seenId {
        case SdkSidecarBotModelSeenTee: return sidecarText("bot_run_badge_tee")
        case SdkSidecarBotModelSeenDevice: return sidecarText("bot_run_badge_local")
        default: return nil
        }
    }

    /// Why the chosen model can't be sent to; nil while it can.
    static func hold(_ holdId: String) -> String? {
        switch holdId {
        case SdkSidecarBotHoldReview: return sidecarText("attached_title")
        case SdkSidecarBotHoldTeam: return sidecarText("models_team_tee_floor")
        case SdkSidecarBotHoldTeamTierOff: return sidecarText("model_tiers_model_off_team")
        case SdkSidecarBotHoldTierOff: return sidecarText("model_tiers_model_off")
        case SdkSidecarBotHoldRefused: return sidecarText("models_not_allowed")
        default: return nil
        }
    }

    // MARK: the composer

    static func command(_ command: String) -> String? {
        switch command {
        case SdkSidecarBotCommandNew: return sidecarText("bot_run_new_session")
        case SdkSidecarBotCommandCompact: return sidecarText("bot_run_compact_title")
        case SdkSidecarBotCommandModel: return sidecarText("bot_run_models_title")
        case SdkSidecarBotCommandTemplates: return sidecarText("templates")
        default: return nil
        }
    }

    /// What the core says of a failure is never shown: its text is not for a
    /// person, and may name what isn't theirs to see.
    static func notice(_ notice: BotRunScreen.Notice) -> String {
        switch notice.id {
        case SdkSidecarBotNoticeUnknownCommand: return sidecarText("bot_run_unknown_command", sidecarName(notice.text))
        case SdkSidecarBotNoticeUnknownModel: return sidecarText("bot_run_unknown_model", sidecarName(notice.text))
        case SdkSidecarBotNoticeNextModel: return sidecarText("bot_run_next_model", sidecarName(notice.text))
        case SdkSidecarBotNoticeNoSession: return sidecarText("bot_run_no_session")
        case SdkSidecarBotNoticeSendOffline:
            return KitRules.facts([sidecarText("bot_run_send_failed"), sidecarText("bot_agent_status_offline")]) ?? ""
        case SdkSidecarBotNoticeSendUnsure: return sidecarText("bot_agents_send_unsure")
        case SdkSidecarBotNoticeStopFailed: return sidecarText("something_went_wrong")
        default: return withReason(sidecarText("bot_run_send_failed"), notTakenReason(notice.failedId))
        }
    }

    /// What failed has no full stop, so why is a line of its own.
    static func withReason(_ failed: String, _ reason: String?) -> String {
        [failed, reason].compactMap { $0 }.joined(separator: "\n")
    }

    /// Why the Bot didn't take a message, a model or a compacting.
    static func notTakenReason(_ failedId: String) -> String? {
        switch failedId {
        // the agents' settings are in the person's own storage
        case SdkSidecarBotFailedNotReady, SdkSidecarBotFailedNoVault: return sidecarText("storage_being_set_up")
        case SdkSidecarBotFailedNothingToCompact: return sidecarText("bot_run_compact_nothing")
        case SdkSidecarBotFailedPickModel: return sidecarText("bot_run_pick_model")
        default: return nil
        }
    }

    /// "Nothing to compact" is the whole of it.
    static func notCompacted(_ failedId: String) -> String {
        let reason = notTakenReason(failedId)
        if failedId == SdkSidecarBotFailedNothingToCompact, let reason {
            return reason
        }
        return withReason(sidecarText("bot_run_compact_failed"), reason)
    }

    /// Why a run or its compacting ended on an error.
    static func failed(_ failedId: String) -> String? {
        switch failedId {
        case SdkSidecarThreadFailedPlanNotAllowed, SdkSidecarThreadFailedModelRefused:
            return sidecarText("bot_run_failed_model")
        case SdkSidecarThreadFailedPlanLimit: return sidecarText("bot_run_failed_plan_limit")
        case SdkSidecarThreadFailedInsufficientQuota: return sidecarText("bot_run_failed_credit")
        case SdkSidecarThreadFailedCapacity: return sidecarText("bot_run_failed_busy")
        case SdkSidecarThreadFailedPaused: return sidecarText("bot_run_failed_paused")
        case SdkSidecarThreadFailedContextLength: return sidecarText("bot_run_failed_long")
        case SdkSidecarThreadFailedEngineFailed, SdkSidecarThreadFailedEgressUnavailable:
            return sidecarText("bot_run_failed_engine")
        case SdkSidecarThreadFailedDisclosureRequired: return sidecarText("bot_run_failed_disclosure")
        case SdkSidecarThreadFailedTeeUnverified: return sidecarText("bot_run_failed_unproved")
        case SdkSidecarThreadFailedServiceModel: return sidecarText("bot_run_failed_limited")
        default: return nil
        }
    }

    static func isFailure(_ notice: BotRunScreen.Notice) -> Bool {
        [
            SdkSidecarBotNoticeSendFailed, SdkSidecarBotNoticeSendOffline,
            SdkSidecarBotNoticeSendUnsure, SdkSidecarBotNoticeStopFailed,
        ].contains(notice.id)
    }

    /// An answer or a change that was not taken, and why.
    static func notTaken(_ reasonId: String) -> String {
        switch reasonId {
        case SdkSidecarRunActOffline: return sidecarText("bot_thr_offline")
        case SdkSidecarRunActChanged: return sidecarText("bot_thr_changed")
        default: return sidecarText("bot_run_answer_failed")
        }
    }

    // MARK: what is left open (T35)

    /// The parts by their names, and one count for where they don't fit. Nil
    /// until it was read, and where nothing is open but the sdk doesn't say that
    /// nothing is left: a count of none isn't that.
    static func leftOpen(_ counts: BotLeftOpenCounts) -> (parts: String, short: String)? {
        if counts.isNothingLeft {
            return (sidecarText("bot_thr_zero"), sidecarText("bot_thr_zero"))
        }
        guard counts.shown.body == .content || counts.shown.body == .empty, 0 < counts.openCount else { return nil }
        let short = sidecarText("bot_thr_open", counts.openCount)
        let parts = KitRules.facts([
            counts.questionCount == 0 ? nil : sidecarText("bot_thr_questions", counts.questionCount),
            counts.workCount == 0 ? nil : sidecarText("bot_thr_unmerged", counts.workCount),
            counts.problemCount == 0 ? nil : sidecarText("bot_thr_problems", counts.problemCount),
        ])
        return (parts ?? short, short)
    }

    /// Whether this device keeps folders with unsaved work (T85), nil for
    /// nothing to say: there are none, or it isn't known yet.
    static func kept(_ keptId: String) -> String? {
        switch keptId {
        case SdkSidecarLeftOpenKeptWork: return sidecarText("kept_title")
        case SdkSidecarLeftOpenKeptUnread: return sidecarText("bot_thr_kept_unread")
        default: return nil
        }
    }

    // MARK: the transcript

    /// Over a text that a teammate wrote into the person's session.
    static func from(guest name: String) -> String {
        name.isEmpty ? sidecarText("agent_access_from_teammate") : sidecarText("agent_access_from", sidecarAddress(name))
    }

    /// Over the thread, one line for each removed device.
    static func notChecked(deviceName: String) -> String {
        sidecarText("thread_not_checked", sidecarName(deviceName))
    }

    /// In the place of a text that a removed device erased, unchecked.
    static func hidden(by deviceName: String) -> String {
        sidecarText("thread_gone_hidden", sidecarName(deviceName))
    }

    static func gone(_ goneId: String) -> String {
        switch goneId {
        case SdkSidecarThreadGoneErased: return sidecarText("bot_run_gone_erased")
        case SdkSidecarThreadGoneExpired: return sidecarText("bot_run_gone_expired")
        case SdkSidecarThreadGoneAway: return sidecarText("bot_run_gone_away")
        default: return sidecarText("bot_run_gone_invalid")
        }
    }

    /// What a call waits for, or was refused for want of. Nil where the run's
    /// device didn't say, or says what this build has no words for.
    static func needs(_ needsId: String, of thing: String, deviceName: String) -> String? {
        switch needsId {
        case SdkSidecarThreadNeedsApproval: return sidecarText("bot_run_needs_approval")
        case SdkSidecarThreadNeedsPrivateInput:
            return deviceName.isEmpty
                ? sidecarText("bot_run_needs_private_input")
                : sidecarText("bot_run_needs_private_input_on", sidecarName(deviceName))
        case SdkSidecarThreadNeedsPrivateInputNotHere: return sidecarText("bot_run_needs_private_input_not_here")
        case SdkSidecarThreadNeedsFile:
            return thing.isEmpty ? nil : sidecarText("bot_run_needs_file", sidecarAddress(thing))
        case SdkSidecarThreadNeedsDisclosure: return sidecarText("bot_run_needs_disclosure")
        case SdkSidecarThreadNeedsConnection: return sidecarText("bot_run_needs_connection")
        case SdkSidecarThreadNeedsConfirmation: return sidecarText("bot_run_needs_confirmation")
        default: return nil
        }
    }

    /// Why a search went on to the company that answered it, and that the first one
    /// may have read it too.
    static func passed(_ passed: BotThreadTool.Passed, to providerName: String) -> String {
        let id: String
        switch passed.reasonId {
        case SdkSidecarThreadSearchPassedRefused: id = "thread_search_passed_refused"
        case SdkSidecarThreadSearchPassedRateLimited: id = "thread_search_passed_busy"
        case SdkSidecarThreadSearchPassedPrice, SdkSidecarThreadSearchPassedPayee: id = "thread_search_passed_payment"
        case SdkSidecarThreadSearchPassedClosed: id = "thread_search_passed_closed"
        default: id = "thread_search_passed_unavailable"
        }
        return sidecarText(id, sidecarName(passed.providerName), sidecarName(providerName))
    }

    /// What became of a parked call.
    static func parkedOutcome(_ outcomeId: String) -> String? {
        switch outcomeId {
        case "": return nil
        case "ran": return sidecarText("bot_run_approved")
        case "changed": return sidecarText("bot_run_approval_changed")
        case "refused", "denied": return sidecarText("bot_run_denied")
        default: return sidecarText("bot_run_approval_closed")
        }
    }

    static func approval(_ approval: BotThreadApproval) -> String {
        if approval.isChanged {
            return sidecarText("bot_run_approval_changed")
        }
        if approval.isAutomatic {
            return sidecarText("bot_run_approved_auto")
        }
        switch approval.stateId {
        case "": return sidecarText(approval.isUnsent ? "bot_run_approval_unsent" : "bot_run_approval_title")
        case "approved": return sidecarText("bot_run_approved")
        case "denied": return sidecarText("bot_run_denied")
        default: return sidecarText("bot_run_approval_closed")
        }
    }

    static func step(_ stateId: String) -> String {
        switch stateId {
        case "doing": return sidecarText("bot_work_step_doing")
        case "done": return sidecarText("bot_work_step_done")
        case "failed": return sidecarText("bot_work_step_failed")
        case "skipped": return sidecarText("bot_work_step_skipped")
        case "blocked": return sidecarText("bot_work_step_blocked")
        default: return sidecarText("bot_work_step_todo")
        }
    }

    static func plan(_ plan: BotThreadPlan) -> String? {
        KitRules.facts([
            plan.isNewGoal ? sidecarText("bot_work_new_goal") : nil,
            plan.totalCount == 0 ? nil : sidecarText("bot_work_of", plan.doneCount, plan.totalCount),
            plan.addedCount == 0 ? nil : sidecarText("bot_work_added", plan.addedCount),
            plan.failedCount == 0 ? nil : sidecarText("bot_work_failed", plan.failedCount),
            plan.blockedCount == 0 ? nil : sidecarText("bot_work_blocked", plan.blockedCount),
            plan.skippedCount == 0 ? nil : sidecarText("bot_work_skipped", plan.skippedCount),
            plan.togetherCount < 2 ? nil : sidecarText("plan_simultaneous", plan.togetherCount),
        ])
    }

    static func severity(_ severityId: String) -> String? {
        switch severityId {
        case SdkSidecarReviewSeverityMinor: return sidecarText("delivery_review_minor")
        case SdkSidecarReviewSeverityMajor: return sidecarText("delivery_review_major")
        case SdkSidecarReviewSeverityBlocker: return sidecarText("delivery_review_blocker")
        default: return nil
        }
    }

    /// After each answer: its model, what it cost and what the run did.
    static func status(_ status: BotThreadStatus) -> String? {
        KitRules.facts([status.model, seen(label: status.seenId), costs(status)])
    }

    /// What it cost and what the run did, beside the model.
    static func costs(_ status: BotThreadStatus) -> String? {
        KitRules.facts([
            status.nanoUsd <= 0 ? nil : sidecarText("bot_run_cost_answer", price(status.nanoUsd)),
            status.runNanoUsd <= 0 ? nil : sidecarText("bot_run_cost_run", price(status.runNanoUsd)),
            status.mentorCount <= 0 ? nil : sidecarText("amp_mentor_count", status.mentorCount),
            status.mentorNanoUsd <= 0 ? nil : price(status.mentorNanoUsd),
            status.attempt < 2 ? nil : sidecarText("amp_attempt", status.attempt),
        ])
    }

    /// How long a run waited, and for what: one sentence for each cause the
    /// core has, and the time alone for one it has since.
    static func waited(causeId: String, time: String) -> String {
        switch causeId {
        case "person": return sidecarText("bot_waited_person", time)
        case "approval": return sidecarText("bot_waited_approval", time)
        case "job": return sidecarText("bot_waited_job", time)
        case "agent": return sidecarText("bot_waited_agent", time)
        case "provider": return sidecarText("bot_waited_provider", time)
        case "store": return sidecarText("bot_waited_store", time)
        case "session": return sidecarText("bot_waited_session", time)
        case "device": return sidecarText("bot_waited_device", time)
        case "key": return sidecarText("bot_waited_key", time)
        case "host": return sidecarText("bot_waited_host", time)
        default: return sidecarText("bot_waited_other", time)
        }
    }

    /// Nil for a line of a newer core, whose meaning isn't known here.
    static func line(_ line: BotThreadLine) -> String? {
        switch line.whatId {
        case SdkSidecarThreadLinePickWarning: return line.text
        case SdkSidecarThreadLinePlanCut: return sidecarText("bot_deadline_cut", sidecarName(line.text))
        case SdkSidecarThreadLineCompacting: return sidecarText("bot_run_compacting")
        case SdkSidecarThreadLineCompacted: return sidecarText("bot_run_compacted", line.first, line.second)
        case SdkSidecarThreadLineCompactFailed: return sidecarText("bot_run_compact_failed")
        case SdkSidecarThreadLineAborted: return sidecarText("bot_run_stopped")
        case SdkSidecarThreadLineProblem: return sidecarText("bot_run_problem_reported")
        case SdkSidecarThreadLineWaited:
            // what the line's text has of it is the core's English
            return waited(causeId: line.causeId, time: wait(millis: line.first))
        case SdkSidecarThreadLineFailed: return sidecarText("bot_run_run_failed")
        case SdkSidecarThreadLineRetrying: return sidecarText("bot_run_retrying", line.first, line.second)
        case SdkSidecarThreadLineSpawned:
            // where it runs, "" beside the run itself
            return line.detail.isEmpty
                ? sidecarText("bot_run_spawned", sidecarName(line.text))
                : sidecarText("bot_run_spawned_on", sidecarName(line.text), sidecarName(line.detail))
        case SdkSidecarThreadLineExited: return sidecarText("bot_run_exited", sidecarName(line.text))
        case SdkSidecarThreadLinePlanLimit: return sidecarText("plan_limit_title", sidecarName(line.text))
        case SdkSidecarThreadLineEnded: return sidecarText("bot_run_ended")
        case SdkSidecarThreadLineNotesNotStored:
            return line.detail == SdkSidecarThreadNotesNotRead
                ? sidecarText("bot_run_notes_not_read") : sidecarText("bot_run_notes_unavailable")
        default: return nil
        }
    }
}

/// The first or the last lines of a long text.
enum BotFold {
    /// The first or the last `count` lines of `text`, or nil where that is all
    /// of it. What ends in blank lines has no more lines for them.
    static func lines(_ text: String, _ count: Int, fromEnd: Bool) -> String? {
        let whole = trimmed(text)
        var seen = 0
        if fromEnd {
            var at = whole.endIndex
            while seen < count {
                guard let line = whole[..<at].lastIndex(where: \.isNewline) else { return nil }
                at = line
                seen += 1
            }
            return String(whole[whole.index(after: at)...])
        }
        var from = whole.startIndex
        var at = whole.startIndex
        while seen < count {
            guard let line = whole[from...].firstIndex(where: \.isNewline) else { return nil }
            at = line
            from = whole.index(after: line)
            seen += 1
        }
        return String(whole[..<at])
    }

    /// Without the white space it ends in.
    static func trimmed(_ text: String) -> Substring {
        guard let last = text.lastIndex(where: { !$0.isWhitespace }) else { return "" }
        return text[...last]
    }
}
