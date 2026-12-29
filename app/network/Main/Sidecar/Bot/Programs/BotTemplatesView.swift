//
//  BotTemplatesView.swift
//  URnetwork
//
//  The templates of this release (DESIGN-UI T50) and one of them (T51): its
//  choices, then on the same page all it will do, whole, before it is
//  installed. A program's update and its drafts are the same page without the
//  list.
//

import SwiftUI
import URnetworkSdk

/// The list, and the template that was opened from it beside it or over it.
struct BotTemplatesView: View {
    /// a page of Account over this one, which stays as it is
    let onAccount: (SidecarAccountRoute) -> Void
    let onProgram: (_ programId: String) -> Void

    var body: some View {
        SidecarDetailScreen(
            open: { BotTemplatesController($0, of: .install) },
            detailId: { $0.form?.template?.id },
            onCloseDetail: { $0.choose("") }
        ) { screen, controller in
            BotTemplatesList(screen: screen, controller: controller)
        } detail: { screen, controller in
            BotTemplatePage(
                screen: screen, of: .install, controller: controller, onAccount: onAccount, onProgram: onProgram
            )
        }
    }
}

/// A program's update, or the model that drafts for it.
struct BotTemplateChangeView: View {
    let of: BotTemplatesOf
    /// a page of Account over this one, which stays as it is
    let onAccount: (SidecarAccountRoute) -> Void
    let onDone: () -> Void

    var body: some View {
        SidecarScreen(open: { BotTemplatesController($0, of: of) }) { screen, controller in
            // back is the program itself
            BotTemplatePage(screen: screen, of: of, controller: controller, onAccount: onAccount) { _ in onDone() }
        }
    }
}

private struct BotTemplatesList: View {
    let screen: BotTemplatesScreen?
    let controller: BotTemplatesController?

    var body: some View {
        KitScreen(title: sidecarText("programs_new_template")) {
            KitRead(
                shown: screen?.shown ?? .loading,
                words: .page(
                    empty: sidecarText("programs_no_templates"), failed: BotReviewWords.loadFailed
                ),
                skeletonCount: 6,
                onRetry: { controller?.retry() }
            ) {
                // once for all of them
                KitPageNote(sidecarText("templates_signed"))
                KitSection {
                    KitRows(rows: screen?.templates ?? []) { template in
                        KitRow(
                            title: template.name,
                            supporting: template.summary.isEmpty ? nil : template.summary,
                            end: .go(template.release),
                            isSelected: template.id == screen?.form?.template?.id
                        ) { controller?.choose(template.id) }
                    }
                }
            }
            .padding(.top, screen?.shown.body == .content ? 0 : KitSpace.gap(.block))
        }
    }
}

private struct BotTemplatePage: View {
    /// What is open over the page.
    private enum Sheet: String, Identifiable {
        case time
        case hours
        case instructions
        /// one of the person's own repositories to pick
        case repositories

        var id: String { rawValue }
    }

    /// A model to pick, for the plan with this version, 0 before there is one.
    private enum Picking: Identifiable {
        case drafts(Int64)
        case reviewer(Int64)

        var id: String { "\(self)" }
    }

    @State private var sheet: Sheet?
    @State private var picking: Picking?
    @State private var checkId: Int?
    /// goes up each time that one of their own repositories was picked
    @State private var pickCount = 0

    let screen: BotTemplatesScreen?
    let of: BotTemplatesOf
    let controller: BotTemplatesController?
    let onAccount: (SidecarAccountRoute) -> Void
    let onProgram: (_ programId: String) -> Void

    private var review: BotReview { screen?.review ?? BotReview() }
    /// What is wrong with the repository stands under it, in place of the line
    /// that says only that there is no plan.
    private var footReview: BotReview {
        var review = review
        if screen?.form?.repositoryProblem != nil {
            review.problemId = ""
        }
        return review
    }
    private var isDrafts: Bool { screen?.form?.changeId == SdkSidecarTemplateDrafts }

    private var title: String {
        if let form = screen?.form {
            return form.template?.name ?? form.programName
        }
        switch of {
        case .install: return sidecarText("programs_template_name")
        case .update: return String(localized: "Update")
        case .drafts: return sidecarText("templates_drafts")
        }
    }

