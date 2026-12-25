//
//  BotSkillImportView.swift
//  URnetwork
//
//  One import (DESIGN-UI T57): where it stands, what it spent, its commands
//  and branches, what it sent, and what it can reach (T59). Its update shows
//  every change before it runs (T58), and each other act says what it does on
//  a sheet of its own.
//

import SwiftUI
import URnetworkSdk

struct BotSkillImportView: View {
    let id: String
    let links: BotProgramLinks
    /// it was removed
    let onDone: () -> Void

    var body: some View {
        SidecarScreen(open: { BotSkillImportController($0, id: id) }) { screen, controller in
            BotSkillImportPage(screen: screen, controller: controller) {
                links.open(.programPage(.skillCopy(name: id)))
            }
            .onChange(of: screen?.isRemoved ?? false) { isRemoved in
                if isRemoved {
                    onDone()
                }
            }
            .onChange(of: screen?.talkAgentId ?? "") { agentId in
                // answered once: the session opens, and this page stays
                if !agentId.isEmpty {
                    controller?.closeTalk()
                    links.session(agentId)
                }
            }
        }
    }
}

private struct BotSkillImportPage: View {
    @State private var isLogOpen = false

    let screen: BotSkillImportScreen?
    let controller: BotSkillImportController?
    /// T56 with its values
    let onChange: () -> Void

    private var item: BotSkillImport? { screen?.shown.body == .content ? screen?.item : nil }
    private var isUpdating: Bool { screen?.isUpdating ?? false }

    var body: some View {
        KitScreen(
            title: isUpdating ? String(localized: "Update") : item?.name ?? sidecarText("skills_import"), menu: menu
        ) {
            KitRead(
                shown: screen?.shown ?? .loading,
                words: .page(
                    empty: sidecarText("sidecar_state_unavailable"), failed: BotReviewWords.loadFailed
                ),
                skeletonCount: 6,
                onRetry: { controller?.retry() }
            ) {
                if let screen, isUpdating {
                    BotSkillUpdatePage(screen: screen, controller: controller)
                } else if let screen, let item = screen.item {
                    if screen.isRemoved {
                        KitSection { KitMessage(text: sidecarText("program_status_stopped"), isInCard: true) }
                    } else {
                        content(item, screen)
                    }
                }
            }
            .padding(.top, screen?.shown.body == .content ? 0 : KitSpace.gap(.block))
            KitRequestEnd()
        }
        .kitFoot(
            isShown: isUpdating || item?.canTalk == true || item?.canRetry == true,
            request: isUpdating && screen?.resultId.isEmpty == true ? screen?.review.asked : nil
        ) { foot }
        .sidecarSheet(actId, id: { $0 }, onClose: { controller?.closeAct() }) { actId in
            if let screen {
                BotSkillActSheet(actId: actId, screen: screen, controller: controller)
            }
        }
        .sidecarSheet(screen?.change, id: \.file.id, onClose: { controller?.closeFile() }) { change in
            BotSkillFileSheet(change: change) { controller?.closeFile() }
        }
        .signedInSheet(isPresented: $isLogOpen) {
            BotSkillLogSheet(log: item?.log ?? "") { isLogOpen = false }
        }
    }

    /// The act on a sheet; an update has the page.
    private var actId: String? {
        guard let screen, !screen.actId.isEmpty, !screen.isUpdating else { return nil }
        return screen.actId
    }

    private var menu: [KitAction] {
        guard let item, !isUpdating, screen?.isRemoved == false else { return [] }
        var actions = [
            KitAction(label: String(localized: "Update")) { controller?.ask(SdkSidecarSkillActUpdate) },
            KitAction(label: String(localized: "Change"), run: onChange),
        ]
        if item.canStop {
            actions.append(KitAction(label: sidecarText("bot_run_stop")) { controller?.ask(SdkSidecarSkillActStop) })
        }
        actions.append(KitAction(label: String(localized: "Remove"), isDanger: true) {
            controller?.ask(SdkSidecarSkillActRemove)
        })
        return actions
    }

    @ViewBuilder
    private var foot: some View {
        if let screen, isUpdating {
            BotSkillActFoot(
                act: String(localized: "Update"), screen: screen, controller: controller
            )
        } else if item?.canTalk == true {
            KitButton(
                action: KitAction(label: sidecarText("skills_talk")) { controller?.talk() }, weight: .primary,
                isFullWidth: true, isBusy: screen?.isTalking ?? false
            )
        } else {
            KitButton(
                action: KitAction(label: String(localized: "Retry")) { controller?.ask(SdkSidecarSkillActRetry) },
                weight: .primary, isFullWidth: true
            )
        }
    }

    // MARK: how it stands

