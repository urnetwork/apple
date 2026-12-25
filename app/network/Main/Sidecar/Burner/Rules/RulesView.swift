//
//  RulesView.swift
//  URnetwork
//
//  Rules (DESIGN-UI D-UI-162, from B18): what a model on the person's own device may do with
//  their mail by itself. One is turned on from the lists that it would leave,
//  each of which can be taken out first.
//

import SwiftUI
import URnetworkSdk

struct RulesView: View {
    let open: SidecarOpen<BurnerRoute>
    /// Settings, Models, where a model for this device is got
    let onModels: () -> Void

    var body: some View {
        SidecarDetailScreen(
            open: RulesController.init,
            detailId: { $0.preview?.id },
            onCloseDetail: { $0.cancelPreview() }
        ) { screen, controller in
            RulesPage(screen: screen, controller: controller, open: open, onModels: onModels)
        } detail: { screen, controller in
            if let preview = screen.preview {
                RulePreviewPage(preview: preview, errorId: screen.errorId, controller: controller)
            }
        }
    }
}

private struct RulesPage: View {
    let screen: RulesScreen?
    let controller: RulesController?
    let open: SidecarOpen<BurnerRoute>
    let onModels: () -> Void

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        KitScreen(title: sidecarText("burner_rules")) {
            if let screen, screen.preview == nil {
                RuleError(errorId: screen.errorId, controller: controller)
            }
            KitRead(
                shown: shown,
                words: burnerReadWords(shown, empty: sidecarText("burner_unavailable")),
                skeletonCount: 2,
                onRetry: { controller?.retry() }
            ) {
                ForEach(screen?.rules ?? []) { rule in
                    if let name = RuleWords.name(rule.ruleId) {
                        self.rule(rule, name: name)
                    }
                }
            }
            .padding(.top, shown.body == .content ? 0 : KitSpace.gap(.block))
        }
    }

    /// Its switch, the lists it would leave or those it left, and what it does
    /// and never does.
    private func rule(_ rule: RulesScreen.Rule, name: String) -> some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: name,
                    supporting: RuleWords.today(rule),
                    // turning it on asks first, with the lists it would leave
                    end: rule.isWorking ? .busy : .toggle(isOn: rule.isOn) { isOn in
                        isOn ? controller?.preview(rule) : controller?.turnOff(rule)
                    },
                    isEnabled: controller != nil && (rule.isOn ? rule.canTurnOff : rule.canTurnOn),
                    isWhole: true
                )
                if !rule.isOn, rule.canTurnOn {
                    // what the switch opens too, for one who only wants to look
                    KitRow(
                        title: sidecarText("burner_rule_see_lists"), end: .go(),
                        isEnabled: controller != nil && !rule.isWorking
                    ) { controller?.preview(rule) }
                }
                if 0 < rule.doneCount {
                    KitRow(title: sidecarText("burner_rule_done", rule.doneCount), end: .go()) {
                        open(.blocked(filter: SdkSidecarMailBlockedFilterRule))
                    }
                }
                if rule.canGetModel {
                    KitRow(title: sidecarText("burner_rule_get_model"), end: .go(), action: onModels)
                }
            }
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if let words = RuleWords.notHere(rule) {
                    KitNote(text: words)
                    if !rule.isOn, rule.notHereId == SdkSidecarMailRuleModelUnread {
                        KitButton(
                            action: KitAction(label: String(localized: "Try again")) { controller?.retry() },
                            weight: .text
                        )
                    }
                }
                KitNote(text: sidecarText(
                    "burner_rule_unopened_lists_line", rule.messageMinCount, rule.windowDays, rule.dayMaxCount
                ))
                KitNote(text: sidecarText("burner_rule_private"))
                KitNote(text: sidecarText("burner_rule_never"))
            }
            .padding(.top, KitSpace.s)
        }
    }
}

/// The lists it would leave, and then the one press that turns it on.
private struct RulePreviewPage: View {
    let preview: RulesScreen.Preview
    let errorId: String
    let controller: RulesController?

    var body: some View {
        KitScreen(title: sidecarText("burner_rule_preview_title")) {
            RuleError(errorId: errorId, controller: controller)
            KitPageNote(sidecarText("burner_rule_preview_line"))
            if preview.checkedCount < preview.toCheckCount {
                KitPageNote(sidecarText("burner_rule_checking", preview.checkedCount, preview.toCheckCount))
            }
            if !preview.rows.rows.isEmpty {
                // they fill in while the model still reads
                senders
            }
            if preview.rows.rows.isEmpty || preview.shown.body != .content {
                KitRead(
                    shown: preview.shown,
                    words: burnerReadWords(preview.shown, empty: sidecarText("burner_rule_none_today")),
                    skeletonCount: preview.rows.rows.isEmpty ? 5 : 1,
                    onRetry: { controller?.retry() }
                ) {}
                .padding(.top, KitSpace.gap(.block))
            }
            if preview.shown.body == .content, preview.leaveCount == 0 {
                KitPageNote(sidecarText("burner_rule_none_today"))
            }
            if 0 < preview.todayCount {
                KitPageNote(sidecarText("burner_rule_today", preview.todayCount))
            }
            KitPageNote(sidecarText("burner_rule_after"))
        }
        .kitFoot(isShown: true) {
            KitButton(
                action: KitAction(
                    label: preview.leaveCount == 0
                        ? sidecarText("turn_on") : sidecarText("burner_rule_turn_on_count", preview.leaveCount),
                    isEnabled: preview.canTurnOn && controller != nil
                ) { controller?.turnOn(preview) },
                weight: .primary,
                isFullWidth: true,
                isBusy: preview.isWorking
            )
        }
    }

    /// Each with a switch: one that is taken out is kept.
    private var senders: some View {
        KitSection {
            KitRows(rows: preview.rows.rows) { sender in
                KitRow(
                    title: sender.name.isEmpty ? burnerAddress(sender.address) : sender.name,
                    supporting: RuleWords.sender(sender),
                    end: .toggle(isOn: sender.isLeaving) { controller?.setLeaving(sender, $0) },
                    isEnabled: !preview.isWorking && controller != nil,
                    isWhole: true
                )
                .accessibilityHint(Text(verbatim: sidecarText("burner_rule_leave")))
            }
            BurnerMore(edges: preview.rows.edges, count: preview.rows.rows.count) {
                controller?.loadMore()
            }
        }
    }
}

/// Why the last act wasn't done, until the person has read it.
private struct RuleError: View {
    let errorId: String
    let controller: RulesController?

    var body: some View {
        if !errorId.isEmpty {
            KitSection {
                KitMessage(
                    text: RuleWords.error(errorId),
                    action: KitAction(label: String(localized: "Got it")) { controller?.clearError() },
                    isInCard: true
                )
            }
            .onAppear { KitAnnouncement.say(RuleWords.error(errorId)) }
        }
    }
}
