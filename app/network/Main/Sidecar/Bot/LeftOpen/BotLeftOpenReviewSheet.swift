//
//  BotLeftOpenReviewSheet.swift
//  URnetwork
//
//  A Finish (DESIGN-UI T36), a Drop (T37) or a Restore before it is made:
//  what it does and what it takes away, every line of it, what it still needs
//  of the person, and the one button that makes it. The button stays in view,
//  and works only while all of the review is listed.
//

import SwiftUI
import URnetworkSdk

struct BotLeftOpenReviewSheet: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var query = ""

    let review: BotLeftOpenReview
    let controller: BotLeftOpenController?

    private var isRead: Bool { review.shown.body == .content || review.shown.body == .empty }

    var body: some View {
        NavigationStack {
            KitWindowList(
                rows: isRead ? review.effects : SidecarRows(),
                newest: .first,
                failed: sidecarText("something_went_wrong"),
                onOlder: { controller?.loadOlderOfReview() },
                onNewer: { controller?.loadNewerOfReview() },
                onAtNewest: { controller?.setAtNewestOfReview($0) }
            ) { effect in
                BotLeftOpenEffectRow(effect: effect)
            } head: {
                head
                    .padding(.top, KitSpace.gap(.block))
            }
            .kitPage(title: BotLeftOpenWords.verb(review))
            // a review that was read again is another one
            .kitFoot(request: AnyHashable(review.version)) { foot }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { controller?.back() }
                        .disabled(review.isConfirming)
                }
            }
        }
        .interactiveDismissDisabled(review.isConfirming)
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: TabletLayout.contentWidth, minHeight: 480)
        #endif
        .onChange(of: query) { controller?.searchReview(filterId: review.filterId, words: $0) }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            if review.isUntrusted {
                KitChip(text: sidecarText("bot_thr_untrusted"), tone: .caution)
            }
            if !review.title.isEmpty {
                Text(verbatim: review.title)
                    .font(themeManager.currentTheme.kitHeadingFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
            }
            if isRead {
                content
            } else {
                KitRead(
                    shown: review.shown,
                    words: .page(
                        empty: sidecarText("sidecar_state_unavailable"),
                        failed: sidecarText("something_went_wrong"),
                        notAllowed: sidecarText("sidecar_state_unavailable")
                    ),
                    skeletonCount: 4,
                    onRetry: { controller?.retryReview() }
                ) {}
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        let facts = BotLeftOpenReviewWords.facts(review)
        if !facts.isEmpty {
            KitGroup { KitFacts(facts: facts) }
        }
        ForEach(Array(review.notes.enumerated()), id: \.offset) { _, note in
            KitNote(text: BotLeftOpenReviewWords.note(note))
        }
        if review.canSetPractice {
            KitChoice(
                label: BotLeftOpenWords.verb(review),
                options: [
                    KitOption(id: SdkSidecarLeftOpenPracticeMerge, label: sidecarText("bot_thr_merge")),
                    KitOption(id: SdkSidecarLeftOpenPracticePull, label: sidecarText("bot_thr_pull")),
                ],
                selected: review.practiceId,
                onSelect: {
                    if $0 != review.practiceId {
                        controller?.setPractice(review, $0)
                    }
                }
            )
        }
        if !review.question.isEmpty {
            BotQuestionParts(
                parts: review.question,
                isEnabled: !review.isConfirming,
                onChoose: { controller?.choose(part: $0, option: $1, isChosen: $2) },
                onOther: { controller?.setOther(part: $0, $1) }
            )
        } else if review.needId == SdkSidecarLeftOpenNeedAnswer {
            BotAnswerField(
                label: sidecarText("bot_thr_reply"), held: review.answer, isEnabled: !review.isConfirming
            ) { controller?.setAnswer($0) }
        }
        if review.canSetAlways || review.canSetClosePull {
            KitGroup {
                if review.canSetClosePull {
                    KitRow(
                        title: sidecarText("bot_thr_close_pull"),
                        end: .toggle(isOn: review.closesPull) { controller?.setClosePull(review, $0) },
                        isWhole: true
                    )
                }
                if review.canSetAlways {
                    KitRow(
                        title: sidecarText("bot_thr_always"),
                        end: .toggle(isOn: review.isAlways) { controller?.setAlways(review, $0) },
                        isWhole: true
                    )
                }
            }
        }
        if review.canSearch {
            KitSearch(text: $query, label: sidecarText("bot_thr_review_search"))
            KitFilters(
                options: BotLeftOpenReviewWords.kinds(review),
                selected: [review.filterId],
                onToggle: { controller?.searchReview(filterId: $0 == review.filterId ? "" : $0, words: query) }
            )
        }
    }

    /// Why it can't be made as it is, or what came of the last try, over the
    /// button that makes it.
    private var foot: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if let said = BotLeftOpenReviewWords.said(review) {
                KitNote(text: said)
                    .onAppear { KitAnnouncement.say(said) }
            }
            KitButton(action: act, weight: .primary, isFullWidth: true, isBusy: review.isConfirming)
        }
    }

    private var act: KitAction {
        if review.outcomeId == SdkSidecarLeftOpenOutcomeChanged || review.outcomeId == SdkSidecarLeftOpenOutcomeRefused {
            // what was shown is not so any more: it is read again before
            // anything can be confirmed
            return KitAction(label: String(localized: "Retry")) { controller?.retryReview() }
        }
        if !review.query.isEmpty || !review.filterId.isEmpty {
            return KitAction(label: sidecarText("bot_agents_show_all")) {
                query = ""
                controller?.searchReview(filterId: "", words: "")
            }
        }
        if review.canReviewAnswer {
            return KitAction(label: sidecarText("bot_thr_review")) { controller?.reviewAnswer(review) }
        }
        return KitAction(
            label: BotLeftOpenWords.verb(review), isEnabled: review.canConfirm && controller != nil, needsAll: true
        ) { controller?.confirm(review) }
    }
}

