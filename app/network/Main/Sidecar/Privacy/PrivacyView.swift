//
//  PrivacyView.swift
//  URnetwork
//
//  Settings > Privacy (DESIGN-UI T40, T41): the secrets that were found in
//  runs, and the ones that the person saved.
//

import SwiftUI
import URnetworkSdk

struct PrivacyView: View {
    var body: some View {
        SidecarDetailScreen(
            open: PrivacyController.init,
            // an entry or a saved secret, by its key
            detailId: { screen, openKey in
                let isHere = screen.entries.contains { $0.id == openKey } || screen.saved.contains { $0.id == openKey }
                return isHere ? openKey : nil
            }
        ) { screen, controller, open in
            PrivacyList(screen: screen ?? PrivacyScreen(), controller: controller) { open($0) }
        } detail: { screen, openKey, controller in
            if let entry = screen.entries.first(where: { $0.id == openKey }) {
                PrivacyEntryPage(entry: entry, screen: screen, controller: controller)
            } else if let secret = screen.saved.first(where: { $0.id == openKey }) {
                SavedSecretPage(secret: secret, screen: screen, controller: controller)
            }
        }
    }
}

private struct PrivacyList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: PrivacyScreen
    let controller: PrivacyController?
    let onOpen: (String) -> Void

    var body: some View {
        KitScreen(title: sidecarText("private_title")) {
            // what is still to be done, in full: an earlier copy is never said
            // to be gone
            KitPageNote(screen.leavesCommits ? sidecarText("private_commits") : nil)
            KitPageNote(screen.isDeviceOnly ? sidecarText("private_local") : nil)
            KitPageNote(screen.isRewritePending ? sidecarText("private_copies") : nil)
            KitPageNote(screen.isRescanPending ? sidecarText("private_rescan") : nil)
            KitPageNote(screen.isTeamDeliveryPending ? sidecarText("private_team_pending") : nil)
            // the device's prompt for its key stops the page for a moment, and
            // what is read again then leaves the key's question open
            if SidecarPresenceKeys.isSupported {
                ApprovalKeySection()
            }
            if screen.isLoading {
                KitSection { KitSkeleton(count: 4) }
            } else {
                found
                saved
            }
        }
    }

    private var found: some View {
        KitSection(title: sidecarText("private_redacted")) {
            if screen.areEntriesUnavailable {
                unavailable
            } else if screen.entries.isEmpty {
                KitMessage(text: sidecarText("private_none"), isInCard: true)
            } else {
                KitRows(rows: screen.entries) { entry in
                    KitRow(
                        title: KitRules.facts([PrivacyWords.name(entry), entry.tail]) ?? "",
                        supporting: KitRules.facts([entry.place, entry.run, entry.foundAt.map { sidecarWhen($0) }]),
                        end: end(entry),
                        isSelected: entry.id == besideId,
                        action: { onOpen(entry.id) }
                    )
                }
            }
        }
    }

    private var saved: some View {
        KitSection(title: sidecarText("private_saved")) {
            if screen.isSavedUnavailable {
                unavailable
            } else if screen.saved.isEmpty {
                KitMessage(text: sidecarText("private_saved_none"), isInCard: true)
            } else {
                KitRows(rows: screen.saved) { secret in
                    KitRow(
                        title: secret.label,
                        supporting: sidecarAddress(secret.destination),
                        end: .go(),
                        isSelected: secret.id == besideId,
                        action: { onOpen(secret.id) }
                    )
                }
            }
        }
    }

    private var unavailable: some View {
        KitMessage(
            text: sidecarText("sidecar_state_unavailable"),
            action: KitAction(label: String(localized: "Retry"), isEnabled: !screen.isBusy) { controller?.refresh() },
            isInCard: true
        )
    }

    private func end(_ entry: PrivacyScreen.Entry) -> KitEnd {
        if entry.isQuestion {
            return .chip(sidecarText("other_device_review"), .caution)
        }
        return .go(entry.isKept ? sidecarText("private_kept") : nil)
    }
}

/// One secret that was found: where, who may have a copy, and the decision.
private struct PrivacyEntryPage: View {
    let entry: PrivacyScreen.Entry
    let screen: PrivacyScreen
    let controller: PrivacyController?

