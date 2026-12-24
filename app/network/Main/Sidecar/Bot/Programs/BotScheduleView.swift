//
//  BotScheduleView.swift
//  URnetwork
//
//  A program's schedule (DESIGN-UI T18): when it runs and where, what a run
//  may do and spend, and then all of what the approval will allow, on the same
//  page, before it is made.
//

import SwiftUI
import URnetworkSdk

struct BotScheduleView: View {
    let programId: String
    /// it is made: the program shows it
    let onDone: () -> Void

    var body: some View {
        SidecarScreen(open: { BotScheduleController($0, programId: programId) }) { screen, controller in
            BotSchedulePage(screen: screen, controller: controller)
                .onChange(of: screen?.review.isDone ?? false) { isDone in
                    if isDone {
                        onDone()
                    }
                }
        }
    }
}

private struct BotSchedulePage: View {
    /// What is open over the form.
    private enum Sheet: Identifiable {
        case time
        case dueTime
        case date
        case hours
        case dueMinutes
        case catchUp
        case pause
        /// an SdkSidecarScheduleReach* kind
        case reach(String)
        case finish

        var id: String {
            switch self {
            case .reach(let kindId): return "reach \(kindId)"
            default: return "\(self)"
            }
        }
    }

    @State private var sheet: Sheet?

    let screen: BotScheduleScreen?
    let controller: BotScheduleController?

    private var review: BotReview { screen?.review ?? BotReview() }