/// One line of what a review does. All of it is there to read.
struct BotLeftOpenEffectRow: View {
    let effect: BotLeftOpenReview.Effect

    var body: some View {
        if let step = effect.step {
            KitRow(title: step.repository, supporting: BotLeftOpenReviewWords.step(step), isWhole: true)
        } else if let loss = effect.loss {
            KitRow(title: loss.title, supporting: BotLeftOpenReviewWords.loss(loss), isWhole: true)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if isExact {
                    KitCodeRow(text: effect.text, supporting: facts)
                } else {
                    KitRow(title: effect.text, supporting: facts, isWhole: true)
                }
                if !effect.preview.isEmpty {
                    KitCode(text: effect.preview, isWords: true)
                        .padding(.horizontal, KitSpace.edge)
                        .padding(.bottom, KitSpace.m)
                }
            }
        }
    }

    private var facts: String? {
        KitRules.facts([
            BotLeftOpenReviewWords.effect(effect), effect.about, BotLeftOpenReviewWords.size(effect.byteCount),
        ])
    }

    /// A command, a check or a path, and no words about one.
    private var isExact: Bool {
        switch effect.kindId {
        case SdkSidecarLeftOpenEffectCommand, SdkSidecarLeftOpenEffectCheck, SdkSidecarLeftOpenEffectCommitFile,
             SdkSidecarLeftOpenEffectFile, SdkSidecarLeftOpenEffectIgnoredFile:
            return true
        default:
            return false
        }
    }
}

enum BotLeftOpenReviewWords {
    static func size(_ byteCount: Int64) -> String? {
        byteCount <= 0 ? nil : byteCount.formatted(.byteCount(style: .file))
    }

