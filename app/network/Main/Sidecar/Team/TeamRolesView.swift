//
//  TeamRolesView.swift
//  URnetwork
//
//  The Team's roles with the groups and tags of its policy (DESIGN-UI TM5),
//  and one of them beside the list (TM6): who holds it, what it can manage and
//  what it reaches, as the policy that this device last verified has it. What
//  the Team made itself is changed from here, on pages of its own.
//

import SwiftUI
import URnetworkSdk

struct TeamRolesView: View {
    let open: SidecarAccountOpen

    var body: some View {
        SidecarDetailScreen(
            open: TeamRolesController.init,
            detailId: { $0.change == nil ? $0.open?.id : TeamRulesDetail.review },
            canClose: { $0.change?.stateId != SdkSidecarTeamRulesStepSaving },
            onCloseDetail: { $0.closeOpen() }
        ) { screen, controller in
            TeamRolesList(screen: screen ?? TeamRolesScreen(), controller: controller) {
                open(.team(.ownRole(roleKey: "")))
            }
        } detail: { screen, controller in
            if let change = screen.change {
                // the rules it names are on their own page
                TeamRulesReviewPage(change: change, ruleTitle: { _ in nil }, drafting: controller)
            } else if let role = screen.open {
                Group {
                    if role.role.map(TeamRolesWords.isOwn) == true {
                        TeamOwnRolePart(roleKey: role.id) { own, ownController in
                            page(role, screen, controller, own: own, ownController: ownController)
                        }
                    } else {
                        page(role, screen, controller)
                    }
                }
                // what was typed in its search is this one's
                .id(role.id)
            }
        }
    }

    private func page(
        _ role: TeamRolesScreen.Open, _ screen: TeamRolesScreen, _ controller: TeamRolesController?,
        own: TeamOwnRoleScreen? = nil, ownController: TeamOwnRoleController? = nil
    ) -> some View {
        TeamRolePage(
            open: role, screen: screen, controller: controller, own: own, ownController: ownController,
            links: TeamRoleLinks(
                rules: { open(.team(.rules(roleKey: role.id))) },
                people: { open(.team(.group(roleKey: role.id))) },
                edit: { open(.team(.ownRole(roleKey: role.id))) },
                rights: { open(.team(.rights(roleKey: role.id))) },
                groups: { open(.team(.groupRoles)) }
            )
        )
    }
}

/// What the Team's own role can have done to it, while its page is open.
private struct TeamOwnRolePart<Content: View>: View {
    let roleKey: String
    @ViewBuilder let content: (TeamOwnRoleScreen?, TeamOwnRoleController?) -> Content

    var body: some View {
        SidecarScreen(isPart: true, open: { [roleKey] in TeamOwnRoleController($0, roleKey: roleKey) }) {
            content($0, $1)
        }
    }
}

/// The pages that a role's page leads to.
private struct TeamRoleLinks {
    /// the access rules, with this one's alone
    let rules: () -> Void
    /// who is in it
    let people: () -> Void
    /// what the Team's own role is
    let edit: () -> Void
    /// what its people may manage
    let rights: () -> Void
    /// the provider's groups and the roles that follow them
    let groups: () -> Void
}

