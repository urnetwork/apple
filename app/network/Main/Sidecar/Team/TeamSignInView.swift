//
//  TeamSignInView.swift
//  URnetwork
//
//  How the Team's people sign in (DESIGN-UI TM8): its identity provider,
//  whether they must use it, and the directory sync.
//

import SwiftUI
import URnetworkSdk

struct TeamSignInView: View {
    var body: some View {
        SidecarScreen(pageId: "", open: TeamSignInController.init) { screen, controller in
            TeamSignInPage(screen: screen ?? TeamSignInScreen(), controller: controller)
        }
    }
}

private struct TeamSignInPage: View {
    let screen: TeamSignInScreen
    let controller: TeamSignInController?

    var body: some View {
        KitScreen(title: sidecarText("team_identity_provider")) {
            KitRead(
                shown: screen.shown, words: TeamWords.read(screen.shown), skeletonCount: 2,
                onRetry: { controller?.refresh() }
            ) {
                providers
                if let isSyncOn = screen.isSyncOn {
                    sync(isOn: isSyncOn)
                }
            }
        }
        .kitFoot(isShown: canConnect) {
            TeamFoot(
                note: TeamWords.reason(screen.changeReasonId),
                action: KitAction(
                    label: sidecarText("team_provider_connect"),
                    isEnabled: screen.changeReasonId.isEmpty && controller != nil
                ) { controller?.openConnect() }
            )
        }
        .sidecarSheet(screen.form, id: { "\($0.id)" }, onClose: { screen.form.map { controller?.close($0) } }) { form in
            TeamProviderSheet(form: form, controller: controller)
        }
        .sidecarSheet(screen.sync, id: { "\($0.id)" }, onClose: { screen.sync.map { controller?.close($0) } }) { sync in
            TeamSyncSheet(sync: sync, controller: controller)
        }
    }

    private var canConnect: Bool {
        screen.shown.body == .content && screen.providers.isEmpty && screen.changeReasonId != SdkSidecarTeamNotRole
    }

    private var providers: some View {
        KitSection(note: sidecarText("team_provider_note")) {
            KitGroup {
                if screen.providers.isEmpty {
                    KitRow(title: sidecarText("team_provider_none"))
                }
                ForEach(screen.providers) { provider in
                    KitRow(
                        title: sidecarAddress(provider.issuer),
                        supporting: KitRules.facts([
                            sidecarAddress(provider.clientId),
                            screen.isRequired == true ? sidecarText("team_provider_required") : nil,
                        ]),
                        isWhole: true
                    )
                }
            }
        }
    }

    private func sync(isOn: Bool) -> some View {
        KitSection(title: sidecarText("team_sync")) {
            KitGroup {
                KitRow(
                    title: isOn ? String(localized: "On") : String(localized: "Off"),
                    supporting: isOn && !screen.syncUrl.isEmpty ? sidecarAddress(screen.syncUrl) : nil,
                    end: isOn && !screen.syncUrl.isEmpty
                        ? .act(KitAction(label: String(localized: "Copy")) { KitCopy.copy(screen.syncUrl) })
                        : .none,
                    isWhole: true
                )
                if screen.changeReasonId.isEmpty {
                    KitRow(title: sidecarText("team_sync_new_token"), end: .go(), action: { controller?.askNewToken() })
                    if isOn {
                        KitRow(title: sidecarText("team_sync_turn_off"), end: .go(), action: { controller?.askTurnOff() })
                    }
                }
            }
        }
    }
}

private struct TeamProviderSheet: View {
    let form: TeamSignInScreen.Form
    let controller: TeamSignInController?

    @State private var issuer: String
    @State private var clientId: String
    /// in this field alone, and gone with it
    @State private var secret = ""

    init(form: TeamSignInScreen.Form, controller: TeamSignInController?) {
        self.form = form
        self.controller = controller
        _issuer = State(initialValue: form.issuer)
        _clientId = State(initialValue: form.clientId)
    }

