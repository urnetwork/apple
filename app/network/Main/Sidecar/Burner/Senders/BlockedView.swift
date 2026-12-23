//
//  BlockedView.swift
//  URnetwork
//
//  Blocked senders (DESIGN-UI B25): every sender the person decided on, what
//  became of it, and the way to take it back.
//

import SwiftUI
import URnetworkSdk

struct BlockedView: View {
    let open: SidecarOpen<BurnerRoute>

    var body: some View {
        SidecarScreen(open: BlockedController.init) { screen, controller in
            BlockedPage(screen: screen, controller: controller, open: open)
        }
    }
}

private struct BlockedPage: View {
    private struct Chosen: Identifiable {
        let id: String
    }

    let screen: BlockedScreen?
    let controller: BlockedController?
    let open: SidecarOpen<BurnerRoute>

    @State private var query = ""
    @State private var chosen: Chosen?
    /// the sender's own page, asked about before it opens
    @State private var link: BurnerLink?
    /// what the sheet leads to, once it is gone
    @State private var next: (() -> Void)?

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        KitScreen(title: sidecarText("burner_cleanup_history")) {
            KitRead(
                shown: shown,
                words: burnerReadWords(shown, empty: sidecarText("burner_cleanup_empty")),
                skeletonCount: 6,
                onRetry: { controller?.retry() }
            ) {
                if let screen {
                    content(screen)
                }
            }
            .padding(.top, shown.body == .content ? 0 : KitSpace.gap(.block))
        }
        .sheetOffTheFold(item: $chosen, onDismiss: {
            next?()
            next = nil
        }) { chosen in
            if let sender = screen?.sender(chosen.id) {
                BlockedSheet(sender: sender, canChange: screen?.canChange == true) { step in
                    next = step.map { step in { take(step, sender) } }
                    self.chosen = nil
                }
            }
        }
        .sheetOffTheFold(item: $link) { BurnerLinkSheet(link: $0) }
    }

    private func take(_ step: BlockedStep, _ sender: BlockedScreen.Sender) {
        switch step {
        case .unblock:
            controller?.unblock(sender.id)
        case .page(let url):
            link = BurnerLink(url: url, host: "")
        case .change:
            open(.changeSender(key: sender.id, choice: sender.changeTo))
        }
    }

    @ViewBuilder
    private func content(_ screen: BlockedScreen) -> some View {
        KitSection {
            KitNote(
                text: screen.isFull
                    ? sidecarText("burner_cleanup_limit")
                    : sidecarText("burner_cleanup_capacity", screen.blockedCount.formatted())
            )
        }
        if !screen.oldest.isEmpty {
            KitSection {
                KitRows(rows: screen.oldest) { row($0) }
            }
        }
        KitSection {
            if screen.canSearch {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    KitSearch(text: $query, label: sidecarText("burner_search_title"))
                        .onChange(of: query) { controller?.search($0) }
                    filters(screen)
                }
                .padding(.bottom, KitSpace.gap(.tight))
            }
            KitRows(rows: screen.rows.rows) { row($0) }
            BurnerMore(edges: screen.rows.edges, count: screen.rows.rows.count) {
                controller?.loadMore()
            }
        }
    }

    private func filters(_ screen: BlockedScreen) -> some View {
        KitFilters(
            options: [
                KitOption(id: SdkSidecarMailBlockedFilterAll, label: sidecarText("burner_all")),
                KitOption(
                    id: SdkSidecarMailBlockedFilterBlocked,
                    label: String(localized: "Blocked") + " " + screen.blockedCount.formatted()
                ),
                KitOption(
                    id: SdkSidecarMailBlockedFilterKept,
                    label: sidecarText("burner_cleanup_kept") + " " + screen.keptCount.formatted()
                ),
                KitOption(
                    id: SdkSidecarMailBlockedFilterUnblocked,
                    label: sidecarText("burner_cleanup_unblocked") + " " + screen.unblockedCount.formatted()
                ),
            ],
            selected: [screen.filter],
            onToggle: { controller?.setFilter($0) }
        )
    }

    private func row(_ sender: BlockedScreen.Sender) -> some View {
        KitRow(
            title: sender.name,
            supporting: KitRules.facts([
                SenderWords.state(sender.state),
                sender.failureId.isEmpty ? nil : SenderWords.failure(sender.failureId),
                SenderWords.task(sender.task),
            ]),
            end: sender.task.isRunning ? .busy : .go(),
            action: { chosen = Chosen(id: sender.id) }
        )
    }
}

/// What the sheet of one sender leads to.
private enum BlockedStep {
    case unblock
    case page(url: String)
    case change
}

/// What was decided, and before a list is unblocked that it may not send again
/// by itself.
private struct BlockedSheet: View {
    let sender: BlockedScreen.Sender
    let canChange: Bool
    /// closes, and takes a step where there is one
    let onClose: (BlockedStep?) -> Void

    var body: some View {
        KitSheet(heading: sender.name) {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    KitNote(text: KitRules.facts([
                        SenderWords.kind(sender.kind),
                        SenderWords.state(sender.state),
                        sender.decidedAt.map(burnerMoment),
                    ]) ?? "")
                    if !sender.failureId.isEmpty {
                        KitNote(text: SenderWords.failure(sender.failureId))
                    }
                    if sender.canUnblock, sender.kind == "list" {
                        KitNote(text: sidecarText("burner_cleanup_warning"))
                    }
                    if !sender.unsubscribeUrl.isEmpty {
                        page(sidecarText("burner_cleanup_website"), sender.unsubscribeUrl)
                    }
                    if !sender.subscribeUrl.isEmpty, sender.canUnblock {
                        page(sidecarText("burner_cleanup_subscribe"), sender.subscribeUrl)
                    }
                }
            }
        } foot: {
            VStack(spacing: KitSpace.s) {
                if !sender.changeTo.isEmpty {
                    KitButton(
                        action: KitAction(label: SenderWords.choice(sender.changeTo), isEnabled: canChange) {
                            onClose(.change)
                        },
                        isFullWidth: true
                    )
                }
                if sender.canUnblock {
                    KitButtonPair(
                        secondary: cancel,
                        primary: KitAction(
                            label: sidecarText("burner_cleanup_unblock"),
                            isEnabled: canChange && !sender.task.isRunning
                        ) {
                            onClose(.unblock)
                        }
                    )
                } else {
                    KitButton(action: cancel, isFullWidth: true)
                }
            }
        }
    }

    private func page(_ label: String, _ url: String) -> some View {
        KitButton(action: KitAction(label: label) { onClose(.page(url: url)) }, weight: .text)
    }

    private var cancel: KitAction {
        KitAction(label: String(localized: "Cancel")) { onClose(nil) }
    }
}
