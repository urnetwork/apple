//
//  TeamProviderChange.swift
//  URnetwork
//
//  A change of a Team's connected identity provider, as Team > Identity
//  provider asks for it and an Owner's repair of the sign-in does (sdk
//  sidecar_team_sign_in_changes.go): a new client secret, its removal, whether
//  everyone signs in through it, and people let back in.
//

import SwiftUI
import URnetworkSdk

/// A connected provider. It has no secret.
struct TeamProvider: Identifiable, Equatable {
    let id: String
    let issuer: String
    let clientId: String
    /// sign-ins go to it, for a Team with several
    let isUsed: Bool
    /// it has a client secret, which an Owner can renew
    let canRenew: Bool

    static func all(_ list: SdkSidecarTeamProviderRowList?) -> [TeamProvider] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            .init(id: $0.id_, issuer: $0.issuer, clientId: $0.clientId, isUsed: $0.used, canRenew: $0.canRenew)
        }
    }

    /// What its row says under the issuer.
    func facts(among count: Int, isRequired: Bool) -> String? {
        KitRules.facts([
            sidecarAddress(clientId),
            isUsed && 1 < count ? sidecarText("team_provider_used") : nil,
            isRequired ? sidecarText("team_provider_required") : nil,
        ])
    }
}

/// Somebody whose access ended with a provider that the Team removed since.
struct TeamLatePerson: Identifiable, Equatable {
    let id: String
    let email: String
    let roleId: String
    let endedAt: Date?
    var isChosen = false
    /// why this person can't let them in, "" where they can
    var reasonId = ""

    static func all(_ list: SdkSidecarTeamLatePersonList?) -> [TeamLatePerson] {
        sidecarValues(list?.len(), { list?.get($0) }) {
            .init(
                id: $0.memberId,
                email: $0.email,
                roleId: $0.roleId,
                endedAt: sidecarDate(millis: $0.endMillis),
                isChosen: $0.chosen,
                reasonId: $0.reasonId
            )
        }
    }

    /// Their role, and the day their access ended.
    var facts: [String?] {
        [
            TeamWords.role(roleId),
            endedAt.map { sidecarText("team_late_ended", $0.formatted(date: .abbreviated, time: .omitted)) },
        ]
    }
}

struct TeamProviderChange: Identifiable, Equatable {
    let id: Int64
    /// an SdkSidecarTeamSignIn*
    let actId: String
    let stateId: String
    var issuer = ""
    var needsSecret = false
    /// the controller holds the secret that was typed
    var hasSecret = false
    /// it is the Team's only provider, which nobody has to use from then on
    var endsRequired = false
    /// what a removal does to the people's access, and did once it is done. Nil
    /// while it is read, and where it can't be known
    var effect: TeamProviderEffect?
    /// a removal is asked about with no effect: who keeps their access isn't known
    var isEffectUnknown = false
    var people: [TeamLatePerson] = []
    var letInCount: Int64 = 0
    /// the key it switches to is new, and the provider may not have it
    var isKeyFresh = false
    var canSend = false
    var refusal: TeamRefusal?

    var isSending: Bool { stateId == SdkSidecarTeamStepSending }
    /// what a removal does is still read, and nothing is agreed to before
    var isChecking: Bool { stateId == SdkSidecarTeamStepChecking }
    /// a removal that ended without one: the person opens it again
    var isRemovalRefused: Bool {
        actId == SdkSidecarTeamSignInRemove && stateId == SdkSidecarTeamStepFailed && !canSend
    }
    /// it is done, or it may be: it is never sent again
    var isOver: Bool { stateId == SdkSidecarTeamStepDone || refusal?.id == SdkSidecarTeamErrorUnknown }

    var title: String {
        switch actId {
        case SdkSidecarTeamSignInRenew: return sidecarText("team_provider_renew")
        case SdkSidecarTeamSignInRemove: return sidecarText("team_provider_remove_title", sidecarName(issuer))
        case SdkSidecarTeamSignInRequire: return sidecarText("team_provider_require_title")
        case SdkSidecarTeamSignInNotRequire: return sidecarText("team_provider_not_require_title")
        case SdkSidecarTeamSignInReadmit: return sidecarText("team_late_confirm")
        case SdkSidecarTeamSignInNewKey: return sidecarText("team_key_new_title")
        case SdkSidecarTeamSignInUseKey: return sidecarText("team_key_use_title")
        default: return ""
        }
    }

    /// What it does, for the person to read before they agree.
    var effects: [String] {
        switch actId {
        case SdkSidecarTeamSignInRenew:
            return [sidecarText("team_provider_renew_text")]
        case SdkSidecarTeamSignInRemove:
            return [sidecarText("team_provider_remove_effect")]
                + (endsRequired ? [sidecarText("team_provider_remove_ends_required")] : [])
                + (isEffectUnknown ? [sidecarText("team_provider_remove_effect_unknown")] : [])
        case SdkSidecarTeamSignInRequire:
            return [sidecarText("team_provider_require_effect")]
        case SdkSidecarTeamSignInNotRequire:
            return [sidecarText("team_provider_not_require_effect")]
        case SdkSidecarTeamSignInReadmit:
            return [sidecarText("team_late_effect")]
        case SdkSidecarTeamSignInNewKey:
            return [sidecarText("team_key_new_text")]
        case SdkSidecarTeamSignInUseKey:
            return [sidecarText("team_key_use_text")] + (isKeyFresh ? [sidecarText("team_key_use_fresh")] : [])
        default:
            return []
        }
    }

