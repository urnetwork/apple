//
//  SearchView.swift
//  URnetwork
//
//  The search of mail and categories (DESIGN-UI B5), in the place it was
//  opened from until the person widens it.
//

import SwiftUI
import URnetworkSdk

struct SearchView: View {
    let address: String
    let category: String
    let groupRepoId: String
    let open: SidecarOpen<BurnerRoute>

    var body: some View {
        SidecarScreen(open: {
            SearchController($0, address: address, category: category, groupRepoId: groupRepoId)
        }) { screen, controller in
            SearchPage(screen: screen, controller: controller, open: open)
        }
    }
}

private struct SearchPage: View {
    /// The matches of one inbox.
    private struct Inbox: Identifiable {
        /// its first match
        let id: String
        let name: String
        var matches: [SearchScreen.Match]
    }

    /// What the chips under the field narrow: the place, or how old.
    private enum Chip: Hashable {
        case place
        case time(String)
    }

    let screen: SearchScreen?
    let controller: SearchController?
    let open: SidecarOpen<BurnerRoute>

    @State private var text = ""
    @State private var isChoosing = false

    /// The search that is done, nil until one is.
    private struct Ended: Equatable {
        let text: String
        let scopeName: String
        let time: String
        let isOlder: Bool
    }

    private var ended: Ended? {
        screen.flatMap { screen in
            screen.isDone
                ? Ended(text: screen.text, scopeName: screen.scopeName, time: screen.time, isOlder: screen.isOlder)
                : nil
        }
    }

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        KitScreen(title: sidecarText("burner_search_title")) {
            KitRead(
                shown: shown,
                words: burnerReadWords(
                    shown,
                    empty: sidecarText("burner_search_unavailable"),
                    failed: sidecarText("burner_search_unavailable"),
                    unavailable: sidecarText("burner_search_unavailable")
                ),
                onRetry: { controller?.retry() }
            ) {
                if let screen {
                    content(screen)
                }
            }
            .padding(.top, shown.body == .content ? 0 : KitSpace.gap(.block))
        }
        .sidecarSearch(text, in: controller, tell: Press.search(acts: controller))
        .burnerSheet(isChoosing ? screen : nil, onClose: { isChoosing = false }) { screen in
            SearchPlaceSheet(screen: screen) { isChoosing = false } onChoose: { scope in
                isChoosing = false
                controller?.setScope(scope)
            }
        }
        .kitOnChange(of: ended) { ended in
            // once for each search, and not again with each page of what it found
            if ended != nil, let screen, let status = SearchWords.status(screen) {
                KitAnnouncement.say(status)
            }
        }
    }

    @ViewBuilder
    private func content(_ screen: SearchScreen) -> some View {
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitSearch(
                    text: $text,
                    label: screen.scopeName.isEmpty
                        ? sidecarText("burner_search_hint")
                        : sidecarText("burner_search_one", burnerAddress(screen.scopeName))
                )
                chips(screen)
                if let status = SearchWords.status(screen) {
                    KitNote(text: status)
                }
            }
        }
        asks(screen)
        if !screen.categories.isEmpty {
            KitSection {
                KitRows(rows: screen.categories) { category in
                    KitRow(
                        title: category.name,
                        end: .go(),
                        action: { open(.category(label: category.category)) }
                    )
                }
            }
        }
        ForEach(inboxes(screen)) { inbox in
            KitSection(title: inbox.name.isEmpty ? nil : burnerAddress(inbox.name)) {
                KitRows(rows: inbox.matches) { match in
                    row(match, screen)
                }
            }
        }
        BurnerMore(edges: edges(screen), count: screen.matches.rows.count) {
            controller?.loadMore()
        }
        end(screen)
    }

    // the sdk says apart from the list whether there is more to ask for
    private func edges(_ screen: SearchScreen) -> SidecarListEdges {
        var edges = screen.matches.edges
        edges.hasOlder = screen.canLoadMore
        return edges
    }

    private func chips(_ screen: SearchScreen) -> some View {
        KitFilters(
            options: [
                KitOption(
                    id: Chip.place,
                    label: screen.scopeName.isEmpty
                        ? sidecarText("burner_search_inboxes_categories") : burnerAddress(screen.scopeName)
                ),
                KitOption(id: Chip.time(SdkSidecarMailSearchWeek), label: sidecarText("burner_search_past_week")),
                KitOption(id: Chip.time(SdkSidecarMailSearchMonth), label: sidecarText("burner_search_past_month")),
                KitOption(id: Chip.time(SdkSidecarMailSearchYear), label: sidecarText("burner_search_past_year")),
            ],
            selected: Set([
                screen.scopeName.isEmpty ? nil : Chip.place,
                screen.time == SdkSidecarMailSearchAnyTime ? nil : Chip.time(screen.time),
            ].compactMap { $0 }),
            onToggle: { chip in
                switch chip {
                case .place:
                    isChoosing = true
                case .time(let time):
                    // the time that is on goes off
                    controller?.setTime(time == screen.time ? SdkSidecarMailSearchAnyTime : time)
                }
            }
        )
    }

    /// In the order the sdk gave: each inbox's matches stand together where
    /// they are grouped.
    private func inboxes(_ screen: SearchScreen) -> [Inbox] {
        var inboxes: [Inbox] = []
        for match in screen.matches.rows {
            if let last = inboxes.indices.last, !screen.isGrouped || inboxes[last].name == match.inboxName {
                inboxes[last].matches.append(match)
            } else {
                inboxes.append(.init(id: match.id, name: screen.isGrouped ? match.inboxName : "", matches: [match]))
            }
        }
        return inboxes
    }

    private func row(_ match: SearchScreen.Match, _ screen: SearchScreen) -> some View {
        KitRow(
            title: MailWords.sender(name: burnerOwn(match.senderName), address: match.senderAddress),
            supporting: [
                burnerOwn(MailWords.subject(match.subject)),
                burnerOwn(match.snippet),
                KitRules.facts([
                    SearchWords.match(match),
                    screen.isGrouped ? nil : burnerAddress(match.inboxName),
                ]) ?? "",
            ].filter { !$0.isEmpty }.joined(separator: "\n"),
            end: match.date.map { .value(BurnerDay.time($0)) } ?? .none,
            supportingLines: 4,
            action: { open(.message(id: match.messageId)) }
        ) {
            SenderCircle(initial: match.senderInitial, color: match.senderColor)
        }
    }

    /// What the search waits for, above what it found: the person's answer, a
    /// download they allow, or the network.
    @ViewBuilder
    private func asks(_ screen: SearchScreen) -> some View {
        if let words = SearchWords.failed(screen.errorId) {
            KitSection {
                KitMessage(text: words, action: retry, isInCard: true)
            }
        }
        if screen.isGroupUnavailable {
            KitSection {
                KitMessage(text: sidecarText("burner_group_unavailable"), isInCard: true)
            }
        }
        if let notice = screen.notice {
            KitSection(note: SearchWords.isAgain(notice.task) ? String(localized: "Please try again.") : nil) {
                self.notice(notice)
            }
        }
        if let download = screen.download {
            KitSection {
                KitAttention(
                    title: sidecarText("burner_search_older"),
                    message: KitRules.facts([
                        sidecarText("burner_search_metered"),
                        burnerSize(download.byteCount),
                    ]),
                    actions: [
                        KitAction(label: sidecarText("burner_search_download")) { controller?.allow(download) },
                    ]
                )
            }
        }
        if screen.waiting == "update" {
            KitSection {
                KitMessage(text: sidecarText("burner_search_update"), isInCard: true)
            }
        } else if !screen.waiting.isEmpty {
            KitSection {
                KitMessage(text: sidecarText("sidecar_state_offline"), action: retry, isInCard: true)
            }
        }
    }

    private var retry: KitAction {
        KitAction(label: String(localized: "Retry")) { controller?.retry() }
    }

    /// Another person's device: who has it, whose inbox it would search, and
    /// that it sees the words typed.
    private func notice(_ notice: SearchScreen.Notice) -> some View {
        KitAttention(
            title: sidecarText("burner_search_older"),
            message: notice.canAllow
                ? sidecarText("burner_search_notice", notice.device, notice.member, burnerAddress(notice.inbox))
                : sidecarText("burner_search_notice_unavailable"),
            actions: [
                notice.canAllow
                    ? KitAction(
                        label: sidecarText("burner_search_title"),
                        isEnabled: !notice.task.isRunning
                    ) {
                        controller?.answerNotice(notice.number, true)
                    } : nil,
                KitAction(label: sidecarText("burner_search_own_devices"), isEnabled: !notice.task.isRunning) {
                    controller?.answerNotice(notice.number, false)
                },
            ].compactMap { $0 }
        )
    }

    /// Under the matches: what was not looked at, that there were none, and
    /// the way to older mail.
    @ViewBuilder
    private func end(_ screen: SearchScreen) -> some View {
        if screen.isSearching, screen.matches.rows.isEmpty {
            KitSection {
                KitSkeleton(count: 3)
            }
        }
        let notes = SearchWords.notes(screen)
        if !notes.isEmpty {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    ForEach(notes, id: \.self) { KitNote(text: $0) }
                }
            }
        }
        if screen.isNothing {
            KitSection {
                KitMessage(text: sidecarText("burner_search_no_matches"))
            }
        }
        if screen.canSearchOlder {
            KitSection {
                KitButton(
                    action: KitAction(label: sidecarText("burner_search_older")) { controller?.searchOlder() },
                    isFullWidth: true
                )
            }
        }
    }
}

