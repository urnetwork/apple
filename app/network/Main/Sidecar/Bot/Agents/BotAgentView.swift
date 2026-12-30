//
//  BotAgentView.swift
//  URnetwork
//
//  An agent (DESIGN-UI T8): what it is and does, then a row for each thing it
//  has, which opens on a page of its own.
//

import SwiftUI
import URnetworkSdk

/// What of an agent opens on a page of its own.
enum BotAgentPart: String, Hashable, Codable {
    case summaries
    case threads
    case children
    case runs
}

/// Where the rows of an agent's pages lead.
struct BotAgentLinks {
    var agent: (String) -> Void = { _ in }
    var part: (BotAgentPart) -> Void = { _ in }
    var message: () -> Void = {}
    /// T1 with this session
    var session: (_ agentId: String) -> Void = { _ in }
    var reviewer: () -> Void = {}
    var amplifiers: (_ agentId: String) -> Void = { _ in }
}

struct BotAgentView: View {
    @StateObject private var pages: BotAgentPages

    let name: String
    /// nil for the agent itself
    let part: BotAgentPart?
    let links: BotAgentLinks

    init(name: String, part: BotAgentPart? = nil, open: BotAgentsOpen, links: BotAgentLinks) {
        self.name = name
        self.part = part
        self.links = links
        _pages = StateObject(wrappedValue: open.pages(name))
    }

    var body: some View {
        TimelineView(.everyMinute) { clock in
            BotAgentPage(
                name: name, part: part, now: clock.date, links: links, agent: pages.agent, sessions: pages.sessions
            )
        }
        .modifier(BotPlaceFollowing { pages.follow($0, isShown: $1, in: $2) })
    }
}

private struct BotAgentPage: View {
    @EnvironmentObject private var host: SidecarHost

    let name: String
    let part: BotAgentPart?
    let now: Date
    let links: BotAgentLinks
    @ObservedObject var agent: BotHolder<BotAgentController>
    @ObservedObject var sessions: BotHolder<BotSessionsController>

    private var screen: BotAgentScreen? { agent.screen }

    var body: some View {
        Group {
            if host.isOff {
                SidecarHostStateView()
            } else {
                content
            }
        }
        .botPage(title: title, primary: part == nil && screen?.canMessage == true ? message : nil)
        // the thread opens over the page that lists it
        .sidecarSheet(part == .threads ? screen?.open : nil, id: \.key, onClose: { agent.controller?.closeThread() }) { open in
            BotAgentThreadSheet(item: open.item, shown: open.shown, now: now) { agent.controller?.retry() }
        }
        .modifier(BotSessionOpening(
            screen: part == .runs ? sessions.screen : nil, controller: sessions.controller, onOpen: links.session
        ))
    }

    private var message: KitAction {
        KitAction(label: sidecarText("bot_agent_message", sidecarName(name)), run: links.message)
    }

    private var title: String {
        switch part {
        case nil: return name
        case .summaries: return sidecarText("bot_agent_summary")
        case .threads:
            return Self.counted(sidecarText("bot_agent_threads"), screen?.threadCount, screen?.threads.count)
        case .children:
            return Self.counted(
                sidecarText("bot_agents_started_by", sidecarName(name)), screen?.childCount, screen?.children.count
            )
        case .runs:
            return Self.counted(sidecarText("bot_sessions_title"), screen?.runCount, screen?.runs.count)
        }
    }