    /// How much a review takes: the conflicts first, then what is committed,
    /// or what is lost.
    static func facts(_ review: BotLeftOpenReview) -> [KitFact] {
        let counts: [(String, Int, KitTone)] = [
            (sidecarText("bot_thr_conflicts"), review.conflictCount, .caution),
            (sidecarText("bot_thr_branches"), 1 < review.stepCount ? review.stepCount : 0, .neutral),
            (sidecarText("bot_thr_commit_files"), review.commitFileCount, .neutral),
            (sidecarText("bot_thr_commits"), review.commitCount, .neutral),
            (sidecarText("bot_thr_files"), review.fileCount, .neutral),
            (sidecarText("bot_thr_stashes"), review.stashCount, .neutral),
        ]
        var facts = counts.filter { 0 < $0.1 }.map { KitFact(label: $0.0, value: $0.1.formatted(), tone: $0.2) }
        if 0 < review.ignoredCount {
            facts.append(KitFact(
                label: sidecarText("bot_thr_ignored"),
                value: KitRules.facts([review.ignoredCount.formatted(), size(review.ignoredByteCount)]) ?? "",
                tone: .caution
            ))
        }
        return facts
    }

    /// The filters over a long review: each kind that is in it.
    static func kinds(_ review: BotLeftOpenReview) -> [KitOption<String>] {
        let kinds: [(String, String, Int)] = [
            (SdkSidecarLeftOpenEffectCommitFile, sidecarText("bot_thr_commit_files"), review.commitFileCount),
            (SdkSidecarLeftOpenEffectCommit, sidecarText("bot_thr_commits"), review.commitCount),
            (SdkSidecarLeftOpenEffectFile, sidecarText("bot_thr_files"), review.fileCount),
            (SdkSidecarLeftOpenEffectStash, sidecarText("bot_thr_stashes"), review.stashCount),
            (SdkSidecarLeftOpenEffectIgnoredFile, sidecarText("bot_thr_ignored"), review.ignoredCount),
        ]
        return kinds.filter { 0 < $0.2 }.map {
            KitOption(id: $0.0, label: sidecarText("bot_sessions_group_count", $0.1, $0.2))
        }
    }

    static func said(_ review: BotLeftOpenReview) -> String? {
        if !review.outcomeId.isEmpty {
            return BotLeftOpenWords.failure(review.outcomeId)
        }
        switch review.blockedId {
        case "":
            return review.needId == SdkSidecarLeftOpenNeedPractice && !review.canSetPractice
                ? sidecarText("bot_thr_one_repository") : nil
        case "answer": return sidecarText("bot_thr_blocked_answer")
        case "no_session": return sidecarText("bot_thr_blocked_session")
        case "run_busy": return sidecarText("bot_thr_blocked_busy")
        case "open_harness": return sidecarText("bot_thr_blocked_harness", device(review))
        case "approval": return sidecarText("bot_thr_blocked_approval")
        case "returning": return sidecarText("bot_thr_blocked_returning", device(review))
        case "enclave": return sidecarText("bot_thr_blocked_enclave", sidecarName(review.blockedText))
        case "other_device": return sidecarText("bot_thr_blocked_other_device", device(review))
        case "needs_branch": return sidecarText("bot_thr_blocked_needs_branch", sidecarName(review.blockedText))
        case "agent_folder": return sidecarText("bot_thr_blocked_agent_folder", sidecarName(review.blockedText))
        case "changed": return sidecarText("bot_thr_blocked_changed")
        case "unreadable": return sidecarText("bot_thr_blocked_unreadable")
        case "other_first": return sidecarText("bot_thr_blocked_other_first", sidecarName(review.blockedText))
        case "practice":
            return review.canSetPractice
                ? sidecarText("bot_thr_blocked_practice") : sidecarText("bot_thr_one_repository")
        default: return sidecarText("sidecar_state_unavailable")
        }
    }

    /// The device that the reason is on, which may have no name.
    private static func device(_ review: BotLeftOpenReview) -> String {
        review.blockedText.isEmpty ? sidecarText("burner_provider_other_device") : sidecarName(review.blockedText)
    }

