//
//  GroupPeoplePicker.swift
//  URnetwork
//
//  The people to choose for a group (DESIGN-UI B15, B17), or why there is
//  nobody but the person.
//

import SwiftUI
import URnetworkSdk

/// What choosing people asks for. New group and a group have it alike.
protocol GroupPeopleControlling: AnyObject {
    func retry()
    func choose(_ personId: String, _ isChosen: Bool)
    func searchPeople(_ query: String)
    func loadMorePeople()
}

struct GroupPeoplePicker: View {
    let people: GroupPeople
    let controller: GroupPeopleControlling?
    /// opens the Team, where people join the network
    let onTeam: () -> Void

    @State private var query = ""

    var body: some View {
        switch people.scope {
        case SdkSidecarMailPeopleTeam:
            team
        case SdkSidecarMailPeopleAlone, SdkSidecarMailPeopleNotSignedIn:
            KitGroup {
                KitRow(
                    title: people.scope == SdkSidecarMailPeopleAlone
                        ? sidecarText("burner_group_create_team_to_add_people")
                        : sidecarText("burner_group_member_sign_in"),
                    end: .go(),
                    action: onTeam
                )
            }
        default:
            KitMessage(
                text: sidecarText("burner_group_team_status_unavailable"),
                action: people.shown.body == .skeleton
                    ? nil : KitAction(label: String(localized: "Retry")) { controller?.retry() },
                isInCard: true
            )
        }
    }

    @ViewBuilder
    private var team: some View {
        if people.canSearch {
            KitSearch(text: $query, label: sidecarText("burner_search_title"))
                .padding(.bottom, KitSpace.gap(.tight))
                .onChange(of: query) { controller?.searchPeople($0) }
        }
        KitRows(rows: people.rows.rows) { person in
            KitRow(
                title: GroupWords.name(person),
                supporting: KitRules.facts([
                    GroupWords.line(person),
                    person.task.words(unknown: sidecarText("burner_group_write_unknown")) { _ in
                        sidecarText("burner_group_partial")
                    },
                ]),
                end: .toggle(isOn: person.isChosen) { controller?.choose(person.id, $0) }
            )
        }
        BurnerMore(edges: people.rows.edges, count: people.rows.rows.count) {
            controller?.loadMorePeople()
        }
        if people.count == 0 {
            KitMessage(text: sidecarText("burner_group_nobody"), isInCard: true)
        }
        if people.canInvite {
            KitGroup {
                KitRow(
                    title: sidecarText("burner_group_invite"),
                    supporting: sidecarText("burner_group_invite_line"),
                    end: .go(),
                    action: onTeam
                )
            }
            .padding(.top, KitSpace.gap(.block))
        }
    }
}

enum GroupWords {
    /// What a person is called: by the Team, else by their address, else by
    /// their role.
    static func name(_ person: GroupPerson) -> String {
        if person.isMe {
            return String(localized: "You")
        }
        if !person.name.isEmpty {
            return person.name
        }
        return person.address.isEmpty ? role(person.role) : burnerAddress(person.address)
    }

    static func line(_ person: GroupPerson) -> String? {
        let isNamed = person.isMe || !person.name.isEmpty
        return KitRules.facts([
            isNamed ? burnerAddress(person.address) : nil,
            !person.role.isEmpty && (isNamed || !person.address.isEmpty) ? role(person.role) : nil,
        ])
    }

    private static func role(_ role: String) -> String {
        switch role {
        case "owner":
            return sidecarText("team_people_role_owner")
        case "admin":
            return sidecarText("team_people_role_admin")
        case "guest":
            return String(localized: "Guest")
        default:
            return sidecarText("team_people_role_member")
        }
    }
}
