//
//  TeamRulesDraftView.swift
//  URnetwork
//
//  The foot of the page of the access rules and of a group's page while a
//  person has changes that aren't saved (DESIGN-UI TM6 and TM7).
//

import SwiftUI
import URnetworkSdk

extension View {
    /// The foot while there is a draft, and the question before it is thrown
    /// away.
    func teamRulesDraft(_ draft: TeamRulesDraft, isBusy: Bool, drafting: TeamRulesDrafting?) -> some View {
        modifier(TeamRulesDraftFoot(draft: draft, isBusy: isBusy, drafting: drafting))
    }
}

private struct TeamRulesDraftFoot: ViewModifier {
    let draft: TeamRulesDraft
    /// a change is shown already
    let isBusy: Bool
    let drafting: TeamRulesDrafting?

    @State private var isDiscarding = false

    func body(content: Content) -> some View {
        content
            .kitFoot(isShown: 0 < draft.editCount) {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    ForEach(TeamRulesDraftWords.notes(draft), id: \.self) { KitNote(text: $0) }
                    KitButtonPair(
                        secondary: KitAction(
                            label: sidecarText("programs_discard"), isEnabled: !isBusy && drafting != nil
                        ) { isDiscarding = true },
                        primary: KitAction(
                            label: sidecarText("other_device_review"),
                            isEnabled: draft.reviewReasonId.isEmpty && !isBusy && drafting != nil
                        ) { drafting?.review() }
                    )
                }
            }
            .sidecarSheet(isDiscarding ? true : nil, id: { _ in "discard" }, onClose: { isDiscarding = false }) { _ in
                TeamDiscardSheet(body: sidecarText("team_rules_discard_body"), onCancel: { isDiscarding = false }) {
                    isDiscarding = false
                    drafting?.discardDraft()
                }
            }
    }
}

/// Asks before what a person has changed is thrown away.
struct TeamDiscardSheet: View {
    let text: String
    let onCancel: () -> Void
    let onDiscard: () -> Void

    init(body text: String, onCancel: @escaping () -> Void, onDiscard: @escaping () -> Void) {
        self.text = text
        self.onCancel = onCancel
        self.onDiscard = onDiscard
    }

    var body: some View {
        KitSheet(heading: sidecarText("team_rules_discard_title")) {
            KitSection { KitPlainText(text: text) }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onCancel),
                primary: KitAction(label: sidecarText("programs_discard"), isDanger: true, run: onDiscard)
            )
        }
        .presentationDetents([.medium])
    }
}

enum TeamRulesDraftWords {
    /// How much isn't saved, and why it can't be reviewed. A conflict is said
    /// with how many there are, and not once more as the reason.
    static func notes(_ draft: TeamRulesDraft) -> [String] {
        [
            sidecarText("team_rules_unsaved", draft.editCount.formatted()),
            0 < draft.conflictCount ? sidecarText("team_rules_conflicts", draft.conflictCount.formatted()) : nil,
            0 < draft.conflictCount ? nil : reason(draft.reviewReasonId),
        ].compactMap { $0 }
    }

    private static func reason(_ id: String) -> String? {
        id == SdkSidecarTeamRulesRoleName ? sidecarText("team_own_role_name_first") : TeamWords.reason(id)
    }
}
