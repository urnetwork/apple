//
//  BotProgramWords.swift
//  URnetwork
//
//  What the pages of programs say alike.
//

import Foundation
import URnetworkSdk

enum BotProgramWords {
    /// The heading of a group: by section in a short list, by what they do now
    /// in a longer one.
    static func group(_ groupId: String) -> String {
        switch groupId {
        case SdkSidecarProgramSectionRunning: return sidecarText("programs_section_running")
        case SdkSidecarProgramSectionScheduled: return sidecarText("programs_section_scheduled")
        case SdkSidecarProgramSectionFavorites: return sidecarText("programs_section_favorites")
        case SdkSidecarProgramSectionRecent: return sidecarText("programs_section_recent")
        case SdkSidecarProgramSectionOther: return sidecarText("programs_section_other")
        case SdkSidecarProgramNeedsYou: return sidecarText("programs_group_needs_you")
        case SdkSidecarProgramActive: return sidecarText("program_status_working")
        case SdkSidecarProgramIdle: return sidecarText("program_status_idle")
        case SdkSidecarProgramOffline: return sidecarText("program_status_offline")
        case SdkSidecarProgramNotRunning: return sidecarText("programs_group_not_running")
        default: return sidecarText("program_status_unavailable")
        }
    }

    /// Where a program came from: "From a prompt", or its kind and the
    /// source's own words. Nil for a kind this app doesn't know.
    static func from(kindId: String, source: String) -> String? {
        let kind: String?
        switch kindId {
        case SdkSidecarProgramKindPrompt: kind = sidecarText("programs_prompt")
        case SdkSidecarProgramKindImport: kind = sidecarText("programs_imported")
        case SdkSidecarProgramKindDerived: kind = sidecarText("programs_derived")
        default: kind = nil
        }
        return KitRules.facts([kind, source])
    }

    static func place(_ place: BotProgramPlace) -> String {
        guard place.name.isEmpty else { return place.name }
        switch place.kindId {
        case SdkSidecarProgramPlaceThisDevice: return sidecarText("bot_run_this_device")
        case SdkSidecarProgramPlaceEnclave: return sidecarText("programs_place_enclave")
        default: return sidecarText("programs_place_device")
        }
    }

    /// "2 of 3 agents running · This device and nas".
    static func agents(_ program: BotProgram) -> String? {
        var places: [String] = []
        for place in program.places.map(place) where !places.contains(place) {
            places.append(place)
        }
        return KitRules.facts([
            sidecarText("programs_row_agents", program.agentsRunning, program.agentsTotal),
            places.isEmpty ? nil : places.formatted(.list(type: .and)),
        ])
    }

    /// When its schedule runs it next, or that a run of it waits on the person.
    static func next(isPaused: Bool, at: Date?) -> String? {
        if isPaused {
            return sidecarText("programs_row_schedule_paused")
        }
        return at.map { sidecarText("programs_row_next_run", time($0)) }
    }

    /// "Dec 29 at 7:00 AM", with its year where that is another.
    static func time(_ at: Date) -> String {
        let format = Date.FormatStyle.dateTime.month(.abbreviated).day().hour().minute()
        return at.formatted(
            Calendar.current.isDate(at, equalTo: Date(), toGranularity: .year) ? format : format.year()
        )
    }

    static func money(_ nanoUsd: Int64) -> String {
        KitMoney.text(nanoUsd: nanoUsd, form: .balance)
    }

    /// The one line under a program's name.
    static func row(_ program: BotProgram) -> String? {
        let isRunning = 0 < program.agentsRunning && !program.isNotChecked
        let facts: [String?] = [
            program.failedId.isEmpty ? nil : sidecarText("connected_apps_unconfirmed"),
            program.isFavorite && program.groupId != SdkSidecarProgramSectionFavorites
                ? sidecarText("programs_favorite") : nil,
            // where any other came from is on its own page
            program.kindId == SdkSidecarProgramKindImport ? from(kindId: program.kindId, source: program.source) : nil,
            // no agents and no spend say nothing of one that isn't running
            isRunning ? agents(program) : nil,
            // off says more than anything that it did
            program.isNotChecked ? sidecarText("programs_not_checked") : nil,
            program.spendTodayNanoUsd.flatMap {
                isRunning || 0 < $0 ? sidecarText("programs_row_spend_today", money($0)) : nil
            },
            program.isNotChecked ? nil : next(isPaused: program.isSchedulePaused, at: program.nextRunAt),
            program.problemCount == 0 ? nil : sidecarText(
                "bot_sessions_group_count", sidecarText("programs_open_problems"), program.problemCount
            ),
            program.status.isRun || program.isNotChecked ? nil : BotWorkWords.progress(program.status),
        ]
        return KitRules.facts(facts)
    }