    /// What the person agrees to: the names too, where it lets somebody in or
    /// leaves an access open.
    var asked: [String] {
        [title] + effects + (effect?.asked ?? []) + people.map(\.id)
    }

    /// Nil for an act that this app doesn't know, which it never sends.
    var act: String? {
        switch actId {
        case SdkSidecarTeamSignInRenew: return String(localized: "Save")
        case SdkSidecarTeamSignInRemove: return sidecarText("team_provider_remove")
        case SdkSidecarTeamSignInRequire: return sidecarText("team_provider_require")
        case SdkSidecarTeamSignInNotRequire: return String(localized: "Continue")
        case SdkSidecarTeamSignInReadmit: return sidecarText("team_late_let_in")
        case SdkSidecarTeamSignInNewKey: return sidecarText("team_key_new")
        case SdkSidecarTeamSignInUseKey: return sidecarText("team_key_use")
        default: return nil
        }
    }

    /// What was done; nil where the page under it shows that itself.
    var done: String? {
        guard stateId == SdkSidecarTeamStepDone else { return nil }
        switch actId {
        case SdkSidecarTeamSignInRenew: return sidecarText("team_provider_renewed")
        case SdkSidecarTeamSignInRemove: return sidecarText("team_provider_removed")
        case SdkSidecarTeamSignInReadmit: return sidecarText("team_late_done", letInCount)
        case SdkSidecarTeamSignInNewKey: return sidecarText("team_key_new_done")
        case SdkSidecarTeamSignInUseKey: return sidecarText("team_key_use_done")
        default: return nil
        }
    }

    var refusalWords: String? {
        guard let refusal else { return nil }
        switch refusal.id {
        case SdkSidecarTeamErrorOwnSignInFirst: return sidecarText("team_provider_error_own_sign_in")
        case SdkSidecarTeamErrorProviderGone, SdkSidecarTeamErrorNoProvider: return sidecarText("team_provider_error_gone")
        case SdkSidecarTeamErrorKeyGone: return sidecarText("team_key_error_gone")
        case SdkSidecarTeamErrorKeyWaits: return sidecarText("team_key_error_waits")
        case SdkTeamRepairErrorUsed: return sidecarText("team_repair_used")
        case SdkTeamRepairErrorOtherOwner: return sidecarText("team_repair_other_owner")
        default: return refusal.words
        }
    }
}

extension TeamProviderChange {
    init(_ change: SdkSidecarTeamSignInChange) {
        self.init(
            id: change.id_,
            actId: change.actId,
            stateId: change.stateId,
            issuer: change.issuer,
            needsSecret: change.needsSecret,
            hasSecret: change.hasSecret,
            endsRequired: change.endsRequired,
            effect: change.effect.map { TeamProviderEffect($0) },
            isEffectUnknown: change.effectUnknown,
            people: TeamLatePerson.all(change.people),
            letInCount: change.letInCount,
            isKeyFresh: change.keyFresh,
            canSend: change.canSend,
            refusal: TeamRefusal(id: change.errorId, message: change.errorMessage)
        )
    }
}

/// The change asked, then what came of it. The new secret is typed for the
/// controller alone.
struct TeamProviderChangeSheet: View {
    let change: TeamProviderChange
    let setSecret: (String) -> Void
    let confirm: () -> Void
    let close: () -> Void

    /// in this field alone, and gone with it
    @State private var secret = ""

    var body: some View {
        KitSheet(heading: change.title, request: request) {
            if let done = change.done {
                KitSection { KitPlainText(text: done) }
                if let effect = change.effect {
                    TeamProviderEffectRows(effect: effect)
                }
            } else {
                ForEach(change.effects, id: \.self) { effect in
                    KitSection { KitPlainText(text: effect) }
                }
                if let effect = change.effect {
                    TeamProviderEffectRows(effect: effect)
                } else if change.isChecking {
                    KitSection { KitSkeleton(count: 1) }
                }
                if !change.people.isEmpty {
                    KitSection {
                        KitGroup {
                            ForEach(change.people) { person in
                                KitRow(
                                    title: TeamWords.person(person.email),
                                    supporting: KitRules.facts(person.facts),
                                    isWhole: true
                                )
                                .privacySensitive()
                            }
                        }
                    }
                }
                if change.needsSecret, !change.isOver {
                    KitSection {
                        TeamField(
                            label: sidecarText("team_auth_client_secret"),
                            text: $secret,
                            kind: .secret,
                            isEnabled: !change.isSending
                        )
                    }
                }
                KitOutcome(change.refusalWords)
            }
        } foot: {
            if change.isOver {
                TeamDone(run: close)
            } else if change.isRemovalRefused {
                KitButton(
                    action: KitAction(label: String(localized: "Cancel"), run: close),
                    weight: .secondary, isFullWidth: true
                )
            } else {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !change.isSending, run: close),
                    primary: KitAction(
                        label: change.act ?? "",
                        isDanger: change.actId == SdkSidecarTeamSignInRemove,
                        isEnabled: change.canSend && change.act != nil,
                        needsAll: true,
                        run: confirm
                    ),
                    isBusy: change.isSending || change.isChecking
                )
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(change.isSending)
        .onChange(of: secret) { setSecret($0) }
        .kitOnChange(of: change.hasSecret) { hasSecret in
            // sent, refused, or the person had left the app: it is typed again
            if !hasSecret {
                secret = ""
            }
        }
        .onAppear {
            // a resize built the field anew, and an empty one sends nothing
            if change.hasSecret, secret.isEmpty {
                setSecret("")
            }
        }
    }

    private var request: AnyHashable { AnyHashable(change.asked) }
}
