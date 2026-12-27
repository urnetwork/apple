//
//  TeamProviderEffect.swift
//  URnetwork
//
//  What the removal of a Team's identity provider does to its people's access
//  (sdk sidecar_team_provider_removal.go): read before it is agreed to, and
//  said again once it is done.
//

import SwiftUI
import URnetworkSdk

struct TeamProviderEffect: Equatable {
    /// Somebody whose access no deadline ends any more.
    struct Person: Identifiable, Equatable {
        let id: String
        let email: String
        /// an SdkSidecarTeamRole*
        let roleId: String

        var title: String { TeamWords.person(email) }
        var facts: String? { KitRules.facts([TeamWords.personId(email, id: id), TeamWords.role(roleId)]) }
    }

    /// everybody whose access stays open, and the first of them by name
    var openCount: Int64 = 0
    var open: [Person] = []
    var hasMoreOpen = false
    /// who has to sign in through the next provider, and who stays out
    var boundedCount: Int64 = 0
    var overCount: Int64 = 0
    var endsSync = false

    /// Over the names: one of them may be somebody whom the provider had shut
    /// out. Nil where nobody's access stays open.
    var openWords: String? {
        0 < openCount ? sidecarText("team_idp_open", openCount.formatted()) : nil
    }

    /// What stands under them, a line each.
    var notes: [String] {
        [
            0 < openCount && hasMoreOpen ? sidecarText("team_idp_open_more") : nil,
            0 < boundedCount ? sidecarText("team_idp_bounded", boundedCount.formatted()) : nil,
            0 < overCount ? sidecarText("team_idp_over", overCount.formatted()) : nil,
            endsSync ? sidecarText("team_idp_sync_ends") : nil,
        ].compactMap { $0 }
    }

    /// All of it, for the question that is asked with it.
    var asked: [String] {
        [openWords].compactMap { $0 } + open.flatMap { [$0.id, $0.title, $0.facts ?? ""] } + notes
    }
}

extension TeamProviderEffect {
    init(_ effect: SdkSidecarTeamProviderEffect) {
        self.init(
            openCount: effect.openCount,
            open: sidecarValues(effect.open?.len(), { effect.open?.get($0) }) {
                .init(id: $0.memberId, email: $0.email, roleId: $0.roleId)
            },
            hasMoreOpen: effect.hasMoreOpen,
            boundedCount: effect.boundedCount,
            overCount: effect.overCount,
            endsSync: effect.endsSync
        )
    }
}

struct TeamProviderEffectRows: View {
    let effect: TeamProviderEffect

    var body: some View {
        if let words = effect.openWords {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    KitNote(text: words, tone: .caution)
                    if !effect.open.isEmpty {
                        KitGroup {
                            ForEach(effect.open) { person in
                                KitRow(title: person.title, supporting: person.facts, isWhole: true)
                                    .privacySensitive()
                            }
                        }
                    }
                }
            }
        }
        ForEach(effect.notes, id: \.self) { KitPageNote($0) }
    }
}