    static func external(_ agent: BotProgramsScreen.External) -> String? {
        KitRules.facts([agent.harness, agent.model, agent.place.map(place)])
    }

    /// One of each kind at a time, as the sdk narrows them: the id has what it
    /// is before the sdk's own.
    static func filters(_ screen: BotProgramsScreen) -> [KitOption<BotProgramFilter>] {
        screen.groups.map {
            KitOption(id: .activity($0.id), label: [group($0.id), $0.count.formatted()].joined(separator: " "))
        } + [
            KitOption(id: .kind(SdkSidecarProgramKindPrompt), label: sidecarText("programs_prompt")),
            KitOption(id: .kind(SdkSidecarProgramKindTemplate), label: sidecarText("templates")),
            KitOption(id: .kind(SdkSidecarProgramKindImport), label: sidecarText("programs_imported")),
            KitOption(id: .kind(SdkSidecarProgramKindDerived), label: sidecarText("programs_derived")),
            KitOption(id: .place(SdkSidecarProgramPlaceThisDevice), label: sidecarText("bot_run_this_device")),
            KitOption(id: .place(SdkSidecarProgramPlaceDevice), label: sidecarText("programs_place_device")),
            KitOption(id: .place(SdkSidecarProgramPlaceEnclave), label: sidecarText("programs_place_enclave")),
        ]
    }

    // MARK: what a removed device turned off

    /// The device by its name, and where none is known what it was.
    static func removed(_ deviceName: String) -> String {
        deviceName.isEmpty ? sidecarText("programs_removed_device") : sidecarName(deviceName)
    }

    /// Under a text that can be kept: what it is, when it was saved and where,
    /// and that it is read and trusted again where nobody checked it.
    static func lines(of text: BotProgramScreen.NotChecked.Text) -> String {
        [
            text.about.isEmpty ? nil : text.about,
            text.savedAt.map { sidecarText("programs_text_saved", time($0), removed(text.deviceName)) },
            text.isNotChecked ? sidecarText("programs_text_not_checked") : nil,
        ].compactMap { $0 }.joined(separator: "\n")
    }

    /// What keeping a text does, asked before it, with each personal plan that
    /// is chosen again.
    static func keepQuestion(_ text: BotProgramScreen.NotChecked.Text) -> String {
        ([sidecarText("programs_keep_body")] + text.plans.map {
            sidecarText("programs_keep_plan", sidecarName($0.agent), sidecarName($0.model))
        }).joined(separator: "\n")
    }

    // MARK: a program's page

    static func deadline(_ page: BotProgramScreen.Page) -> String {
        if 0 < page.itemDeadlineSeconds {
            return sidecarText("programs_deadline_item", BotWorkWords.duration(seconds: page.itemDeadlineSeconds))
        }
        return 0 < page.deadlineSeconds
            ? BotWorkWords.duration(seconds: page.deadlineSeconds) : sidecarText("bot_deadline_none")
    }

    /// How far a run came, and what it cost: a refined one beside the last
    /// plain one.
    static func run(_ run: BotProgramScreen.Run) -> String? {
        KitRules.facts([
            BotWorkWords.progress(run.status, isPage: true),
            run.spendNanoUsd.map(money),
            run.refinedNanoUsd.map { [sidecarText("programs_refine_runs"), money($0)].joined(separator: " ") },
            run.plainNanoUsd == 0
                ? nil : [sidecarText("programs_refine_previous_plain"), money(run.plainNanoUsd)].joined(separator: " "),
        ])
    }

