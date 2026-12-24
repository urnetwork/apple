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
    var body: some View {
        SidecarDetailScreen(
            open: TeamRolesController.init,
            detailId: { $0.open?.id },
            onCloseDetail: { $0.closeRole() }
        ) { screen, controller in
            TeamRolesList(screen: screen ?? TeamRolesScreen(), controller: controller)
        } detail: { screen, controller in
            if let open = screen.open {
                TeamRolePage(open: open, screen: screen, controller: controller)
                    // what was typed in its search is this one's
                    .id(open.id)
            }
        }
    }
}

private struct TeamRolesList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: TeamRolesScreen
    let controller: TeamRolesController?

    @State private var query = ""

    var body: some View {
        let words = TeamRolesWords.read(screen.shown)
        KitWindowList(
            rows: screen.roles,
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
                about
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
    private var about: some View {
        if screen.shown.stale != .none, let signedAt = screen.signedAt {
            KitPageNote(sidecarText("go_app_last_seen", sidecarWhen(signedAt)))
        }
        if !screen.hasPolicy {
            KitPageNote(sidecarText("team_roles_default_policy"))
        }
        if let addresses = screen.addresses {
            KitSection(note: TeamRolesWords.taken(addresses)) {
                KitGroup { KitFacts(facts: TeamRolesWords.addresses(addresses)) }
            }
            .privacySensitive()
        }
        if TeamRolesWords.hasSearch(screen.roles, query: query) {
            KitSection {
                KitSearch(text: $query, label: sidecarText("team_roles_search"))
            }
        }
    }
}

/// One role, group or tag: the list is of who or what holds it.
private struct TeamRolePage: View {
    let open: TeamRolesScreen.Open
    let screen: TeamRolesScreen
    let controller: TeamRolesController?

    @State private var query = ""

    var body: some View {
        if let role = open.role {
            KitWindowList(
                rows: screen.holders,
                newest: .first,
                failed: sidecarText("team_failed"),
                group: { _ in TeamRolesWords.holders(role) },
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
        KitSection {
            KitGroup {
                KitCardText(text: TeamRolesWords.facts(role) ?? "")
                if let range = TeamRolesWords.range(role.rangeId) {
                    KitFacts(facts: [KitFact(label: sidecarText("team_roles_range"), value: range)])
                }
            }
        }
        let manages = open.manages.compactMap(TeamRolesWords.manages)
        if !manages.isEmpty {
            KitSection(title: sidecarText("team_role_manages")) {
                KitGroup { KitCardText(text: manages.joined(separator: "\n")) }
            }
        }
        if !open.owners.isEmpty {
            KitSection(title: sidecarText("team_role_tag_owners")) {
                KitGroup { KitCardText(text: open.owners.joined(separator: "\n"), isCode: true) }
            }
        }
        rules(role)
        if TeamRolesWords.hasSearch(screen.holders, query: query) {
            KitSection {
                KitSearch(text: $query, label: TeamRolesWords.searchHolders(role))
            }
        }
        // none that has the query in its name is not the same as nobody
        if screen.holders.rows.isEmpty, query.isEmpty {
            KitSection { KitPlainText(text: TeamRolesWords.nobody(role)) }
        }
    }

    @ViewBuilder
    private func rules(_ role: TeamRolesScreen.Role) -> some View {
        KitSection(
            title: sidecarText("team_scope_policy"), note: TeamRolesWords.more(shown: open.rules.count, of: role.ruleCount)
        ) {
            if open.rules.isEmpty {
                KitPlainText(text: sidecarText("team_role_no_rules"))
            } else {
                KitGroup {
                    ForEach(Array(open.rules.enumerated()), id: \.offset) { _, rule in
                        TeamRoleRule(rule: rule)
                    }
                }
            }
        }
    }
}

private struct TeamRoleRule: View {
    let rule: TeamRolesScreen.Rule

    var body: some View {
        let notes = TeamRolesWords.notes(rule)
        VStack(alignment: .leading, spacing: 0) {
            KitRow(
                title: TeamRolesWords.title(rule),
                supporting: notes.isEmpty ? nil : notes.joined(separator: "\n"),
                isWhole: true
            )
            KitFacts(facts: TeamRolesWords.facts(rule))
        }
    }
}
