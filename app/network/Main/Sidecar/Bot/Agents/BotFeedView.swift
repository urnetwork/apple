//
//  BotFeedView.swift
//  URnetwork
//
//  The agents (DESIGN-UI T5): what waits for the person's approval, who they
//  are, what they did and said newest first, and at the foot the message to
//  them (T6). A page of its own, and in a wide window the pane beside the run.
//

import SwiftUI
import URnetworkSdk

struct BotFeedView: View {
    let pages: BotFeedPages
    let onAgent: (String) -> Void
    /// T1 with this session
    let onSession: (_ agentId: String) -> Void

    var body: some View {
        // the times stand against the clock
        TimelineView(.everyMinute) { clock in
            BotFeedPage(
                pages: pages, feed: pages.feed, approvals: pages.approvals, deliveries: pages.deliveries,
                sessions: pages.sessions, kept: pages.kept, now: clock.date, onAgent: onAgent, onSession: onSession
            )
        }
        .modifier(BotPlaceFollowing { pages.follow($0, isShown: $1, in: $2) })
    }
}

private struct BotFeedPage: View {
    @EnvironmentObject private var host: SidecarHost
    @State private var query = ""

    let pages: BotFeedPages
    @ObservedObject var feed: BotHolder<BotFeedController>
    @ObservedObject var approvals: BotHolder<BotApprovalsController>
    @ObservedObject var deliveries: BotHolder<BotDeliveriesController>
    @ObservedObject var sessions: BotHolder<BotSessionsController>
    @ObservedObject var kept: BotRunKept
    let now: Date
    let onAgent: (String) -> Void
    let onSession: (_ agentId: String) -> Void

    /// a feed of this many has no search and no filters
    private static let smallCount = 12
    /// what is longer is whole in its thread or on its agent's page
    private static let lineCount = 6

    private var screen: BotFeedScreen? { feed.screen }
    private var shown: KitShown { screen?.shown ?? .loading }
    /// nobody takes a message where the feed could not be read
    private var isOff: Bool { host.isOff || shown.body.isRefused }

    var body: some View {
        Group {
            if host.isOff {
                SidecarHostStateView()
            } else {
                list
            }
        }
        .kitPage(title: sidecarText("bot_agents_title"))
        .kitFoot(isShown: isOff ? !kept.feedDraft.isEmpty : screen != nil) {
            BotFeedComposer(
                pages: pages, composer: screen?.composer ?? .init(), draft: kept.feedDraft, isOff: isOff,
                controller: feed.controller
            )
        }
        .sidecarSheet(screen?.open, id: \.id, onClose: { feed.controller?.closeItem() }) { item in
            BotAgentThreadSheet(item: item, shown: KitShown(body: .content), now: now, onRetry: {})
        }
        .modifier(BotSessionOpening(screen: sessions.screen, controller: sessions.controller, onOpen: onSession))
        .onChange(of: query) { feed.controller?.setQuery($0) }
        .kitOnChange(of: feed.controller.map(ObjectIdentifier.init)) { _ in
            // a new controller is told again what the page holds
            if !query.isEmpty {
                feed.controller?.setQuery(query)
            }
        }
    }

