//
//  TeamAuditView.swift
//  URnetwork
//
//  The Team's audit log (DESIGN-UI TM1): what was done, by whom and to what,
//  newest first under its days. An event opens all that the log holds of it.
//

import SwiftUI
import URnetworkSdk

struct TeamAuditView: View {
    let open: SidecarAccountOpen

    var body: some View {
        SidecarScreen(open: TeamAuditController.init) { screen, controller in
            TeamAuditPage(screen: screen ?? TeamAuditScreen(), controller: controller, open: open)
        }
    }
}

private struct TeamAuditPage: View {
    let screen: TeamAuditScreen
    let controller: TeamAuditController?
    let open: SidecarAccountOpen

    @State private var event: TeamAuditScreen.Event?

    var body: some View {
        let words = TeamWords.read(screen.shown, empty: sidecarText("compute_breakdown_empty"))
        KitWindowList(
            rows: screen.events,
            newest: .first,
            failed: words.failed,
            group: { BurnerDay.title(screen.days[$0.id] ?? "") },
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) },
            tail: screen.decidedShown.map { shown in
                AnyView(TeamAuditDecidedSection(shown: shown, rows: screen.decided, controller: controller))
            }
        ) { event in
            KitRow(
                title: TeamAuditWords.title(of: event),
                supporting: KitRules.facts([
                    TeamAuditWords.actor(event.actor),
                    event.isTargetShown ? TeamAuditWords.party(event.target) : nil,
                    event.isResultTold || event.resultId.isEmpty ? nil : sidecarAddress(event.resultId),
                ]),
                end: .value(TeamAuditWords.time(event.at, day: screen.days[event.id] ?? "")),
                action: { self.event = event }
            )
            .privacySensitive()
        } head: {
            KitRead(shown: screen.shown, words: words, skeletonCount: 6, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(
            title: sidecarText("team_audit_log"),
            menu: screen.webhooksShown == nil
                ? []
                : [KitAction(label: sidecarText("team_webhooks")) { open(.team(.webhooks)) }]
        )
        .sidecarSheet(event, id: { $0.id }, onClose: { event = nil }) { event in
            TeamAuditEventSheet(event: event, onDone: { self.event = nil })
        }
    }
}

/// What the log that this device joined, shortened, decided by itself. It is
/// no alarm.
private struct TeamAuditDecidedSection: View {
    let shown: KitShown
    let rows: [TeamAuditScreen.Decided]
    let controller: TeamAuditController?

    var body: some View {
        KitSection(
            title: sidecarText("team_audit_decided_title"), note: sidecarText("team_audit_decided_line")
        ) {
            KitRead(
                shown: shown,
                words: TeamWords.read(shown, empty: sidecarText("compute_breakdown_empty")),
                skeletonCount: 2,
                isInCard: true,
                onRetry: { controller?.refresh() }
            ) {
                KitGroup {
                    ForEach(rows) { row in
                        KitRow(
                            title: TeamAuditDecidedWords.title(row),
                            supporting: TeamAuditDecidedWords.lines(row),
                            isWhole: true
                        )
                    }
                }
            }
        }
        .privacySensitive()
    }
}

/// All that the log holds of an event: whole ids, and the server's own words,
/// which an export has too.
private struct TeamAuditEventSheet: View {
    let event: TeamAuditScreen.Event
    let onDone: () -> Void

    var body: some View {
        KitSheet(heading: TeamAuditWords.title(of: event)) {
            KitPageNote(event.at.formatted(date: .abbreviated, time: .standard))
            KitSection {
                KitGroup { KitFacts(facts: facts) }
            }
            .textSelection(.enabled)
        } foot: {
            TeamDone(run: onDone)
        }
        .presentationDetents([.medium, .large])
        .privacySensitive()
    }

    private var facts: [KitFact] {
        [
            (sidecarText("team_audit_event"), sidecarAddress(event.actionId)),
            (sidecarText("team_audit_by"), Self.whole(event.actor)),
            (sidecarText("team_audit_target"), Self.whole(event.target)),
            (sidecarText("team_audit_result"), sidecarAddress(event.resultId)),
        ]
        .filter { !$0.1.isEmpty }
        .map { KitFact(label: $0.0, value: $0.1) }
    }

    /// The address, the kind and the whole id, each where there is one.
    private static func whole(_ party: TeamAuditScreen.Party) -> String {
        [party.email, party.kindId, party.id].filter { !$0.isEmpty }.map(sidecarAddress).joined(separator: "\n")
    }
}

/// Where the log is sent, for an Owner.
struct TeamWebhooksView: View {
    var body: some View {
        // its signing key is given once
        SidecarScreen(pageId: "webhooks", open: TeamAuditController.init) { screen, controller in
            TeamWebhooksPage(screen: screen ?? TeamAuditScreen(), controller: controller)
        }
    }
}

