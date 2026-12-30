//
//  TeamRulesView.swift
//  URnetwork
//
//  The Team's access rules (DESIGN-UI TM7): what waits for another admin, the
//  check, the switch for people's own Bot sessions, and the rules in the
//  policy's order. A rule, a waiting change and the check open beside the list.
//

import SwiftUI
import URnetworkSdk

/// What is open beside the list, as the page's own key.
enum TeamRulesDetail: Equatable {
    case check
    case rule(String)
    case change(String)

    /// The controller opens these two itself.
    static let review = "review"
    static func newRule(_ id: Int64) -> String { "new \(id)" }

    private static let ruleStart = "rule "
    private static let changeStart = "change "

    init?(_ key: String) {
        if key == Self.check.key {
            self = .check
        } else if key.hasPrefix(Self.ruleStart) {
            self = .rule(String(key.dropFirst(Self.ruleStart.count)))
        } else if key.hasPrefix(Self.changeStart) {
            self = .change(String(key.dropFirst(Self.changeStart.count)))
        } else {
            return nil
        }
    }

    var key: String {
        switch self {
        case .check: return "check"
        case .rule(let id): return Self.ruleStart + id
        case .change(let id): return Self.changeStart + id
        }
    }
}

struct TeamRulesView: View {
    /// the role whose rules are listed at first, "" for all
    let roleKey: String
    let open: SidecarAccountOpen

    var body: some View {
        SidecarDetailScreen(
            open: { [roleKey] in TeamRulesController($0, roleKey: roleKey) },
            detailId: { screen, key in
                if screen.change?.isOfDraft == true { return TeamRulesDetail.review }
                if let rule = screen.editor {
                    // a rule of the policy is changed over its own page
                    return rule.isNew ? TeamRulesDetail.newRule(rule.id) : key ?? TeamRulesDetail.rule(rule.ruleId).key
                }
                guard screen.shown.body == .content, let key, let detail = TeamRulesDetail(key) else { return nil }
                // a rule that the list no longer finds goes with it
                if case .rule(let id) = detail, !screen.query.isEmpty || screen.role != nil,
                   !screen.rules.rows.contains(where: { $0.id == id }) {
                    return nil
                }
                if let droppedId = screen.droppedRuleId, detail == .rule(droppedId),
                   !screen.rules.rows.contains(where: { $0.id == droppedId }) {
                    return nil
                }
                return key
            },
            canClose: { $0.change?.stateId != SdkSidecarTeamRulesStepSaving },
            asksToLeave: { $0.editor?.isWorthAsking == true },
            onCloseDetail: { $0.closeOpen() },
            innerId: { screen in screen.editor.flatMap { $0.isNew ? nil : "\($0.id)" } },
            onCloseInner: { $0.closeRule() }
        ) { screen, controller, open in
            TeamRulesList(
                screen: screen ?? TeamRulesScreen(), controller: controller,
                open: { detail in
                    // beside the list, a review or a rule that nobody changed
                    // makes room
                    if screen?.editor?.isWorthAsking != true {
                        controller?.closeOpen()
                    }
                    open(detail.key)
                }
            )
        } detail: { screen, key, controller in
            if let change = screen.change, change.isOfDraft {
                TeamRulesReviewPage(change: change, ruleTitle: screen.title(ofRule:), drafting: controller)
            } else if let rule = screen.editor, rule.isNew {
                TeamRuleEditorPage(rule: rule, title: "", controller: controller)
            } else {
                switch key.flatMap(TeamRulesDetail.init) {
                case .check:
                    TeamCheckPage(screen: screen, controller: controller)
                case .rule(let id):
                    TeamRulePage(
                        rule: screen.rules.rows.first { $0.id == id }, canEdit: screen.editReasonId.isEmpty,
                        controller: controller
                    )
                case .change(let id):
                    TeamWaitingChangePage(
                        change: screen.waiting.first { $0.id == id },
                        sign: screen.sign.flatMap { $0.key == id ? $0 : nil },
                        controller: controller,
                        openApprovals: { open(.approvals(.pending)) }
                    )
                    // a signature is for one of them
                    .id(id)
                case nil:
                    EmptyView()
                }
            }
        } inner: { screen, controller in
            if let rule = screen.editor {
                TeamRuleEditorPage(
                    rule: rule, title: screen.title(ofRule: rule.ruleId) ?? sidecarText("team_rules_rules"),
                    controller: controller
                )
            }
        }
    }
}

