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
    let open: SidecarAccountOpen

    var body: some View {
        SidecarScreen(pageId: "", open: TeamSignInController.init) { screen, controller in
            TeamSignInPage(screen: screen ?? TeamSignInScreen(), controller: controller, open: open)
        }
    }
}

struct TeamSignInPage: View {
    let screen: TeamSignInScreen
    let controller: TeamSignInController?
    let open: SidecarAccountOpen

    var body: some View {
        KitScreen(title: sidecarText("team_identity_provider")) {
            KitRead(
                shown: screen.shown, words: TeamWords.read(screen.shown), skeletonCount: 2,
                onRetry: { controller?.refresh() }
            ) {
                providers
                if screen.keys.isShown {
                    TeamSignInKeyBlock(keys: screen.keys, failed: failedKey, controller: controller)
                }
                late
                if let isSyncOn = screen.isSyncOn {
                    sync(isOn: isSyncOn)
                }
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("team_groups_row"),
                            supporting: TeamGroupRolesWords.reason(screen.groupsReasonId),
                            end: .go(0 < screen.groupsWaitingCount ? screen.groupsWaitingCount.formatted() : nil),
                            isEnabled: screen.groupsReasonId.isEmpty,
                            isWhole: true,
                            action: { open(.team(.groupRoles)) }
                        )
                    }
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
            // what is asked of the key stands over the form that shows it
            TeamProviderSheet(form: form, keys: screen.keys, failedKey: failedKey, controller: controller)
                .modifier(TeamProviderAsking(change: shownChange, controller: controller))
        }
        .sidecarSheet(screen.sync, id: { "\($0.id)" }, onClose: { screen.sync.map { controller?.close($0) } }) { sync in
            TeamSyncSheet(sync: sync, controller: controller)
        }
        .modifier(TeamProviderAsking(change: screen.form == nil ? shownChange : nil, controller: controller))
        .kitOnChange(of: screen.change?.stateId ?? "") { _ in
            // the switch shows it, so there is nothing to read first
            if let change = screen.change, change.stateId == SdkSidecarTeamStepDone, change.done == nil {
                controller?.close(change)
            }
        }
    }

    /// The change that has something to ask or to say. The Team's first key is
    /// made without a question, and its block says what went wrong.
    private var shownChange: TeamProviderChange? {
        screen.change.flatMap {
            $0.actId == SdkSidecarTeamSignInMakeKey || $0.stateId == SdkSidecarTeamStepDone && $0.done == nil ? nil : $0
        }
    }

    private var failedKey: TeamProviderChange? {
        screen.change.flatMap {
            $0.actId == SdkSidecarTeamSignInMakeKey && $0.stateId == SdkSidecarTeamStepFailed ? $0 : nil
        }
    }

    private var canChange: Bool { screen.changeReasonId.isEmpty && controller != nil }

    private var canConnect: Bool {
        screen.shown.body == .content && screen.providers.isEmpty && screen.changeReasonId != SdkSidecarTeamNotRole
    }

    private var providers: some View {
        KitSection(note: Self.note(screen)) {
            KitGroup {
                if screen.providers.isEmpty {
                    KitRow(title: sidecarText("team_provider_none"))
                }
                ForEach(screen.providers) { provider in
                    KitRow(
                        title: sidecarAddress(provider.issuer),
                        supporting: provider.facts(among: screen.providers.count, isRequired: screen.isRequired == true),
                        isWhole: true
                    )
                    if canChange {
                        if provider.canRenew {
                            KitRow(
                                title: sidecarText("team_provider_renew"), end: .go(),
                                action: { controller?.askRenew(provider) }
                            )
                        }
                        KitRow(
                            title: sidecarText("team_provider_remove"), end: .go(),
                            action: { controller?.askRemove(provider) }
                        )
                    }
                }
                if canChange, !screen.providers.isEmpty, let isRequired = screen.isRequired {
                    KitRow(
                        title: sidecarText("team_provider_require"),
                        end: .toggle(isOn: isRequired) { controller?.askRequire($0) },
                        isWhole: true
                    )
                }
            }
        }
    }

    /// What a provider means, and how long somebody who is turned off there
    /// can still get in. The number is the server's.
    static func note(_ screen: TeamSignInScreen) -> String {
        [
            sidecarText("team_provider_note"),
            screen.accessDays.map { sidecarText("team_provider_days", $0) },
        ].compactMap { $0 }.joined(separator: "\n")
    }

    /// Who is outside since their provider was removed. Its removal lets nobody
    /// in, and nothing here says that everybody is back.
    @ViewBuilder
    private var late: some View {
        if !screen.late.isEmpty {
            KitSection(title: sidecarText("team_late_title"), note: Self.lateNote(screen)) {
                KitPlainText(text: sidecarText("team_late_text"))
                    .padding(.bottom, KitSpace.s)
                KitGroup {
                    ForEach(screen.late) { person in
                        lateRow(person)
                            .privacySensitive()
                    }
                    if screen.lateReasonId.isEmpty {
                        if screen.late.contains(where: \.isChosen) {
                            KitRow(title: sidecarText("team_late_let_in"), end: .go(), action: { controller?.askLetInChosen() })
                        }
                        let count = Self.canLetIn(screen)
                        if 0 < count {
                            KitRow(
                                title: sidecarText("team_late_let_in_all", Int64(count)), end: .go(),
                                action: { controller?.askLetInAll() }
                            )
                        }
                    }
                }
            }
        }
    }

    private func lateRow(_ person: TeamLatePerson) -> some View {
        let isOpen = screen.lateReasonId.isEmpty && person.reasonId.isEmpty
        let reason = screen.lateReasonId.isEmpty ? TeamWords.reason(person.reasonId) : nil
        return KitRow(
            title: TeamWords.person(person.email),
            supporting: KitRules.facts(person.facts + [reason]),
            end: isOpen ? .toggle(isOn: person.isChosen) { controller?.choose(person, isChosen: $0) } : .none,
            isWhole: true
        )
    }

    /// The rows with a switch, which is whom "all" lets in.
    static func canLetIn(_ screen: TeamSignInScreen) -> Int {
        guard screen.lateReasonId.isEmpty else { return 0 }
        return screen.late.filter(\.reasonId.isEmpty).count
    }

    static func lateNote(_ screen: TeamSignInScreen) -> String? {
        let lines = [
            TeamWords.reason(screen.lateReasonId),
            screen.hasMoreLate ? sidecarText("team_late_more") : nil,
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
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

/// The question of a change, and what came of it.
private struct TeamProviderAsking: ViewModifier {
    let change: TeamProviderChange?
    let controller: TeamSignInController?

    func body(content: Content) -> some View {
        content
            .sidecarSheet(change, id: { "\($0.id)" }, onClose: { change.map { controller?.close($0) } }) { change in
                TeamProviderChangeSheet(
                    change: change,
                    setSecret: { controller?.set(change, clientSecret: $0) },
                    confirm: { controller?.confirm(change) },
                    close: { controller?.close(change) }
                )
            }
    }
}

private struct TeamProviderSheet: View {
    let form: TeamSignInScreen.Form
    let keys: TeamSignInKeys
    let failedKey: TeamProviderChange?
    let controller: TeamSignInController?

    @State private var issuer: String
    @State private var clientId: String
    /// in this field alone, and gone with it
    @State private var secret = ""

    init(
        form: TeamSignInScreen.Form, keys: TeamSignInKeys, failedKey: TeamProviderChange?,
        controller: TeamSignInController?
    ) {
        self.form = form
        self.keys = keys
        self.failedKey = failedKey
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
        if form.needsKey {
            TeamSignInKeyBlock(keys: keys, failed: failedKey, controller: controller)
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

    @State private var isCopied = false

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
                    TeamCopySecret(secret: secret) { isCopied = true }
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
        // the token is given here alone, so until it was copied only Done takes
        // it away
        .sheetHeld(sync.secret != nil && !isCopied)
    }
}