    private var act: String {
        switch of {
        case .install: return sidecarText("templates_install")
        case .update: return String(localized: "Update")
        case .drafts: return String(localized: "Save")
        }
    }

    var body: some View {
        KitScreen(title: title) {
            KitRead(
                shown: screen?.shown ?? .loading,
                words: .page(
                    empty: sidecarText("sidecar_state_unavailable"), failed: BotReviewWords.loadFailed
                ),
                skeletonCount: 6,
                onRetry: { controller?.retry() }
            ) {
                if let receipt = screen?.receipt {
                    BotTemplateReceipt(receipt: receipt)
                } else if let plan = screen?.plan {
                    BotReviewPending(review: review)
                    BotTemplatePlan(
                        plan: plan, isDrafts: isDrafts, review: review, controller: controller,
                        onInstructions: { sheet = .instructions },
                        onCheck: { checkId = $0.id },
                        onDrafts: { picking = .drafts(review.version) },
                        onReviewer: { picking = .reviewer(review.version) }
                    )
                } else if let form = screen?.form {
                    about(form)
                    if screen?.isNotYet == false {
                        choices(form)
                    }
                }
            }
            .padding(.top, screen?.form == nil ? KitSpace.gap(.block) : 0)
            KitRequestEnd()
        }
        .kitFoot(isShown: screen?.form != nil, request: screen?.plan == nil ? nil : review.asked) { foot }
        .sidecarSheet(open, id: \.id, onClose: { sheet = nil }) { self.sheet($0) }
        .sidecarSheet(check, id: { String($0.id) }, onClose: { checkId = nil }) { check in
            BotTemplateCheckSheet(check: check) { checkId = nil }
        }
        .sidecarSheet(screen?.change, id: \.id, onClose: { controller?.closeFile() }) { change in
            BotTemplateChangeSheet(change: change) { controller?.closeFile() }
        }
        .sidecarSheet(picking, id: \.id, onClose: { picking = nil }) { picking in
            switch picking {
            case .drafts(let version):
                BotModelChoiceSheet(onCancel: { self.picking = nil }) {
                    self.picking = nil
                    controller?.setDraftModel(version, $0)
                }
            case .reviewer(let version):
                BotReviewerSheet(onCancel: { self.picking = nil }) { model, quote in
                    self.picking = nil
                    controller?.setReviewer(version, model: model, quote: quote)
                }
            }
        }
    }

    /// One whose form or plan is gone is closed.
    private var open: Sheet? {
        switch sheet {
        case .time, .hours: return screen?.plan == nil && screen?.form?.time != nil ? sheet : nil
        case .instructions: return screen?.plan == nil ? nil : sheet
        case .repositories: return screen?.plan == nil && screen?.form != nil ? sheet : nil
        case nil: return nil
        }
    }

    private var check: BotTemplatesScreen.Check? {
        checkId.flatMap { id in screen?.plan?.checks.first { $0.id == id } }
    }

    // MARK: its choices