private struct TeamRulesList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: TeamRulesScreen
    let controller: TeamRulesController?
    let open: (TeamRulesDetail) -> Void

    @State private var query = ""
    @State private var isChoosingRole = false
    @State private var isChoosingKind = false

    var body: some View {
        let words = TeamRulesWords.read(screen)
        KitWindowList(
            rows: screen.rules,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: {},
            notes: screen.shown.body == .content ? TeamRulesWords.notes(ofPolicy: screen) : []
        ) { rule in
            KitRow(
                title: rule.title,
                supporting: rule.lines(withFrom: true),
                end: .go(),
                isSelected: besideId == TeamRulesDetail.rule(rule.id).key,
                // the rule's page has all of it
                supportingLines: 6,
                action: { open(.rule(rule.id)) }
            )
            .privacySensitive()
        } head: {
            if screen.shown.body == .content {
                head
            }
            KitRead(shown: screen.shown, words: words, skeletonCount: 6, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(
            title: sidecarText("team_scope_policy"),
            action: screen.shown.body == .content && screen.editReasonId.isEmpty
                ? KitAction(
                    label: sidecarText("team_rules_new"), systemImage: "plus",
                    isEnabled: screen.editor == nil && screen.change == nil && controller != nil
                ) { isChoosingKind = true }
                : nil
        )
        .teamRulesDraft(
            screen.draft, isBusy: screen.change != nil || screen.editor != nil, drafting: controller
        )
        .onAppear {
            // the page is built anew in another column, and its search stands
            if query.isEmpty {
                query = screen.query
            }
        }
        .sidecarSearch(query, in: controller) { query in
            if query != screen.query {
                controller?.search(query)
            }
        }
        .sidecarSheet(isChoosingRole ? screen.check.askers : nil, id: { _ in "role" }, onClose: endChoice) { choices in
            TeamChoiceSheet(
                heading: sidecarText("team_rules_of"),
                search: sidecarText("team_roles_search"),
                choices: choices,
                // the rules are listed by role
                isShown: { $0.kindId != SdkSidecarTeamAccessDevice },
                chosenId: screen.role?.id,
                every: sidecarText("team_rules_of_all"),
                onSearch: { controller?.search(askers: $0) },
                onChoose: { role in
                    controller?.list(rulesOf: role)
                    endChoice()
                },
                onCancel: endChoice
            )
        }
        .teamRulesChange(screen.change, controller: controller)
        .sidecarSheet(isChoosingKind ? true : nil, id: { _ in "kind" }, onClose: { isChoosingKind = false }) { _ in
            kinds
        }
    }

    /// What a new rule does: the two kinds that a policy has.
    private var kinds: some View {
        KitSheet(heading: sidecarText("team_rules_new")) {
            KitSection {
                KitGroup {
                    KitRow(title: sidecarText("team_rules_new_access"), end: .go(), isWhole: true) {
                        begin(SdkSidecarTeamAccessRuleGrant)
                    }
                    KitRow(
                        title: sidecarText("team_rules_new_request"),
                        supporting: sidecarText("team_role_rule_request"),
                        end: .go(),
                        isWhole: true
                    ) {
                        begin(SdkSidecarTeamAccessRuleRequest)
                    }
                }
            }
        } foot: {
            KitButton(
                action: KitAction(label: String(localized: "Cancel")) { isChoosingKind = false }, weight: .text
            )
        }
        .presentationDetents([.medium])
    }

    private func begin(_ kindId: String) {
        isChoosingKind = false
        controller?.newRule(kindId: kindId)
    }

    /// The check has the same list of roles, so its search ends with the sheet.
    private func endChoice() {
        isChoosingRole = false
        controller?.search(askers: "")
    }

    @ViewBuilder
    private var head: some View {
        if screen.shown.stale != .none, let signedAt = screen.signedAt {
            KitPageNote(sidecarText("go_app_last_seen", sidecarWhen(signedAt)))
        }
        if !screen.hasPolicy {
            KitPageNote(sidecarText("team_roles_default_policy"))
        }
        if let taken = screen.taken {
            TeamRulesTakenCard(taken: taken, controller: controller)
                .padding(.top, KitSpace.gap(.block))
        }
        // nothing can be changed before the Team has a policy of its own
        if screen.editReasonId == SdkSidecarTeamRulesNoPolicy {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("team_rules_start"),
                        supporting: sidecarText("team_rules_start_about"),
                        end: .go(),
                        isEnabled: screen.change == nil && controller != nil,
                        action: { controller?.startPolicy() }
                    )
                }
            }
        }
        if !screen.waiting.isEmpty {
            waiting
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("team_rules_check"),
                    end: .go(),
                    isSelected: besideId == TeamRulesDetail.check.key,
                    action: { open(.check) }
                )
            }
        }
        if let own = screen.ownSessions, !own.stateId.isEmpty {
            TeamOwnSessionsSection(own: own, isBusy: screen.change != nil, controller: controller)
        }
        if let unlock = screen.computerUnlock, !unlock.stateId.isEmpty {
            TeamComputerUnlockSection(unlock: unlock, isBusy: screen.change != nil, controller: controller)
        }
        // the rules' own title, over what narrows them
        KitSection(title: sidecarText("team_rules_rules")) {
            KitGroup {
                KitRow(
                    title: sidecarText("team_rules_of"),
                    end: .go(screen.role.map(TeamRulesWords.title) ?? sidecarText("team_rules_of_all")),
                    isEnabled: controller != nil,
                    action: { isChoosingRole = true }
                )
            }
        }
        if TeamRolesWords.hasSearch(screen.rules, query: query) {
            KitSection {
                KitSearch(text: $query, label: sidecarText("team_rules_search"))
            }
        }
        if screen.rules.rows.isEmpty {
            KitSection { KitMessage(text: TeamRulesWords.none(screen), isInCard: true) }
        }
    }

    private var waiting: some View {
        KitSection(
            title: sidecarText("other_device_pending"),
            note: screen.neededCount < 2 ? nil : sidecarText(
                "team_change_takes", screen.neededCount.formatted(), screen.adminCount.formatted()
            )
        ) {
            KitGroup {
                ForEach(screen.waiting) { change in
                    KitRow(
                        title: TeamRulesWords.title(change),
                        supporting: TeamRulesWords.line(change),
                        end: .go(),
                        isSelected: besideId == TeamRulesDetail.change(change.id).key,
                        action: { open(.change(change.id)) }
                    )
                }
            }
        }
        .privacySensitive()
    }
}