    var body: some View {
        KitSheet(heading: sidecarText("team_provider_connect")) {
            fields
                .disabled(form.isSending || form.isOver)
            KitPageNote(TeamWords.reason(form.sendReasonId))
            KitOutcome(form.refusal?.words)
        } foot: {
            if form.isOver {
                TeamDone { controller?.close(form) }
            } else {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !form.isSending) {
                        controller?.close(form)
                    },
                    primary: KitAction(label: String(localized: "Connect"), isEnabled: form.canSend) {
                        controller?.connect(form)
                    },
                    isBusy: form.isSending
                )
            }
        }
        .interactiveDismissDisabled(form.isSending)
        .onChange(of: issuer) { controller?.set(form, issuer: $0) }
        .onChange(of: clientId) { controller?.set(form, clientId: $0) }
        .onChange(of: secret) { controller?.set(form, clientSecret: $0) }
        .onChange(of: form.hasSecret) { hasSecret in
            // the controller let go of it, as after a refusal, or once the
            // person had left the app: it is typed again
            if !hasSecret {
                secret = ""
            }
        }
        .onAppear {
            // a resize built the field anew, and an empty one sends nothing
            if form.hasSecret, secret.isEmpty {
                controller?.set(form, clientSecret: "")
            }
        }
    }

    @ViewBuilder
    private var fields: some View {
        KitSection {
            TeamField(
                label: sidecarText("team_provider_issuer"),
                text: $issuer,
                kind: .address,
                error: TeamWords.field(form.issuerErrorId),
                isEnabled: !form.isSending && !form.isOver,
                onLeave: { controller?.leaveIssuer(form) }
            )
        }
        KitSection {
            TeamField(
                label: String(localized: "Client ID"),
                text: $clientId,
                kind: .address,
                isEnabled: !form.isSending && !form.isOver
            )
        }
        KitSection {
            KitChoice(
                label: sidecarText("team_identity_provider"),
                options: form.auths.map { KitOption(id: $0, label: Self.auth($0)) },
                selected: form.authId,
                onSelect: { controller?.set(form, authId: $0) }
            )
        }
        if form.needsSecret {
            KitSection {
                TeamField(
                    label: sidecarText("team_auth_client_secret"),
                    text: $secret,
                    kind: .secret,
                    isEnabled: !form.isSending && !form.isOver
                )
            }
        }
    }

    private static func auth(_ id: String) -> String {
        id == SdkSidecarTeamAuthPrivateKeyJwt
            ? sidecarText("team_auth_private_key")
            : sidecarText("team_auth_client_secret")
    }
}

/// A new token or the sync turned off: asked once, then the token to copy or
/// what went wrong.
private struct TeamSyncSheet: View {
    let sync: TeamSignInScreen.SyncChange
    let controller: TeamSignInController?

    private var title: String {
        sidecarText(sync.isNewToken ? "team_sync_new_token" : "team_sync_turn_off")
    }

    var body: some View {
        if sync.stateId == SdkSidecarTeamStepDone || sync.stateId == SdkSidecarTeamStepFailed {
            result
        } else {
            let isSending = sync.stateId == SdkSidecarTeamStepSending
            SidecarQuestion(
                title: title,
                message: sidecarText(effectWordsId),
                confirm: KitAction(
                    label: sync.isNewToken ? String(localized: "Create") : title,
                    isDanger: !sync.isNewToken || sync.endsToken
                ) { controller?.confirm(sync) },
                isBusy: isSending,
                onCancel: { controller?.close(sync) }
            )
            .interactiveDismissDisabled(isSending)
        }
    }

    private var effectWordsId: String {
        guard sync.isNewToken else { return "team_sync_turn_off_effect" }
        return sync.endsToken ? "team_sync_new_token_effect" : "team_secret_once"
    }

    private var result: some View {
        KitSheet(heading: title) {
            KitOutcome(sync.refusal?.words)
            if let secret = sync.secret {
                KitSection(note: sidecarText("team_secret_once")) {
                    TeamCopySecret(secret: secret)
                }
                if !sync.url.isEmpty {
                    KitSection {
                        KitGroup {
                            KitRow(
                                title: sidecarAddress(sync.url),
                                end: .act(KitAction(label: String(localized: "Copy")) { KitCopy.copy(sync.url) }),
                                isWhole: true
                            )
                        }
                    }
                }
            } else if sync.refusal == nil {
                KitSection {
                    KitPlainText(text: String(localized: "Off"))
                }
            }
        } foot: {
            TeamDone { controller?.close(sync) }
        }
        .presentationDetents([.medium, .large])
        // the token is given here alone, so only Done takes it away
        .interactiveDismissDisabled(sync.secret != nil)
    }
}