    @ViewBuilder
    private func about(_ form: BotTemplatesScreen.Form) -> some View {
        if let template = form.template {
            KitPageNote(template.summary)
            if form.changeId == SdkSidecarTemplateInstall, !template.languages.isEmpty || !template.installs.isEmpty {
                KitSection {
                    KitGroup {
                        if !template.languages.isEmpty {
                            KitRow(
                                title: sidecarText("templates_languages"),
                                supporting: BotScheduleWords.list(template.languages)
                            )
                        }
                        if !template.installs.isEmpty {
                            KitRow(
                                title: sidecarText("templates_checks"),
                                supporting: BotScheduleWords.list(template.installs)
                            )
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func choices(_ form: BotTemplatesScreen.Form) -> some View {
        if form.changeId == SdkSidecarTemplateInstall, form.template?.canTeach == true {
            KitSection(note: form.isTeaching ? sidecarText("templates_teach_line") : nil) {
                KitChoice(
                    label: form.template?.name ?? "",
                    options: [
                        KitOption(id: false, label: sidecarText("templates_measure")),
                        KitOption(id: true, label: sidecarText("templates_teach")),
                    ],
                    selected: form.isTeaching,
                    onSelect: { controller?.setTeach($0) }
                )
            }
        }
        KitSection {
            if form.changeId == SdkSidecarTemplateInstall {
                BotFormField(label: sidecarText("programs_repository"), value: form.repository, kind: .name) {
                    controller?.setRepository($0)
                }
                // what was typed goes once one is picked: the field starts anew
                .id(pickCount)
                KitGroup {
                    KitRow(
                        title: form.repositoryName.isEmpty
                            ? sidecarText("templates_repository_pick") : sidecarName(form.repositoryName),
                        end: .go(), isWhole: true
                    ) { sheet = .repositories }
                }
                .padding(.top, KitSpace.s)
                .kitOnChange(of: form.repositoryName) { name in
                    if !name.isEmpty {
                        pickCount += 1
                    }
                }
                BotTemplateRepositoryNote(problem: form.repositoryProblem, onAccount: onAccount)
            } else {
                KitGroup {
                    KitRow(
                        title: sidecarText("programs_repository"),
                        end: .value(BotTemplateWords.place(form.repository, name: form.repositoryName)),
                        isWhole: true
                    )
                    // a program that teaches keeps its library
                    if form.isTeaching {
                        KitRow(
                            title: sidecarText("templates_teach_library"), end: .value(sidecarAddress(form.library)),
                            isWhole: true
                        )
                    }
                }
                BotTemplateRepositoryNote(problem: form.repositoryProblem, onAccount: onAccount)
            }
        }
        if form.changeId == SdkSidecarTemplateInstall, form.isTeaching {
            KitSection {
                BotFormField(label: sidecarText("templates_teach_library"), value: form.library, kind: .name) {
                    controller?.setLibrary($0)
                }
            }
        }
        if let time = form.time, !isDrafts {
            KitSection(title: sidecarText("programs_when")) {
                KitChoice(
                    label: sidecarText("programs_when"),
                    options: BotScheduleWords.every.filter { $0.id != SdkSidecarScheduleOnce },
                    selected: time.everyId,
                    onSelect: { controller?.setEvery($0) }
                )
            }
            KitSection {
                KitGroup {
                    times(time)
                    KitRow(
                        title: sidecarText("settings_calendar_zone"),
                        end: .value(time.zone.isEmpty ? sidecarText("programs_place_enclave") : time.zone)
                    )
                }
            }
        }
        if form.template?.canDraft == true {
            KitSection(note: isDrafts ? sidecarText("templates_draft_settings") : nil) {
                KitGroup {
                    BotTemplateDraftsRow(
                        model: form.draftModel,
                        supporting: draftHint(form),
                        isNeeded: form.isTeaching
                    ) {
                        controller?.setDraftModel(0, "")
                    } onPick: {
                        picking = .drafts(0)
                    }
                }
            }
        }
    }

    private func draftHint(_ form: BotTemplatesScreen.Form) -> String? {
        guard form.isTeaching else { return sidecarText("templates_draft_hint") }
        return form.needsDraftModel ? sidecarText("templates_teach_model") : nil
    }

    @ViewBuilder
    private func times(_ time: BotScheduleTime) -> some View {
        switch time.everyId {
        case "":
            KitCardText(text: sidecarText("programs_time_other"))
        case SdkSidecarScheduleHourly:
            KitRow(title: sidecarText("programs_hourly"), end: .go(BotScheduleWords.hours(time.hours))) {
                sheet = .hours
            }
        default:
            if time.everyId == SdkSidecarScheduleWeekly {
                BotDaysRow(days: time.days) { controller?.setDay($0, $1) }
            }
            KitRow(
                title: sidecarText("programs_time"), end: .go(BotDayTime.clock(hour: time.hour, minute: time.minute))
            ) { sheet = .time }
        }
    }

    @ViewBuilder
    private func sheet(_ open: Sheet) -> some View {
        switch open {
        case .time:
            if let time = screen?.form?.time {
                BotTimeSheet(title: sidecarText("programs_time"), hour: time.hour, minute: time.minute) {
                    controller?.setTime(hour: $0, minute: $1)
                    sheet = nil
                }
            }
        case .hours:
            if let form = screen?.form, let time = form.time {
                BotHoursSheet(choices: form.hourChoices, hours: time.hours) {
                    controller?.setHours($0)
                    sheet = nil
                }
            }
        case .repositories:
            if let form = screen?.form {
                BotTemplateRepositoriesSheet(
                    form: form, onRetry: { controller?.retry() }, onCancel: { sheet = nil }
                ) {
                    controller?.pick($0)
                    sheet = nil
                }
            }
        case .instructions:
            BotTextSheet(title: sidecarText("agent_prefs_instructions"), text: screen?.plan?.instructions ?? "") {
                sheet = nil
            }
        }
    }

    // MARK: the one act of each step

    @ViewBuilder
    private var foot: some View {
        if let receipt = screen?.receipt {
            KitButton(
                action: KitAction(label: sidecarText("programs_open")) { onProgram(receipt.programId) },
                weight: .primary, isFullWidth: true
            )
        } else if screen?.isNotYet == true {
            BotNotYet()
        } else if let plan = screen?.plan, !plan.blockedId.isEmpty {
            // what is only proposed or can't run has nothing to agree to
            KitButton(
                action: KitAction(label: String(localized: "Change")) { controller?.back() }, isFullWidth: true
            )
        } else {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if screen?.plan == nil, let needs = BotScheduleWords.needs(screen?.form?.timeProblemIds ?? []) {
                    KitNote(text: needs)
                }
                BotReviewFoot(
                    review: footReview,
                    act: act,
                    onChange: { controller?.back() },
                    onReview: { controller?.review() },
                    onAct: { controller?.install($0) }
                )
            }
        }
    }
}

/// The person's own repositories that a template can go into, by name.
private struct BotTemplateRepositoriesSheet: View {
    let form: BotTemplatesScreen.Form
    let onRetry: () -> Void
    let onCancel: () -> Void
    let onPick: (BotTemplatesScreen.OwnRepository) -> Void

    var body: some View {
        KitSheet(heading: sidecarText("templates_repository_pick")) {
            KitRead(
                shown: form.ownRepositoriesShown,
                words: .page(
                    empty: sidecarText("templates_repository_pick_none"),
                    failed: sidecarText("storage_repositories_failed")
                ),
                onRetry: onRetry
            ) {
                KitSection {
                    KitRows(rows: form.ownRepositories) { repository in
                        KitRow(title: sidecarName(repository.name), isWhole: true) { onPick(repository) }
                    }
                }
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Cancel"), run: onCancel), weight: .text)
        }
        .presentationDetents([.medium, .large])
    }
}

/// Why the repository gets no plan, and the page where the person can change
/// that, for one that has a page.
private struct BotTemplateRepositoryNote: View {
    let problem: BotTemplatesScreen.RepositoryProblem?
    let onAccount: (SidecarAccountRoute) -> Void

    var body: some View {
        if let problem, let words = BotTemplateWords.repository(problem) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                BotReviewProblem(text: words)
                    .padding(.horizontal, KitSpace.edge)
                if let way = BotTemplateWords.repositoryWay(problem) {
                    KitButton(action: KitAction(label: way.label) { onAccount(way.route) }, isFullWidth: true)
                }
            }
            .padding(.top, KitSpace.s)
        }
    }
}

/// The model that drafts beside the agents: off, or which, and back to off. One
/// that writes a library's skill can only be changed.
private struct BotTemplateDraftsRow: View {
    let model: String
    var supporting: String?
    var isNeeded = false
    var isEnabled = true
    let onRemove: () -> Void
    let onPick: () -> Void

    var body: some View {
        if model.isEmpty {
            KitRow(
                title: sidecarText("templates_drafts"), supporting: supporting,
                end: isNeeded ? .go() : .go(String(localized: "Off")),
                isEnabled: isEnabled, isWhole: true, action: onPick
            )
        } else if isNeeded {
            KitRow(
                title: sidecarText("templates_drafts"), supporting: KitRules.facts([model, supporting]), end: .go(),
                isEnabled: isEnabled, isWhole: true, action: onPick
            )
        } else {
            KitRow(
                title: sidecarText("templates_drafts"), supporting: KitRules.facts([model, supporting]),
                end: .act(KitAction(
                    label: String(localized: "Remove"), isDanger: true, isEnabled: isEnabled, run: onRemove
                )),
                isEnabled: isEnabled, isWhole: true, action: onPick
            )
        }
    }
}

// MARK: all it will do

/// What stops it first, then what is accepted by itself, then each part whole.
private struct BotTemplatePlan: View {
    let plan: BotTemplatesScreen.Plan
    let isDrafts: Bool
    let review: BotReview
    let controller: BotTemplatesController?
    let onInstructions: () -> Void
    let onCheck: (BotTemplatesScreen.Check) -> Void
    let onDrafts: () -> Void
    let onReviewer: () -> Void

    private var canChange: Bool {
        !review.isActing && !review.isReviewing && !review.isPending
            && plan.blockedId != SdkSidecarTemplateProposalOnly
    }

    var body: some View {
        if !plan.blockedId.isEmpty {
            KitSection(note: BotTemplateWords.wayOn(plan)) {
                KitMessage(text: BotTemplateWords.blocked(plan), isInCard: true)
            }
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: BotTemplateWords.place(plan.repository, name: plan.repositoryName),
                    supporting: sidecarAddress(plan.base), isWhole: true
                )
                if !plan.previous.isEmpty {
                    KitRow(
                        title: String(localized: "Update"),
                        end: .value(BotTemplateWords.change(from: plan.previous, to: plan.release)), isWhole: true
                    )
                }
                KitRow(
                    title: sidecarText("templates_languages"),
                    supporting: KitRules.facts([
                        plan.languages.isEmpty ? String(localized: "None") : BotScheduleWords.list(plan.languages),
                        BotTemplateWords.named(sidecarText("templates_unsupported"), plan.unsupported),
                        BotTemplateWords.named(sidecarText("templates_missing_pins"), plan.missingPins),
                    ])
                )
            }
        }
        if let teach = plan.teach {
            self.teach(teach)
        }
        BotReviewAsks(review: review, onRetry: { controller?.retry() }) { controller?.accept(review, $0, $1) }
        if !isDrafts {
            work
        }
        runs
        costs
    }

    /// The library, the tasks its skill is written from and measured on, what
    /// that costs and what it would propose; the last two where it can run.
    private func teach(_ teach: BotTemplatesScreen.Teach) -> some View {
        KitSection(title: sidecarText("templates_teach")) {
            KitGroup {
                KitRow(
                    title: sidecarAddress(teach.library),
                    supporting: (
                        [sidecarText("templates_teach_tasks", teach.minedCount, teach.ownCount)]
                            + BotTemplateWords.unread(teach.unreadTasks)
                            + [sidecarText("templates_teach_split", teach.draftedFromCount, teach.measuredOnCount)]
                    ).joined(separator: "\n"),
                    isWhole: true
                )
                if teach.runCount > 0 {
                    KitRow(
                        title: sidecarText(
                            "templates_teach_cost", KitMoney.text(nanoUsd: teach.costNanoUsd, form: .exact),
                            teach.runCount
                        ),
                        supporting: teach.asksOverNanoUsd == 0
                            ? nil
                            : sidecarText(
                                "templates_teach_asks", KitMoney.text(nanoUsd: teach.asksOverNanoUsd, form: .exact)
                            ),
                        isWhole: true
                    )
                    KitRow(
                        title: sidecarText("templates_teach_proposal"),
                        supporting: teach.skillPaths.map(sidecarAddress).joined(separator: "\n"),
                        isWhole: true
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var work: some View {
        if !plan.checks.isEmpty {
            KitSection(title: sidecarText("templates_checks")) {
                KitRows(rows: plan.checks) { check in
                    KitRow(
                        title: check.tool, supporting: BotTemplateWords.check(check), end: .go(check.release),
                        isWhole: true
                    ) { onCheck(check) }
                }
            }
        }
        if !plan.changes.isEmpty {
            files(sidecarText("templates_changed"), plan.changes)
        }
        if !plan.files.isEmpty {
            files(sidecarText("templates_new_files"), plan.files)
        }
        KitSection(title: sidecarText("agent_prefs_instructions")) {
            KitGroup {
                KitRow(
                    title: sidecarText("templates_all_instructions"),
                    supporting: plan.hiddenCount == 0
                        ? nil : sidecarText("programs_hidden_characters", plan.hiddenCount),
                    end: .go(),
                    isWhole: true,
                    action: onInstructions
                )
            }
        }
    }

    private func files(_ title: String, _ files: [BotTemplatesScreen.File]) -> some View {
        KitSection(title: title) {
            KitRows(rows: files) { file in
                KitRow(
                    title: sidecarAddress(file.path), end: .go(BotTemplateWords.file(file.actionId)), isWhole: true
                ) { controller?.openFile(review, file.id) }
            }
        }
    }

    private var runs: some View {
        KitSection(title: sidecarText("programs_how"), note: sidecarText("programs_template")) {
            KitGroup {
                KitRow(
                    title: sidecarText("bot_agent_runs_on"),
                    end: .value(plan.runnerName.isEmpty ? String(localized: "None") : plan.runnerName), isWhole: true
                )
                if let time = plan.time {
                    KitRow(
                        title: BotScheduleWords.time(time),
                        supporting: time.zone.isEmpty ? sidecarText("programs_place_enclave") : time.zone,
                        isWhole: true
                    )
                }
                KitRow(title: sidecarText("bot_run_models_title"), end: .value(plan.model), isWhole: true)
                if plan.canDraft {
                    BotTemplateDraftsRow(
                        model: plan.draftModel,
                        supporting: plan.draftModel.isEmpty || plan.draftLabel.isEmpty ? nil : plan.draftLabel,
                        isNeeded: plan.teach != nil,
                        isEnabled: canChange
                    ) {
                        controller?.setDraftModel(review.version, "")
                    } onPick: {
                        onDrafts()
                    }
                }
                KitRow(
                    title: sidecarText("templates_branch"), end: .value(sidecarAddress(plan.prefix)), isWhole: true
                )
            }
        }
    }

    /// Every amount the approval allows.
    private var costs: some View {
        KitSection(title: sidecarText("programs_budget")) {
            KitGroup {
                price(sidecarText("programs_run_budget"), plan.runBudgetNanoUsd)
                price(sidecarText("programs_month_budget"), plan.monthBudgetNanoUsd)
                if plan.draftNanoUsd != 0 {
                    price(
                        sidecarText("templates_draft_cost"), plan.draftNanoUsd,
                        supporting: sidecarText("templates_drafts")
                    )
                }
                if plan.createNanoUsd != 0 {
                    price(sidecarText("templates_create_enclave"), plan.createNanoUsd)
                }
                ForEach(plan.agents) { agent in
                    KitRow(
                        title: sidecarText("programs_reviewer"),
                        supporting: KitRules.facts([
                            agent.name, agent.model, BotRunWords.seen(label: agent.label, isAlone: true),
                            BotProgramWords.reviewerPrice(agent.reviewer),
                        ]),
                        end: .go(BotProgramWords.reviewer(agent.reviewer)),
                        isEnabled: canChange && !isDrafts,
                        isWhole: true,
                        action: onReviewer
                    )
                }
            }
        }
    }

    private func price(_ title: String, _ nanoUsd: Int64, supporting: String? = nil) -> some View {
        KitRow(
            title: title, supporting: supporting, end: .value(KitMoney.text(nanoUsd: nanoUsd, form: .exact)),
            isWhole: true
        )
    }
}

/// What it did: the branch it pushed, and what its checks found at the start.
private struct BotTemplateReceipt: View {
    let receipt: BotTemplatesScreen.Receipt

    var body: some View {
        KitSection {
            KitGroup {
                if receipt.isWaiting {
                    KitRow(
                        title: sidecarText("bot_run_approval_title"),
                        supporting: sidecarText("bot_run_approval_elsewhere"), isWhole: true
                    )
                } else {
                    KitRow(
                        title: sidecarText("templates_installed"),
                        supporting: receipt.isParked ? sidecarText("templates_parked") : nil, isWhole: true
                    )
                }
                if !receipt.branch.isEmpty {
                    KitRow(
                        title: sidecarText("templates_branch"),
                        supporting: receipt.isDraft ? sidecarText("templates_draft_pull") : nil,
                        end: .value(sidecarAddress(receipt.branch)),
                        isWhole: true
                    )
                }
                KitRow(
                    title: sidecarText("templates_findings"), supporting: sidecarText("templates_baseline"),
                    end: .value(receipt.findingCount.formatted()), isWhole: true
                )
            }
        }
        .onAppear {
            KitAnnouncement.say(
                receipt.isWaiting ? sidecarText("bot_run_approval_title") : sidecarText("templates_installed")
            )
        }
    }
}

// MARK: what one row of it holds

/// The command as it runs, and the digest its tool is checked by.
private struct BotTemplateCheckSheet: View {
    let check: BotTemplatesScreen.Check
    let onDone: () -> Void

    var body: some View {
        KitSheet(heading: check.tool) {
            KitSection {
                KitGroup { KitCardText(text: check.command, isCode: true) }
            }
            if !check.sha256.isEmpty {
                KitSection(title: sidecarText("programs_file_digest")) {
                    KitGroup { KitCardText(text: check.sha256, isCode: true) }
                }
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Done"), run: onDone), isFullWidth: true)
        }
    }
}

/// What changes in one file, or the whole of a new one.
private struct BotTemplateChangeSheet: View {
    let change: BotTemplatesScreen.Change
    let onDone: () -> Void

    var body: some View {
        KitSheet(heading: sidecarAddress(change.file.path)) {
            if change.isLoading {
                KitSection { KitSkeleton(count: 4, hasSupporting: false) }
            } else {
                KitSection(
                    title: KitRules.facts([
                        BotTemplateWords.file(change.file.actionId),
                        BotTemplateWords.lines(added: change.addedCount, removed: change.removedCount),
                    ])
                ) {
                    KitGroup {
                        BotDiffText(lines: change.lines)
                            .padding(.top, KitSpace.m)
                    }
                }
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Done"), run: onDone), isFullWidth: true)
        }
    }
}

/// One text whole, to read before it is agreed to.
struct BotTextSheet: View {
    let title: String
    let text: String
    let onDone: () -> Void

    var body: some View {
        KitSheet(heading: title) {
            KitSection {
                KitGroup { KitCardText(text: text) }
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Done"), run: onDone), isFullWidth: true)
        }
    }
}

enum BotTemplateWords {
    /// Why it can't be installed.
    static func blocked(_ plan: BotTemplatesScreen.Plan) -> String {
        switch plan.blockedId {
        case SdkSidecarTemplateProposalOnly: return sidecarText("templates_proposal_only")
        case SdkSidecarTemplateNoChecks: return sidecarText("templates_no_checks")
        case SdkSidecarTemplateMissingPins:
            return named(sidecarText("templates_missing_pins"), plan.missingPins)
                ?? sidecarText("templates_missing_pins")
        case SdkSidecarTemplateNoRunner: return sidecarText("templates_no_runner")
        case SdkSidecarTemplateNoModel: return sidecarText("templates_no_model")
        case SdkSidecarTemplateTeachTooFew:
            return sidecarText(
                "templates_teach_few", plan.teach?.measuredOnCount ?? 0, plan.teach?.neededCount ?? 0
            )
        case SdkSidecarTemplateTeachNotUsed: return sidecarText("templates_teach_not_used")
        case SdkSidecarTemplateTeachHasSkill: return sidecarText("templates_teach_has_skill")
        default: return sidecarText("templates_unavailable")
        }
    }

    /// Under the count of the tasks: the files that it leaves out, each on a
    /// line of its own, and what a task is. Nothing where there are none.
    static func unread(_ names: [String]) -> [String] {
        guard !names.isEmpty else { return [] }
        return [sidecarText("templates_teach_unread")] + names.map(sidecarAddress)
            + [sidecarText("templates_teach_unread_how")]
    }

    /// What would let it be installed after all; nil where nothing here does.
    static func wayOn(_ plan: BotTemplatesScreen.Plan) -> String? {
        guard plan.blockedId == SdkSidecarTemplateTeachTooFew, let teach = plan.teach else { return nil }
        return sidecarText("templates_teach_add", sidecarAddress(teach.ownTasksPath))
    }

    /// One of the person's own by its name, any other by its address.
    static func place(_ repository: String, name: String) -> String {
        name.isEmpty ? sidecarAddress(repository) : sidecarName(name)
    }

    /// Why the repository gets no plan. What it names is a person's or a host's
    /// text, and stands apart from the sentence.
    static func repository(_ problem: BotTemplatesScreen.RepositoryProblem) -> String? {
        let name = sidecarName(problem.name)
        switch problem.id {
        case SdkSidecarTemplateRepositoryConnect: return sidecarText("templates_repository_connect")
        case SdkSidecarTemplateRepositoryTwoConnections:
            return sidecarText("templates_repository_two_connections", name, sidecarName(problem.other))
        case SdkSidecarTemplateRepositoryModels: return sidecarText("templates_repository_models", name)
        case SdkSidecarTemplateRepositoryWrite: return sidecarText("templates_repository_write", name)
        case SdkSidecarTemplateRepositoryRead: return sidecarText("templates_repository_read", name)
        case SdkSidecarTemplateRepositoryHost: return sidecarText("templates_repository_host")
        case SdkSidecarTemplateRepositoryRenamed: return sidecarText("templates_repository_renamed", name)
        case SdkSidecarTemplateRepositoryEnclave: return sidecarText("templates_repository_enclave", name)
        case SdkSidecarTemplateRepositoryEmpty: return sidecarText("templates_repository_empty")
        case SdkSidecarTemplateRepositoryLarge: return sidecarText("templates_repository_large")
        case SdkSidecarTemplateRepositoryName: return sidecarText("templates_repository_name")
        case SdkSidecarTemplateRepositoryBrowser: return sidecarText("templates_repository_browser")
        default: return nil
        }
    }

    /// Where the person can change that, nil where another repository is the way.
    static func repositoryWay(
        _ problem: BotTemplatesScreen.RepositoryProblem
    ) -> (label: String, route: SidecarAccountRoute)? {
        switch problem.wayId {
        case SdkSidecarTemplateRepositoryWayConnections:
            return (sidecarText("templates_repository_connections"), .connectedServices(.home))
        case SdkSidecarTemplateRepositoryWayAccess:
            return (sidecarText("templates_repository_access"), .storage(.repository(key: problem.repositoryKey)))
        default: return nil
        }
    }

    /// "Not checked: Ruby, Perl"; nil for none.
    static func named(_ title: String, _ names: [String]) -> String? {
        names.isEmpty ? nil : [title, BotScheduleWords.list(names)].joined(separator: ": ")
    }

    static func check(_ check: BotTemplatesScreen.Check) -> String? {
        KitRules.facts([
            check.language,
            check.licence,
            check.isHolding ? sidecarText("templates_holds") : nil,
            BotWorkWords.duration(seconds: check.seconds),
        ])
    }

    /// What is done with a file.
    static func file(_ actionId: String) -> String {
        switch actionId {
        case SdkSidecarTemplateFileNew: return sidecarText("templates_new")
        case SdkSidecarTemplateFileMerge: return sidecarText("templates_merged")
        case SdkSidecarTemplateFileBeside: return sidecarText("templates_beside")
        case SdkSidecarTemplateFileKept: return sidecarText("templates_kept")
        case SdkSidecarTemplateFileBaseline: return sidecarText("templates_baseline")
        default: return String(localized: "Update")
        }
    }

    /// "+12 −3".
    static func lines(added: Int, removed: Int) -> String {
        ["+" + added.formatted(), "−" + removed.formatted()].joined(separator: " ")
    }

    /// "1.4.0 → 1.5.0", in the page's own direction.
    static func change(from: String, to: String) -> String {
        [sidecarName(from), KitRules.isRightToLeft ? "←" : "→", sidecarName(to)].joined(separator: " ")
    }
}