private struct TeamRolesList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: TeamRolesScreen
    let controller: TeamRolesController?
    let openNew: () -> Void

    @State private var query = ""

    /// The roles stand in for what is about all of them while a search narrows
    /// them.
    private var isSearching: Bool { !screen.query.isEmpty }

    var body: some View {
        let words = TeamRolesWords.read(screen.shown)
        // a kind that this app has no word for stays out
        let roles = screen.roles.showing(TeamRolesWords.isKnown)
        let hasOwn = roles.rows.first.map(TeamRolesWords.isOwn) == true
        KitWindowList(
            rows: roles,
            newest: .first,
            failed: words.failed,
            group: { TeamRolesWords.group($0, hasOwn: hasOwn) },
            onOlder: { controller?.loadOlder() },
            onNewer: {}
        ) { role in
            KitRow(
                title: TeamRolesWords.title(role),
                supporting: TeamRolesWords.facts(role),
                end: .go(),
                isSelected: role.id == besideId,
                action: { controller?.open(role) }
            )
            .privacySensitive()
        } head: {
            if screen.shown.body == .content {
                about(roles)
            }
            KitRead(shown: screen.shown, words: words, skeletonCount: 7, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(
            title: sidecarText("team_roles"),
            action: screen.shown.body == .content && screen.editReasonId.isEmpty
                ? KitAction(
                    label: sidecarText("team_own_role_new"), systemImage: "plus",
                    isEnabled: screen.change == nil && controller != nil, run: openNew
                )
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
    }

    @ViewBuilder
    private func about(_ roles: SidecarRows<TeamRolesScreen.Role>) -> some View {
        if screen.shown.stale != .none, let signedAt = screen.signedAt {
            KitPageNote(sidecarText("go_app_last_seen", sidecarWhen(signedAt)))
        }
        if TeamRolesWords.hasSearch(screen.roles, query: query) {
            KitSection {
                KitSearch(text: $query, label: sidecarText("team_roles_search"))
            }
        }
        if !isSearching {
            if let addresses = screen.addresses {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("team_roles_block"),
                            supporting: TeamRolesWords.taken(addresses.taken, of: addresses.limit),
                            end: .value(sidecarAddress(addresses.block))
                        )
                        if !addresses.services.isEmpty {
                            KitRow(
                                title: sidecarText("team_roles_block_services"),
                                end: .value(sidecarAddress(addresses.services))
                            )
                        }
                    }
                }
                .privacySensitive()
            }
            if !screen.hasPolicy {
                KitPageNote(sidecarText("team_roles_default_policy"))
            }
        } else if roles.rows.isEmpty {
            KitSection { KitMessage(text: sidecarText("bot_agents_no_match")) }
        }
    }
}

/// One role, group or tag: the list is of who or what holds it.
private struct TeamRolePage: View {
    let open: TeamRolesScreen.Open
    let screen: TeamRolesScreen
    let controller: TeamRolesController?
    /// of the Team's own role alone
    let own: TeamOwnRoleScreen?
    let ownController: TeamOwnRoleController?
    let links: TeamRoleLinks

    @State private var query = ""

    private var isSearchShown: Bool { TeamRolesWords.hasSearch(screen.holders, query: query) }

    var body: some View {
        if let role = open.role {
            KitWindowList(
                rows: screen.holders,
                newest: .first,
                failed: sidecarText("team_failed"),
                // over the search where there is one, which the head has
                group: { isSearchShown ? "" : TeamRolesWords.holders(role, like: $0) },
                onOlder: { controller?.loadOlderHolders() },
                onNewer: {}
            ) { holder in
                KitRow(
                    title: TeamRolesWords.title(holder),
                    supporting: TeamRolesWords.facts(holder),
                    isWhole: true
                )
            } head: {
                head(role)
            }
            .kitPage(title: TeamRolesWords.title(role), menu: canEdit(role) && TeamRolesWords.isOwn(role) ? menu : [])
            .privacySensitive()
            .onAppear {
                if query.isEmpty {
                    query = screen.holderQuery
                }
            }
            .onChange(of: query) { query in
                if query != screen.holderQuery {
                    controller?.search(holders: query)
                }
            }
        } else {
            KitScreen(title: sidecarText("team_roles")) {
                KitSection { KitPlainText(text: sidecarText("team_role_gone")) }
            }
        }
    }

    /// What is taken out of the policy isn't changed on.
    private func canEdit(_ role: TeamRolesScreen.Role) -> Bool {
        screen.shown.body == .content && screen.editReasonId.isEmpty
            && role.markId != SdkSidecarTeamRulesMarkRemoved
    }

    private var menu: [KitAction] {
        [
            KitAction(label: sidecarText("programs_edit"), run: links.edit),
            KitAction(label: sidecarText("team_own_role_remove"), isDanger: true, isEnabled: ownController != nil) {
                ownController?.remove()
            },
        ]
    }

