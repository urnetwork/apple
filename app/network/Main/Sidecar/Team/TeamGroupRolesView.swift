//
//  TeamGroupRolesView.swift
//  URnetwork
//
//  Team > Identity provider > Groups and roles (DESIGN-UI TM8): which group at
//  the provider stands for which role, who waits to get a role by their group,
//  and who left one. Nobody gets a role by a group alone: a person who may give
//  it confirms everybody by name.
//

import SwiftUI
import URnetworkSdk

struct TeamGroupRolesView: View {
    let open: SidecarAccountOpen

    var body: some View {
        SidecarDetailScreen(
            open: TeamGroupRolesController.init,
            detailId: { $0.group?.id },
            onCloseDetail: { $0.closeGroup() }
        ) { held, controller in
            let screen = held ?? TeamGroupRolesScreen()
            TeamGroupRolesList(screen: screen, controller: controller, open: open)
                // over the group's page where one is open, which covers this
                .teamGroupChange(screen.group == nil ? screen.change : nil, controller: controller)
        } detail: { screen, controller in
            if let group = screen.group {
                TeamProviderGroupPage(screen: screen, group: group, controller: controller)
                    .teamGroupChange(screen.change, controller: controller)
            }
        }
    }
}

private struct TeamGroupRolesList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: TeamGroupRolesScreen
    let controller: TeamGroupRolesController?
    let open: SidecarAccountOpen

    @State private var query = ""

    var body: some View {
        let words = TeamWords.read(screen.shown)
        KitWindowList(
            rows: screen.groups,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: {}
        ) { group in
            VStack(alignment: .leading, spacing: 0) {
                KitRow(
                    title: sidecarName(group.name),
                    supporting: TeamGroupRolesWords.facts(group),
                    end: .go(),
                    isSelected: group.id == besideId,
                    isWhole: true,
                    action: { controller?.open(group) }
                )
                ForEach(TeamGroupRolesWords.cautions(group), id: \.self) {
                    KitNote(text: $0, tone: .caution)
                        .padding(.bottom, KitSpace.s)
                }
            }
        } head: {
            KitRead(shown: screen.shown, words: words, skeletonCount: 4, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                if screen.isConnected {
                    connected
                } else {
                    KitSection {
                        KitMessage(
                            text: sidecarText("team_groups_none"),
                            action: KitAction(label: sidecarText("team_provider_connect")) { open(.team(.signIn)) },
                            isInCard: true
                        )
                    }
                }
            }
        }
        .kitPage(title: sidecarText("team_groups_title"))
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
    }

    @ViewBuilder
    private var connected: some View {
        KitPageNote(screen.isSignInsOnly ? sidecarText("team_groups_sign_ins_only") : nil)
        if !screen.waiting.isEmpty {
            waiting
        }
        if !screen.leaving.isEmpty {
            leaving
        }
        if screen.groups.rows.isEmpty, query.isEmpty, screen.query.isEmpty {
            KitSection {
                KitPlainNote(text: sidecarText("team_groups_empty"))
            }
        } else {
            KitSection {
                KitSearch(text: $query, label: sidecarText("team_groups_search"))
            }
        }
    }

    private var waiting: some View {
        KitSection(
            title: sidecarText("team_groups_waiting"),
            action: KitAction(label: sidecarText("burner_all"), isEnabled: controller != nil) {
                controller?.chooseAll()
            },
            note: screen.hasMoreWaiting ? sidecarText("team_late_more") : nil
        ) {
            KitPlainText(text: sidecarText("team_groups_waiting_text"))
                .padding(.bottom, KitSpace.s)
            KitGroup {
                ForEach(screen.waiting) { person in
                    KitRow(
                        title: TeamWords.person(person.email),
                        supporting: TeamGroupRolesWords.facts(person),
                        end: person.reasonId.isEmpty
                            ? .toggle(isOn: person.isChosen) { controller?.choose(person, isChosen: $0) } : .none,
                        isWhole: true
                    )
                    .privacySensitive()
                }
                if 0 < screen.chosenCount {
                    KitRow(
                        title: sidecarText("team_groups_give", Int(screen.chosenCount)), end: .go(),
                        action: { controller?.askGive() }
                    )
                }
            }
        }
    }

    private var leaving: some View {
        KitSection(title: sidecarText("team_groups_leaving")) {
            KitPlainText(text: sidecarText("team_groups_leaving_text"))
                .padding(.bottom, KitSpace.s)
            KitGroup {
                ForEach(screen.leaving) { person in
                    KitRow(
                        title: TeamWords.person(person.email),
                        supporting: TeamGroupRolesWords.facts(person),
                        end: person.canTake
                            ? .act(KitAction(
                                label: sidecarText("team_groups_take"), isDanger: true, isEnabled: controller != nil
                            ) { controller?.askTake(person) })
                            : .none,
                        isWhole: true
                    )
                    .privacySensitive()
                }
            }
        }
    }
}

/// One group: who it has, and the role that follows it.
private struct TeamProviderGroupPage: View {
    let screen: TeamGroupRolesScreen
    let group: TeamGroupRolesScreen.Group
    let controller: TeamGroupRolesController?

    private var canChange: Bool { screen.changeReasonId.isEmpty && controller != nil }

