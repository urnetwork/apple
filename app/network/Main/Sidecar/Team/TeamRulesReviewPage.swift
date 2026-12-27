//
//  TeamRulesReviewPage.swift
//  URnetwork
//
//  What saving the draft of the access rules does (DESIGN-UI TM6 and TM7): what
//  has to be put right first, what to think of twice, who gains and who loses
//  access, and the rules before and after. Then what became of it. The sdk works
//  all of it out.
//

import SwiftUI
import URnetworkSdk

struct TeamRulesReviewPage: View {
    let change: TeamRulesScreen.Change
    /// the list's words for a rule, by its id; nil for one that isn't there
    let ruleTitle: (String) -> String?
    let drafting: TeamRulesDrafting?

    private var isSaving: Bool { change.stateId == SdkSidecarTeamRulesStepSaving }
    private var isAsked: Bool { change.stateId == SdkSidecarTeamRulesStepConfirm || isSaving }
    private var outcome: String? { TeamRulesReviewWords.outcome(change) }

    var body: some View {
        KitScreen(title: TeamRulesReviewWords.title(change)) {
            if let outcome {
                KitSection { KitPlainText(text: outcome) }
            } else if change.stateId == SdkSidecarTeamRulesStepReading {
                KitSection { KitSkeleton(count: 4) }
            } else {
                if change.stateId == SdkSidecarTeamRulesStepBlocked {
                    blocked
                }
                about
                KitRequestEnd()
            }
        }
        .kitFoot(isShown: isAsked || outcome != nil, request: AnyHashable(TeamRulesReviewWords.asked(change))) {
            if outcome != nil {
                TeamDone { drafting?.close(change) }
            } else {
                let isTold = TeamRulesReviewWords.isTold(change)
                TeamFoot(
                    note: isTold ? nil : sidecarText("team_change_not_shown"),
                    action: KitAction(
                        label: String(localized: "Save"),
                        isEnabled: change.canConfirm && isTold && !isSaving && drafting != nil,
                        needsAll: true
                    ) { drafting?.confirm(change) },
                    isBusy: isSaving
                )
            }
        }
        .navigationBarBackButtonHidden(isSaving)
        .privacySensitive()
        .onChange(of: outcome) { outcome in
            if let outcome {
                KitAnnouncement.say(outcome)
            }
        }
    }

    // MARK: what has to be put right

    @ViewBuilder
    private var blocked: some View {
        if !change.problems.isEmpty || !change.failed.isEmpty {
            KitSection(title: sidecarText("team_rules_blocked")) {
                KitGroup {
                    ForEach(Array(change.problems.enumerated()), id: \.offset) { _, problem in
                        KitRow(
                            title: TeamRuleEditorWords.problem(problem),
                            supporting: ruleTitle(problem.ruleId),
                            isWhole: true
                        )
                    }
                    ForEach(change.failed) { test in
                        KitRow(
                            title: TeamRulesReviewWords.test(test),
                            end: .act(KitAction(
                                label: sidecarText("team_rules_test_remove"), isEnabled: drafting != nil
                            ) { drafting?.removeTest(test.id, from: change) }),
                            isWhole: true
                        )
                    }
                }
            }
        }
        if !change.departed.isEmpty {
            KitSection(title: sidecarText("team_rules_departed")) {
                KitGroup {
                    ForEach(change.departed, id: \.self) { KitRow(title: sidecarAddress($0), isWhole: true) }
                }
            }
            KitSection {
                KitButton(
                    action: KitAction(label: sidecarText("team_rules_departed_drop"), isEnabled: drafting != nil) {
                        drafting?.dropDeparted(from: change)
                    },
                    weight: .secondary
                )
            }
        }
    }

    // MARK: what it does

