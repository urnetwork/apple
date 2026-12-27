//
//  TeamAddView.swift
//  URnetwork
//
//  Add people and devices (DESIGN-UI TM2), and the auth keys and OAuth clients
//  there are (TM4). One controller stands behind each of the three pages.
//

import SwiftUI
import URnetworkSdk

/// One row for each way this role has.
struct TeamAddView: View {
    let open: SidecarAccountOpen

    var body: some View {
        TeamAddFrame(title: sidecarText("team_add")) { screen, controller in
            KitRead(
                shown: screen.shown, words: TeamWords.read(screen.shown), skeletonCount: 6,
                onRetry: { controller?.refresh() }
            ) {
                KitSection {
                    KitGroup {
                        ForEach(screen.ways) { way in
                            KitRow(
                                title: TeamWords.way(way.id),
                                supporting: TeamWords.reason(way.reasonId),
                                end: .go(count(of: way, on: screen)),
                                isEnabled: way.reasonId.isEmpty && controller != nil,
                                action: { go(way, controller) }
                            )
                        }
                    }
                }
                if screen.way(SdkSidecarTeamWayInvite) != nil {
                    KitSection {
                        KitGroup {
                            KitRow(title: sidecarText("team_invites_open"), end: .go(), action: { open(.team(.invites)) })
                        }
                    }
                }
            }
        }
    }

    private func count(of way: TeamAddScreen.Way, on screen: TeamAddScreen) -> String? {
        guard way.id == SdkSidecarTeamWayWaiting, let count = screen.waitingCount, 0 < count else { return nil }
        return count.formatted()
    }

    private func go(_ way: TeamAddScreen.Way, _ controller: TeamAddController?) {
        switch way.id {
        case SdkSidecarTeamWayIdentityProvider:
            open(.team(.signIn))
        case SdkSidecarTeamWayWaiting:
            open(.team(.waiting))
        default:
            controller?.openForm(way.id)
        }
    }
}

struct TeamAuthKeysView: View {
    var body: some View {
        TeamAddFrame(title: sidecarText("team_auth_keys"), newWayId: SdkSidecarTeamWayAuthKey) { screen, controller in
            KitRead(
                shown: screen.keysShown,
                words: TeamWords.read(screen.keysShown, empty: sidecarText("compute_breakdown_empty")),
                onRetry: { controller?.refresh() }
            ) {
                KitSection {
                    KitGroup {
                        ForEach(screen.keys) { key in
                            KitRow(
                                title: sidecarAddress(key.id),
                                supporting: facts(of: key),
                                end: revoke(key.canRevoke) { controller?.askEnd(key) },
                                isWhole: true
                            )
                        }
                    }
                }
            }
        }
    }

    private func facts(of key: TeamAddScreen.AuthKey) -> String? {
        KitRules.facts([
            key.isMine ? sidecarText("team_people_you") : nil,
            sidecarText("team_key_used", key.uses, key.maxUses),
            key.expiresAt.map { String(localized: "Expires") + " " + sidecarWhen($0) },
            key.isEphemeral ? sidecarText("team_key_ephemeral") : nil,
        ])
    }
}

struct TeamOauthClientsView: View {
    var body: some View {
        TeamAddFrame(title: sidecarText("team_oauth_clients"), newWayId: SdkSidecarTeamWayOauthClient) { screen, controller in
            KitRead(
                shown: screen.clientsShown,
                words: TeamWords.read(screen.clientsShown, empty: sidecarText("compute_breakdown_empty")),
                onRetry: { controller?.refresh() }
            ) {
                KitSection {
                    KitGroup {
                        ForEach(screen.clients) { client in
                            KitRow(
                                title: sidecarAddress(client.clientId),
                                supporting: KitRules.facts(client.scopes.map(TeamWords.scope)),
                                end: revoke(client.canRevoke) { controller?.askEnd(client) },
                                isWhole: true
                            )
                        }
                    }
                }
            }
        }
    }
}

private func revoke(_ canRevoke: Bool, _ run: @escaping () -> Void) -> KitEnd {
    canRevoke ? .act(KitAction(label: sidecarText("agent_prefs_revoke"), isDanger: true, run: run)) : .none
}

/// The page, with the form or the question that is open over it, and Create at
/// its foot for a role that has `newWayId`.
private struct TeamAddFrame<Content: View>: View {
    let title: String
    var newWayId: String?
    @ViewBuilder let content: (TeamAddScreen, TeamAddController?) -> Content

    var body: some View {
        SidecarScreen(pageId: newWayId ?? "", open: TeamAddController.init) { held, controller in
            let screen = held ?? TeamAddScreen()
            let new = newWayId.flatMap(screen.way)
            KitScreen(title: title) {
                content(screen, controller)
            }
            .kitFoot(isShown: new != nil) {
                if let new {
                    TeamFoot(
                        note: TeamWords.reason(new.reasonId),
                        action: KitAction(
                            label: String(localized: "Create"), isEnabled: new.reasonId.isEmpty && controller != nil
                        ) { controller?.openForm(new.id) }
                    )
                }
            }
            .sidecarSheet(screen.form, id: { "\($0.id)" }, onClose: { screen.form.map { controller?.close($0) } }) { form in
                TeamAddSheet(form: form, controller: controller)
            }
            .sidecarSheet(screen.end, id: { "\($0.id)" }, onClose: { screen.end.map { controller?.close($0) } }) { end in
                TeamKeyEndSheet(end: end, controller: controller)
            }
        }
    }
}

/// Asks once before a key or a client ends, and then says what became of it.
private struct TeamKeyEndSheet: View {
    let end: TeamAddScreen.End
    let controller: TeamAddController?

    var body: some View {
        let title = sidecarText("agent_prefs_revoke")
        if end.stateId == SdkSidecarTeamStepDone || end.stateId == SdkSidecarTeamStepFailed {
            KitSheet(heading: title) {
                KitSection {
                    KitPlainText(text: end.refusal?.words ?? sidecarText("other_device_revoked"))
                }
                KitPageNote(end.doesKeyStillAdmit ? sidecarText("team_remove_key_admits") : nil)
            } foot: {
                TeamDone { controller?.close(end) }
            }
            .presentationDetents([.medium, .large])
        } else {
            let isSending = end.stateId == SdkSidecarTeamStepSending
            SidecarQuestion(
                title: title,
                message: sidecarText(end.isKey ? "team_auth_key_end_effect" : "team_oauth_client_end_effect"),
                confirm: KitAction(label: title, isDanger: true) { controller?.confirm(end) },
                isBusy: isSending,
                onCancel: { controller?.close(end) }
            )
            .interactiveDismissDisabled(isSending)
        }
    }
}