    var body: some View {
        KitScreen(title: sidecarName(group.name)) {
            ForEach(TeamGroupRolesWords.cautions(group), id: \.self) { caution in
                KitSection { KitMessage(text: caution, isInCard: true) }
            }
            KitPageNote(TeamGroupRolesWords.people(group))
            KitPageNote(0 < group.outsideCount ? sidecarText("team_groups_outside", Int(group.outsideCount)) : nil)
            KitSection(title: sidecarText("team_change_role"), note: note) {
                KitGroup {
                    row(String(localized: "None"), role: nil)
                    ForEach(screen.roles) { role in
                        row(TeamRulesWords.title(role), role: role)
                    }
                }
            }
        }
    }

    private func row(_ title: String, role: TeamRulesScreen.Choice?) -> some View {
        KitRow(
            title: title,
            end: .choice(isChosen: group.role?.id == role?.id),
            isEnabled: canChange,
            action: { controller?.choose(role: role) }
        )
    }

    private var note: String {
        [TeamGroupRolesWords.reason(screen.changeReasonId), sidecarText("team_groups_never_owner")]
            .compactMap { $0 }.joined(separator: "\n")
    }
}

private extension View {
    func teamGroupChange(
        _ change: TeamGroupRolesScreen.Change?, controller: TeamGroupRolesController?
    ) -> some View {
        sidecarSheet(change, id: { "\($0.id)" }, onClose: { change.map { controller?.close($0) } }) { change in
            TeamGroupChangeSheet(change: change, controller: controller)
        }
    }
}

/// Who loses the role as soon as it follows the group, each whole and never cut
/// short, and what a sign-in without groups does. Said before any yes to it.
struct TeamGroupLosing: View {
    let losing: TeamGroupRolesScreen.Losing

    var body: some View {
        if let count = TeamGroupRolesWords.losingCount(losing) {
            KitSection {
                KitNote(text: count, tone: .caution)
                    .padding(.bottom, KitSpace.s)
                KitGroup {
                    ForEach(losing.people) { person in
                        KitRow(
                            title: TeamWords.person(person.email),
                            supporting: TeamGroupRolesWords.reason(person.reasonId),
                            isWhole: true
                        )
                    }
                }
            }
            .privacySensitive()
        }
        if losing.isBySignIn {
            KitSection { KitNote(text: sidecarText("team_groups_follow_by_sign_in"), tone: .caution) }
        }
    }
}

/// What a press would do, and then what became of it.
private struct TeamGroupChangeSheet: View {
    let change: TeamGroupRolesScreen.Change
    let controller: TeamGroupRolesController?

    var body: some View {
        KitSheet(heading: TeamGroupRolesWords.title(change), request: AnyHashable(change.asked)) {
            if change.isDone {
                KitSection { KitPlainText(text: sidecarText(change.isPending ? "team_sign_pending" : "team_groups_waits")) }
            } else {
                KitSection {
                    ForEach(TeamGroupRolesWords.effects(change), id: \.self) { KitPlainText(text: $0) }
                }
                TeamGroupLosing(losing: change.losing)
                ForEach(TeamGroupRolesWords.counts(change), id: \.self) { KitPageNote($0) }
                if !change.people.isEmpty {
                    KitSection {
                        KitGroup {
                            // whole, never cut short: a yes is about each of them
                            ForEach(change.people) { person in
                                KitRow(
                                    title: TeamWords.person(person.email),
                                    supporting: person.role.map(TeamRulesWords.title),
                                    isWhole: true
                                )
                            }
                        }
                    }
                    .privacySensitive()
                }
                TeamRulesWarnings(
                    warnings: change.warnings, needsUnderstood: change.needsUnderstood,
                    isUnderstood: change.isUnderstood,
                    onUnderstand: change.isSending
                        ? nil : controller.map { controller in { controller.understand(change, isUnderstood: $0) } }
                )
                if let addresses = change.addresses {
                    TeamAddressMovesSection(addresses: addresses)
                }
                TeamKeysLoss(
                    keys: change.keys, yes: sidecarText("team_role_change_anyway"),
                    isEnabled: !change.isSending && controller != nil
                ) { controller?.setLosesKeys($0, by: change) }
                KitOutcome(TeamGroupRolesWords.refusal(change))
            }
        } foot: {
            if change.isDone || change.stateId == SdkSidecarTeamStepFailed {
                TeamDone { controller?.close(change) }
            } else {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !change.isSending) {
                        controller?.close(change)
                    },
                    primary: KitAction(
                        label: TeamGroupRolesWords.act(change),
                        isDanger: change.actId == SdkSidecarTeamGroupTake,
                        isEnabled: change.canSend && controller != nil
                            && change.addresses.map(TeamAddressMovesWords.isTold) != false,
                        needsAll: true
                    ) { controller?.confirm(change) },
                    isBusy: change.isSending
                )
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(change.isSending)
        .onAppear(perform: closeWhereNothingIsToSay)
        .kitOnChange(of: change.stateId) { _ in closeWhereNothingIsToSay() }
    }

    /// The page behind shows what was done. Only one that waits for others, or
    /// that may not have arrived, says so first.
    private func closeWhereNothingIsToSay() {
        if change.isDone, !change.isWaiting, !change.isPending {
            controller?.close(change)
        }
    }
}
