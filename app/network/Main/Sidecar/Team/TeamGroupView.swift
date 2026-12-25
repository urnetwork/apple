//
//  TeamGroupView.swift
//  URnetwork
//
//  Who is in a group of the Team's policy (DESIGN-UI TM6), opened from the
//  group's page: its people with Remove or Undo, and Add people. What changed
//  waits in the draft that the access rules have too.
//

import SwiftUI
import URnetworkSdk

struct TeamGroupView: View {
    let roleKey: String

    var body: some View {
        SidecarDetailScreen(
            open: { [roleKey] in TeamGroupController($0, roleKey: roleKey) },
            detailId: { $0.change == nil ? nil : "review" },
            canClose: { $0.change?.stateId != SdkSidecarTeamRulesStepSaving },
            onCloseDetail: { $0.closeOpen() }
        ) { screen, controller in
            TeamGroupList(screen: screen ?? TeamGroupScreen(), controller: controller)
        } detail: { screen, controller in
            if let change = screen.change {
                // the rules it names are on their own page
                TeamRulesReviewPage(change: change, ruleTitle: { _ in nil }, drafting: controller)
            }
        }
    }
}

private struct TeamGroupList: View {
    let screen: TeamGroupScreen
    let controller: TeamGroupController?

    @State private var query = ""
    @State private var isAdding = false

    private var canEdit: Bool { screen.editReasonId.isEmpty && controller != nil }

    var body: some View {
        let words = TeamRolesWords.read(screen.shown)
        KitWindowList(
            rows: screen.people,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: {}
        ) { person in
            KitRow(
                title: sidecarAddress(person.email),
                supporting: TeamGroupWords.facts(person),
                end: end(person),
                isWhole: true
            )
            .privacySensitive()
        } head: {
            if screen.shown.body == .content {
                head
            }
            KitRead(shown: screen.shown, words: words, skeletonCount: 4, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(
            title: screen.name.isEmpty ? sidecarText("approval_field_group") : sidecarName(screen.name),
            action: screen.shown.body == .content && !screen.name.isEmpty && screen.editReasonId.isEmpty
                ? KitAction(
                    label: sidecarText("team_group_add"), systemImage: "plus", isEnabled: controller != nil
                ) { isAdding = true }
                : nil
        )
        .teamRulesDraft(screen.draft, isBusy: screen.change != nil, drafting: controller)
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
        .sidecarSheet(isAdding ? screen : nil, id: { _ in "add" }, onClose: endAdding) { screen in
            TeamGroupAddSheet(screen: screen, controller: controller, onClose: endAdding)
        }
    }

    private func endAdding() {
        isAdding = false
        controller?.offer("")
    }

    /// The same place takes back what isn't saved.
    private func end(_ person: TeamGroupScreen.Person) -> KitEnd {
        guard screen.editReasonId.isEmpty else { return .none }
        if person.markId.isEmpty {
            return .act(KitAction(label: String(localized: "Remove"), isEnabled: canEdit) {
                controller?.remove(person)
            })
        }
        return .act(KitAction(label: sidecarText("burner_undo"), isEnabled: canEdit) { controller?.undo(person) })
    }

    @ViewBuilder
    private var head: some View {
        if screen.name.isEmpty {
            KitSection { KitMessage(text: sidecarText("team_role_gone"), isInCard: true) }
        } else {
            KitPageNote(TeamGroupWords.reason(screen.editReasonId))
            if TeamRolesWords.hasSearch(screen.people, query: query) {
                KitSection { KitSearch(text: $query, label: sidecarText("team_group_search")) }
            }
            if screen.people.rows.isEmpty {
                KitSection {
                    KitMessage(
                        text: sidecarText(screen.query.isEmpty ? "team_group_empty" : "bot_agents_no_match"),
                        isInCard: true
                    )
                }
            }
        }
    }
}

/// People of the Team to add, each with one press; the sheet stays for the next.
private struct TeamGroupAddSheet: View {
    let screen: TeamGroupScreen
    let controller: TeamGroupController?
    let onClose: () -> Void

    @State private var query = ""

    var body: some View {
        KitSheet(heading: sidecarText("team_group_add")) {
            KitSection(note: refusal) {
                KitSearch(text: $query, label: sidecarText("team_group_search"))
            }
            if screen.choices.isEmpty {
                KitSection { KitPlainText(text: sidecarText("team_group_none")) }
            } else {
                KitSection(note: screen.hasMoreChoices ? sidecarText("team_rules_more") : nil) {
                    KitGroup {
                        ForEach(screen.choices) { person in
                            KitRow(
                                title: TeamRuleEditorWords.title(person),
                                end: .act(KitAction(label: sidecarText("add"), isEnabled: controller != nil) {
                                    controller?.add(email: person.name)
                                }),
                                isWhole: true
                            )
                        }
                    }
                }
            }
        } foot: {
            TeamDone(run: onClose)
        }
        .presentationDetents([.medium, .large])
        .privacySensitive()
        .onAppear { controller?.offer("") }
        .onChange(of: query) { controller?.offer($0) }
    }

    private var refusal: String? { screen.problem.map(TeamRuleEditorWords.problem) }
}

enum TeamGroupWords {
    static func facts(_ person: TeamGroupScreen.Person) -> String? {
        KitRules.facts([
            TeamRuleEditorWords.mark(person.markId),
            person.isMe ? sidecarText("team_people_you") : nil,
            person.isGone ? sidecarText("team_rule_person_gone") : nil,
            // one who left has no address at the server either
            person.addressId.isEmpty || person.isGone ? nil : sidecarText("team_address_unconfirmed"),
        ])
    }

    /// Why nobody can be added or removed here.
    static func reason(_ id: String) -> String? {
        switch id {
        case SdkSidecarTeamRuleProblemDirectory: return sidecarText("team_rule_bad_directory")
        case SdkSidecarTeamRulesNoPolicy: return sidecarText("team_rules_no_policy")
        default: return TeamWords.reason(id)
        }
    }
}
