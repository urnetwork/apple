//
//  MailToolsView.swift
//  URnetwork
//
//  The tools of one inbox or group (DESIGN-UI B18), or the inboxes to choose
//  one from.
//

import SwiftUI
import URnetworkSdk

struct MailToolsView: View {
    /// "" for the inboxes to choose from
    let address: String
    let groupRepoId: String
    let open: SidecarOpen<BurnerRoute>
    /// Settings, Automatic approvals, where adding events is asked for or not
    let onApprovals: () -> Void

    var body: some View {
        SidecarScreen(open: {
            MailToolsController($0, address: address, groupRepoId: groupRepoId)
        }) { screen, controller in
            MailToolsPage(
                screen: screen,
                controller: controller,
                isChosen: !address.isEmpty,
                open: open,
                onApprovals: onApprovals
            )
        }
    }
}

private struct MailToolsPage: View {
    let screen: MailToolsScreen?
    let controller: MailToolsController?
    /// one inbox's tools, and not the choice of one
    let isChosen: Bool
    let open: SidecarOpen<BurnerRoute>
    let onApprovals: () -> Void

    @State private var query = ""
    /// the person hasn't said whether the app may read their contacts
    @State private var offersContacts = CleanupContacts.canAsk

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        KitScreen(title: title) {
            if isChosen {
                tools
            } else {
                KitRead(
                    shown: shown,
                    words: burnerReadWords(shown, empty: sidecarText("burner_unavailable")),
                    onRetry: { controller?.retry() }
                ) {
                    if let screen {
                        inboxes(screen)
                    }
                }
                .padding(.top, shown.body == .content ? 0 : KitSpace.gap(.block))
            }
        }
        .sidecarSearch(query, in: controller) { controller?.search($0) }
    }

    private var title: String {
        guard isChosen, let screen else { return sidecarText("burner_mail_tools") }
        if !screen.name.isEmpty {
            return screen.name
        }
        return screen.address.isEmpty ? sidecarText("burner_mail_tools") : burnerAddress(screen.address)
    }

    private func inboxes(_ screen: MailToolsScreen) -> some View {
        KitSection {
            if screen.canSearch {
                KitSearch(text: $query, label: sidecarText("burner_search_title"))
                    .padding(.bottom, KitSpace.gap(.tight))
            }
            KitRows(rows: screen.inboxes.rows) { inbox in
                KitRow(
                    title: inbox.name.isEmpty ? burnerAddress(inbox.address) : inbox.name,
                    supporting: inbox.name.isEmpty ? nil : burnerAddress(inbox.address),
                    end: .go(),
                    action: { open(.mailTools(address: inbox.address, groupRepoId: inbox.groupRepoId)) }
                )
            }
            BurnerMore(edges: screen.inboxes.edges, count: screen.inboxes.rows.count) {
                controller?.loadMore()
            }
        }
    }

    @ViewBuilder
    private var tools: some View {
        switch screen?.target {
        case SdkSidecarMailToolsAvailable:
            if let screen {
                if screen.canClean {
                    senders(screen)
                }
                MailSpamRow(open: open)
                calendars(screen)
            }
        case SdkSidecarMailToolsUnavailable:
            KitSection {
                KitMessage(
                    text: screen?.groupRepoId.isEmpty == false
                        ? sidecarText("burner_group_unavailable") : sidecarText("burner_unavailable"),
                    action: KitAction(label: String(localized: "Retry")) { controller?.retry() }
                )
            }
        default:
            KitSection {
                KitNote(text: sidecarText("burner_mail_tools_checking_access"))
                    .padding(.bottom, KitSpace.gap(.tight))
                KitSkeleton(count: 3)
            }
        }
    }

    /// The Block Wizard, with how many senders it would show, and those
    /// already decided on.
    private func senders(_ screen: MailToolsScreen) -> some View {
        KitSection {
            KitGroup {
                cleanup(screen)
                if offersContacts {
                    KitRow(
                        title: sidecarText("burner_cleanup_contacts"),
                        supporting: sidecarText("burner_cleanup_contacts_here"),
                        isWhole: true,
                        action: {
                            Task {
                                await controller?.askContacts()
                                offersContacts = CleanupContacts.canAsk
                            }
                        }
                    )
                }
                KitRow(
                    title: sidecarText("burner_cleanup_history"),
                    end: .go(),
                    action: { open(.blocked()) }
                )
                if screen.canRule {
                    KitRow(
                        title: sidecarText("burner_rules"),
                        supporting: screen.rulesOnCount == 0
                            ? nil : sidecarText("burner_rules_on", screen.rulesOnCount),
                        end: .go(),
                        action: { open(.rules) }
                    )
                }
                if screen.canForward {
                    KitRow(
                        title: sidecarText("burner_forwarding"),
                        end: .go(ForwardingWords.row(screen.forwardingId)),
                        action: { open(.forwarding) }
                    )
                }
                KitRow(
                    title: sidecarText("burner_mail_tools_unsubscribe"),
                    supporting: sidecarText("burner_cleanup_from_list")
                )
            }
        }
        .onAppear {
            controller?.countRules()
            controller?.readForwarding()
        }
    }

    @ViewBuilder
    private func cleanup(_ screen: MailToolsScreen) -> some View {
        let title = sidecarText("burner_cleanup_title")
        switch screen.cleanupShown.body {
        case .content:
            KitRow(
                title: sidecarText("burner_cleanup_count", screen.cleanupCount.formatted()),
                end: .go(),
                action: { open(.cleanup(isSpam: false)) }
            )
        case .skeleton:
            KitRow(title: title, end: .busy)
        case .empty:
            KitRow(title: title, supporting: sidecarText("burner_cleanup_empty"))
        default:
            KitRow(
                title: title,
                supporting: String(localized: "Couldn't load. Check your connection and try again."),
                end: .act(KitAction(label: String(localized: "Retry")) { controller?.countCleanup() })
            )
        }
    }

    /// How the events an agent finds are approved, nil while it isn't known.
    private func events(_ mode: String) -> String? {
        switch mode {
        case SdkSidecarAutoApprovalAsk:
            return sidecarText("settings_auto_approval_ask")
        case SdkSidecarAutoApprovalAuto:
            return sidecarText("auto")
        default:
            return nil
        }
    }

    @ViewBuilder
    private func calendars(_ screen: MailToolsScreen) -> some View {
        KitSection(title: sidecarText("calendar_links_title")) {
            KitRead(
                shown: screen.calendarShown,
                words: burnerReadWords(
                    screen.calendarShown,
                    empty: sidecarText("calendar_links_empty"),
                    failed: sidecarText("calendar_links_failed"),
                    notAllowed: sidecarText("calendar_links_refused")
                ),
                skeletonCount: 1,
                isInCard: true,
                onRetry: { controller?.retry() }
            ) {
                KitRows(rows: screen.calendars) { calendar in
                    KitRow(
                        title: calendar.label.isEmpty ? calendar.calendar : calendar.label,
                        supporting: KitRules.facts([
                            calendar.label.isEmpty ? nil : calendar.calendar,
                            burnerAddress(calendar.host),
                            calendar.isWritable
                                ? sidecarText("calendar_links_writable") : sidecarText("calendar_links_read_only"),
                            calendar.isDefault ? sidecarText("calendar_links_default") : nil,
                        ])
                    )
                }
            }
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("burner_mail_tools_events"),
                    supporting: events(screen.eventsMode),
                    end: .go(),
                    action: onApprovals
                )
            }
        }
    }
}