    @ViewBuilder
    private func content(_ item: BotSkillImport, _ screen: BotSkillImportScreen) -> some View {
        if let warning = item.warning {
            KitSection {
                KitAttention(
                    title: sidecarText("skills_withdrawn"),
                    message: BotSkillWords.warning(warning),
                    actions: [
                        KitAction(label: String(localized: "Update")) { controller?.ask(SdkSidecarSkillActUpdate) },
                        KitAction(label: sidecarText("skills_keep")) { controller?.ask(SdkSidecarSkillActKeep) },
                    ]
                )
            }
        }
        if screen.hasTalkFailed {
            KitPageNote(sidecarText("connected_apps_unconfirmed"))
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: BotSkillWords.phase(item.phaseId),
                    supporting: KitRules.facts([
                        item.setupStep, item.hasUpdate ? sidecarText("skills_update_available") : nil,
                    ]),
                    isWhole: true
                )
                if !item.log.isEmpty {
                    KitRow(title: sidecarText("skills_log"), end: .go()) { isLogOpen = true }
                }
            }
        }
        month(item)
        BotSkillFacts(title: sidecarText("skills_commands"), facts: item.commands)
        if !item.branches.isEmpty {
            KitSection(title: sidecarText("skills_branches")) {
                KitRows(rows: item.branches) { branch in
                    KitRow(
                        title: sidecarAddress(branch.pull.branch),
                        supporting: KitRules.facts([sidecarAddress(branch.pull.repository), branch.pull.title]),
                        end: .act(KitAction(label: sidecarText("skills_pull")) {
                            controller?.ask(SdkSidecarSkillActPull, branchId: branch.id)
                        }),
                        isWhole: true
                    )
                }
            }
        }
        if let runs = item.runs {
            self.runs(runs)
        }
        sent(item)
        if let reach = screen.reach {
            BotSkillReach(reach: reach)
        }
    }

    /// What it spent of this month's limit, and what an hour costs.
    private func month(_ item: BotSkillImport) -> some View {
        let spent = KitMoney.text(nanoUsd: item.spentNanoUsd, form: .exact)
        return KitSection(title: sidecarText("programs_budget")) {
            KitGroup {
                KitRow(
                    title: sidecarText("skills_spent"),
                    end: .value(item.limitNanoUsd == 0 ? spent : sidecarText(
                        "program_status_progress_count", spent,
                        KitMoney.text(nanoUsd: item.limitNanoUsd, form: .exact)
                    )),
                    isWhole: true
                )
                if item.canRaise {
                    KitRow(title: sidecarText("skills_raise"), end: .go(), isWhole: true) {
                        controller?.ask(SdkSidecarSkillActRaise)
                    }
                }
                if item.pricePerHourNanoUsd != 0 {
                    KitRow(
                        title: BotSkillWords.perHour(item.pricePerHourNanoUsd),
                        supporting: sidecarText("skills_hour"), isWhole: true
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func runs(_ runs: BotSkillRuns) -> some View {
        KitSection(title: sidecarText("programs_how")) {
            KitGroup {
                KitRow(
                    title: sidecarAddress(runs.source),
                    supporting: KitRules.facts([
                        runs.ref, runs.commit.isEmpty ? nil : sidecarAddress(runs.commit),
                    ]),
                    isWhole: true
                )
                KitRow(
                    title: sidecarText("bot_run_models_title"), supporting: runs.harness, end: .value(runs.model),
                    isWhole: true
                )
                BotSkillSitesRow(runs: runs)
            }
        }
        BotSkillLicences(licences: runs.licences)
    }

    @ViewBuilder
    private func sent(_ item: BotSkillImport) -> some View {
        if !item.usage.isEmpty {
            KitSection(title: sidecarText("skills_sent")) {
                KitGroup {
                    ForEach(Array(item.usage.enumerated()), id: \.offset) { _, use in
                        KitRow(
                            title: sidecarAddress(use.host),
                            end: .value(use.isDenied ? sidecarText("skills_held_back") : sidecarSize(use.byteCount)),
                            isWhole: true
                        )
                    }
                }
            }
        }
    }
}

private struct BotSkillLogSheet: View {
    let log: String
    let onDone: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("skills_log")) {
            KitSection {
                KitGroup { KitCardText(text: log, isCode: true) }
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Done"), run: onDone), isFullWidth: true)
        }
    }
}

// MARK: an act on it

/// The review's button beside the way out of it, or what came of the act.
private struct BotSkillActFoot: View {
    let act: String
    var isDanger = false
    let screen: BotSkillImportScreen
    let controller: BotSkillImportController?

    private var review: BotReview { screen.review }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if let problem = BotReviewWords.problem(review.problemId, deviceName: review.problemDeviceName) {
                BotReviewProblem(text: problem)
            }
            if screen.resultId.isEmpty, !review.isNotYet {
                let isBusy = review.isReviewing || review.isActing
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !review.isActing) {
                        controller?.closeAct()
                    },
                    primary: KitAction(
                        label: review.isReviewed ? act : sidecarText("bot_thr_review"),
                        isDanger: isDanger && review.isReviewed,
                        isEnabled: review.isReviewed ? review.canAct : review.canReview,
                        needsAll: review.isReviewed
                    ) {
                        if review.isReviewed {
                            controller?.confirm(review.version)
                        } else {
                            controller?.review()
                        }
                    },
                    isBusy: isBusy
                )
            } else {
                KitButton(
                    action: KitAction(label: String(localized: "Done")) { controller?.closeAct() }, weight: .primary,
                    isFullWidth: true
                )
            }
        }
    }
}