    var body: some View {
        KitScreen(title: sidecarText("programs_schedule")) {
            KitRead(
                shown: screen?.shown ?? .loading,
                words: .page(empty: sidecarText("programs_failed"), failed: sidecarText("programs_failed")),
                skeletonCount: 6,
                onRetry: { controller?.retry() }
            ) {
                if let terms = screen?.terms {
                    BotScheduleTermsPage(terms: terms, review: review, controller: controller)
                } else if let form = screen?.form {
                    self.form(form)
                }
            }
            .padding(.top, screen?.form == nil ? KitSpace.gap(.block) : 0)
            KitRequestEnd()
        }
        .kitFoot(isShown: screen?.form != nil, request: screen?.terms == nil ? nil : review.asked) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                // what is still open, beside the button that waits for it
                if screen?.terms == nil, let needs = BotScheduleWords.needs(screen?.form?.problemIds ?? []) {
                    KitNote(text: needs)
                }
                BotReviewFoot(
                    review: review,
                    act: sidecarText("programs_schedule"),
                    onChange: { controller?.back() },
                    onReview: { controller?.review() },
                    onAct: { controller?.act($0) }
                )
            }
        }
        // one that went with its form is closed
        .sidecarSheet(screen?.form == nil ? nil : sheet, id: \.id, onClose: { sheet = nil }) { sheet in
            if let form = screen?.form {
                self.sheet(sheet, form)
            }
        }
    }

    // MARK: the form

    @ViewBuilder
    private func form(_ form: BotScheduleScreen.Form) -> some View {
        if form.isReachUnread {
            KitPageNote(sidecarText("programs_reach_unread"))
        }
        KitSection(title: sidecarText("programs_when")) {
            KitChoice(
                label: sidecarText("programs_when"),
                options: BotScheduleWords.every,
                selected: form.time.everyId,
                onSelect: { controller?.setEvery($0) }
            )
        }
        KitSection {
            KitGroup { times(form) }
        }
        KitSection(title: sidecarText("bot_agent_runs_on")) {
            KitGroup {
                if form.runners.isEmpty {
                    KitCardText(text: sidecarText("programs_no_runner"))
                }
                ForEach(form.runners) { runner in
                    KitRow(
                        title: runner.name,
                        supporting: BotScheduleWords.standing(runner),
                        end: .choice(isChosen: runner.id == form.runnerId),
                        isEnabled: runner.isFit,
                        isWhole: true
                    ) { controller?.setRunner(runner) }
                }
                BotAppOpenRow(isHere: form.isRunHere)
            }
        }
        reach(form)
        KitSection(title: sidecarText("programs_budget")) {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                BotFormField(label: sidecarText("programs_run_budget"), value: form.runBudget, kind: .amount) {
                    controller?.setRunBudget($0)
                }
                BotFormField(
                    label: sidecarText("programs_month_budget"), value: form.monthBudget, kind: .amount,
                    note: form.problemIds.contains(SdkSidecarScheduleMonthUnderRun)
                        ? sidecarText("programs_month_under_run") : nil
                ) { controller?.setMonthBudget($0) }
            }
        }
        KitPageNote(sidecarText("programs_schedule_notice"))
    }

    @ViewBuilder
    private func times(_ form: BotScheduleScreen.Form) -> some View {
        let time = form.time
        switch time.everyId {
        case "":
            // a time the controls can't show: one of the four over it replaces
            // it
            KitCardText(text: sidecarText("programs_time_other"))
        case SdkSidecarScheduleHourly:
            KitRow(title: sidecarText("programs_hourly"), end: .go(BotScheduleWords.hours(time.hours))) {
                sheet = .hours
            }
        default:
            if time.everyId == SdkSidecarScheduleWeekly {
                BotDaysRow(days: time.days) { controller?.setDay($0, $1) }
            }
            if time.everyId == SdkSidecarScheduleOnce {
                KitRow(
                    title: sidecarText("programs_date"),
                    end: .go(BotDayTime.words(day: time.date) ?? String(localized: "None"))
                ) { sheet = .date }
            }
            KitRow(
                title: sidecarText("programs_time"), end: .go(BotDayTime.clock(hour: time.hour, minute: time.minute))
            ) { sheet = .time }
        }
        if !time.everyId.isEmpty {
            KitRow(
                title: sidecarText("programs_due"), end: .toggle(isOn: time.hasDue) { controller?.setHasDue($0) }
            )
            if time.hasDue, time.everyId == SdkSidecarScheduleHourly {
                KitRow(
                    title: sidecarText("programs_due_within"),
                    end: .go(BotScheduleWords.length(minutes: Int64(time.dueMinutes)))
                ) { sheet = .dueMinutes }
            } else if time.hasDue {
                KitRow(
                    title: sidecarText("programs_due_by"),
                    end: .go(BotDayTime.clock(hour: time.dueHour, minute: time.dueMinute))
                ) { sheet = .dueTime }
            }
        }
        KitRow(title: sidecarText("settings_calendar_zone"), end: .value(time.zone))
        KitRow(
            title: sidecarText("programs_catch"), end: .go(BotScheduleWords.length(minutes: form.catchUpMinutes))
        ) { sheet = .catchUp }
        KitRow(
            title: sidecarText("programs_pause"), end: .go(BotScheduleWords.length(minutes: form.pauseMinutes))
        ) { sheet = .pause }
    }

    private func reach(_ form: BotScheduleScreen.Form) -> some View {
        KitSection(title: sidecarText("programs_allowed")) {
            KitGroup {
                ForEach(BotScheduleWords.reachKinds, id: \.self) { kindId in
                    let names = form.reach.names(kindId)
                    KitRow(
                        title: BotScheduleWords.reach(kindId),
                        supporting: names.isEmpty ? nil : BotScheduleWords.list(Array(names.prefix(3))),
                        end: .go(names.isEmpty ? String(localized: "None") : names.count.formatted())
                    ) { sheet = .reach(kindId) }
                }
                KitRow(
                    title: sidecarText("programs_allow_finish"),
                    end: .toggle(isOn: form.allowsFinish) { controller?.setAllowsFinish($0) },
                    isWhole: true
                )
                ForEach(form.finishes) { finish in
                    KitRow(
                        title: finish.branch,
                        supporting: KitRules.facts([finish.repository, BotScheduleWords.finish(finish)]),
                        end: .act(KitAction(label: String(localized: "Remove"), isDanger: true) {
                            controller?.remove(finish)
                        }),
                        isWhole: true
                    )
                }
                if form.allowsFinish {
                    KitRow(title: sidecarText("programs_add_branch"), end: .go()) { sheet = .finish }
                }
            }
        }
    }

    // MARK: what one row of it is set in

    @ViewBuilder
    private func sheet(_ open: Sheet, _ form: BotScheduleScreen.Form) -> some View {
        let time = form.time
        switch open {
        case .time:
            BotTimeSheet(title: sidecarText("programs_time"), hour: time.hour, minute: time.minute) {
                controller?.setTime(hour: $0, minute: $1)
                sheet = nil
            }
        case .dueTime:
            BotTimeSheet(title: sidecarText("programs_due_by"), hour: time.dueHour, minute: time.dueMinute) {
                controller?.setDueTime(hour: $0, minute: $1)
                sheet = nil
            }
        case .date:
            BotDaySheet(title: sidecarText("programs_date"), day: time.date) {
                controller?.setDate($0)
                sheet = nil
            }
        case .hours:
            BotHoursSheet(choices: form.hourChoices, hours: time.hours) {
                controller?.setHours($0)
                sheet = nil
            }
        case .dueMinutes:
            lengths(sidecarText("programs_due_within"), form.dueChoices, Int64(time.dueMinutes)) {
                controller?.setDueMinutes(Int($0))
            }
        case .catchUp:
            lengths(sidecarText("programs_catch"), form.catchUpChoices, form.catchUpMinutes) {
                controller?.setCatchUp(minutes: $0)
            }
        case .pause:
            lengths(sidecarText("programs_pause"), form.pauseChoices, form.pauseMinutes) {
                controller?.setPause(minutes: $0)
            }
        case .reach(let kindId):
            BotReachSheet(
                title: BotScheduleWords.reach(kindId),
                names: form.reach.names(kindId),
                isBad: screen?.badEntryId == kindId,
                onAdd: { controller?.addReach(kindId, $0) },
                onRemove: { controller?.removeReach(kindId, $0) },
                onDone: { sheet = nil }
            )
        case .finish:
            BotFinishSheet(
                count: form.finishes.count,
                isBad: screen?.badEntryId == SdkSidecarScheduleNeedsFinish,
                onAdd: { controller?.add($0) },
                onDone: { sheet = nil }
            )
        }
    }

    private func lengths(
        _ title: String, _ choices: [Int64], _ selected: Int64, onPick: @escaping (Int64) -> Void
    ) -> some View {
        BotPickSheet(
            title: title, choices: choices, selected: selected,
            words: BotScheduleWords.length(minutes:)
        ) {
            onPick($0)
            sheet = nil
        }
    }
}

