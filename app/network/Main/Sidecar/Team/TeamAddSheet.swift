//
//  TeamAddSheet.swift
//  URnetwork
//
//  The form of one way into the Team: an invitation, a key, an MDM profile or
//  an OAuth client. Once it is made, the sheet gives it once and takes it with
//  it.
//

import SwiftUI
import URnetworkSdk

struct TeamAddSheet: View {
    let form: TeamAddScreen.Form
    let controller: TeamAddController?

    @State private var isCopied = false

    var body: some View {
        KitSheet(heading: TeamWords.way(form.wayId)) {
            if form.isDone {
                TeamMade(form: form) { isCopied = true }
            } else {
                fields
                    .disabled(form.isSending)
                KitPageNote(TeamWords.reason(form.sendReasonId))
                KitOutcome(form.refusal?.words)
            }
        } foot: {
            if form.isDone || form.isUnknown {
                TeamDone { controller?.close(form) }
            } else {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !form.isSending) {
                        controller?.close(form)
                    },
                    primary: KitAction(label: String(localized: "Create"), isEnabled: form.canSend) {
                        controller?.send(form)
                    },
                    isBusy: form.isSending
                )
            }
        }
        // what was made is given here alone, so until it was copied only Done
        // takes it away
        .sheetHeld(form.isSending || form.isDone && form.secret != nil && !isCopied)
    }

    @ViewBuilder
    private var fields: some View {
        switch form.wayId {
        case SdkSidecarTeamWayInvite:
            TeamInviteFields(form: form, controller: controller)
        case SdkSidecarTeamWayOauthClient:
            KitSection {
                KitGroup {
                    ForEach(form.scopes, id: \.self) { scope in
                        KitRow(
                            title: TeamWords.scope(scope),
                            end: .toggle(isOn: form.chosenScopes.contains(scope)) { isChosen in
                                controller?.set(form, scope: scope, isChosen: isChosen)
                            }
                        )
                    }
                }
            }
        default:
            TeamKeyFields(form: form, controller: controller)
        }
    }
}

private struct TeamInviteFields: View {
    let form: TeamAddScreen.Form
    let controller: TeamAddController?

    @State private var email: String

    init(form: TeamAddScreen.Form, controller: TeamAddController?) {
        self.form = form
        self.controller = controller
        _email = State(initialValue: form.email)
    }

    var body: some View {
        KitSection {
            TeamField(
                label: String(localized: "Email"),
                text: $email,
                kind: .address,
                error: TeamWords.field(form.emailErrorId),
                isEnabled: !form.isSending,
                onLeave: { controller?.leaveEmail(form) }
            )
        }
        .onChange(of: email) { controller?.set(form, email: $0) }
        KitSection {
            KitGroup {
                ForEach(form.roles, id: \.self) { role in
                    KitRow(
                        title: TeamWords.role(role),
                        end: .choice(isChosen: role == form.roleId),
                        action: { controller?.set(form, roleId: role) }
                    )
                }
            }
        }
        KitSection(note: sidecarText("team_invite_send")) {
            TeamDays(
                days: form.expireDaysChoices,
                chosen: form.expireDays,
                onChoose: { controller?.set(form, expireDays: $0) }
            )
        }
        KitPageNote(form.isSeatsFull ? sidecarText("team_seats_full") : nil)
    }
}

private struct TeamKeyFields: View {
    let form: TeamAddScreen.Form
    let controller: TeamAddController?

    @State private var name: String
    @State private var uses: String

    init(form: TeamAddScreen.Form, controller: TeamAddController?) {
        self.form = form
        self.controller = controller
        _name = State(initialValue: form.keyName)
        _uses = State(initialValue: String(form.uses))
    }

