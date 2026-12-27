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
                .teamEnding(screen.open == nil ? screen.ending : nil, in: screen, controller: controller)
        } detail: { screen, controller in
            if let open = screen.open {
                TeamPersonPage(open: open, restoring: screen.restoring(open.person.id), controller: controller)
                    .teamEnding(screen.ending, in: screen, controller: controller)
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
            TeamAdminsNotice(standingId: screen.adminsStandingId)
            ForEach(screen.owedMemberIds, id: \.self) { memberId in
                TeamRemovalOwed(
                    memberId: memberId,
                    email: screen.email(of: memberId),
                    standingId: screen.adminsStandingId,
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
    let standingId: String
    let controller: TeamPeopleController?

    var body: some View {
        KitSection {
            KitAttention(
                title: TeamWords.person(email),
                message: KitRules.facts([
                    TeamWords.personId(email, id: memberId), TeamWords.removalOwed(standingId),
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
    /// their access coming back, while it is sent and after
    let restoring: TeamPeopleScreen.Suspension?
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
            KitPageNote(person.doesRemovalWait ? sidecarText("team_suspended_removal_waits") : nil)
            if open.canRestore {
                let isSending = restoring?.isSending == true
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("team_restore"),
                            supporting: restoring?.refusal?.words,
                            end: isSending ? .busy : .none,
                            isEnabled: !isSending && controller != nil,
                            action: { controller?.restore(memberId: person.id) }
                        )
                    }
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

extension TeamPeopleScreen.Person {
    /// Why the person has no access, nil for one who has it. Nobody whose
    /// access was ended waits to be let in.
    var waits: String? {
        isSuspended
            ? sidecarText("team_suspended")
            : isPending
                ? sidecarText("team_people_pending")
                : isWaitingForSeat ? sidecarText("team_seat_waiting") : nil
    }
}

private extension TeamPeopleScreen {
    /// "" for a person the server lists no more.
    func email(of memberId: String) -> String {
        people.rows.first { $0.id == memberId }?.email ?? ""
    }
}

private extension View {
    func teamEnding(
        _ ending: TeamPeopleScreen.Ending?, in screen: TeamPeopleScreen, controller: TeamPeopleController?
    ) -> some View {
        sidecarSheet(ending, id: { $0.id }, onClose: { ending.map { controller?.close($0) } }) { ending in
            switch ending {
            case .removal(let removal):
                TeamRemovalSheet(
                    removal: removal,
                    unsigned: removal.unsignedMemberIds.map { .init(id: $0, email: screen.email(of: $0)) },
                    controller: controller
                )
            case .suspension(let suspension):
                TeamSuspensionSheet(
                    suspension: suspension, email: screen.email(of: suspension.memberId), controller: controller
                )
            }
        }
    }
}

/// How ending a person's access went, where their removal waits.
private struct TeamSuspensionSheet: View {
    let suspension: TeamPeopleScreen.Suspension
    let email: String
    let controller: TeamPeopleController?

    var body: some View {
        KitSheet(heading: TeamWords.person(email), request: nil) {
            KitPageNote(TeamWords.personId(email, id: suspension.memberId))
            KitSection {
                switch suspension.stateId {
                case SdkSidecarTeamStepDone:
                    KitPlainText(text: sidecarText("team_suspended"))
                case SdkSidecarTeamStepFailed:
                    KitPlainText(text: suspension.refusal?.words ?? sidecarText("storage_act_refused"))
                default:
                    KitSkeleton(count: 1)
                }
            }
        } foot: {
            if !suspension.isSending {
                TeamDone { controller?.close(.suspension(suspension)) }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(suspension.isSending)
        .privacySensitive()
    }
}

/// What removing the person signs, asked once, and then what became of it.
private struct TeamRemovalSheet: View {
    /// Somebody whose removal the admins sign first.
    struct Unsigned: Identifiable {
        /// the member id
        let id: String
        let email: String
    }

    let removal: TeamPeopleScreen.Removal
    /// whose removals come first
    let unsigned: [Unsigned]
    let controller: TeamPeopleController?

    /// the removal over which ending the access is asked
    @State private var suspendsOverId: Int64?

    private var asksSuspension: Bool { removal.canSuspend && suspendsOverId == removal.id }
    private var isSending: Bool { removal.stateId == SdkSidecarTeamStepSending }
    private var isOver: Bool {
        removal.stateId == SdkSidecarTeamStepDone || removal.stateId == SdkSidecarTeamStepFailed
    }

    var body: some View {
        KitSheet(heading: title, request: request) {
            KitPageNote(
                asksSuspension
                    ? KitRules.facts([
                        TeamWords.person(removal.email), TeamWords.personId(removal.email, id: removal.memberId),
                    ])
                    : TeamWords.personId(removal.email, id: removal.memberId)
            )
            if asksSuspension {
                KitSection {
                    KitPlainText(text: sidecarText("team_suspend_effect"))
                    KitPlainText(text: sidecarText("team_suspend_keeps"))
                        .padding(.top, KitSpace.m)
                }
            } else {
                content
            }
        } foot: {
            if asksSuspension {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { suspendsOverId = nil },
                    primary: KitAction(
                        label: sidecarText("team_suspend"), isDanger: true, isEnabled: controller != nil, needsAll: true
                    ) { controller?.suspend(removal) }
                )
            } else if isOver {
                TeamDone { controller?.close(removal) }
            } else {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !isSending) {
                        controller?.close(removal)
                    },
                    primary: KitAction(
                        label: String(localized: "Remove"),
                        isDanger: true,
                        isEnabled: removal.canConfirm && controller != nil,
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

    private var request: AnyHashable? {
        asksSuspension
            ? AnyHashable(["suspend", "\(removal.id)", removal.memberId, removal.email])
            : removal.asked.map { AnyHashable($0) }
    }

    private var title: String {
        guard !asksSuspension else { return sidecarText("team_suspend") }
        return removal.email.isEmpty
            ? sidecarText("team_remove")
            : sidecarText("models_remove_title", sidecarAddress(removal.email))
    }

    @ViewBuilder
    private var content: some View {
        switch removal.stateId {
        case SdkSidecarTeamStepChecking:
            KitSection { KitSkeleton(count: 1) }
        case SdkSidecarTeamStepFailed:
            KitSection {
                KitPlainText(
                    text: TeamWords.removalWaits(removal.refusal?.id ?? "")
                        ?? removal.refusal?.words ?? sidecarText("storage_act_refused")
                )
            }
            if removal.canSuspend {
                waiting
            }
        case SdkSidecarTeamStepDone:
            KitSection { KitPlainText(text: outcome) }
            KitPageNote(removal.doesKeyStillAdmit ? sidecarText("team_remove_key_admits") : nil)
        default:
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.m) {
                    KitPlainText(text: sidecarText("team_remove_effect"))
                    KitPlainText(text: sidecarText("team_remove_invites"))
                    KitPlainText(text: sidecarText("team_remove_keeps"))
                    KitPlainText(text: sidecarText("team_remove_services"))
                }
            }
            KitSection {
                KitGroup { KitFacts(facts: facts) }
            }
            KitPageNote(removal.needsOwner ? sidecarText("team_sign_owner_needed") : nil)
            TeamKeysLoss(
                keys: removal.keys, yes: sidecarText("team_remove_anyway"), isEnabled: !isSending && controller != nil
            ) { controller?.setLosesKeys($0, by: removal) }
        }
    }

    /// The removals to sign first, and ending the access without this one.
    @ViewBuilder
    private var waiting: some View {
        if !unsigned.isEmpty {
            KitSection {
                KitGroup {
                    ForEach(unsigned) { person in
                        KitRow(
                            title: TeamWords.person(person.email),
                            supporting: KitRules.facts([
                                TeamWords.personId(person.email, id: person.id), sidecarText("team_removal_owed"),
                            ]),
                            end: .go(),
                            isEnabled: controller != nil,
                            action: { controller?.askRemoval(memberId: person.id) }
                        )
                    }
                }
            }
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("team_suspend"),
                    isEnabled: controller != nil,
                    action: { suspendsOverId = removal.id }
                )
            }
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
