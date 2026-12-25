//
//  TeamPeopleView.swift
//  URnetwork
//
//  The Team's people (DESIGN-UI TM1): the list with its search, one person's
//  page beside it, and removing a person, with what that ends.
//

import SwiftUI
import URnetworkSdk

struct TeamPeopleView: View {
    var body: some View {
        SidecarDetailScreen(
            open: TeamPeopleController.init,
            detailId: { $0.open?.person.id },
            onCloseDetail: { $0.closePerson() }
        ) { held, controller in
            let screen = held ?? TeamPeopleScreen()
            TeamPeopleList(screen: screen, controller: controller)
                // over the person's page where one is open, which covers this
                .teamRemoval(screen.open == nil ? screen.removal : nil, controller: controller)
        } detail: { screen, controller in
            if let open = screen.open {
                TeamPersonPage(open: open, controller: controller)
                    .teamRemoval(screen.removal, controller: controller)
                    .sidecarSheet(
                        screen.roleChange, id: { "\($0.id)" },
                        onClose: { screen.roleChange.map { controller?.close($0) } }
                    ) { change in
                        TeamRoleChangeSheet(change: change, controller: controller)
                    }
            }
        }
    }
}

private struct TeamPeopleList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: TeamPeopleScreen
    let controller: TeamPeopleController?

    @State private var query = ""

    var body: some View {
        let words = TeamWords.read(
            screen.shown,
            empty: sidecarText("team_people_empty"),
            notAllowed: sidecarText("team_people_role_refused")
        )
        KitWindowList(
            rows: screen.people,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) }
        ) { person in
            KitRow(
                title: TeamWords.person(person.email),
                supporting: KitRules.facts([
                    person.isMe ? sidecarText("team_people_you") : nil,
                    TeamWords.personId(person.email, id: person.id),
                    TeamWords.role(person.roleId),
                    person.waits,
                ]),
                end: .go(),
                isSelected: person.id == besideId,
                action: { controller?.open(person) }
            )
            .privacySensitive()
        } head: {
            ForEach(screen.owedMemberIds, id: \.self) { memberId in
                TeamRemovalOwed(
                    memberId: memberId,
                    email: screen.people.rows.first { $0.id == memberId }?.email ?? "",
                    controller: controller
                )
            }
            // nobody but an Owner makes another one
            KitPageNote(screen.hasOneOwner ? sidecarText("team_one_owner_advice") : nil)
            if screen.hasSearch {
                KitSection {
                    KitSearch(text: $query, label: sidecarText("team_people_search"))
                }
            }
            KitRead(shown: screen.shown, words: words, skeletonCount: 6, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("team_people"))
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
}

/// A person the server removed, whose devices keep their access until this
/// person signs it.
private struct TeamRemovalOwed: View {
    let memberId: String
    let email: String
    let controller: TeamPeopleController?

    var body: some View {
        KitSection {
            KitAttention(
                title: TeamWords.person(email),
                message: KitRules.facts([
                    TeamWords.personId(email, id: memberId), sidecarText("team_removal_owed"),
                ]),
                actions: [
                    KitAction(label: sidecarText("other_device_review"), isEnabled: controller != nil) {
                        controller?.askRemoval(memberId: memberId)
                    },
                ]
            )
        }
        .privacySensitive()
    }
}

/// Who the person is to the Team, and removing them for a role that can.
private struct TeamPersonPage: View {
    let open: TeamPeopleScreen.Open
    let controller: TeamPeopleController?

    private var person: TeamPeopleScreen.Person { open.person }

    /// A role that can't, and the person's own page, have no row for it.
    private var isRemovalShown: Bool {
        open.removeReasonId != SdkSidecarTeamNotRole && open.removeReasonId != SdkSidecarTeamNotMe
    }
    private var isRoleChangeShown: Bool {
        open.roleReasonId != SdkSidecarTeamNotRole && open.roleReasonId != SdkSidecarTeamNotMe
    }