/// Under a schedule that this Mac runs, while "Keep running in the background"
/// is off: it runs only while the app is open, and the way to that switch.
struct BotAppOpenRow: View {
    @EnvironmentObject private var host: SidecarHost
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    /// the schedule runs on the device in hand
    let isHere: Bool

    var body: some View {
        if BotScheduleWords.needsAppOpen(isHere: isHere, background: host.background) {
            KitRow(
                title: sidecarText("settings_keep_running"),
                supporting: sidecarText("programs_schedule_app_open_only"),
                end: .go(String(localized: "Off")),
                isWhole: true
            ) { deepLinkRouter.open(.place(.account([.settings]))) }
        }
    }
}

/// The days of the week a schedule runs on, each on or off.
struct BotDaysRow: View {
    let days: [String]
    let onDay: (_ dayId: String, _ isOn: Bool) -> Void

    var body: some View {
        KitFilters(
            options: BotDayTime.weekDays.map { KitOption(id: $0.id, label: $0.label) },
            selected: Set(days),
            onToggle: { onDay($0, !days.contains($0)) }
        )
        .padding(.horizontal, KitSpace.edge)
        .padding(.vertical, KitSpace.s)
    }
}

struct BotHoursSheet: View {
    let choices: [Int64]
    let hours: Int
    let onHours: (Int) -> Void

    var body: some View {
        BotPickSheet(
            title: sidecarText("programs_hourly"), choices: choices, selected: Int64(hours),
            words: { BotScheduleWords.hours(Int($0)) }
        ) { onHours(Int($0)) }
    }
}

/// The names of one kind a run may use or reach, each added and removed at
/// once.
private struct BotReachSheet: View {
    @State private var typed = ""
    /// a name that was taken shows under it, so its field is free for the next
    @State private var added = 0

    let title: String
    let names: [String]
    let isBad: Bool
    let onAdd: (String) -> Void
    let onRemove: (String) -> Void
    let onDone: () -> Void

