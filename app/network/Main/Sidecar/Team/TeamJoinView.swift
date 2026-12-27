//
//  TeamJoinView.swift
//  URnetwork
//
//  Join a Team (DESIGN-UI TM2), for a person in a network of their own: the
//  invitation, the address they join as, and then the way into the Team.
//

import SwiftUI
import URnetworkSdk

struct TeamJoinView: View {
    @EnvironmentObject private var host: SidecarHost

    var body: some View {
        let open = host.openTeamJoin()
        SidecarScreen(pageId: "", on: .signIn { TeamJoinController(open($0)) }) { screen, controller in
            TeamJoinPage(screen: screen ?? TeamJoinScreen(), controller: controller)
                // the invitation is one person's
                .id(controller.map { ObjectIdentifier($0) })
        }
    }
}

private struct TeamJoinPage: View {
    @Environment(\.switchNetwork) private var switchNetwork

    let screen: TeamJoinScreen
    let controller: TeamJoinController?

    /// a secret: it is in this field alone, and gone once it was used
    @State private var invite = ""
    /// the one they joined with, for their first device there to ask with
    @State private var used: TeamSecret?

    var body: some View {
        KitScreen(title: sidecarText("team_join")) {
            KitRead(
                shown: screen.shown,
                words: TeamWords.read(
                    screen.shown,
                    failed: String(localized: "Couldn't load. Check your connection and try again.")
                ),
                skeletonCount: 2,
                onRetry: { controller?.refresh() }
            ) {
                if screen.isJoined {
                    KitSection {
                        KitMessage(text: screen.joinedWords)
                    }
                    .onAppear { KitAnnouncement.say(screen.joinedWords) }
                    KitPageNote(screen.isNotKept ? sidecarText("team_join_not_kept") : nil)
                    if !screen.roleId.isEmpty {
                        KitSection {
                            KitGroup {
                                KitFacts(facts: [
                                    KitFact(label: sidecarText("team_join_role"), value: TeamWords.role(screen.roleId)),
                                ])
                            }
                        }
                    }
                    NameReportLink(name: screen.networkName, placeId: SdkSidecarNameReportPlaceInvite)
                } else {
                    form
                }
            }
        }
        .kitFoot(isShown: screen.shown.body == .content) { foot }
        .onChange(of: invite) { invite in
            if !screen.isJoined {
                controller?.set(invite: invite)
            }
        }
        .onChange(of: screen.isJoined) { isJoined in
            if isJoined {
                used = TeamSecret(invite)
                invite = ""
            }
        }
        .onChange(of: screen.opening?.byJwt) { byJwt in
            if let byJwt {
                if let used {
                    TeamInvitationHeld.shared.keep(used, for: byJwt)
                }
                switchNetwork?(to: byJwt) {
                    TeamInvitationHeld.shared.forget()
                    controller?.stayHere()
                }
            }
        }
    }

    @ViewBuilder
    private var form: some View {
        KitSection {
            TeamField(
                label: sidecarText("team_join_invitation"),
                text: $invite,
                kind: .address,
                error: screen.inviteErrorId.isEmpty ? nil : sidecarText("team_join_invalid"),
                isEnabled: !screen.isJoining,
                onSubmit: join
            )
            .privacySensitive()
        }
        if let invitation = screen.invitation {
            TeamInvitationPart(invitation: invitation) { controller?.set(invite: invite) }
        }
        if !screen.addresses.isEmpty {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("team_join_as"),
                        supporting: screen.addresses.map(sidecarAddress).joined(separator: "\n"),
                        isWhole: true
                    )
                }
            }
        }
    }

    /// Join until it is done, then the way into the Team, each with what stands
    /// in its way.
    @ViewBuilder
    private var foot: some View {
        if screen.isJoined {
            TeamFoot(
                note: screen.opening?.refusal?.words
                    ?? sidecarText("team_switch_effect", sidecarName(screen.networkName)),
                action: KitAction(label: sidecarText("team_join_open"), isEnabled: controller != nil, run: openTeam),
                isBusy: screen.opening?.isSending == true
            )
        } else {
            TeamFoot(
                note: screen.hasNoAddress
                    ? sidecarText("team_join_no_address")
                    : screen.refusal.map { TeamInvitationWords.refused($0.id) ?? $0.words },
                action: KitAction(label: sidecarText("bot_sessions_join"), isEnabled: screen.canJoin, run: join),
                isBusy: screen.isJoining
            )
        }
    }

    private func join() {
        if screen.canJoin {
            controller?.join(with: invite)
        }
    }

    /// The person can stay, to save their payout key first, and ask again.
    private func openTeam() { controller?.openTeam() }
}

