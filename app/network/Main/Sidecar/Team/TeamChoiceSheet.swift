//
//  TeamChoiceSheet.swift
//  URnetwork
//
//  One role, group, tag or device of the Team's policy to choose, found by its
//  name. The sdk gives the first that match, and says when there are more.
//

import SwiftUI

struct TeamChoiceSheet: View {
    let heading: String
    let search: String
    let choices: TeamRulesScreen.Choices
    var isShown: (TeamRulesScreen.Choice) -> Bool = { _ in true }
    let chosenId: String?
    /// a first row that chooses none of them, nil for no such row
    var every: String?
    let onSearch: (String) -> Void
    /// nil for the first row
    let onChoose: (TeamRulesScreen.Choice?) -> Void
    let onCancel: () -> Void

    @State private var query = ""

    var body: some View {
        let shown = choices.choices.filter(isShown)
        KitSheet(heading: heading) {
            // what is found needs no field while all of it is on the screen
            if choices.hasMore || !choices.query.isEmpty || !query.isEmpty {
                KitSection { KitSearch(text: $query, label: search) }
            }
            if let every, query.isEmpty {
                KitSection {
                    KitGroup {
                        KitRow(title: every, end: .choice(isChosen: chosenId == nil), action: { onChoose(nil) })
                    }
                }
            }
            KitSection(note: choices.hasMore ? sidecarText("team_rules_more") : nil) {
                if shown.isEmpty {
                    KitPlainText(text: sidecarText("bot_agents_no_match"))
                } else {
                    KitGroup {
                        ForEach(shown) { choice in
                            KitRow(
                                title: TeamRulesWords.title(choice),
                                supporting: TeamRulesWords.facts(choice),
                                end: .choice(isChosen: choice.id == chosenId),
                                isWhole: true,
                                action: { onChoose(choice) }
                            )
                        }
                    }
                }
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Cancel"), run: onCancel), weight: .text)
        }
        .presentationDetents([.medium, .large])
        .privacySensitive()
        .onChange(of: query, perform: onSearch)
    }
}
