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
    var body: some View {
        SidecarScreen(pageId: "", on: .signIn(TeamJoinController.init)) { screen, controller in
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
                note: screen.hasNoAddress ? sidecarText("team_join_no_address") : screen.refusal?.words,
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