/// One rule, all of it, and what isn't saved of it.
private struct TeamRulePage: View {
    /// nil once the policy has it no more
    let rule: TeamRule?
    let canEdit: Bool
    let controller: TeamRulesController?

    var body: some View {
        if let rule {
            // what is taken out, or stands against somebody else's, isn't
            // changed on
            let isFree = canEdit
                && ![SdkSidecarTeamRulesMarkRemoved, SdkSidecarTeamRulesMarkConflict].contains(rule.markId)
            KitScreen(
                title: rule.title,
                menu: isFree ? menu(rule) : [],
                primary: isFree
                    ? KitAction(label: sidecarText("programs_edit"), isEnabled: controller != nil) {
                        controller?.edit(rule)
                    }
                    : nil
            ) {
                if let mark = TeamRuleEditorWords.mark(rule.markId) {
                    unsaved(rule, mark: mark)
                }
                ForEach(rule.notes, id: \.self) { KitPageNote($0) }
                KitSection {
                    KitGroup { KitFacts(facts: rule.facts) }
                }
                if !rule.comment.isEmpty {
                    KitSection(title: sidecarText("team_rule_comment")) {
                        KitGroup { KitCardText(text: rule.comment, isCode: true) }
                    }
                }
                KitPageNote(TeamRuleEditorWords.kept(rule.keptKeys, in: "team_rule_kept"))
            }
            .privacySensitive()
        } else {
            KitScreen(title: sidecarText("team_scope_policy")) {
                KitSection { KitPlainText(text: sidecarText("team_role_gone")) }
            }
        }
    }

    @ViewBuilder
    private func unsaved(_ rule: TeamRule, mark: String) -> some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: mark,
                    supporting: TeamRulesWords.unsaved(rule),
                    end: .act(KitAction(label: sidecarText("burner_undo"), isEnabled: canEdit && controller != nil) {
                        controller?.undo(rule)
                    }),
                    isWhole: true
                )
            }
        }
        if rule.markId == SdkSidecarTeamRulesMarkConflict, rule.wantedId == SdkSidecarTeamRulesMarkChanged {
            KitSection {
                KitButton(
                    action: KitAction(
                        label: sidecarText("team_rule_keep"), isEnabled: canEdit && controller != nil
                    ) { controller?.keepAsNew(rule) },
                    weight: .secondary
                )
            }
        }
    }

    private func menu(_ rule: TeamRule) -> [KitAction] {
        [
            KitAction(label: sidecarText("bot_deadline_move_up"), isEnabled: rule.canMoveUp && controller != nil) {
                controller?.moveUp(rule)
            },
            KitAction(label: sidecarText("team_rule_move_down"), isEnabled: rule.canMoveDown && controller != nil) {
                controller?.moveDown(rule)
            },
            KitAction(label: String(localized: "Remove"), isDanger: true, isEnabled: controller != nil) {
                controller?.remove(rule)
            },
        ]
    }
}

