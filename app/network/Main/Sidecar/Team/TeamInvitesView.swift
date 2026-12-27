//
//  TeamInvitesView.swift
//  URnetwork
//
//  Open invitations (DESIGN-UI TM2): who was invited and hasn't joined yet, as
//  what, by whom and until when, and taking one back. The link is never here.
//

import SwiftUI
import URnetworkSdk

struct TeamInvitesView: View {
    var body: some View {
        SidecarScreen(open: TeamInvitesController.init) { held, controller in
            let screen = held ?? TeamInvitesScreen()
            KitScreen(title: sidecarText("team_invites_open")) {
                KitRead(
                    shown: screen.shown,
                    words: TeamWords.read(screen.shown, empty: sidecarText("team_invites_empty")),
                    skeletonCount: 2,
                    onRetry: { controller?.refresh() }
                ) {
                    KitSection {
                        KitGroup {
                            ForEach(screen.invites) { invite in
                                KitRow(
                                    title: sidecarAddress(invite.email),
                                    supporting: TeamInvitesWords.facts(of: invite),
                                    end: takeBack(invite, on: screen, controller),
                                    isWhole: true
                                )
                            }
                        }
                    }
                    KitPageNote(screen.hasMore ? sidecarText("team_invites_more") : nil)
                    KitPageNote(TeamWords.reason(screen.changeReasonId))
                }
            }
            .sidecarSheet(screen.asked, id: { "\($0.id)" }, onClose: { screen.asked.map { controller?.close($0) } }) { asked in
                TeamInviteTakeBackSheet(asked: asked, controller: controller)
            }
            .privacySensitive()
        }
    }

    private func takeBack(
        _ invite: TeamInvitesScreen.Invite, on screen: TeamInvitesScreen, _ controller: TeamInvitesController?
    ) -> KitEnd {
        guard screen.changeReasonId.isEmpty, controller != nil else { return .none }
        return .act(KitAction(label: sidecarText("approvals_lasting_take_back"), isDanger: true) {
            controller?.ask(invite)
        })
    }
}

/// Asks once before the link stops working, and says why where it didn't.
private struct TeamInviteTakeBackSheet: View {
    let asked: TeamInvitesScreen.TakeBack
    let controller: TeamInvitesController?

    var body: some View {
        if asked.stateId == SdkSidecarTeamStepFailed {
            KitSheet(heading: sidecarText("team_invite_take_back_title")) {
                KitSection {
                    KitPlainText(text: TeamInvitesWords.refusal(asked.refusal))
                }
            } foot: {
                TeamDone { controller?.close(asked) }
            }
            .presentationDetents([.medium, .large])
        } else {
            SidecarQuestion(
                title: sidecarText("team_invite_take_back_title"),
                message: sidecarText("team_invite_take_back_effect", sidecarAddress(asked.email)),
                confirm: KitAction(label: sidecarText("approvals_lasting_take_back"), isDanger: true) {
                    controller?.confirm(asked)
                },
                isBusy: asked.isSending,
                onCancel: { controller?.close(asked) }
            )
            .interactiveDismissDisabled(asked.isSending)
        }
    }
}

enum TeamInvitesWords {
    /// As what, by whom and until when. An inviter whose address isn't known
    /// isn't named.
    static func facts(of invite: TeamInvitesScreen.Invite) -> String? {
        KitRules.facts([
            TeamWords.role(invite.roleId),
            invite.isMine
                ? sidecarText("team_people_you")
                : invite.inviterEmail.isEmpty ? nil : sidecarText("team_invite_by", sidecarAddress(invite.inviterEmail)),
            invite.expiresAt.map { sidecarText("bot_thr_until", $0.formatted(date: .abbreviated, time: .shortened)) },
        ])
    }

    /// Why an invitation wasn't taken back.
    static func refusal(_ refusal: TeamRefusal?) -> String {
        switch refusal?.id {
        case SdkSidecarTeamErrorInviteAccepted: return sidecarText("team_invite_take_back_accepted")
        case SdkSidecarTeamErrorInviteNotOpen: return sidecarText("team_invite_take_back_ended")
        default: return refusal?.words ?? sidecarText("storage_act_refused")
        }
    }
}
