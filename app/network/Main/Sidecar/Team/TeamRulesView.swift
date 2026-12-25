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
                guard screen.shown.body == .content, let key, let detail = TeamRulesDetail(key) else { return nil }
                // a rule that the list no longer finds goes with it
                if case .rule(let id) = detail, !screen.query.isEmpty || screen.role != nil,
                   !screen.rules.rows.contains(where: { $0.id == id }) {
                    return nil
                }
                return key
            }
        ) { screen, controller, open in
            TeamRulesList(
                screen: screen ?? TeamRulesScreen(), controller: controller, open: { open($0.key) }
            )
        } detail: { screen, key, controller in
            switch key.flatMap(TeamRulesDetail.init) {
            case .check:
                TeamCheckPage(screen: screen, controller: controller)
            case .rule(let id):
                TeamRulePage(rule: screen.rules.rows.first { $0.id == id })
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
    }
}

private struct TeamRulesList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: TeamRulesScreen
    let controller: TeamRulesController?
    let open: (TeamRulesDetail) -> Void

    @State private var query = ""
    @State private var isChoosingRole = false

    var body: some View {
        let words = TeamRulesWords.read(screen)
        KitWindowList(
            rows: screen.rules,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: {}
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
        .kitPage(title: sidecarText("team_scope_policy"))
        .onAppear {
            // the page is built anew in another column, and its search stands
            if query.isEmpty {
                query = screen.query
            }
        }
        .onChange(of: query) { query in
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

/// One rule, all of it.
private struct TeamRulePage: View {
    /// nil once the policy has it no more
    let rule: TeamRule?

    var body: some View {
        if let rule {
            KitScreen(title: rule.title) {
                ForEach(rule.notes, id: \.self) { KitPageNote($0) }
                KitSection {
                    KitGroup { KitFacts(facts: rule.facts) }
                }
            }
            .privacySensitive()
        } else {
            KitScreen(title: sidecarText("team_scope_policy")) {
                KitSection { KitPlainText(text: sidecarText("team_role_gone")) }
            }
        }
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
            .onChange(of: sign?.isDone) { isDone in
                if isDone == true, let sign {
                    KitAnnouncement.say(TeamSignatureWords.outcome(sign.signatureId, done: done))
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if let change {
            page(change)
                .kitFoot(isShown: hasFoot(change), request: AnyHashable(TeamRulesWords.asked(change))) {
                    foot(change)
                }
                .onAppear { ask(change) }
                // what was read is what is signed
                .onChange(of: TeamRulesWords.asked(change)) { _ in ask(change) }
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
            ForEach(TeamRulesWords.notes(change), id: \.self) { KitPageNote($0) }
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
        change.reasonId.isEmpty && sign?.isDone != true
    }

    private func hasFoot(_ change: TeamRulesScreen.Waiting) -> Bool {
        canSign(change) || (sign?.isDone != true && TeamRulesWords.reason(change) != nil)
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
                note: TeamRulesWords.signs(change, sign),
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