private struct TeamWebhooksPage: View {
    let screen: TeamAuditScreen
    let controller: TeamAuditController?

    var body: some View {
        // nil once the page was read: the person isn't its Owner any more
        let shown = screen.webhooksShown ?? screen.shown
        KitScreen(title: sidecarText("team_webhooks")) {
            KitRead(
                shown: shown,
                words: TeamWords.read(shown, empty: sidecarText("compute_breakdown_empty")),
                skeletonCount: 2,
                onRetry: { controller?.refresh() }
            ) {
                if screen.webhooksShown == nil {
                    KitMessage(text: sidecarText("team_reason_role"))
                }
                KitSection {
                    KitGroup {
                        ForEach(screen.webhooks) { webhook in
                            KitRow(
                                title: sidecarAddress(webhook.url),
                                // "since 3 hr. ago" is no language's: a date
                                supporting: webhook.failingSince.map {
                                    sidecarText(
                                        "team_webhook_failing", $0.formatted(date: .abbreviated, time: .shortened)
                                    )
                                },
                                end: screen.webhooksReasonId.isEmpty
                                    ? .act(KitAction(label: String(localized: "Remove"), isDanger: true) {
                                        controller?.askRemoval(webhook)
                                    })
                                    : .none,
                                isWhole: true
                            )
                        }
                    }
                }
            }
        }
        .privacySensitive()
        .kitFoot(isShown: screen.webhooksShown != nil) {
            TeamFoot(
                note: TeamWords.reason(screen.webhooksReasonId),
                action: KitAction(
                    label: sidecarText("team_webhook_add"),
                    isEnabled: screen.webhooksReasonId.isEmpty && !screen.isWebhooksFull && controller != nil
                ) { controller?.openAddWebhook() }
            )
        }
        .sidecarSheet(open, id: { "\($0.id)" }, onClose: { open.map { controller?.close($0) } }) { change in
            if change.isRemoval {
                TeamWebhookRemovalSheet(change: change, controller: controller)
            } else {
                TeamWebhookSheet(change: change, controller: controller)
            }
        }
    }

    /// A removal that is done says so by the list.
    private var open: TeamAuditScreen.Change? {
        screen.change.flatMap { $0.isRemoval && $0.stateId == SdkSidecarTeamStepDone ? nil : $0 }
    }
}

private struct TeamWebhookRemovalSheet: View {
    let change: TeamAuditScreen.Change
    let controller: TeamAuditController?

    var body: some View {
        let title = sidecarText("models_remove_title", sidecarAddress(change.url))
        if let refusal = change.refusal {
            KitSheet(heading: title) {
                KitSection { KitPlainText(text: refusal.words) }
            } foot: {
                TeamDone { controller?.close(change) }
            }
            .presentationDetents([.medium, .large])
        } else {
            SidecarQuestion(
                title: title,
                message: sidecarText("team_webhook_remove_effect"),
                confirm: KitAction(label: String(localized: "Remove"), isDanger: true) { controller?.confirm(change) },
                isBusy: change.isSending,
                onCancel: { controller?.close(change) }
            )
            .sheetWaits(change.isSending)
        }
    }
}

/// A webhook's address, and then the key it signs each event with, to copy.
private struct TeamWebhookSheet: View {
    let change: TeamAuditScreen.Change
    let controller: TeamAuditController?

    @State private var url: String
    @State private var isCopied = false

    init(change: TeamAuditScreen.Change, controller: TeamAuditController?) {
        self.change = change
        self.controller = controller
        _url = State(initialValue: change.url)
    }

    var body: some View {
        KitSheet(heading: sidecarText("team_webhook_add")) {
            if let secret = change.secret {
                KitSection(title: String(localized: "Secret"), note: sidecarText("team_secret_once")) {
                    TeamCopySecret(secret: secret) { isCopied = true }
                }
            } else {
                KitSection {
                    TeamField(
                        label: sidecarText("burner_address_label"),
                        text: $url,
                        kind: .address,
                        error: TeamWords.field(change.urlErrorId),
                        isEnabled: !change.isSending && !change.isOver,
                        onLeave: { controller?.leaveUrl(change) }
                    )
                }
                .onChange(of: url) { controller?.set(change, url: $0) }
                KitPageNote(TeamWords.reason(change.sendReasonId))
                KitOutcome(change.refusal?.words)
            }
        } foot: {
            if change.isOver {
                TeamDone { controller?.close(change) }
            } else {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !change.isSending) {
                        controller?.close(change)
                    },
                    primary: KitAction(label: sidecarText("add"), isEnabled: change.canSend) {
                        controller?.confirm(change)
                    },
                    isBusy: change.isSending
                )
            }
        }
        .presentationDetents([.medium, .large])
        // the key is given here alone, so until it was copied only Done takes
        // it away
        .sheetHeld(change.isSending || change.secret != nil && !isCopied)
    }
}
