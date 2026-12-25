//
//  TeamRulesChangeView.swift
//  URnetwork
//
//  The switches for people's own Bot sessions and for approving with a
//  computer's own unlock (DESIGN-UI TM7), and the one confirmation of every
//  change of the access rules: what it adds and takes out, as the policy writes
//  it, and then what became of it.
//

import SwiftUI
import URnetworkSdk

struct TeamOwnSessionsSection: View {
    let own: TeamRulesScreen.OwnSessions
    /// a change is shown already
    let isBusy: Bool
    let controller: TeamRulesController?

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("team_rules_own_sessions"),
                    end: end,
                    isEnabled: own.reasonId.isEmpty && !isBusy && controller != nil,
                    isWhole: true
                )
            }
            ForEach(TeamRulesWords.notes(own), id: \.self) { KitNote(text: $0).padding(.top, KitSpace.s) }
        }
    }

    /// Where rules let some people alone it is neither on nor off, and each
    /// way is offered.
    private var end: KitEnd {
        if let isOn = TeamRulesWords.isOn(own) {
            return .toggle(isOn: isOn) { controller?.askOwnSessions(isOn: $0) }
        }
        return .menu(
            [
                KitAction(label: sidecarText("team_rules_own_sessions_everyone"), isEnabled: own.reasonId.isEmpty) {
                    controller?.askOwnSessions(isOn: true)
                },
                KitAction(label: sidecarText("team_rules_own_sessions_nobody"), isEnabled: own.reasonId.isEmpty) {
                    controller?.askOwnSessions(isOn: false)
                },
            ],
            label: sidecarText("team_rules_own_sessions")
        )
    }
}

/// Below it. Rules that say otherwise are named and left alone, so some of them
/// taking an unlock is still off.
struct TeamComputerUnlockSection: View {
    let unlock: TeamRulesScreen.ComputerUnlock
    /// a change is shown already
    let isBusy: Bool
    let controller: TeamRulesController?

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("team_rules_unlock"),
                    end: .toggle(isOn: TeamRulesWords.isOn(unlock)) { controller?.askComputerUnlock(isOn: $0) },
                    isEnabled: unlock.reasonId.isEmpty && !isBusy && controller != nil,
                    isWhole: true
                )
            }
            ForEach(TeamRulesWords.notes(unlock), id: \.self) { KitNote(text: $0).padding(.top, KitSpace.s) }
        }
    }
}

extension View {
    /// The change over the page while there is one.
    func teamRulesChange(_ change: TeamRulesScreen.Change?, controller: TeamRulesController?) -> some View {
        // the review of the draft is a page
        sidecarSheet(
            change.flatMap { $0.isOfDraft ? nil : $0 }, id: { "\($0.id)" },
            onClose: { change.map { controller?.close($0) } }
        ) { change in
            TeamRulesChangeSheet(change: change, controller: controller)
        }
    }
}

private struct TeamRulesChangeSheet: View {
    let change: TeamRulesScreen.Change
    let controller: TeamRulesController?

    private var isSaving: Bool { change.stateId == SdkSidecarTeamRulesStepSaving }
    private var isAsked: Bool { change.stateId == SdkSidecarTeamRulesStepConfirm || isSaving }
    private var isRead: Bool { change.stateId == SdkSidecarTeamRulesStepReading }

    var body: some View {
        KitSheet(heading: sidecarText("team_rules_change"), request: isAsked ? AnyHashable(asked) : nil) {
            content
        } foot: {
            if isAsked || isRead {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !isSaving) {
                        controller?.close(change)
                    },
                    primary: KitAction(
                        label: TeamRulesWords.action(change),
                        // nobody agrees to what this app can't say
                        isEnabled: change.stateId == SdkSidecarTeamRulesStepConfirm
                            && TeamRulesWords.effect(change) != nil,
                        needsAll: true
                    ) { controller?.confirm(change) },
                    isBusy: isSaving
                )
            } else {
                TeamDone { controller?.close(change) }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(isSaving)
        .privacySensitive()
    }

    /// All that Save agrees to.
    private var asked: [String] {
        ["\(change.id)", change.changeId] + change.added + ["-"] + change.removed
            + TeamRulesWords.others(change)
    }

    @ViewBuilder
    private var content: some View {
        switch change.stateId {
        case SdkSidecarTeamRulesStepReading:
            KitSection { KitSkeleton(count: 2) }
        case SdkSidecarTeamRulesStepDone:
            KitSection { KitPlainText(text: sidecarText("team_rules_saved")) }
        case SdkSidecarTeamRulesStepChanged:
            KitSection { KitPlainText(text: sidecarText("team_rules_changed")) }
        case SdkSidecarTeamRulesStepConfirm, SdkSidecarTeamRulesStepSaving:
            KitSection {
                KitPlainText(text: TeamRulesWords.effect(change) ?? sidecarText("team_change_not_shown"))
            }
            rules("team_rules_added", change.added)
            rules("team_rules_removed", change.removed)
            TeamRulesOthersChanges(change: change)
        default:
            KitSection { KitPlainText(text: TeamRulesWords.refusal(change)) }
        }
    }

    /// Exactly as the policy has them.
    @ViewBuilder
    private func rules(_ title: String, _ rules: [String]) -> some View {
        if !rules.isEmpty {
            KitSection(title: sidecarText(title)) {
                KitGroup {
                    ForEach(Array(rules.enumerated()), id: \.offset) { _, rule in
                        KitCardText(text: rule, isCode: true)
                    }
                }
            }
        }
    }
}

/// What of others comes in force with a change of the rules, and what of theirs
/// it drops, in the question before each of them.
struct TeamRulesOthersChanges: View {
    let change: TeamRulesScreen.Change

    var body: some View {
        if !change.pending.isEmpty {
            KitSection(title: sidecarText("team_rules_pending_title"), note: sidecarText("team_rules_pending")) {
                KitGroup { KitFacts(facts: change.pending.map(TeamRulesWords.record)) }
            }
        }
        if !change.leftOut.isEmpty {
            KitSection(title: sidecarText("approval_field_left_out"), note: sidecarText("team_rules_left_out")) {
                KitGroup { KitFacts(facts: change.leftOut.map(TeamRulesWords.record)) }
            }
        }
    }
}