    private var list: some View {
        KitWindowList(
            rows: shown.body == .content ? screen?.items ?? SidecarRows() : SidecarRows(),
            newest: .first,
            failed: sidecarText("something_went_wrong"),
            onOlder: { feed.controller?.loadOlder() },
            onNewer: { feed.controller?.loadNewer() },
            onAtNewest: { feed.controller?.setAtNewest($0) }
        ) { item in
            KitRow(
                title: BotAgentWords.sender(item.agentName, isPerson: item.isPerson),
                supporting: BotAgentWords.item(item),
                end: item.at.map { .value(sidecarWhen($0, now: now)) } ?? .none,
                supportingLines: Self.lineCount
            ) {
                if item.kindId == SdkSidecarFeedKindThread {
                    feed.controller?.openItem(item.id)
                } else {
                    onAgent(item.agentName)
                }
            }
        } head: {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                waiting
                if let screen {
                    // where nothing could be read, the feed's one sentence and
                    // its Retry stand for both
                    if shown.body != .failed || screen.agentsShown.body != .failed {
                        BotAgentStrip(screen: screen, controller: feed.controller, onAgent: onAgent)
                    }
                    narrow(screen)
                }
                KitRead(
                    shown: shown,
                    words: .page(
                        empty: sidecarText("bot_agents_feed_empty"),
                        failed: sidecarText("something_went_wrong"),
                        notAllowed: sidecarText("sidecar_state_unavailable")
                    ),
                    skeletonCount: 5,
                    onRetry: { feed.controller?.retry() }
                ) {}
            }
            .padding(.top, KitSpace.gap(.block))
        }
    }

    /// What waits on the person stands over everything else.
    @ViewBuilder
    private var waiting: some View {
        ForEach(approvals.screen?.approvals ?? []) { BotApprovalCard(approval: $0, controller: approvals.controller) }
        ForEach(deliveries.screen?.deliveries ?? []) { delivery in
            BotDeliveryCard(delivery: delivery, controller: deliveries.controller) {
                sessions.controller?.openRun($0, label: sidecarText("delivery_review_failed"))
            }
        }
        if approvals.screen?.shown.body == .failed {
            // which is not that there are none
            KitStaleLine(
                text: KitRules.facts([
                    sidecarText("settings_pending_approvals"), sidecarText("something_went_wrong"),
                ]) ?? "",
                onRetry: { approvals.controller?.retry() }
            )
        }
    }

    @ViewBuilder
    private func narrow(_ screen: BotFeedScreen) -> some View {
        if screen.isLiveEnded {
            KitStaleLine(text: sidecarText("bot_agents_live_unavailable"))
        }
        if Self.smallCount < screen.itemCount {
            KitSearch(text: $query, label: sidecarText("bot_agents_search"))
            if 1 < screen.hosts.count {
                KitFilters(
                    options: screen.hosts.map { host in
                        KitOption(id: host.name, label: KitRules.facts([host.name, host.count.formatted()]) ?? "")
                    },
                    selected: [screen.hostName],
                    onToggle: { feed.controller?.setHost($0 == screen.hostName ? "" : $0) }
                )
            }
        }
        if shown.body == .content, screen.items.rows.isEmpty, !screen.query.isEmpty || !screen.hostName.isEmpty {
            KitMessage(text: sidecarText("bot_agents_no_match"))
        }
    }
}

/// The agents, those that need someone first, each with its state and where
/// it runs. A tap opens it (T8).
private struct BotAgentStrip: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let screen: BotFeedScreen
    let controller: BotFeedController?
    let onAgent: (String) -> Void

    /// how near an end the next ones are asked for
    private static let nearCount = 5

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            HStack(spacing: KitSpace.s) {
                Text(verbatim: count ?? "")
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // with those that are offline or retired
                KitFilters(
                    options: [KitOption(id: true, label: sidecarText("bot_agents_show_all"))],
                    selected: [screen.isShowingAll],
                    onToggle: { _ in controller?.setShowingAll(!screen.isShowingAll) }
                )
                .fixedSize()
            }
            switch screen.agentsShown.body {
            case .content, .empty:
                if !screen.agents.rows.isEmpty {
                    agents
                }
            case .skeleton:
                KitSkeleton(count: 1)
            default:
                KitMessage(
                    text: screen.agentsShown.body == .failed
                        ? sidecarText("something_went_wrong") : sidecarText("sidecar_state_unavailable"),
                    action: screen.agentsShown.canRetry
                        ? KitAction(label: String(localized: "Retry")) { controller?.retry() } : nil,
                    isInCard: true
                )
            }
            if screen.hasRetiredFailed {
                KitStaleLine(text: sidecarText("something_went_wrong"), onRetry: { controller?.retry() })
            }
        }
    }

    /// How many work, and how many more there are that the read didn't name.
    private var count: String? {
        let isRead = screen.agentsShown.body == .content || screen.agentsShown.body == .empty
        return KitRules.facts([
            !isRead ? nil : screen.activeCount == 0
                ? sidecarText("bot_agents_none_active") : sidecarText("bot_agents_active", screen.activeCount),
            screen.unlistedCount <= 0 ? nil : "+" + screen.unlistedCount.formatted(),
        ])
    }

    private var agents: some View {
        let rows = screen.agents.rows
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: KitSpace.s) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, agent in
                    self.agent(agent)
                        .onAppear {
                            if index == 0 {
                                controller?.setAgentsAtStart(true)
                            }
                            if index < Self.nearCount, screen.agents.edges.hasNewer, screen.agents.edges.newer == .idle {
                                controller?.loadPreviousAgents()
                            }
                            if rows.count - Self.nearCount <= index, screen.agents.edges.hasOlder,
                               screen.agents.edges.older == .idle {
                                controller?.loadMoreAgents()
                            }
                        }
                        .onDisappear {
                            if index == 0 {
                                controller?.setAgentsAtStart(false)
                            }
                        }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func agent(_ agent: BotFeedScreen.Agent) -> some View {
        Button {
            onAgent(agent.id)
        } label: {
            HStack(spacing: KitSpace.s) {
                KitDotMark(dot: BotAgentWords.dot(agent.stateId, isRetired: agent.isRetired))
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: agent.id)
                        .font(themeManager.currentTheme.kitBodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    Text(verbatim: KitRules.facts([
                        BotAgentWords.state(agent.stateId, isRetired: agent.isRetired), agent.hostName,
                    ]) ?? "")
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .lineLimit(1)
            }
            .padding(.horizontal, KitSpace.m)
            .padding(.vertical, KitSpace.s)
            .frame(maxWidth: TabletLayout.contentWidth / 2, minHeight: KitSpace.row)
            .background(
                themeManager.currentTheme.tintedBackgroundBase, in: RoundedRectangle(cornerRadius: KitRadius.group)
            )
            .contentShape(RoundedRectangle(cornerRadius: KitRadius.group))
        }
        .buttonStyle(.plain)
    }
}