/// Stop, retry, a pull request, a raise, keep and remove: what it does whole,
/// then one button.
private struct BotSkillActSheet: View {
    let actId: String
    let screen: BotSkillImportScreen
    let controller: BotSkillImportController?

    private var act: String {
        switch actId {
        case SdkSidecarSkillActStop: return sidecarText("bot_run_stop")
        case SdkSidecarSkillActRetry: return String(localized: "Retry")
        case SdkSidecarSkillActPull: return sidecarText("skills_pull")
        case SdkSidecarSkillActRaise: return sidecarText("skills_raise")
        case SdkSidecarSkillActKeep: return sidecarText("skills_keep")
        default: return String(localized: "Remove")
        }
    }

    /// The one line that says all there is to an act.
    private var line: String? {
        switch actId {
        case SdkSidecarSkillActStop: return sidecarText("skills_snapshot")
        case SdkSidecarSkillActRetry: return sidecarText("skills_retry")
        case SdkSidecarSkillActRemove: return sidecarText("skills_remove")
        default: return nil
        }
    }

    var body: some View {
        KitSheet(
            heading: act,
            request: screen.review.isReviewed && BotSkillWords.waits(actId: actId) ? screen.review.asked : nil
        ) {
            if !screen.resultId.isEmpty {
                KitSection {
                    KitMessage(
                        text: screen.isResultPending
                            ? sidecarText("bot_run_approval_elsewhere") : String(localized: "Done"),
                        isInCard: true
                    )
                }
            } else if screen.review.isNotYet {
                // the foot says it
                EmptyView()
            } else if let terms = screen.terms {
                if let line {
                    KitSection { KitGroup { KitCardText(text: line, isLarge: true) } }
                }
                BotReviewAsks(review: screen.review, onRetry: { controller?.retry() }) {
                    controller?.accept(screen.review, $0, $1)
                }
                self.terms(terms)
            } else if actId == SdkSidecarSkillActRaise {
                KitSection {
                    BotFormField(
                        label: sidecarText("skills_limit"), value: screen.limitText, kind: .amount,
                        note: screen.isLimitFit || screen.limitText.isEmpty
                            ? nil : sidecarText("skills_limit_unfit")
                    ) { controller?.setLimit($0) }
                }
            } else if screen.review.isReviewing {
                KitSection { KitSkeleton(count: 3) }
            }
        } foot: {
            BotSkillActFoot(
                act: act, isDanger: actId == SdkSidecarSkillActRemove, screen: screen, controller: controller
            )
        }
    }

    @ViewBuilder
    private func terms(_ terms: BotSkillImportScreen.Terms) -> some View {
        if let pull = terms.pull {
            self.pull(pull)
        }
        if actId == SdkSidecarSkillActRaise {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("skills_spent"),
                        end: .value(KitMoney.text(nanoUsd: terms.spentNanoUsd, form: .exact)), isWhole: true
                    )
                    KitRow(
                        title: sidecarText("skills_limit"),
                        supporting: sidecarText(
                            "skills_before", KitMoney.text(nanoUsd: terms.limitNanoUsd, form: .exact)
                        ),
                        end: .value(KitMoney.text(nanoUsd: terms.newLimitNanoUsd, form: .exact)),
                        isWhole: true
                    )
                }
            }
        }
        if let warning = terms.warning {
            KitSection { KitGroup { KitCardText(text: BotSkillWords.warning(warning), isLarge: true) } }
        }
    }

    /// What the repository will show, in the words the skill wrote.
    @ViewBuilder
    private func pull(_ pull: BotSkillPull) -> some View {
        KitSection(note: sidecarText("bot_run_untrusted_text")) {
            KitGroup {
                KitRow(
                    title: sidecarAddress(pull.repository),
                    supporting: BotTemplateWords.change(from: pull.branch, to: pull.target), isWhole: true
                )
                KitCardText(text: pull.title, isLarge: true)
                if !pull.body.isEmpty {
                    KitCardText(text: pull.body)
                }
            }
        }
        KitSection(title: sidecarText("skills_commits")) {
            KitGroup {
                KitRow(
                    title: BotTemplateWords.change(from: String(pull.base.prefix(12)), to: String(pull.head.prefix(12))),
                    isWhole: true
                )
                ForEach(Array(pull.commits.enumerated()), id: \.offset) { _, commit in
                    KitRow(
                        title: commit.text.isEmpty ? sidecarAddress(commit.name) : commit.text,
                        supporting: commit.text.isEmpty ? nil : sidecarAddress(commit.name),
                        isWhole: true
                    )
                }
            }
        }
        if !pull.files.isEmpty {
            KitSection(title: sidecarText("templates_new_files")) {
                KitGroup {
                    ForEach(pull.files, id: \.self) { KitRow(title: sidecarAddress($0), isWhole: true) }
                }
            }
        }
    }
}