    /// Of the Team's own role: what isn't saved of it, and why it wasn't
    /// removed.
    @ViewBuilder
    private func unsaved(_ role: TeamRolesScreen.Role) -> some View {
        if let mark = TeamRuleEditorWords.mark(role.markId) {
            let isRemoved = role.markId == SdkSidecarTeamRulesMarkRemoved
            KitSection {
                KitGroup {
                    KitRow(
                        title: mark,
                        supporting: sidecarText("team_rule_unsaved"),
                        end: isRemoved && screen.editReasonId.isEmpty
                            ? .act(KitAction(label: sidecarText("burner_undo"), isEnabled: ownController != nil) {
                                ownController?.restore()
                            })
                            : .none,
                        isWhole: true
                    )
                }
            }
        }
        if let error = TeamOwnRoleWords.error(own?.errorId ?? "") {
            KitSection { KitMessage(text: error, isInCard: true) }
        }
    }

    @ViewBuilder
    private func head(_ role: TeamRolesScreen.Role) -> some View {
        if screen.shown.stale != .none, let signedAt = screen.signedAt {
            KitPageNote(sidecarText("go_app_last_seen", sidecarWhen(signedAt)))
        }
        if TeamRolesWords.isOwn(role) {
            unsaved(role)
        }
        if let range = TeamRolesWords.range(role) {
            KitSection {
                KitGroup {
                    KitFacts(facts: [KitFact(label: sidecarText("team_roles_range"), value: range)])
                }
            }
        }
        if role.isFromDirectory {
            KitPageNote(sidecarText("team_role_directory"))
        }
        reaches(role)
        if TeamRolesWords.isOwn(role) {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("team_role_manages"),
                        supporting: TeamOwnRoleWords.rights(open.manages) ?? String(localized: "None"),
                        end: .go(),
                        action: links.rights
                    )
                }
            }
        } else if let manages = KitRules.facts(open.manages.map(TeamRolesWords.manages)) {
            KitSection(title: sidecarText("team_role_manages")) {
                KitGroup { KitCardText(text: manages) }
            }
        }
        if !open.owners.isEmpty {
            KitSection(title: sidecarText("team_role_tag_owners")) {
                KitGroup { KitCardText(text: sidecarAddress(open.owners.joined(separator: ", "))) }
            }
        }
        // an identity provider keeps its own groups
        if TeamRolesWords.isOwn(role) || role.kindId == SdkSidecarTeamAccessGroup, !role.isFromDirectory,
           canEdit(role) {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText(TeamRolesWords.isOwn(role) ? "team_group_add" : "team_group_edit"),
                        end: .go(),
                        action: links.people
                    )
                }
            }
        }
        if TeamRolesWords.isOwn(role) || TeamRolesWords.isBuiltIn(role) {
            KitSection {
                KitGroup {
                    KitRow(title: sidecarText("team_groups_follow"), end: .go(), action: links.groups)
                }
            }
        }
        let isNobody = screen.holders.rows.isEmpty
        if isSearchShown || isNobody {
            KitSection(title: TeamRolesWords.holders(role)) {
                if isSearchShown {
                    KitSearch(text: $query, label: TeamRolesWords.searchHolders(role))
                }
                if isNobody {
                    // none that has the query in its name is not the same as
                    // nobody
                    KitMessage(
                        text: query.isEmpty ? TeamRolesWords.nobody(role) : sidecarText("bot_agents_no_match"),
                        isInCard: true
                    )
                    .padding(.top, isSearchShown ? KitSpace.gap(.tight) : 0)
                }
            }
        }
    }

    /// The first rules that let its holders reach something. The page is who
    /// they are for, so a rule says only where it leads.
    private func reaches(_ role: TeamRolesScreen.Role) -> some View {
        KitSection(
            title: sidecarText("approval_field_reaches"),
            note: TeamRolesWords.more(shown: open.rules.count, of: role.ruleCount)
        ) {
            if open.rules.isEmpty {
                KitMessage(text: sidecarText("team_role_no_rules"), isInCard: true)
            } else {
                KitGroup {
                    ForEach(open.rules) { rule in
                        KitRow(title: rule.title, supporting: rule.lines(withFrom: false), isWhole: true)
                    }
                    KitRow(title: sidecarText("bot_agents_show_all"), end: .go(), action: links.rules)
                }
            }
        }
    }
}