/// The places the search can be kept to: everything, an inbox, a group or a
/// category.
private struct SearchPlaceSheet: View {
    let screen: SearchScreen
    let onClose: () -> Void
    let onChoose: (SearchScreen.Scope?) -> Void

    var body: some View {
        KitSheet(heading: sidecarText("burner_search_inboxes_categories")) {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("burner_search_all"),
                        end: .choice(isChosen: screen.scopeName.isEmpty),
                        action: { onChoose(nil) }
                    )
                }
            }
            if !screen.scopes.rows.isEmpty {
                KitSection {
                    KitRows(rows: screen.scopes.rows) { scope in
                        KitRow(
                            title: burnerAddress(scope.name),
                            end: .choice(isChosen: scope.name == screen.scopeName),
                            action: { onChoose(scope) }
                        )
                    }
                }
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Cancel"), run: onClose), isFullWidth: true)
        }
    }
}

enum SearchWords {
    /// What stands where a search couldn't be made, nil where it could.
    static func failed(_ errorId: String) -> String? {
        errorId.isEmpty ? nil : sidecarText("burner_search_unavailable")
    }

    /// What was searched, by what, and how much of it shows.
    static func status(_ screen: SearchScreen) -> String? {
        let count = screen.matches.rows.count
        guard screen.hasText, screen.isDone || screen.isSearching || 0 < count else { return nil }
        return KitRules.facts([
            screen.isOlder ? sidecarText("burner_search_older_status") : sidecarText("burner_search_recent"),
            remote(screen.remote),
            count == 0 ? nil : sidecarText("burner_search_matches", count),
        ])
    }