    /// How many there are, where not all of them are here.
    private static func counted(_ title: String, _ count: Int?, _ shown: Int?) -> String {
        guard let count, let shown, shown < count else { return title }
        return sidecarText("bot_sessions_group_count", title, count)
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitSpace.gap(.block)) {
                KitRead(
                    shown: screen?.shown ?? .loading,
                    words: .page(
                        empty: sidecarText("bot_agent_gone"),
                        failed: sidecarText("something_went_wrong"),
                        notAllowed: sidecarText("sidecar_state_unavailable")
                    ),
                    skeletonCount: 4,
                    onRetry: { agent.controller?.retry() }
                ) {
                    if let screen, let facts = screen.facts {
                        switch part {
                        case nil: BotAgentOverview(
                            name: name, screen: screen, facts: facts, now: now, links: links,
                            onRetry: { agent.controller?.retry() },
                            onSkillLibrary: { agent.controller?.setSkillLibraryOn($0) }
                        )
                        case .summaries: summaries(screen)
                        case .threads: threads(screen)
                        case .children: children(screen)
                        case .runs: runs(screen)
                        }
                    }
                }
                if part == nil {
                    // also of a session that no longer runs, whose answer to a
                    // teammate can still wait here
                    BotAgentAccess(name: name)
                        // its sections stand apart by themselves, and it may have none
                        .padding(.top, -KitSpace.gap(.block))
                    if let screen, let facts = screen.facts, screen.shown.body == .content {
                        BotAgentAddress(name: name, isEnded: facts.isRetired)
                            .padding(.top, -KitSpace.gap(.block))
                        BotAgentEnd(name: name, end: screen.end) { agent.controller?.end() }
                    }
                }
            }
            .padding(.vertical, KitSpace.gap(.block))
            .padding(.horizontal, KitSpace.edge)
            .tabletReadableColumn()
        }
    }

    // MARK: what it has, each on its page

    private func summaries(_ screen: BotAgentScreen) -> some View {
        KitGroup {
            ForEach(Array(screen.summaries.enumerated()), id: \.offset) { _, summary in
                BotAgentSummaryText(summary: summary, now: now)
            }
        }
    }

    private func threads(_ screen: BotAgentScreen) -> some View {
        LazyVStack(spacing: 0) {
            KitRows(rows: screen.threads) { thread in
                KitRow(
                    title: BotAgentWords.members(thread),
                    supporting: KitRules.facts([
                        sidecarText("bot_agent_thread_messages", thread.messageCount),
                        thread.isClosed ? sidecarText("bot_agents_closed") : nil,
                    ]),
                    end: thread.at.map { .value(sidecarWhen($0, now: now)) } ?? .none
                ) { agent.controller?.openThread(thread.id) }
            }
        }
    }

    private func children(_ screen: BotAgentScreen) -> some View {
        LazyVStack(spacing: 0) {
            KitRows(rows: screen.children) { child in
                KitRow(
                    title: child.id,
                    supporting: KitRules.facts([child.hostName, child.task]),
                    end: .status(BotAgentWords.dot(of: child), BotAgentWords.state(of: child)),
                    supportingLines: 1
                ) { links.agent(child.id) }
            }
        }
    }

    private func runs(_ screen: BotAgentScreen) -> some View {
        LazyVStack(spacing: 0) {
            KitRows(rows: screen.runs) { run in
                let steps = sidecarText("bot_agent_run_entries", run.entryCount)
                KitRow(
                    title: run.at.map { sidecarWhen($0, now: now) } ?? steps,
                    supporting: KitRules.facts([run.model, run.at == nil ? nil : steps]),
                    end: run.isOpen ? .chip(sidecarText("bot_agent_run_open"), .info) : .go()
                ) { sessions.controller?.openRun(run.id, label: name) }
            }
        }
    }
}

/// What the agent is, and a row for each thing it has.
private struct BotAgentOverview: View {
    let name: String
    let screen: BotAgentScreen
    let facts: BotAgentScreen.Facts
    let now: Date
    let links: BotAgentLinks
    let onRetry: () -> Void
    let onSkillLibrary: (Bool) -> Void

    var body: some View {
        KitGroup {
            KitFacts(facts: BotAgentWords.facts(facts))
            if let library = screen.skillLibrary {
                skillLibrary(library)
            }
        }
        KitGroup {
            started
            summary
            part(sidecarText("bot_agent_threads"), screen.threadCount, none: sidecarText("bot_agent_no_threads"), .threads)
            if 0 < screen.childCount {
                part(sidecarText("bot_agents_started_by", sidecarName(name)), screen.childCount, none: "", .children)
            }
            runs
            if !facts.isRetired {
                KitRow(title: sidecarText("delivery_review_title"), end: .go(), action: links.reviewer)
                // its mentor and its memory are chosen on the session that is
                // open here
                if !facts.openAgentId.isEmpty {
                    KitRow(title: sidecarText("amp_title"), end: .go()) { links.amplifiers(facts.openAgentId) }
                }
            }
        }
    }

    /// The switch of its session alone, under its model, with why the last
    /// change of it wasn't saved.
    private func skillLibrary(_ library: BotAgentScreen.SkillLibrary) -> some View {
        let problem = SkillsWords.problem(library.errorId, library.errorText)
        return KitRow(
            title: sidecarText("skill_library_title"),
            supporting: problem,
            end: .toggle(isOn: library.isOn, onChange: onSkillLibrary),
            isWhole: true
        )
        .kitOnChange(of: problem) { problem in
            if let problem {
                KitAnnouncement.say(problem)
            }
        }
    }

    @ViewBuilder
    private var started: some View {
        let at = facts.startedAt.map { sidecarWhen($0, now: now) }
        if !facts.parentName.isEmpty {
            let parent = sidecarName(facts.parentName)
            KitRow(
                title: at.map { sidecarText("bot_agent_started_by_at", parent, $0) }
                    ?? sidecarText("bot_agents_started_by", parent),
                end: .go()
            ) { links.agent(facts.parentName) }
        } else if let at {
            KitRow(title: sidecarText("bot_agent_started_by_you_at", at))
        }
    }