/// T6: the agents that a typed mention may mean, whom the message goes to,
/// and the message.
private struct BotFeedComposer: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let pages: BotFeedPages
    let composer: BotFeedScreen.Composer
    let draft: String
    let isOff: Bool
    let controller: BotFeedController?

    /// more scroll
    private static let mentionCount: CGFloat = 4
    /// T6's word for every agent, the same in every language
    private static let everyone = "@all"

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if !isOff, let mentions = composer.mentions, !mentions.isEmpty || composer.canMentionAll {
                self.mentions(mentions)
            }
            if let outcome = BotAgentWords.outcome(composer) {
                KitStaleLine(text: outcome)
                    .onAppear { KitAnnouncement.say(outcome) }
            }
            // who receives it always stands over the field
            let to = composer.isTooLong ? sidecarText("bot_agents_too_long") : BotAgentWords.recipients(composer)
            if !isOff {
                Text(verbatim: to)
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(isRefused ? KitTone.danger.textColor : themeManager.currentTheme.textMutedColor)
                    .onChange(of: to) { KitAnnouncement.say($0) }
            }
            BotComposer(
                text: Binding(get: { draft }, set: { pages.type($0) }),
                prompt: sidecarText("bot_agents_compose_hint"),
                canSend: composer.canSend && controller != nil,
                isSending: composer.isSending,
                isOff: isOff,
                onSend: { controller?.sendMessage() }
            )
        }
    }

    private var isRefused: Bool {
        composer.isTooLong || composer.toId == SdkSidecarFeedToUnknown || composer.toId == SdkSidecarFeedToOffline
    }

    private func mentions(_ mentions: [BotFeedScreen.Agent]) -> some View {
        BotCards(most: KitSpace.row * Self.mentionCount) {
            KitGroup {
                ForEach(mentions) { agent in
                    KitRow(
                        title: "@" + agent.id,
                        supporting: KitRules.facts([
                            BotAgentWords.state(agent.stateId, isRetired: agent.isRetired), agent.hostName, agent.task,
                        ]),
                        supportingLines: 1
                    ) { controller?.chooseMention(agent.id) }
                }
                if composer.canMentionAll {
                    KitRow(title: Self.everyone, supporting: sidecarText("bot_agents_all_agents")) {
                        controller?.chooseMention("")
                    }
                }
            }
        }
    }
}

/// A thread, whole: its first message and the replies to it.
struct BotAgentThreadSheet: View {
    @EnvironmentObject private var themeManager: ThemeManager

    /// nil while it is read, which `shown` tells of
    let item: BotFeedScreen.Item?
    let shown: KitShown
    let now: Date
    let onRetry: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("bot_agent_thread")) {
            KitSection {
                if let item {
                    VStack(alignment: .leading, spacing: KitSpace.l) {
                        if let facts = BotAgentWords.thread(item) {
                            KitNote(text: facts)
                        }
                        message(
                            BotAgentWords.sender(item.agentName, isPerson: item.isPerson), isVerified: item.isVerified,
                            at: item.at, BotAgentWords.message(item.text, isWithheld: item.isWithheld)
                        )
                        // those between the first message and these are not
                        // read here
                        if item.replies.count < item.replyCount {
                            KitNote(text: sidecarText("bot_agents_more_replies", item.replyCount - item.replies.count))
                        }
                        ForEach(item.replies) { reply in
                            message(
                                BotAgentWords.sender(reply.agentName, isPerson: reply.isPerson),
                                isVerified: reply.isVerified, at: reply.at,
                                BotAgentWords.message(reply.text, isWithheld: reply.isWithheld)
                            )
                        }
                    }
                } else {
                    KitRead(
                        shown: shown,
                        words: .page(
                            empty: sidecarText("bot_agent_no_threads"), failed: sidecarText("something_went_wrong"),
                            notAllowed: sidecarText("sidecar_state_unavailable")
                        ),
                        skeletonCount: 3,
                        onRetry: onRetry
                    ) {}
                }
            }
        } foot: {}
    }

    private func message(_ sender: String, isVerified: Bool, at: Date?, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: KitRules.facts([
                sender, BotAgentWords.unverified(isVerified), at.map { sidecarWhen($0, now: now) },
            ]) ?? "")
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            Text(verbatim: text)
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