// MARK: its update

/// What it asks by itself first, then what changes, then each file, those that
/// can run by themselves first.
private struct BotSkillUpdatePage: View {
    let screen: BotSkillImportScreen
    let controller: BotSkillImportController?

    var body: some View {
        if !screen.resultId.isEmpty {
            KitSection {
                KitMessage(
                    text: screen.isResultPending
                        ? sidecarText("bot_run_approval_elsewhere") : sidecarText("skills_updated"),
                    isInCard: true
                )
            }
        } else if let update = screen.terms?.update {
            self.update(update)
        } else if screen.review.problemId.isEmpty {
            KitSection { KitSkeleton(count: 6) }
        }
    }

    @ViewBuilder
    private func update(_ update: BotSkillImportScreen.Update) -> some View {
        BotReviewAsks(review: screen.review, onRetry: { controller?.retry() }) {
            controller?.accept(screen.review, $0, $1)
        }
        BotSkillLicences(licences: update.licences)
        if !update.changes.isEmpty || !update.itemsOn.isEmpty || !update.itemsOff.isEmpty {
            changes(update)
        }
        KitSection(title: sidecarText("programs_how")) {
            KitGroup { BotSkillRunRows(runs: update.after.runs) }
        }
        BotSkillPrices(preview: update.after)
        BotSkillFacts(title: sidecarText("skills_setup"), facts: update.after.setupSites)
        BotSkillNotices(notices: update.after.notices)
        ForEach(update.groups) { group in
            KitSection(title: BotSkillWords.kind(group.id)) {
                KitRows(rows: group.files) { file in
                    KitRow(title: sidecarAddress(file.id), end: .go(Self.word(file)), isWhole: true) {
                        controller?.openFile(screen.review, file.id)
                    }
                }
            }
        }
        if !update.commits.isEmpty {
            KitSection(title: sidecarText("skills_commits")) {
                KitGroup {
                    ForEach(Array(update.commits.enumerated()), id: \.offset) { _, commit in
                        KitRow(
                            title: commit.message,
                            supporting: KitRules.facts([
                                sidecarAddress(String(commit.commit.prefix(12))), BotSkillWords.day(commit.date),
                                commit.author,
                            ]),
                            isWhole: true
                        )
                    }
                }
            }
        }
    }

    private func changes(_ update: BotSkillImportScreen.Update) -> some View {
        KitSection(title: sidecarText("templates_changed")) {
            KitGroup {
                ForEach(Array(update.changes.enumerated()), id: \.offset) { _, change in
                    KitRow(
                        title: BotSkillWords.field(change.id),
                        supporting: change.before.isEmpty ? nil : sidecarText(
                            "skills_before", sidecarName(BotSkillWords.value(change.id, change.before))
                        ),
                        end: .value(BotSkillWords.value(change.id, change.after)),
                        isWhole: true
                    )
                }
                if !update.itemsOn.isEmpty {
                    KitRow(
                        title: sidecarText("skills_items_on"), supporting: BotScheduleWords.list(update.itemsOn)
                    )
                }
                if !update.itemsOff.isEmpty {
                    KitRow(
                        title: sidecarText("skills_items_off"), supporting: BotScheduleWords.list(update.itemsOff)
                    )
                }
            }
        }
    }

    private static func word(_ file: BotSkillImportScreen.File) -> String? {
        if file.isNew {
            return sidecarText("programs_diff_added")
        }
        return file.isRemoved ? sidecarText("programs_diff_removed") : nil
    }
}

private struct BotSkillFileSheet: View {
    let change: BotSkillImportScreen.FileChange
    let onDone: () -> Void

    var body: some View {
        KitSheet(heading: sidecarAddress(change.file.id)) {
            if change.isLoading {
                KitSection { KitSkeleton(count: 4, hasSupporting: false) }
            } else if change.isUnread {
                KitSection { KitMessage(text: BotReviewWords.loadFailed, isInCard: true) }
            } else if change.isBinary {
                KitSection { KitMessage(text: sidecarText("skills_binary"), isInCard: true) }
            } else {
                KitSection(title: BotTemplateWords.lines(added: change.addedCount, removed: change.removedCount)) {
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