/// A change that waits for another admin: what it does, who signed it, when it
/// ends, and this person's signature at its foot, or why they can't give one.
/// The page is the question, so nothing asks again.
private struct TeamWaitingChangePage: View {
    /// nil once it was carried out, or ended
    let change: TeamRulesScreen.Waiting?
    /// this person's signature on it
    let sign: TeamRulesScreen.Sign?
    let controller: TeamRulesController?
    let openApprovals: () -> Void

    private var done: String { sidecarText("team_sign_done") }

    var body: some View {
        content
            .privacySensitive()
            .onDisappear { sign.map { controller?.close($0) } }
            .kitOnChange(of: sign?.isDone) { isDone in
                if isDone == true, let sign {
                    KitAnnouncement.say(TeamSignatureWords.outcome(sign.signatureId, done: done))
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if let change {
            page(change)
                .kitFoot(
                    isShown: hasFoot(change),
                    request: AnyHashable(
                        TeamRulesWords.asked(change) + (sign.map { TeamGroupRolesWords.lines($0.losing) } ?? [])
                    )
                ) {
                    foot(change)
                }
                .onAppear { ask(change) }
                // what was read is what is signed
                .kitOnChange(of: TeamRulesWords.asked(change)) { _ in ask(change) }
        } else {
            KitScreen(title: sidecarText("other_device_pending")) {
                // one that is in force now waits no more
                if let sign, sign.isDone {
                    TeamSigned(signatureId: sign.signatureId, done: done)
                } else {
                    KitSection { KitPlainText(text: sidecarText("team_change_gone")) }
                }
            }
        }
    }

    private func page(_ change: TeamRulesScreen.Waiting) -> some View {
        KitScreen(title: TeamRulesWords.title(change)) {
            if let sign, sign.isDone {
                TeamSigned(signatureId: sign.signatureId, done: done)
            }
            let facts = TeamRulesWords.facts(change)
            if !facts.isEmpty {
                KitSection {
                    KitGroup { KitFacts(facts: facts) }
                }
            }
            TeamRightsMoves(before: change.rightsBefore, after: change.rightsAfter, people: change.rights)
            ForEach(TeamRulesWords.notes(change), id: \.self) { KitPageNote($0) }
            if let sign, sign.isChecking {
                KitSection { KitSkeleton(count: 1) }
            } else if let sign, !sign.isDone {
                TeamGroupLosing(losing: sign.losing)
            }
            if !change.losses.isEmpty {
                KitSection(title: sidecarText("team_loses_title")) { InboxKeysRows(losses: change.losses) }
            }
            if !change.enclaveKey.isEmpty {
                KitSection(title: sidecarText("team_change_enclave_key")) {
                    KitGroup { KitCardText(text: change.enclaveKey, isCode: true) }
                }
            }
            KitSection(title: TeamRulesWords.signatures(change)) {
                KitGroup {
                    ForEach(Array(change.signers.enumerated()), id: \.offset) { _, signer in
                        let words = TeamRulesWords.signer(signer)
                        KitRow(title: words.title, supporting: words.facts, isWhole: true)
                    }
                }
            }
            KitRequestEnd()
        }
    }

    private func canSign(_ change: TeamRulesScreen.Waiting) -> Bool {
        TeamRulesWords.canSign(change) && sign?.isDone != true
    }

    private func hasFoot(_ change: TeamRulesScreen.Waiting) -> Bool {
        canSign(change) && sign?.isChecking != true
            || (sign?.isDone != true && TeamRulesWords.reason(change) != nil)
    }

    @ViewBuilder
    private func foot(_ change: TeamRulesScreen.Waiting) -> some View {
        if let reason = TeamRulesWords.reason(change) {
            if change.reasonId == SdkSidecarTeamChangeOnApprovals {
                TeamFoot(note: reason, action: KitAction(label: sidecarText("other_device_review"), run: openApprovals))
            } else {
                KitNote(text: reason)
            }
        } else if let sign, sign.isFailed {
            TeamFoot(
                note: TeamSignatureWords.refusal(sign.errorId, presenceId: sign.presenceId),
                action: KitAction(label: String(localized: "Try again"), isEnabled: controller != nil) {
                    controller?.askSign(change)
                }
            )
        } else {
            TeamFoot(
                note: TeamRulesWords.signs(sign),
                action: KitAction(
                    label: sidecarText("team_sign"),
                    isEnabled: sign?.stateId == SdkSidecarTeamStepConfirm,
                    needsAll: true
                ) {
                    // the one that stands on the screen: a change that moved
                    // meanwhile signs nothing
                    if let sign {
                        controller?.confirm(sign)
                    }
                },
                isBusy: sign?.isSending == true
            )
        }
    }

    /// Not over a signature that is on its way.
    private func ask(_ change: TeamRulesScreen.Waiting) {
        if canSign(change), sign?.isSending != true {
            controller?.askSign(change)
        }
    }
}

/// Rules taken over after a long time offline, over the rules until the person
/// says that they looked. It changes no rule.
private struct TeamRulesTakenCard: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let taken: TeamRulesScreen.Taken
    let controller: TeamRulesController?

    var body: some View {
        let lines = TeamRulesTakenWords.lines(taken)
        KitAttentionCard(title: sidecarText("team_rules_taken_title"), request: AnyHashable(taken.key)) {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                ForEach(lines, id: \.self) { line($0) }
                ForEach(Array(TeamRulesTakenWords.gains(taken).enumerated()), id: \.offset) { _, effect in
                    VStack(alignment: .leading, spacing: 0) {
                        line(TeamRulesReviewWords.names(effect.who, of: effect.whoCount))
                        line(TeamRulesReviewWords.effect(effect), isMuted: true)
                    }
                }
                if let more = TeamRulesTakenWords.more(taken) {
                    line(more, isMuted: true)
                }
                KitOutcome(TeamRulesTakenWords.failed(taken))
            }
            .privacySensitive()
        } acts: {
            KitButton(
                action: KitAction(label: sidecarText("team_rules_taken_seen"), isEnabled: controller != nil) {
                    controller?.seeRulesTaken(taken)
                },
                isBusy: taken.stepId == SdkSidecarTeamRulesTakenWorking
            )
        }
    }