    @ViewBuilder
    private var about: some View {
        KitPageNote(change.changeId == SdkSidecarTeamRulesStart ? sidecarText("team_rules_start_about") : nil)
        TeamRulesWarnings(
            warnings: change.warnings, needsUnderstood: change.needsUnderstood, isUnderstood: change.isUnderstood,
            onUnderstand: isSaving ? nil : drafting.map { drafting in { drafting.understand(change, isUnderstood: $0) } }
        )
        effects("team_rules_gains", change.gains)
        effects("team_rules_loses", change.loses)
        KitPageNote(
            0 < change.moreEffectCount
                ? sidecarText("team_rules_effects_more", change.moreEffectCount.formatted()) : nil
        )
        KitPageNote(0 < change.repoCount ? sidecarText("team_rules_repos", change.repoCount.formatted()) : nil)
        if !change.repos.isEmpty {
            KitSection(title: sidecarText("team_rules_repos_moved")) {
                KitRows(rows: change.repos) { repo in
                    KitRow(
                        title: sidecarAddress(repo.id), supporting: TeamRulesReviewWords.repo(repo), isWhole: true
                    )
                }
            }
        }
        if !change.closedEnclaves.isEmpty {
            KitSection(title: sidecarText("team_rules_closed_enclaves")) {
                KitRows(rows: change.closedEnclaves) { KitRow(title: TeamRuleEditorWords.title($0), isWhole: true) }
            }
            KitNote(text: sidecarText("team_rules_closed_enclaves_why"), tone: .caution)
                .padding(.top, KitSpace.gap(.tight))
        }
        if let addresses = change.addresses {
            TeamAddressMovesSection(addresses: addresses)
        }
        if !change.people.isEmpty {
            KitSection(title: sidecarText("team_rules_people")) {
                KitGroup {
                    ForEach(change.people, id: \.email) { person in
                        KitRow(
                            title: sidecarAddress(person.email),
                            supporting: KitRules.facts([
                                TeamWords.role(person.roleId), sidecarText("team_roles_devices", person.deviceCount),
                            ]),
                            isWhole: true
                        )
                    }
                }
            }
        }
        ForEach(Array(change.items.enumerated()), id: \.offset) { _, item in
            TeamRulesReviewItem(item: item)
        }
        TeamRulesOthersChanges(change: change)
    }

    @ViewBuilder
    private func effects(_ title: String, _ effects: [TeamRulesScreen.Effect]) -> some View {
        if !effects.isEmpty {
            KitSection(title: sidecarText(title)) {
                KitGroup {
                    ForEach(Array(effects.enumerated()), id: \.offset) { _, effect in
                        KitRow(
                            title: TeamRulesReviewWords.names(effect.who, of: effect.whoCount),
                            supporting: TeamRulesReviewWords.effect(effect),
                            isWhole: true
                        )
                    }
                }
            }
        }
    }
}

/// What to think of twice before a change of the Team's rules: the hard ones
/// first, over the one switch that is for them.
struct TeamRulesWarnings: View {
    let warnings: [TeamRulesScreen.Warning]
    let needsUnderstood: Bool
    let isUnderstood: Bool
    /// nil while it can't be answered
    let onUnderstand: ((Bool) -> Void)?

    var body: some View {
        let hard = warnings.filter(\.isHard)
        if !hard.isEmpty || needsUnderstood {
            KitSection {
                KitGroup {
                    ForEach(Array(hard.enumerated()), id: \.offset) { _, warning in
                        KitRow(title: TeamRulesReviewWords.warning(warning), isWhole: true)
                    }
                    if needsUnderstood {
                        KitRow(
                            title: sidecarText("bot_run_understand"),
                            end: .toggle(isOn: isUnderstood) { onUnderstand?($0) },
                            isEnabled: onUnderstand != nil,
                            isWhole: true
                        )
                    }
                }
            }
        }
        ForEach(Array(warnings.filter { !$0.isHard }.enumerated()), id: \.offset) { _, warning in
            KitPageNote(TeamRulesReviewWords.warning(warning))
        }
    }
}

/// One rule or person, as it is and as it will be.
private struct TeamRulesReviewItem: View {
    let item: TeamRulesScreen.Item