    /// When it runs next, or what a paused one waits for, and under that one
    /// sentence at most: that this computer starts none now, else what became of
    /// the last time (PORTING-PROGRAMS.md has the order).
    static func times(_ times: BotProgramScreen.Times) -> String? {
        // in place of the next run
        if !times.offDeviceId.isEmpty {
            return sidecarText("programs_schedule_off_removed", removed(times.offDeviceName))
        }
        let saving = times.monthSavingNanoUsd == 0
            ? nil : sidecarText("programs_local_month_saving", money(times.monthSavingNanoUsd))
        let sentence = paused(times.pausedId)
        let lines = [
            sentence,
            KitRules.facts([sentence == nil ? next(isPaused: times.isPaused, at: times.nextRunAt) : nil, saving]),
            times.isPaused ? nil : trouble(times),
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private static func trouble(_ times: BotProgramScreen.Times) -> String? {
        if times.isNotStarting {
            return sidecarText("programs_schedule_not_starting")
        }
        return failed(times)
            ?? (times.isInterrupted ? sidecarText("programs_schedule_interrupted") : nil)
            ?? skipped(times)
    }

    /// Why the time that was due last had no run; nil where it had one.
    private static func skipped(_ times: BotProgramScreen.Times) -> String? {
        guard let at = times.skippedAt.map(time) else { return nil }
        switch times.skippedId {
        case SdkSidecarScheduleSkippedLate: return sidecarText("programs_schedule_skipped_late", at)
        case SdkSidecarScheduleSkippedBusy: return sidecarText("programs_schedule_skipped_busy", at)
        case SdkSidecarScheduleSkippedLimit: return sidecarText("programs_schedule_skipped_limit", at)
        default: return nil
        }
    }

    /// Why the last run failed; nil where it didn't. One of a later sdk ended
    /// before it was done too.
    private static func failed(_ times: BotProgramScreen.Times) -> String? {
        guard !times.failedId.isEmpty, let at = times.failedAt.map(time) else { return nil }
        switch times.failedId {
        case SdkSidecarScheduleFailedProvider: return sidecarText("programs_schedule_failed_provider", at)
        case SdkSidecarScheduleFailedPlanLimit: return sidecarText("programs_schedule_failed_plan_limit", at)
        case SdkSidecarScheduleFailedSpendLimit: return sidecarText("programs_schedule_failed_spend_limit", at)
        case SdkSidecarScheduleFailedUnanswered: return sidecarText("programs_schedule_failed_unanswered", at)
        default: return sidecarText("programs_schedule_failed_unfinished", at)
        }
    }

    /// What the person has to do before a paused schedule runs again, nil where
    /// this version has no word for it.
    private static func paused(_ id: String) -> String? {
        switch id {
        case SdkSidecarSchedulePausedApproval: return sidecarText("programs_schedule_paused_approval")
        case SdkSidecarSchedulePausedModel: return sidecarText("programs_schedule_paused_model")
        case SdkSidecarSchedulePausedBudget: return sidecarText("programs_schedule_paused_budget")
        case SdkSidecarSchedulePausedBalance: return sidecarText("programs_schedule_paused_balance")
        case SdkSidecarSchedulePausedProgram: return sidecarText("programs_schedule_paused_program")
        default: return nil
        }
    }

    /// What refining means, and last what a provider of the model could see,
    /// whole: the core's own words where they aren't ones this app has.
    static func refine(_ refine: BotProgramScreen.Refine) -> [String] {
        let isKnown = refine.termsId == SdkSidecarRefineTermsEstimate
        return [
            isKnown ? sidecarText("programs_refine_estimate") : refine.cost,
            sidecarText("programs_refine_copies"),
            isKnown ? sidecarText("programs_refine_approval") : refine.approval,
            sidecarText("programs_refine_scheduled"),
            refine.disclosure,
        ].filter { !$0.isEmpty }
    }

    /// Off, automatic or the model.
    static func reviewer(_ reviewer: BotProgramScreen.Reviewer) -> String {
        switch reviewer.reviewerId {
        case SdkSidecarReviewerNone: return String(localized: "Off")
        case SdkSidecarReviewerAuto:
            return KitRules.facts([sidecarText("dev_ip_family_auto"), reviewer.model]) ?? ""
        default: return reviewer.model
        }
    }

    /// What two checks of a delivery reserve, to the last digit, and that the
    /// reviewer is of the worker's own family.
    static func reviewerPrice(_ reviewer: BotProgramScreen.Reviewer) -> String? {
        KitRules.facts([
            reviewer.holdNanoUsd == 0
                ? nil : sidecarText("programs_review_hold", KitMoney.text(nanoUsd: reviewer.holdNanoUsd, form: .exact)),
            reviewer.isSameFamily ? sidecarText("programs_review_same_family") : nil,
        ])
    }

    /// A template check's state in one word; nil where it has none.
    static func check(_ stateId: String) -> String? {
        switch stateId {
        case SdkSidecarTemplateCheckPaused: return sidecarText("burner_paused")
        case SdkSidecarTemplateCheckFindings: return sidecarText("templates_findings")
        case SdkSidecarTemplateCheckPassing: return sidecarText("templates_passing")
        case SdkSidecarTemplateCheckUnavailable: return sidecarText("templates_unavailable")
        default: return nil
        }
    }

    /// What the repository says of a pull request, in its own words where this
    /// app has none for it.
    static func ci(_ ciId: String) -> String {
        ciId == "passing" ? sidecarText("templates_passing") : ciId
    }

    static func stop(_ program: BotProgram, run: @escaping () -> Void) -> KitConfirmation {
        KitConfirmation(
            title: sidecarText("programs_stop_title", sidecarName(program.name)),
            message: sidecarText("programs_stop_local"),
            action: KitAction(label: sidecarText("bot_run_stop"), isDanger: true, run: run)
        )
    }
}

/// What the list is narrowed to: one of each at a time.
enum BotProgramFilter: Hashable {
    case activity(String)
    case kind(String)
    case place(String)
}
