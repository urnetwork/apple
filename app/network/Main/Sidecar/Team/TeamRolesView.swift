//
//  TeamRolesView.swift
//  URnetwork
//
//  The Team's roles with the groups and tags of its policy (DESIGN-UI TM5),
//  and one of them beside the list (TM6): who holds it, what it can manage and
//  what it reaches. It shows the policy that this device last verified and
//  changes nothing.
//

import SwiftUI
import URnetworkSdk

struct TeamRolesView: View {
    let open: SidecarAccountOpen

    var body: some View {
        SidecarDetailScreen(
            open: TeamRolesController.init,
            detailId: { $0.open?.id },
            onCloseDetail: { $0.closeRole() }
        ) { screen, controller in
            TeamRolesList(screen: screen ?? TeamRolesScreen(), controller: controller)
        } detail: { screen, controller in
            if let role = screen.open {
                TeamRolePage(
                    open: role, screen: screen, controller: controller,
                    openRules: { open(.team(.rules(roleKey: role.id))) },
                    openPeople: { open(.team(.group(roleKey: role.id))) }
                )
                // what was typed in its search is this one's
                .id(role.id)
            }
        }
    }
}

private struct TeamRolesList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: TeamRolesScreen
    let controller: TeamRolesController?

    @State private var query = ""

    /// The roles stand in for what is about all of them while a search narrows
    /// them.
    private var isSearching: Bool { !screen.query.isEmpty }

    var body: some View {
        let words = TeamRolesWords.read(screen.shown)
        // a kind that this app has no word for stays out
        let roles = screen.roles.showing(TeamRolesWords.isKnown)
        KitWindowList(
            rows: roles,
            newest: .first,
            failed: words.failed,
            group: TeamRolesWords.group,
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
        .kitPage(title: sidecarText("team_roles"))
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
                            supporting: TeamRolesWords.taken(addresses),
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
    /// the page of the access rules, with this one's alone
    let openRules: () -> Void
    /// the page that changes who is in the group
    let openPeople: () -> Void

    @State private var query = ""

    private var isSearchShown: Bool { TeamRolesWords.hasSearch(screen.holders, query: query) }

    var body: some View {
        if let role = open.role {
            KitWindowList(
                rows: screen.holders,
                newest: .first,
                failed: sidecarText("team_failed"),
                // over the search where there is one, which the head has
                group: { _ in isSearchShown ? "" : TeamRolesWords.holders(role) },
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
            .kitPage(title: TeamRolesWords.title(role))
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

    @ViewBuilder
    private func head(_ role: TeamRolesScreen.Role) -> some View {
        if screen.shown.stale != .none, let signedAt = screen.signedAt {
            KitPageNote(sidecarText("go_app_last_seen", sidecarWhen(signedAt)))
        }
        if let range = TeamRolesWords.range(role.rangeId) {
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
        if let manages = KitRules.facts(open.manages.map(TeamRolesWords.manages)) {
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
        if role.kindId == SdkSidecarTeamAccessGroup, !role.isFromDirectory {
            KitSection {
                KitGroup { KitRow(title: sidecarText("team_group_edit"), end: .go(), action: openPeople) }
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
                    KitRow(title: sidecarText("bot_agents_show_all"), end: .go(), action: openRules)
                }
            }
        }
    }
}