    var body: some View {
        if form.keyNameReasonId.isEmpty {
            KitSection {
                TeamField(
                    label: sidecarText("team_key_name"),
                    text: $name,
                    kind: .words,
                    error: form.keyNameErrorId.isEmpty ? nil : sidecarText("team_key_name_bad"),
                    isEnabled: !form.isSending
                )
            }
            .onChange(of: name) { controller?.set(form, keyName: $0) }
        }
        role
        // a code is for the one device that reads it
        if form.wayId != SdkSidecarTeamWayQrCode {
            KitSection {
                TeamField(
                    label: sidecarText("settings_approval_uses"),
                    text: $uses,
                    kind: .number,
                    error: TeamWords.field(form.usesErrorId),
                    isEnabled: !form.isSending
                )
            }
            .onChange(of: uses) { controller?.set(form, uses: Int64($0) ?? 0) }
        }
        KitSection {
            TeamDays(
                days: form.expireSecondsChoices.map { $0 / TeamWords.daySeconds },
                chosen: form.expireSeconds / TeamWords.daySeconds,
                onChoose: { controller?.set(form, expireSeconds: $0 * TeamWords.daySeconds) }
            )
        }
        KitSection(note: TeamKeyWords.note(form)) {
            KitGroup {
                KitRow(
                    title: sidecarText("team_key_lets_in"),
                    supporting: TeamKeyWords.preApprovedReason(form.preApprovedReasonId),
                    end: .toggle(isOn: form.isPreApproved) { controller?.set(form, isPreApproved: $0) },
                    isEnabled: form.preApprovedReasonId.isEmpty,
                    isWhole: true
                )
                KitRow(
                    title: sidecarText("team_key_ephemeral"),
                    supporting: sidecarText("team_key_ephemeral_note"),
                    end: .toggle(isOn: form.isEphemeral) { controller?.set(form, isEphemeral: $0) }
                )
            }
        }
    }

    /// Whose its devices are: the person's own, or the Team's with a role.
    private var role: some View {
        KitSection(title: sidecarText("team_key_role"), note: TeamKeyWords.accessReason(form.keyRoleReasonId)) {
            KitGroup {
                KitRow(
                    title: sidecarText("team_key_role_own"),
                    end: .choice(isChosen: form.keyRole == nil),
                    action: { controller?.set(form, keyRole: nil) }
                )
                ForEach(form.keyRoles) { role in
                    KitRow(
                        title: TeamRulesWords.title(role),
                        end: .choice(isChosen: form.keyRole?.id == role.id),
                        action: { controller?.set(form, keyRole: role) }
                    )
                }
            }
        }
    }
}

/// How long it can be used.
private struct TeamDays: View {
    let days: [Int64]
    let chosen: Int64
    let onChoose: (Int64) -> Void

    var body: some View {
        KitChoice(
            label: String(localized: "Expires"),
            options: days.map { KitOption(id: $0, label: TeamWords.days($0)) },
            selected: chosen,
            onSelect: onChoose
        )
    }
}

/// What was made, given once: a code to read, or a thing to copy. The text
/// itself is not drawn.
private struct TeamMade: View {
    let form: TeamAddScreen.Form
    let onCopied: () -> Void

    var body: some View {
        if form.wayId == SdkSidecarTeamWayQrCode, let secret = form.secret {
            TeamCode(secret: secret, name: TeamWords.way(form.wayId))
        }
        if form.isPreApproved {
            KitPageNote(sidecarText("team_key_lets_in_done"))
        }
        KitPageNote(sidecarText("team_secret_once"))
        if !form.clientId.isEmpty {
            KitSection {
                KitGroup {
                    KitRow(
                        title: String(localized: "Client ID"),
                        supporting: sidecarAddress(form.clientId),
                        end: .act(KitAction(label: String(localized: "Copy")) { KitCopy.copy(form.clientId) }),
                        isWhole: true
                    )
                }
            }
        }
        if let secret = form.secret {
            KitSection {
                TeamCopySecret(secret: secret, onCopied: onCopied)
            }
        }
        if form.isNameUnsaved {
            KitPageNote(sidecarText("team_key_name_unsaved"))
        }
    }
}

/// Copies it, marked as a secret.
struct TeamCopySecret: View {
    let secret: TeamSecret
    var onCopied: () -> Void = {}

    var body: some View {
        KitButton(
            action: KitAction(label: String(localized: "Copy")) {
                if KitCopy.copy(secret.text, isSecret: true) {
                    onCopied()
                }
            },
            isFullWidth: true
        )
    }
}

/// The secret as a code for another device's camera. One too long for a code
/// draws none, and is copied.
private struct TeamCode: View {
    let secret: TeamSecret
    let name: String

    @State private var isDrawn = false

    private static let size: CGFloat = 240

    var body: some View {
        KitSection {
            if isDrawn {
                VStack(spacing: KitSpace.s) {
                    ExtenderShareCode(text: secret.text, size: Self.size)
                }
                .frame(maxWidth: .infinity)
                .privacySensitive()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: name))
            }
        }
        .onAppear { isDrawn = extenderShareQrImage(secret.text) != nil }
    }
}