    /// A fact of a review, by the core's name for it. One that a newer core
    /// gives and this app can't say is not left out.
    static func note(_ note: BotLeftOpenReview.Note) -> String {
        let count = Int(note.count)
        switch note.id {
        case "continue_run": return sidecarText("bot_thr_note_continue", note.text)
        case "default_stands": return sidecarText("bot_thr_note_stands", note.text)
        case "question_dropped": return sidecarText("bot_thr_note_question_dropped", count)
        case "fixed": return sidecarText("bot_thr_note_fixed", count)
        case "reopened": return sidecarText("bot_thr_note_reopened")
        case "reopened_pull": return sidecarText("bot_thr_note_reopened_pull")
        // of an open jj change too: its branch and files are jj's, and stay
        case "pull_dropped", "change_dropped": return sidecarText("bot_thr_note_pull_dropped", count)
        case "pull_open": return sidecarText("bot_thr_note_pull_open")
        case "pull_left": return sidecarText("bot_thr_note_pull_left", note.text)
        case "pull_closes": return sidecarText("bot_thr_note_pull_closes", note.text)
        case "action_dropped": return sidecarText("bot_thr_note_action_dropped")
        case "drop_waits": return sidecarText("bot_thr_note_waits", sidecarName(note.text))
        case "archived": return sidecarText("bot_thr_note_archived", count, sidecarName(note.text))
        case "restores": return sidecarText("bot_thr_note_restores", sidecarName(note.text))
        case "archive_bytes":
            return sidecarText("bot_thr_note_archive_bytes", size(note.count) ?? 0.formatted())
        case "standing": return sidecarText("bot_thr_note_standing", note.text)
        case "archive_partial": return sidecarText("bot_thr_note_archive_partial")
        case "enclave_ends": return sidecarText("bot_thr_note_enclave_ends", sidecarName(note.text))
        case "stays_open": return sidecarText("bot_thr_note_stays_open", sidecarName(note.text))
        default:
            return KitRules.facts([note.id.replacingOccurrences(of: "_", with: " "), note.text]) ?? ""
        }
    }

    static func step(_ step: BotLeftOpenReview.Effect.Step) -> String? {
        let does: String
        if step.practiceId == SdkSidecarLeftOpenPracticePull {
            does = sidecarText("bot_thr_step_pull", step.branch, step.target)
        } else if step.remote.isEmpty {
            does = sidecarText("bot_thr_step_merge", step.branch, step.target)
        } else {
            does = sidecarText("bot_thr_step_push", step.branch, step.target, step.remote)
        }
        return KitRules.facts([
            step.hasConflict ? sidecarText("bot_thr_step_conflict") : nil,
            does,
            step.destination,
            step.isUpdated ? sidecarText("bot_thr_step_update") : nil,
            step.afterBranch.isEmpty ? nil : sidecarText("bot_thr_step_after", step.afterBranch),
            step.place, step.session,
        ])
    }

    static func loss(_ loss: BotLeftOpenReview.Effect.Loss) -> String? {
        KitRules.facts([
            loss.repository, loss.branch, loss.folder, loss.deviceName, size(loss.archiveByteCount),
            loss.restoreUntil.map(BotLeftOpenWords.until),
        ])
    }

    /// What a line's text is.
    static func effect(_ effect: BotLeftOpenReview.Effect) -> String? {
        let change: String?
        switch effect.changeId {
        case "untracked": change = sidecarText("bot_thr_change_untracked")
        case "staged": change = sidecarText("bot_thr_change_staged")
        case "unstaged": change = sidecarText("bot_thr_change_unstaged")
        case "staged_unstaged": change = sidecarText("bot_thr_change_partly")
        default: change = nil
        }
        let kind: String?
        switch effect.kindId {
        case SdkSidecarLeftOpenEffectCommitFile: kind = sidecarText("bot_thr_effect_commit_file")
        case SdkSidecarLeftOpenEffectCheck: kind = sidecarText("bot_thr_effect_check")
        case SdkSidecarLeftOpenEffectCommand: kind = sidecarText("bot_thr_effect_command")
        case SdkSidecarLeftOpenEffectIgnoredFile: kind = sidecarText("bot_thr_effect_ignored")
        case SdkSidecarLeftOpenEffectCommit: kind = sidecarText("bot_thr_effect_commit")
        case SdkSidecarLeftOpenEffectStash: kind = sidecarText("bot_thr_effect_stash")
        case SdkSidecarLeftOpenEffectOther: kind = sidecarText("bot_thr_effect_other")
        default: kind = nil
        }
        return KitRules.facts([kind, change, effect.isDeleted ? sidecarText("bot_thr_change_deleted") : nil])
    }
}