    var body: some View {
        KitSheet(heading: title) {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    BotFormField(
                        label: title, value: "", kind: .name, note: isBad ? sidecarText("programs_bad_name") : nil
                    ) { typed = $0 }
                    .id(added)
                    KitButton(action: KitAction(label: sidecarText("add"), isEnabled: !name.isEmpty) { onAdd(name) })
                }
            }
            if !names.isEmpty {
                KitSection {
                    KitGroup {
                        ForEach(names, id: \.self) { name in
                            KitRow(
                                title: name,
                                end: .act(KitAction(label: String(localized: "Remove"), isDanger: true) {
                                    onRemove(name)
                                }),
                                isWhole: true
                            )
                        }
                    }
                }
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Done"), run: onDone), isFullWidth: true)
        }
        .onChange(of: names) { names in
            if !name.isEmpty, names.contains(name) {
                typed = ""
                added += 1
            }
        }
    }

    private var name: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// One branch a run may finish, and how it goes out.
private struct BotFinishSheet: View {
    @State private var finish = BotScheduleScreen.Finish()

    /// how many there are: one more, and this one was taken
    let count: Int
    let isBad: Bool
    let onAdd: (BotScheduleScreen.Finish) -> Void
    let onDone: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("programs_add_branch")) {
            KitSection {
                KitChoice(
                    label: sidecarText("programs_add_branch"),
                    options: [SdkSidecarFinishPullRequest, SdkSidecarFinishMerge].map {
                        KitOption(id: $0, label: BotScheduleWords.practice($0))
                    },
                    selected: finish.practiceId,
                    onSelect: { finish.practiceId = $0 }
                )
            }
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.m) {
                    field(sidecarText("programs_repository"), \.repository)
                    field(sidecarText("programs_branch"), \.branch)
                    field(sidecarText("programs_target"), \.target)
                    field(sidecarText("programs_remote"), \.remote)
                    field(sidecarText("bridge_destination"), \.destination)
                    if isBad {
                        KitNote(text: sidecarText("programs_bad_branch"))
                    }
                }
            }
        } foot: {
            KitButton(action: KitAction(label: sidecarText("add")) { onAdd(finish) }, weight: .primary, isFullWidth: true)
        }
        .onChange(of: count) { [count] next in
            if count < next {
                onDone()
            }
        }
    }

    private func field(_ label: String, _ value: WritableKeyPath<BotScheduleScreen.Finish, String>) -> some View {
        BotFormField(label: label, value: finish[keyPath: value], kind: .name) {
            finish[keyPath: value] = $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

// MARK: what the approval will allow

/// All of it: what is new first, then what is accepted by itself, then the
/// terms whole. A name that isn't shown isn't allowed.
private struct BotScheduleTermsPage: View {
    let terms: BotScheduleScreen.Terms
    let review: BotReview
    let controller: BotScheduleController?

    var body: some View {
        BotReviewPending(review: review)
        if terms.isNarrower {
            KitPageNote(sidecarText("programs_narrows"))
        }
        if !terms.widens.isEmpty {
            KitSection(title: sidecarText("programs_widens")) {
                KitGroup {
                    ForEach(Array(terms.widens.enumerated()), id: \.offset) { _, line in
                        KitCardText(text: line, isLarge: true)
                    }
                }
            }
        }
        BotReviewAsks(review: review, onRetry: { controller?.retry() }) { controller?.accept(review, $0, $1) }
        times
        budget
        allowed
        if let template = terms.template {
            KitSection(note: sidecarText("programs_template")) {
                KitGroup {
                    KitRow(
                        title: [template.name, template.release].joined(separator: " "),
                        supporting: KitRules.facts([template.repository, template.prefix] + template.files),
                        isWhole: true
                    )
                    if !template.draftModel.isEmpty {
                        KitRow(
                            title: sidecarText("templates_drafts"),
                            supporting: KitRules.facts([
                                template.draftModel, BotRunWords.seen(label: template.draftLabel, isAlone: true),
                                sidecarText("templates_draft_cost"),
                            ]),
                            end: .value(KitMoney.text(nanoUsd: template.draftNanoUsd, form: .exact)),
                            isWhole: true
                        )
                    }
                }
            }
        }
        KitPageNote(sidecarText("programs_schedule_notice"))
    }

    private var times: some View {
        KitSection(title: sidecarText("programs_when")) {
            KitGroup {
                if let time = terms.time {
                    KitRow(title: BotScheduleWords.time(time), supporting: time.zone, isWhole: true)
                }
                KitRow(title: sidecarText("bot_agent_runs_on"), end: .value(terms.runnerName), isWhole: true)
                KitRow(
                    title: sidecarText("programs_catch"),
                    end: .value(BotScheduleWords.length(minutes: terms.catchUpMinutes)), isWhole: true
                )
                KitRow(
                    title: sidecarText("programs_pause"),
                    end: .value(BotScheduleWords.length(minutes: terms.pauseMinutes)), isWhole: true
                )
            }
            if let cheapest = terms.cheapest {
                KitChoice(
                    label: sidecarText("programs_when"),
                    options: [
                        KitOption(id: false, label: sidecarText("programs_on_time")),
                        KitOption(id: true, label: sidecarText(
                            "programs_cheapest_by",
                            BotWorkWords.duration(seconds: cheapest.seconds),
                            BotProgramWords.money(cheapest.savesNanoUsd)
                        )),
                    ],
                    selected: cheapest.isOn,
                    onSelect: { controller?.setCheapest(review, $0) }
                )
                .disabled(review.isReviewing || review.isActing || review.isPending || review.isDone)
                .padding(.top, KitSpace.gap(.block))
            }
        }
    }

    private var budget: some View {
        KitSection(title: sidecarText("programs_budget")) {
            KitGroup {
                KitRow(
                    title: sidecarText("programs_run_budget"),
                    end: .value(KitMoney.text(nanoUsd: terms.runBudgetNanoUsd, form: .exact)), isWhole: true
                )
                KitRow(
                    title: sidecarText("programs_month_budget"),
                    end: .value(KitMoney.text(nanoUsd: terms.monthBudgetNanoUsd, form: .exact)), isWhole: true
                )
                ForEach(terms.agents) { agent in
                    KitRow(
                        title: agent.name,
                        supporting: KitRules.facts([
                            agent.model, BotRunWords.seen(label: agent.label, isAlone: true),
                            sidecarText("templates_runner_reviewer", BotProgramWords.reviewer(agent.reviewer)),
                            BotProgramWords.reviewerPrice(agent.reviewer),
                        ]),
                        isWhole: true
                    )
                }
            }
        }
    }

    private var allowed: some View {
        KitSection(title: sidecarText("programs_allowed")) {
            KitGroup {
                ForEach(BotScheduleWords.reachKinds, id: \.self) { kindId in
                    let names = terms.reach.names(kindId)
                    KitRow(
                        title: BotScheduleWords.reach(kindId),
                        supporting: names.isEmpty ? String(localized: "None") : BotScheduleWords.list(names)
                    )
                }
                ForEach(Array(terms.links.enumerated()), id: \.offset) { _, link in
                    KitRow(
                        title: link.label,
                        supporting: KitRules.facts([
                            link.link, link.target,
                            link.methods.isEmpty ? nil : BotScheduleWords.list(link.methods),
                        ]),
                        isWhole: true
                    )
                }
                ForEach(terms.finishes) { finish in
                    KitRow(
                        title: finish.branch,
                        supporting: KitRules.facts([finish.repository, BotScheduleWords.finish(finish)]),
                        isWhole: true
                    )
                }
            }
        }
    }
}

// MARK: its words

enum BotScheduleWords {
    static var every: [KitOption<String>] {
        [
            KitOption(id: SdkSidecarScheduleDaily, label: sidecarText("programs_daily")),
            KitOption(id: SdkSidecarScheduleWeekly, label: sidecarText("programs_weekly")),
            KitOption(id: SdkSidecarScheduleHourly, label: sidecarText("programs_hourly")),
            KitOption(id: SdkSidecarScheduleOnce, label: sidecarText("programs_once")),
        ]
    }

    static let reachKinds = [
        SdkSidecarScheduleReachTool, SdkSidecarScheduleReachRecipient, SdkSidecarScheduleReachDomain,
        SdkSidecarScheduleReachSite,
    ]

    static func reach(_ kindId: String) -> String {
        switch kindId {
        case SdkSidecarScheduleReachTool: return sidecarText("programs_tools")
        case SdkSidecarScheduleReachRecipient: return sidecarText("programs_recipients")
        case SdkSidecarScheduleReachDomain: return sidecarText("programs_domains")
        default: return sidecarText("programs_sites")
        }
    }

    /// "Every 2 hours".
    static func hours(_ hours: Int) -> String { sidecarText("programs_every_hours", hours) }

    static func length(minutes: Int64) -> String { BotWorkWords.duration(seconds: minutes * 60) }

    /// Names one after another, each apart from the next in every language.
    static func list(_ names: [String]) -> String {
        names.map(sidecarName).formatted(.list(type: .and, width: .narrow))
    }

    /// Why a device can't run a schedule; nil where it can.
    /// Why a device can't run it, or that it is the one in hand.
    static func standing(_ runner: BotScheduleScreen.Runner) -> String? {
        runner.isFit && runner.isHere ? sidecarText("bot_run_this_device") : unfit(runner.unfitId)
    }

    /// Where nothing shows the switch there is none to turn on, and the
    /// person's own ur stays without it.
    static func needsAppOpen(isHere: Bool, background: SidecarBackground) -> Bool {
        isHere && background.isShown && !background.isOn
    }

    static func unfit(_ unfitId: String) -> String? {
        switch unfitId {
        case SdkSidecarRunnerThisDevice: return sidecarText("programs_runner_this")
        case SdkSidecarRunnerNotLive: return sidecarText("bot_agent_status_offline")
        case SdkSidecarRunnerReadOnly: return sidecarText("calendar_links_read_only")
        case SdkSidecarRunnerTemporary: return sidecarText("programs_runner_temporary")
        default: return nil
        }
    }

    static func practice(_ practiceId: String) -> String {
        practiceId == SdkSidecarFinishMerge ? sidecarText("programs_merge") : sidecarText("programs_pull_request")
    }

    static func finish(_ finish: BotScheduleScreen.Finish) -> String? {
        KitRules.facts([practice(finish.practiceId), finish.target, finish.remote, finish.destination])
    }

    /// What the form still needs, named as its own row is; nil for nothing.
    static func needs(_ problemIds: [String]) -> String? {
        let needs = problemIds.compactMap { problemId -> String? in
            switch problemId {
            case SdkSidecarScheduleNeedsTime: return sidecarText("programs_time")
            case SdkSidecarScheduleNeedsRunner: return String(localized: "Device")
            case SdkSidecarScheduleNeedsDays: return sidecarText("programs_day")
            case SdkSidecarScheduleNeedsDate: return sidecarText("programs_date")
            case SdkSidecarScheduleNeedsZone: return sidecarText("settings_calendar_zone")
            case SdkSidecarScheduleNeedsDue: return sidecarText("programs_due_by")
            case SdkSidecarScheduleNeedsRunBudget: return sidecarText("programs_run_budget")
            case SdkSidecarScheduleNeedsMonthBudget: return sidecarText("programs_month_budget")
            case SdkSidecarScheduleNeedsFinish: return sidecarText("programs_branch")
            // said under its own field
            default: return nil
            }
        }
        return needs.isEmpty ? nil : sidecarText("programs_still_needs", needs.formatted(.list(type: .and)))
    }

    /// "Mon and Wed at 11:55 PM · Due 12:20 AM", with the zone beside it.
    static func time(_ time: BotScheduleTime) -> String {
        let at = BotDayTime.clock(hour: time.hour, minute: time.minute)
        let first: String
        switch time.everyId {
        case SdkSidecarScheduleDaily: first = sidecarText("programs_daily_at", at)
        case SdkSidecarScheduleWeekly:
            let days = BotDayTime.weekDays.filter { time.days.contains($0.id) }.map(\.label)
            first = sidecarText("programs_weekly_at", days.formatted(.list(type: .and)), at)
        case SdkSidecarScheduleHourly: first = hours(time.hours)
        case SdkSidecarScheduleOnce:
            first = sidecarText("programs_once_at", BotDayTime.words(day: time.date) ?? time.date, at)
        default: first = sidecarText("programs_time_other")
        }
        var due: String?
        if time.hasDue {
            due = time.everyId == SdkSidecarScheduleHourly
                ? sidecarText("programs_due_after", length(minutes: Int64(time.dueMinutes)))
                : sidecarText("bot_deadline_due", BotDayTime.clock(hour: time.dueHour, minute: time.dueMinute))
        }
        return KitRules.facts([first, due]) ?? first
    }
}
