//
//  TeamRoleRightsView.swift
//  URnetwork
//
//  What the people of a Team's own role may manage, and who of them does
//  (DESIGN-UI TM6). Being in the role gives nobody its rights: the Team's Owners
//  and Admins sign for each person.
//

import SwiftUI
import URnetworkSdk

struct TeamRoleRightsView: View {
    let roleKey: String

    var body: some View {
        SidecarScreen(open: { [roleKey] in TeamOwnRoleController($0, roleKey: roleKey) }) { screen, controller in
            TeamRoleRightsPage(screen: screen ?? TeamOwnRoleScreen(), controller: controller)
        }
    }
}

private struct TeamRoleRightsPage: View {
    @Environment(\.dismiss) private var dismiss

    let screen: TeamOwnRoleScreen
    let controller: TeamOwnRoleController?

    @State private var query = ""
    @State private var isLeaving = false

    private var isShown: Bool { screen.shown.body == .content && screen.role != nil }
    private var isSearchShown: Bool { TeamRolesWords.hasSearch(screen.holders, query: query) }

    var body: some View {
        let words = TeamRolesWords.read(screen.shown)
        let holders = screen.holders.showing { isShown && TeamOwnRoleWords.isFound($0, by: query) }
        KitWindowList(
            rows: holders,
            newest: .first,
            failed: words.failed,
            // over the search where there is one, which the head has
            group: { _ in isSearchShown ? "" : sidecarText("team_right_holders") },
            onOlder: {},
            onNewer: {}
        ) { holder in
            KitRow(
                title: TeamWords.person(holder.email),
                supporting: TeamOwnRoleWords.facts(holder),
                end: .toggle(isOn: holder.isChosen) { controller?.choose(holder, isOn: $0) },
                isEnabled: holder.canChange && controller != nil,
                isWhole: true
            )
        } head: {
            KitRead(shown: screen.shown, words: words, skeletonCount: 6, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
            if isShown {
                rights
                people(holders.rows.isEmpty)
            } else if screen.shown.body == .content {
                KitSection { KitPlainText(text: sidecarText("team_role_gone")) }
            }
        }
        .kitPage(title: sidecarText("team_role_manages"))
        .kitFoot(isShown: isShown) {
            TeamFoot(
                note: nil,
                action: KitAction(
                    label: sidecarText("team_right_review"),
                    isEnabled: screen.canReviewRights && screen.rightsChange == nil && controller != nil
                ) { controller?.reviewRights() }
            )
        }
        .privacySensitive()
        .modifier(SidecarAskingBack(isAsking: screen.hasChosenRights, isClosed: false) { isLeaving = true })
        .sidecarSheet(
            isLeaving && screen.hasChosenRights ? true : nil, id: { _ in "leave" }, onClose: { isLeaving = false }
        ) { _ in
            TeamDiscardSheet(body: sidecarText("team_right_discard_body"), onCancel: { isLeaving = false }) {
                isLeaving = false
                dismiss()
            }
        }
        .sidecarSheet(
            screen.rightsChange, id: { "\($0.id)" }, onClose: { screen.rightsChange.map { controller?.close($0) } }
        ) { change in
            TeamRightsChangeSheet(change: change, roleName: screen.role?.name ?? "", controller: controller)
        }
        .teamOwnRolesTurnOn(screen, controller: controller)
    }

    @ViewBuilder
    private var rights: some View {
        KitPageNote(sidecarText("team_own_role_halves"))
        KitSection {
            KitGroup {
                // one that this app has no word for stays out
                ForEach(screen.rights.filter { TeamOwnRoleWords.right($0.id) != nil }) { right in
                    KitRow(
                        title: TeamOwnRoleWords.right(right.id) ?? "",
                        supporting: TeamOwnRoleWords.reason(right.reasonId),
                        end: .toggle(isOn: right.isChosen) { controller?.choose(right, isOn: $0) },
                        isEnabled: right.reasonId.isEmpty && controller != nil,
                        isWhole: true
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func people(_ isNobody: Bool) -> some View {
        if isSearchShown || isNobody {
            KitSection(title: sidecarText("team_right_holders")) {
                if isSearchShown {
                    KitSearch(text: $query, label: sidecarText("team_people_search"))
                }
                if isNobody {
                    KitMessage(
                        text: sidecarText(query.isEmpty ? "team_role_empty" : "bot_agents_no_match"), isInCard: true
                    )
                    .padding(.top, isSearchShown ? KitSpace.gap(.tight) : 0)
                }
            }
        }
    }
}

/// Who gets and who loses what: the question that the admin signs, and then what
/// became of it.
private struct TeamRightsChangeSheet: View {
    let change: TeamOwnRoleScreen.RightsChange
    /// written by a person
    let roleName: String
    let controller: TeamOwnRoleController?

    private var isSending: Bool { change.stateId == SdkSidecarTeamStepSending }
    private var isDone: Bool { change.stateId == SdkSidecarTeamStepDone }
    private var isFailed: Bool { change.stateId == SdkSidecarTeamStepFailed }
    private var isTold: Bool { TeamOwnRoleWords.isTold(change) }
    private var done: String { sidecarText("team_right_done") }
    private var refusal: String { TeamSignatureWords.refusal(change.errorId, presenceId: change.presenceId) }

    var body: some View {
        KitSheet(heading: sidecarText("team_right_change"), request: TeamOwnRoleWords.asked(change).map { AnyHashable($0) }) {
            if isDone {
                TeamSigned(signatureId: change.signatureId, done: done, endsAt: change.endsAt)
            } else if isFailed {
                KitSection { KitPlainText(text: refusal) }
            } else if change.stateId == SdkSidecarTeamStepChecking {
                KitSection { KitSkeleton(count: 3) }
            } else {
                TeamRightsMoves(before: change.before, after: change.after, people: change.people)
                TeamFollowsGroup(role: sidecarName(roleName), group: change.followsGroup)
                ForEach(TeamOwnRoleWords.notes(change), id: \.self) { KitPageNote($0) }
            }
        } foot: {
            if isDone || isFailed {
                TeamDone { controller?.close(change) }
            } else {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    if change.stateId == SdkSidecarTeamStepConfirm, !isTold {
                        KitNote(text: sidecarText("team_change_not_shown"))
                    }
                    KitButtonPair(
                        secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !isSending) {
                            controller?.close(change)
                        },
                        primary: KitAction(
                            label: String(localized: "Change"),
                            isEnabled: change.stateId == SdkSidecarTeamStepConfirm
                                && TeamOwnRoleWords.isTold(change),
                            needsAll: true
                        ) { controller?.confirm(change) },
                        isBusy: isSending
                    )
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(isSending)
        .privacySensitive()
        .kitOnChange(of: change.stateId) { _ in
            if isDone {
                KitAnnouncement.say(TeamSignatureWords.outcome(change.signatureId, done: done))
            } else if isFailed {
                KitAnnouncement.say(refusal)
            }
        }
    }
}

/// What the role may do before and after, and each person with what they get and
/// what they lose. A change that waits for another admin shows the same.
struct TeamRightsMoves: View {
    let before: [String]
    let after: [String]
    let people: [TeamOwnRoleScreen.Move]

    var body: some View {
        let facts = TeamOwnRoleWords.facts(before: before, after: after)
        if !facts.isEmpty {
            KitSection(title: sidecarText("team_role_manages")) {
                KitGroup { KitFacts(facts: facts) }
            }
        }
        if !people.isEmpty {
            KitSection(title: sidecarText("team_right_holders")) {
                KitGroup {
                    ForEach(people, id: \.memberId) { person in
                        KitRow(
                            title: TeamWords.person(person.email),
                            supporting: TeamOwnRoleWords.lines(person),
                            isWhole: true
                        )
                    }
                }
            }
        }
    }
}
