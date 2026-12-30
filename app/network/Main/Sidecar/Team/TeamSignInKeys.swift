//
//  TeamSignInKeys.swift
//  URnetwork
//
//  The key that a Team signs in to its own identity provider with (DESIGN-UI
//  TM8; sdk sidecar_team_sign_in_keys.go): the server keeps its private half,
//  and the provider reads the public one at an address. On the page, and in the
//  form where the method needs a key.
//

import SwiftUI
import URnetworkSdk

struct TeamSignInKeys: Equatable {
    struct Key: Identifiable, Equatable {
        let id: String
        /// an SdkSidecarTeamKeyUsed, Next or Past
        let stateId: String
        let madeAt: Date?
        /// when an old one can't be read any more
        let endsAt: Date?
        /// the public key as text
        let pem: String
        let canUse: Bool
    }

    /// the page has the block
    var isShown = false
    var url = ""
    /// the one in use first
    var keys: [Key] = []
    var canMake = false
    var isMaking = false
    var canMakeNew = false
    /// why the person can change nothing here, "" where they can
    var reasonId = ""
}

extension TeamSignInKeys {
    init(_ keys: SdkSidecarTeamSignInKeys?) {
        guard let keys else {
            self.init()
            return
        }
        self.init(
            isShown: keys.shown,
            url: keys.url,
            keys: sidecarValues(keys.keys?.len(), { keys.keys?.get($0) }) {
                .init(
                    id: $0.id_, stateId: $0.stateId, madeAt: sidecarDate(millis: $0.madeMillis),
                    endsAt: sidecarDate(millis: $0.endMillis), pem: $0.pem, canUse: $0.canUse
                )
            },
            canMake: keys.canMake,
            isMaking: keys.making,
            canMakeNew: keys.canNew,
            reasonId: keys.reasonId
        )
    }
}

enum TeamSignInKeyWords {
    static func state(_ key: TeamSignInKeys.Key) -> String {
        switch key.stateId {
        case SdkSidecarTeamKeyUsed: return sidecarText("team_key_in_use")
        case SdkSidecarTeamKeyNext: return sidecarText("team_key_next")
        case SdkSidecarTeamKeyPast: return sidecarText("team_key_past", key.endsAt.map { sidecarWhen($0) } ?? "")
        default: return sidecarText("sidecar_state_unavailable")
        }
    }

    static func made(_ key: TeamSignInKeys.Key) -> String? {
        key.madeAt.map { sidecarText("team_key_made", $0.formatted(date: .abbreviated, time: .omitted)) }
    }
}

struct TeamSignInKeyBlock: View {
    let keys: TeamSignInKeys
    /// making the first key failed: it says why here, since it asked nothing
    let failed: TeamProviderChange?
    let controller: TeamSignInController?

    var body: some View {
        KitSection(
            title: sidecarText("team_key_title"),
            note: keys.keys.isEmpty ? sidecarText("team_key_none") : TeamWords.reason(keys.reasonId)
        ) {
            KitGroup {
                if keys.canMake || keys.isMaking {
                    KitRow(
                        title: sidecarText("team_key_make"),
                        end: keys.isMaking ? .busy : .go(),
                        isEnabled: !keys.isMaking && controller != nil,
                        action: { controller?.makeKey() }
                    )
                }
                if !keys.url.isEmpty {
                    KitRow(
                        title: sidecarText("team_key_address"),
                        supporting: sidecarAddress(keys.url),
                        end: .act(KitAction(label: String(localized: "Copy")) { KitCopy.copy(keys.url) }),
                        isWhole: true
                    )
                }
                ForEach(keys.keys) { key in
                    KitRow(
                        title: TeamSignInKeyWords.state(key),
                        supporting: TeamSignInKeyWords.made(key),
                        end: .act(KitAction(label: sidecarText("team_key_copy")) { KitCopy.copy(key.pem) }),
                        isWhole: true
                    )
                    if key.canUse {
                        KitRow(
                            title: sidecarText("team_key_use"), end: .go(), isEnabled: controller != nil,
                            action: { controller?.askUse(key) }
                        )
                    }
                }
                if keys.canMakeNew {
                    KitRow(
                        title: sidecarText("team_key_new"), end: .go(), isEnabled: controller != nil,
                        action: { controller?.askNewKey() }
                    )
                }
            }
        }
        KitPageNote(keys.url.isEmpty ? nil : sidecarText("team_key_address_text"))
        if let failed, let words = failed.refusalWords {
            KitSection {
                KitMessage(
                    text: words, action: KitAction(label: String(localized: "Close")) { controller?.close(failed) },
                    isInCard: true
                )
            }
        }
    }
}