    var body: some View {
        KitScreen(
            title: PrivacyWords.name(entry),
            menu: entry.canRedactAll
                ? [KitAction(label: sidecarText("private_redact_all")) { decide(keep: false, all: true) }]
                : []
        ) {
            if entry.isQuestion && entry.isRedactAdvised {
                KitPageNote("\(sidecarText("private_recommended")): \(sidecarText("private_redact"))")
            }
            KitPageNote(entry.leavesCommits ? sidecarText("private_commits") : nil)
            KitSection {
                KitGroup { KitFacts(facts: facts) }
            }
            if !entry.copies.isEmpty {
                KitSection(
                    title: sidecarText("private_recipients"),
                    note: entry.copies.contains(where: \.isExposed) ? sidecarText("private_sent") : nil
                ) {
                    KitGroup {
                        ForEach(Array(entry.copies.enumerated()), id: \.offset) { _, copy in
                            KitRow(
                                title: PrivacyWords.who(copy),
                                supporting: copy.at.map { sidecarWhen($0) },
                                isWhole: true
                            )
                        }
                    }
                }
            }
        }
        .kitFoot(isShown: entry.isQuestion) { foot }
    }

    /// The sdk says which of the two there are; while it is busy, neither.
    @ViewBuilder
    private var foot: some View {
        let keep = KitAction(label: sidecarText("private_keep"), isEnabled: entry.canKeep) { decide(keep: true) }
        let redact = KitAction(label: sidecarText("private_redact"), isEnabled: entry.canRedact) { decide(keep: false) }
        if screen.isBusy || entry.canKeep && entry.canRedact {
            KitButtonPair(secondary: keep, primary: redact, isBusy: screen.isBusy)
        } else if entry.canRedact {
            KitButton(action: redact, weight: .primary, isFullWidth: true)
        } else if entry.canKeep {
            KitButton(action: keep, isFullWidth: true)
        }
    }

    private func decide(keep: Bool, all: Bool = false) {
        controller?.decide(entry, keep: keep, all: all, version: screen.version)
    }

    private var facts: [KitFact] {
        var facts: [KitFact] = []
        if !entry.tail.isEmpty {
            facts.append(KitFact(label: sidecarText("private_ends_with"), value: sidecarAddress(entry.tail)))
        }
        if !entry.maskedContext.isEmpty {
            facts.append(KitFact(label: sidecarText("private_context"), value: entry.maskedContext))
        }
        if !entry.place.isEmpty {
            facts.append(KitFact(label: sidecarText("private_found_in"), value: entry.place))
        }
        if !entry.run.isEmpty {
            facts.append(KitFact(label: sidecarText("bot_wait_holds_run"), value: entry.run))
        }
        if let foundAt = entry.foundAt {
            facts.append(KitFact(label: sidecarText("private_found_at"), value: sidecarWhen(foundAt)))
        }
        if !entry.isQuestion {
            let decision = entry.isKept ? sidecarText("private_kept") : sidecarText("private_redacted")
            facts.append(KitFact(
                label: sidecarText("private_decision"),
                value: KitRules.facts([decision, entry.decidedBy, entry.decidedAt.map { sidecarWhen($0) }]) ?? ""
            ))
        }
        return facts
    }
}

/// A secret the person saved: where it is used, and erasing it.
private struct SavedSecretPage: View {
    let secret: PrivacyScreen.Saved
    let screen: PrivacyScreen
    let controller: PrivacyController?

    @State private var confirmation: KitConfirmation?

    var body: some View {
        KitScreen(title: secret.label) {
            KitSection {
                KitGroup {
                    KitFacts(facts: [
                        KitFact(label: sidecarText("bridge_destination"), value: sidecarAddress(secret.destination)),
                    ])
                }
            }
            KitPageNote(KitRules.facts([
                secret.savedAt.map { sidecarText("private_saved_at", sidecarWhen($0)) },
                secret.usedAt.map { sidecarText("private_used_at", sidecarWhen($0)) },
            ]))
        }
        .kitFoot(isShown: secret.canErase || screen.isBusy) {
            KitButton(
                action: KitAction(
                    label: sidecarText("private_erase"), isDanger: true, isEnabled: secret.canErase, run: ask
                ),
                isFullWidth: true,
                isBusy: screen.isBusy
            )
        }
        .kitConfirmation($confirmation)
    }

    private func ask() {
        // the yes is of the reading the person saw
        let secret = secret
        let version = screen.version
        confirmation = KitConfirmation(
            title: sidecarText("private_erase_check"),
            message: "\(secret.label)\n\(secret.destination)",
            action: KitAction(label: sidecarText("private_erase"), isDanger: true) {
                controller?.erase(secret, version: version)
            }
        )
    }
}

enum PrivacyWords {
    /// Who has a copy, and how they were seen: in words, and beside them the
    /// code of the evidence, which only this page has.
    static func who(_ copy: PrivacyScreen.Copy) -> String {
        KitRules.facts([
            copy.provider,
            copy.model,
            BotRunWords.seen(label: copy.label, isAlone: true),
            ["A1", "A2", "AP"].contains(copy.label) ? copy.label : nil,
        ]) ?? ""
    }

    static func name(_ entry: PrivacyScreen.Entry) -> String {
        entry.kind.isEmpty ? sidecarText("private_secret") : entry.kind
    }
}