    private func line(_ text: String, isMuted: Bool = false) -> some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(
                isMuted ? themeManager.currentTheme.textMutedColor : themeManager.currentTheme.textColor
            )
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// What the card says.
enum TeamRulesTakenWords {
    /// Why it couldn't check, who signed, and whether they allow more.
    static func lines(_ taken: TeamRulesScreen.Taken) -> [String] {
        [
            taken.beforeAt.map { sidecarText("team_rules_taken_body", day($0)) }
                ?? sidecarText("team_rules_taken_body_unknown"),
            signed(taken),
            allows(taken),
        ].compactMap { $0 }
    }

    private static func day(_ at: Date) -> String {
        at.formatted(date: .abbreviated, time: .omitted)
    }

    private static func signed(_ taken: TeamRulesScreen.Taken) -> String? {
        guard let signer = taken.signer, let at = taken.takenAt else { return nil }
        let name = signer.isRecovery ? sidecarText("team_change_recovery") : TeamRulesWords.signer(signer).title
        return sidecarText("team_rules_taken_signed", name, day(at))
    }

    private static func allows(_ taken: TeamRulesScreen.Taken) -> String {
        guard taken.isCompared else { return sidecarText("team_rules_taken_unknown") }
        return sidecarText(taken.gains.isEmpty ? "team_rules_taken_same" : "team_rules_taken_more")
    }

    /// Only a comparison has rows.
    static func gains(_ taken: TeamRulesScreen.Taken) -> [TeamRulesScreen.Effect] {
        taken.isCompared ? taken.gains : []
    }

    static func more(_ taken: TeamRulesScreen.Taken) -> String? {
        guard taken.isCompared, 0 < taken.moreGainCount else { return nil }
        return sidecarText("team_rules_effects_more", taken.moreGainCount.formatted())
    }

    static func failed(_ taken: TeamRulesScreen.Taken) -> String? {
        taken.stepId == SdkSidecarTeamRulesTakenFailed ? sidecarText("team_rules_taken_failed") : nil
    }
}
