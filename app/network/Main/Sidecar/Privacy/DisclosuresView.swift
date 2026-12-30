//
//  DisclosuresView.swift
//  URnetwork
//
//  Settings > Disclosures: what each service could expose, the person's own
//  and, for who may give them, the network's.
//

import SwiftUI
import URnetworkSdk

struct DisclosuresView: View {
    /// the one that it opens at, "" for the list
    var disclosureId = ""
    /// the person accepted one of them here
    var onAccepted: (() -> Void)?

    var body: some View {
        SidecarDetailScreen(
            open: { DisclosuresController($0, disclosureId: disclosureId) },
            detailId: { $0.detail?.key },
            onCloseDetail: { $0.closeDetail() }
        ) { screen, controller in
            DisclosuresList(screen: screen ?? DisclosuresScreen(), controller: controller)
        } detail: { screen, controller in
            if let detail = screen.detail {
                DisclosurePage(detail: detail, noticeId: screen.noticeId, controller: controller)
                    .kitOnChange(of: detail.acknowledgedAt) { at in
                        if at != nil {
                            onAccepted?()
                        }
                    }
            }
        }
    }
}

/// The same over a page that waits until the person has read them.
struct DisclosuresSheet: View {
    @Environment(\.dismiss) private var dismiss

    /// the one that it opens at, "" for the list
    var disclosureId = ""
    var onAccepted: (() -> Void)?

    var body: some View {
        NavigationStack {
            DisclosuresView(disclosureId: disclosureId, onAccepted: onAccepted)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
        // it is a page of its own, whatever it was opened from
        .environment(\.sidecarPages, nil)
        .environment(\.kitIsBesideList, false)
        #if os(macOS)
        .frame(minWidth: KitSpace.dialogWide, minHeight: 480)
        #endif
    }
}

private struct DisclosuresList: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: DisclosuresScreen
    let controller: DisclosuresController?

    var body: some View {
        let words = KitReadWords.page(
            empty: sidecarText("disclosures_empty"),
            failed: sidecarText("disclosures_failed")
        )
        KitWindowList(
            rows: screen.rows,
            newest: .first,
            failed: words.failed,
            group: { Self.groupName($0.groupId) },
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() }
        ) { row in
            item(row)
        } head: {
            KitOutcome(screen.detail == nil ? DisclosuresWords.notice(screen.noticeId) : nil)
            KitOutcome(screen.isNetworkFailed ? sidecarText("disclosures_network_failed") : nil)
            KitRead(shown: screen.shown, words: words, onRetry: { controller?.refresh() }) {}
                .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("disclosures_title"))
    }

    private static func groupName(_ id: String) -> String {
        switch id {
        case SdkSidecarDisclosureGroupPerson: return sidecarText("disclosures_yours")
        case SdkSidecarDisclosureGroupNetwork: return String(localized: "Your network")
        default: return id
        }
    }

    /// A service, what it could expose in its one line, and a chip only where
    /// the person has something to read. One without a label goes by that
    /// line, since its id names nothing to a person.
    private func item(_ row: DisclosuresScreen.Row) -> some View {
        let updated = row.isChanged ? sidecarText("settings_disclosure_changed") : nil
        let isNeeded = row.standingId == SdkSidecarDisclosureNeeded
        let end: KitEnd
        if isNeeded {
            end = .chip(sidecarText("disclosures_to_read"), .caution)
        } else if let updated {
            end = .chip(updated)
        } else {
            end = .go()
        }
        return KitRow(
            title: row.label.isEmpty ? row.summary : row.label,
            supporting: KitRules.facts([row.label.isEmpty ? nil : row.summary, isNeeded ? updated : nil]),
            end: end,
            isSelected: row.id == besideId,
            isWhole: true,
            action: { controller?.open(row.id) }
        )
    }
}

/// One disclosure whole, and its acknowledgment under it. Without a label its
/// own first line heads the page, and not the bar, which would cut it.
private struct DisclosurePage: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let detail: DisclosuresScreen.Detail
    let noticeId: String
    let controller: DisclosuresController?

    @State private var confirmation: KitConfirmation?

    private var isNetwork: Bool { detail.groupId == SdkSidecarDisclosureGroupNetwork }

    var body: some View {
        KitScreen(title: hasLabel ? detail.text.label : sidecarText("disclosures_title")) {
            KitOutcome(DisclosuresWords.notice(noticeId))
            if !hasLabel {
                Text(verbatim: detail.text.summary)
                    .font(themeManager.currentTheme.kitHeadingFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, KitSpace.gap(.block))
            }
            if !standing.isEmpty {
                KitSection {
                    KitGroup { KitFacts(facts: standing) }
                }
            }
            DisclosureSections(text: detail.text, isSummaryOver: !hasLabel)
            KitRequestEnd()
        }
        .kitFoot(isShown: asks, request: asks ? detail.text.asked : nil) {
            KitButton(action: acknowledge, weight: .primary, isFullWidth: true, isBusy: detail.isAcknowledging)
        }
        .kitConfirmation($confirmation)
    }

    private var asks: Bool { detail.canAcknowledge || detail.isAcknowledging }

    private var hasLabel: Bool { !detail.text.label.isEmpty }

    private var acknowledge: KitAction {
        let detail = self.detail
        let label = isNetwork ? sidecarText("network_disclosures_ack") : sidecarText("bot_run_understand")
        let acknowledge = KitAction(label: label, isEnabled: detail.canAcknowledge, needsAll: true) {
            controller?.acknowledge(detail)
        }
        guard isNetwork else { return acknowledge }
        return KitAction(label: label, isEnabled: detail.canAcknowledge, needsAll: true) {
            confirmation = KitConfirmation(
                title: sidecarText("disclosures_network_confirm"),
                message: sidecarText("disclosures_network_effect"),
                action: acknowledge
            )
        }
    }

    private var standing: [KitFact] {
        var facts: [KitFact] = []
        if let words = DisclosuresWords.standing(detail.standingId) {
            facts.append(KitFact(
                label: sidecarText("disclosures_standing"),
                value: words,
                tone: detail.standingId == SdkSidecarDisclosureNeeded ? .caution : nil
            ))
        }
        if let at = detail.acknowledgedAt {
            facts.append(KitFact(label: sidecarText("disclosures_acknowledged_at"), value: sidecarWhen(at)))
        }
        if !detail.acknowledgedDeviceName.isEmpty {
            facts.append(KitFact(label: String(localized: "Device"), value: detail.acknowledgedDeviceName))
        }
        return facts
    }
}

private enum DisclosuresWords {
    /// Nil for a service that asks for no acknowledgment.
    static func standing(_ id: String) -> String? {
        switch id {
        case SdkSidecarDisclosureAsksNothing: return nil
        case SdkSidecarDisclosureAcknowledged: return sidecarText("disclosures_acknowledged")
        case SdkSidecarDisclosureEarlier: return sidecarText("settings_disclosure_previous")
        case SdkSidecarDisclosureNeeded: return sidecarText("settings_disclosure_unacknowledged")
        default: return sidecarText("disclosures_standing_unknown")
        }
    }

    static func notice(_ id: String) -> String? {
        switch id {
        case SdkSidecarDisclosuresNoticeNone: return nil
        case SdkSidecarDisclosuresNoticeChanged: return sidecarText("disclosures_changed")
        case SdkSidecarDisclosuresNoticeRefused: return sidecarText("disclosures_refused")
        default: return sidecarText("disclosures_check")
        }
    }
}