    var body: some View {
        KitSection(title: TeamRuleEditorWords.mark(item.markId) ?? "") {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if !item.email.isEmpty {
                    KitGroup {
                        KitRow(
                            title: sidecarAddress(item.email),
                            supporting: item.group.isEmpty ? nil : sidecarName(item.group),
                            isWhole: true
                        )
                    }
                }
                text("team_rules_before", item.before)
                text("team_rules_after", item.after)
            }
        }
    }

    /// Exactly as the policy has it.
    @ViewBuilder
    private func text(_ label: String, _ text: String) -> some View {
        if !text.isEmpty {
            KitNote(text: sidecarText(label))
            KitGroup { KitCardText(text: text, isCode: true) }
        }
    }
}

enum TeamRulesReviewWords {
    static func title(_ change: TeamRulesScreen.Change) -> String {
        sidecarText(change.changeId == SdkSidecarTeamRulesStart ? "team_rules_start" : "team_rules_review")
    }

    /// All that Save agrees to. The yes to a warning is no part of it, or the
    /// page would have to be read again for it.
    static func asked(_ change: TeamRulesScreen.Change) -> [String] {
        ["\(change.id)", change.changeId]
            + change.items.flatMap { [$0.markId, $0.group, $0.email, $0.before, $0.after] }
            + change.warnings.map(warning)
            + change.gains.map(line) + ["-"] + change.loses.map(line)
            + change.repos.map { [$0.id, repo($0)].joined(separator: ": ") }
            + change.closedEnclaves.map(\.id)
            + (change.addresses.map(TeamAddressMovesWords.lines) ?? [])
            + TeamRulesWords.others(change)
    }

    /// Who can read it from then on, who no longer, and who waits for a key.
    static func repo(_ repo: TeamRulesScreen.Repo) -> String {
        [
            repo.addedCount == 0 ? nil : sidecarText("team_rules_repo_gains", repo.addedCount.formatted()),
            repo.removedCount == 0 ? nil : sidecarText("team_rules_repo_loses", repo.removedCount.formatted()),
            repo.unseatedCount == 0 ? nil : sidecarText("team_rules_repo_unseated", repo.unseatedCount.formatted()),
        ].compactMap { $0 }.joined(separator: "\n")
    }

    private static func line(_ effect: TeamRulesScreen.Effect) -> String {
        [names(effect.who, of: effect.whoCount), self.effect(effect)].joined(separator: ": ")
    }

    /// This app has words for all of it. Nobody agrees to what it can't say.
    static func isTold(_ change: TeamRulesScreen.Change) -> Bool {
        change.isOfDraft
            && change.warnings.allSatisfy { warnings.contains($0.id) }
            && change.items.allSatisfy { TeamRuleEditorWords.mark($0.markId) != nil }
            && (change.gains + change.loses).allSatisfy { effects.contains($0.kindId) }
            && change.addresses.map(TeamAddressMovesWords.isTold) != false
    }

    private static let warnings: Set<String> = [
        SdkSidecarTeamRulesWarnYou, SdkSidecarTeamRulesWarnAdmins, SdkSidecarTeamRulesWarnNobody,
        SdkSidecarTeamRulesWarnOwn, SdkSidecarTeamRulesWarnOutside, SdkSidecarTeamRulesWarnEveryone,
        SdkSidecarTeamRulesWarnApprover, SdkSidecarTeamRulesWarnFollows,
    ]

    private static let effects: Set<String> = [
        SdkSidecarTeamRulesEffectReach, SdkSidecarTeamRulesEffectRoute, SdkSidecarTeamRulesEffectOwn,
        SdkSidecarTeamRulesEffectOwnRoute, SdkSidecarTeamRulesEffectResource, SdkSidecarTeamRulesEffectAsk,
        SdkSidecarTeamRulesEffectTag, SdkSidecarTeamRulesEffectApprove, SdkSidecarTeamRulesEffectApproveOwn,
    ]

    /// Once nothing more is asked; nil before.
    static func outcome(_ change: TeamRulesScreen.Change) -> String? {
        switch change.stateId {
        case SdkSidecarTeamRulesStepDone: return sidecarText("team_rules_saved")
        case SdkSidecarTeamRulesStepChanged: return sidecarText("team_rules_changed_draft")
        case SdkSidecarTeamRulesStepSame: return sidecarText("team_rules_same")
        case SdkSidecarTeamRulesStepReading, SdkSidecarTeamRulesStepConfirm, SdkSidecarTeamRulesStepBlocked,
             SdkSidecarTeamRulesStepSaving:
            return nil
        default: return TeamRulesWords.refusal(change)
        }
    }