    @ViewBuilder
    private var summary: some View {
        let title = sidecarText("bot_agent_summary")
        if let latest = screen.summaries.first {
            KitRow(
                title: title,
                supporting: latest.isWithheld ? sidecarText("bot_agent_summary_withheld") : latest.text,
                end: .go(),
                supportingLines: 2
            ) { links.part(.summaries) }
        } else {
            KitRow(title: title, supporting: sidecarText("bot_agent_no_summaries"))
        }
    }

    @ViewBuilder
    private var runs: some View {
        let title = sidecarText("bot_sessions_title")
        switch screen.runsShown.body {
        case .failed:
            KitRow(
                title: title,
                supporting: sidecarText("something_went_wrong"),
                end: .act(KitAction(label: String(localized: "Retry"), run: onRetry))
            )
        case .skeleton:
            KitRow(title: title, end: .busy)
        case .content, .empty:
            part(title, screen.runCount, none: sidecarText("bot_agent_no_runs"), .runs)
        default:
            // no harness runs on this device, so there is nothing its runs
            // could be read through
            KitRow(title: title, supporting: sidecarText("sidecar_state_unavailable"))
        }
    }

    /// How many there are, and the way to them; or that there are none.
    @ViewBuilder
    private func part(_ title: String, _ count: Int, none: String, _ part: BotAgentPart) -> some View {
        if count == 0 {
            KitRow(title: title, supporting: none)
        } else {
            KitRow(title: title, end: .go(count.formatted())) { links.part(part) }
        }
    }
}

/// The way to end the agent, apart from the rest and last, or that it has
/// ended. Nothing else ends one: no link, no notification and no other row.
private struct BotAgentEnd: View {
    let name: String
    let end: BotAgentScreen.End
    let onEnd: () -> Void

    @State private var confirmation: KitConfirmation?

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if let words = BotAgentWords.ended(end.outcomeId, name: name) {
                KitPlainText(text: words)
                if end.isDone, !end.hasLeft {
                    KitNote(text: sidecarText("bot_agent_end_later"))
                }
            }
            if !end.isDone, end.isOffered || end.isRunning {
                KitGroup {
                    KitRow(
                        title: sidecarText("bot_agent_end"), end: end.isRunning ? .busy : .none,
                        isEnabled: !end.isRunning, isDanger: true, action: ask
                    )
                }
            }
        }
        .kitConfirmation($confirmation)
        .kitOnChange(of: end.outcomeId) { outcomeId in
            if let words = BotAgentWords.ended(outcomeId, name: name) {
                KitAnnouncement.say(words)
            }
        }
    }

    private func ask() {
        confirmation = KitConfirmation(
            title: sidecarText("bot_agent_end_title", sidecarName(name)),
            message: sidecarText("bot_agent_end_body"),
            action: KitAction(label: sidecarText("bot_agent_end"), isDanger: true, run: onEnd)
        )
    }
}

private struct BotAgentSummaryText: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let summary: BotAgentScreen.Summary
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            if let at = summary.at {
                Text(verbatim: sidecarWhen(at, now: now))
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            Text(verbatim: summary.isWithheld ? sidecarText("bot_agent_summary_withheld") : summary.text)
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(
                    summary.isWithheld ? themeManager.currentTheme.textMutedColor : themeManager.currentTheme.textColor
                )
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, KitSpace.edge)
        .padding(.vertical, KitSpace.m)
    }
}

extension BotAgentWords {
    /// Whom a thread is with.
    static func members(_ thread: BotAgentScreen.Thread) -> String {
        let names = (thread.isWithPerson ? [sidecarText("bot_agents_you")] : []) + thread.names
        return names.isEmpty ? sidecarText("bot_agents_all_agents") : names.joined(separator: ", ")
    }

    static func facts(_ facts: BotAgentScreen.Facts) -> [KitFact] {
        let word = state(facts.stateId, isRetired: facts.isRetired, isStopped: facts.isStopped)
        let state = KitRules.facts([word] + BotWorkWords.counts(facts.counts)) ?? word
        var strength: String?
        switch facts.strength {
        case "strong": strength = sidecarText("bot_harness_strong")
        case "weak": strength = sidecarText("bot_harness_weak")
        default: break
        }
        let rest: [(String, String?)] = [
            (sidecarText("bot_agent_task"), KitRules.facts([facts.task, facts.activity])),
            (sidecarText("bot_agent_runs_on"), facts.hostName),
            (sidecarText("bot_agent_model"), facts.model),
            (sidecarText("bot_agent_harness"), KitRules.facts([facts.harness, strength])),
        ]
        return [
            facts.isTrusted
                ? KitFact(label: sidecarText("bot_agent_status"), value: state)
                : KitFact(
                    label: sidecarText("bot_agent_status"),
                    value: KitRules.facts([state, sidecarText("bot_agents_unverified")]) ?? state,
                    tone: .caution
                ),
        ] + rest.compactMap { label, value in
            guard let value, !value.isEmpty else { return nil }
            return KitFact(label: label, value: value)
        }
    }
}