/// What the invitation is for, before Join is offered.
private struct TeamInvitationPart: View {
    let invitation: TeamJoinScreen.Invitation
    let onRetry: () -> Void

    var body: some View {
        switch invitation.stateId {
        case SdkSidecarTeamInvitationReading:
            KitPageNote(sidecarText("team_invitation_reading"))
        case SdkSidecarTeamInvitationReady:
            KitSection(title: sidecarText("team_invitation_to", sidecarName(invitation.teamName))) {
                if let words = TeamInvitationWords.nameChanged(invitation) {
                    KitNote(text: words, tone: .caution)
                        .padding(.bottom, KitSpace.s)
                }
                KitGroup {
                    KitRow(title: sidecarText("team_join_role"), end: .value(TeamWords.role(invitation.roleId)))
                }
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    if !invitation.inviterEmail.isEmpty {
                        KitNote(text: sidecarText("team_invitation_from", sidecarAddress(invitation.inviterEmail)))
                    }
                    if let words = TeamInvitationWords.standing(invitation) {
                        KitNote(text: words)
                    }
                }
                .padding(.top, KitSpace.s)
            }
        case SdkSidecarTeamInvitationRefused:
            KitSection {
                KitMessage(text: TeamInvitationWords.refusal(invitation.errorId), isInCard: true)
            }
        default:
            KitSection {
                KitMessage(
                    text: TeamInvitationWords.refusal(invitation.errorId),
                    action: KitAction(label: String(localized: "Try again"), run: onRetry), isInCard: true
                )
            }
        }
    }
}

enum TeamInvitationWords {
    /// Whoever knows the name may expect the Team that had it before.
    static func nameChanged(_ invitation: TeamJoinScreen.Invitation) -> String? {
        invitation.nameChangedAt.map {
            sidecarText("team_invitation_name_changed", $0.formatted(date: .abbreviated, time: .omitted))
        }
    }

    static func standing(_ invitation: TeamJoinScreen.Invitation) -> String? {
        guard !invitation.isAccepted else { return sidecarText("team_invitation_accepted") }
        return invitation.expiresAt.map {
            sidecarText("team_invitation_until", $0.formatted(date: .abbreviated, time: .omitted))
        }
    }

    static func refusal(_ id: String) -> String {
        refused(id) ?? sidecarText("team_invitation_failed")
    }

    /// Nil for what isn't about the invitation.
    static func refused(_ id: String) -> String? {
        switch id {
        case SdkSidecarTeamErrorInviteInvalid: return sidecarText("team_invitation_invalid")
        case SdkSidecarTeamErrorInviteExpired: return sidecarText("team_invitation_expired")
        case SdkSidecarTeamErrorInviteOtherEmail: return sidecarText("team_invitation_other_email")
        case SdkSidecarTeamErrorInviteInviterSignIn: return sidecarText("team_invitation_inviter_sign_in")
        case SdkSidecarTeamErrorInviteAlreadyMember: return sidecarText("team_invitation_already_member")
        case SdkSidecarTeamErrorInviteHere: return sidecarText("team_join_here")
        case SdkSidecarTeamErrorInviteKeysUsed: return sidecarText("team_invitation_keys_used")
        case SdkSidecarTeamErrorLimited: return sidecarText("team_invitation_limited")
        default: return nil
        }
    }
}