    static func test(_ test: TeamRulesScreen.FailedTest) -> String {
        let check = sidecarAddress(test.check)
        guard !test.isUnknown, let asker = test.asker, !test.check.isEmpty else {
            return sidecarText("team_rules_test_unknown", check)
        }
        return sidecarText(
            test.wantsAllowed ? "team_rules_test_allow" : "team_rules_test_refuse",
            TeamRuleEditorWords.title(asker), check
        )
    }

    static func warning(_ warning: TeamRulesScreen.Warning) -> String {
        let subjects = names(warning.subjects, of: warning.subjectCount)
        let parts = TeamRuleEditorWords.line(warning.parts) ?? ""
        switch warning.id {
        case SdkSidecarTeamRulesWarnYou: return sidecarText("team_rules_warn_you")
        case SdkSidecarTeamRulesWarnAdmins: return sidecarText("team_rules_warn_admins", subjects)
        case SdkSidecarTeamRulesWarnNobody: return sidecarText("team_rules_warn_nobody")
        case SdkSidecarTeamRulesWarnOwn: return sidecarText("team_rules_warn_own", subjects)
        case SdkSidecarTeamRulesWarnOutside: return sidecarText("team_rules_warn_outside", parts)
        case SdkSidecarTeamRulesWarnEveryone: return sidecarText("team_rules_warn_everyone")
        case SdkSidecarTeamRulesWarnApprover: return sidecarText("team_rules_warn_approver", parts)
        case SdkSidecarTeamRulesWarnFollows: return sidecarText("team_rules_warn_follows_group", subjects, parts)
        // one of a newer sdk: whom and what it names, and Save stays off (isTold)
        default: return KitRules.facts([subjects, parts]) ?? sidecarText("team_change_not_shown")
        }
    }

    /// The first of them, and how many more there are.
    static func names(_ subjects: [TeamRulesScreen.Subject], of count: Int64) -> String {
        let names = subjects.map(TeamRulesWords.subject).joined(separator: ", ")
        let more = count - Int64(subjects.count)
        return 0 < more ? sidecarText("team_rules_and_more", names, more.formatted()) : names
    }

    static func effect(_ effect: TeamRulesScreen.Effect) -> String {
        let to = names(effect.to, of: effect.toCount)
        let what = effect.what.map(TeamRuleEditorWords.title) ?? to
        let ways = effect.ways.map(TeamRuleEditorWords.way).joined(separator: ", ")
        let line: String
        switch effect.kindId {
        case SdkSidecarTeamRulesEffectReach: line = sidecarText("team_rules_effect_reach", to)
        case SdkSidecarTeamRulesEffectRoute: line = sidecarText("team_rules_effect_route", to)
        case SdkSidecarTeamRulesEffectOwn: line = sidecarText("team_rules_effect_own")
        case SdkSidecarTeamRulesEffectOwnRoute: line = sidecarText("team_rules_effect_own_route")
        case SdkSidecarTeamRulesEffectResource: line = sidecarText("team_rules_effect_resource", what, ways)
        case SdkSidecarTeamRulesEffectAsk: line = sidecarText("team_rules_effect_ask", what, ways)
        case SdkSidecarTeamRulesEffectTag: line = sidecarText("team_rules_effect_tag", what)
        case SdkSidecarTeamRulesEffectApprove: line = sidecarText("team_rules_effect_approve", what, ways)
        case SdkSidecarTeamRulesEffectApproveOwn: line = sidecarText("team_rules_effect_approve_own", what, ways)
        default: line = KitRules.facts([what, ways]) ?? ""
        }
        let ports = effect.ports.joined(separator: ", ")
        guard !ports.isEmpty else { return line }
        return KitRules.facts([line, sidecarText("team_rules_ports", sidecarAddress(ports))]) ?? line
    }
}