    private static func remote(_ remote: String) -> String? {
        switch remote {
        case SdkSidecarSearchRemoteStateAnswered, SdkSidecarSearchRemoteStatePartial:
            return sidecarText("burner_search_indexer_answered")
        case SdkSidecarSearchRemoteStateFallback, SdkSidecarSearchRemoteStateOff:
            return sidecarText("burner_search_fallback_local")
        default:
            return nil
        }
    }

    /// How sure a match is, nil for one this device confirmed.
    static func match(_ match: SearchScreen.Match) -> String? {
        switch match.state {
        case SdkSidecarSearchHitNear:
            return KitRules.facts([sidecarText("burner_search_close_match"), match.correction])
        case SdkSidecarSearchHitVerified:
            return match.by.isEmpty ? nil : sidecarText("burner_search_verified_by", match.by)
        case SdkSidecarSearchHitConfirmed:
            return nil
        default:
            return sidecarText("burner_search_possible_match")
        }
    }

    /// What was not looked at, and by whom nothing was found.
    static func notes(_ screen: SearchScreen) -> [String] {
        var notes: [String] = []
        if screen.isIndexerOffline, screen.hasText {
            notes.append(screen.offlineIndexerName.isEmpty
                ? sidecarText("burner_search_indexer_offline")
                : sidecarText("burner_search_device_offline", screen.offlineIndexerName))
        }
        notes += screen.unmatchedBy.map { sidecarText("burner_search_unmatched_by", $0) }
        if screen.isLimited, !screen.isGroupUnavailable {
            notes.append(sidecarText("burner_search_scope_limited"))
        }
        return notes
    }

    /// The answer to a notice didn't reach its device.
    static func isAgain(_ task: BurnerTask) -> Bool {
        task.state == SdkSidecarMailTaskRefused || task.state == SdkSidecarMailTaskUnknown
    }
}