    var body: some View {
        KitScreen(title: TeamWords.person(person.email)) {
            KitSection {
                KitGroup {
                    KitRow(
                        title: TeamWords.role(person.roleId),
                        supporting: KitRules.facts([
                            person.isMe ? sidecarText("team_people_you") : nil,
                            person.isRoleSigned ? sidecarText("team_people_signed_role") : nil,
                            person.waits,
                        ])
                    )
                    KitFacts(facts: [
                        KitFact(label: sidecarText("team_people_member_id"), value: sidecarAddress(person.id)),
                    ])
                }
            }
            if isRoleChangeShown {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("team_role_change"),
                            // nobody let them in yet, or no seat is free for them
                            supporting: open.roleReasonId == SdkSidecarTeamRoleNotAdmitted
                                ? person.waits ?? sidecarText("team_role_not_let_in")
                                : TeamWords.reason(open.roleReasonId),
                            isEnabled: open.roleReasonId.isEmpty && controller != nil,
                            action: { controller?.askRole(memberId: person.id) }
                        )
                    }
                }
            }
            if isRemovalShown {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("team_remove"),
                            supporting: TeamWords.reason(open.removeReasonId),
                            isEnabled: open.removeReasonId.isEmpty && controller != nil,
                            action: { controller?.askRemoval(memberId: person.id) }
                        )
                    }
                }
            }
        }
        .privacySensitive()
    }
}

private extension TeamPeopleScreen.Person {
    /// What the person has no access for yet, nil for one who has it.
    var waits: String? {
        isPending ? sidecarText("team_people_pending") : isWaitingForSeat ? sidecarText("team_seat_waiting") : nil
    }
}

private extension View {
    func teamRemoval(_ removal: TeamPeopleScreen.Removal?, controller: TeamPeopleController?) -> some View {
        sidecarSheet(removal, id: { "\($0.id)" }, onClose: { removal.map { controller?.close($0) } }) { removal in
            TeamRemovalSheet(removal: removal, controller: controller)
        }
    }
}

/// What removing the person signs, asked once, and then what became of it.
private struct TeamRemovalSheet: View {
    let removal: TeamPeopleScreen.Removal
    let controller: TeamPeopleController?

    private var isSending: Bool { removal.stateId == SdkSidecarTeamStepSending }
    private var isOver: Bool {
        removal.stateId == SdkSidecarTeamStepDone || removal.stateId == SdkSidecarTeamStepFailed
    }

    var body: some View {
        KitSheet(heading: title, request: removal.asked.map { AnyHashable($0) }) {
            KitPageNote(TeamWords.personId(removal.email, id: removal.memberId))
            content
        } foot: {
            if isOver {
                TeamDone { controller?.close(removal) }
            } else {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !isSending) {
                        controller?.close(removal)
                    },
                    primary: KitAction(
                        label: String(localized: "Remove"),
                        isDanger: true,
                        isEnabled: removal.stateId == SdkSidecarTeamStepConfirm,
                        needsAll: true
                    ) { controller?.confirm(removal) },
                    isBusy: isSending
                )
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(isSending)
        .privacySensitive()
    }

    private var title: String {
        removal.email.isEmpty
            ? sidecarText("team_remove")
            : sidecarText("models_remove_title", sidecarAddress(removal.email))
    }

    @ViewBuilder
    private var content: some View {
        switch removal.stateId {
        case SdkSidecarTeamStepChecking:
            KitSection { KitSkeleton(count: 1) }
        case SdkSidecarTeamStepFailed:
            KitSection { KitPlainText(text: removal.refusal?.words ?? sidecarText("storage_act_refused")) }
        case SdkSidecarTeamStepDone:
            KitSection { KitPlainText(text: outcome) }
            KitPageNote(removal.doesKeyStillAdmit ? sidecarText("team_remove_key_admits") : nil)
        default:
            KitSection {
                KitPlainText(text: sidecarText("team_remove_effect"))
                KitPlainText(text: sidecarText("team_remove_invites"))
                    .padding(.top, KitSpace.m)
            }
            KitSection {
                KitGroup { KitFacts(facts: facts) }
            }
            KitPageNote(removal.needsOwner ? sidecarText("team_sign_owner_needed") : nil)
        }
    }

    private var outcome: String {
        switch removal.signatureId {
        case SdkSidecarTeamSignatureProposed: return sidecarText("other_device_pending")
        case SdkSidecarTeamSignaturePending: return sidecarText("team_remove_pending")
        default: return sidecarText("team_removed")
        }
    }

    private var facts: [KitFact] {
        var facts = [KitFact(label: sidecarText("team_remove_devices"), value: removal.deviceCount.formatted())]
        if 0 < removal.agentCount {
            facts.append(KitFact(label: sidecarText("team_remove_agents"), value: removal.agentCount.formatted()))
        }
        if 0 < removal.projectCount {
            facts.append(KitFact(label: sidecarText("team_remove_projects"), value: removal.projectCount.formatted()))
        }
        if 1 < removal.signaturesNeeded {
            facts.append(KitFact(
                label: sidecarText("other_device_signatures"), value: removal.signaturesNeeded.formatted(), tone: .caution
            ))
        }
        return facts
    }
}
