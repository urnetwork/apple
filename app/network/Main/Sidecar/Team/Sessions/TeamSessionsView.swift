//
//  TeamSessionsView.swift
//  URnetwork
//
//  Account > Team > Shared sessions: what the Team's people show each other,
//  asking to use one, and using it. Asking gives nothing away: whoever the
//  session belongs to answers.
//

import SwiftUI
import URnetworkSdk

struct TeamSessionsView: View {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    let open: SidecarAccountOpen

    var body: some View {
        SidecarDetailScreen(
            open: { TeamSessionsController($0) },
            detailId: { $0.use.map { "\($0.id)" } },
            onCloseDetail: { $0.closeUse() }
        ) { screen, controller in
            TeamSessionsPage(screen: screen ?? TeamSessionsScreen(), controller: controller, onOwn: openOwn, onGone: open.back)
                // what the person typed is of one controller
                .id(controller.map { ObjectIdentifier($0) })
        } detail: { screen, controller in
            if let use = screen.use {
                TeamSessionUsePage(screen: screen, use: use, controller: controller)
            }
        }
    }

    /// A session of the person's own, where the Bot area has it.
    private func openOwn(_ session: TeamSessionsScreen.Session) {
        deepLinkRouter.open(.place(.bot([.agent(name: session.name)])))
    }
}

private struct TeamSessionsPage: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: TeamSessionsScreen
    let controller: TeamSessionsController?
    let onOwn: (TeamSessionsScreen.Session) -> Void
    let onGone: () -> Void

    @State private var query = ""

    var body: some View {
        KitScreen(title: sidecarText("agent_access_title")) {
            if screen.use == nil || besideId != nil {
                TeamSessionNotice(notice: screen.notice) { controller?.dismissNotice() }
            }
            KitPageNote(sidecarText("agent_access_line"))
            if screen.isClosedByRules {
                KitSection {
                    KitMessage(
                        text: [
                            sidecarText("agent_access_rules_closed"),
                            screen.canChangeRules ? sidecarText("agent_access_rules_closed_admin") : nil,
                        ].compactMap { $0 }.joined(separator: "\n"),
                        isInCard: true
                    )
                }
            }
            if screen.offersSearch {
                KitSection {
                    KitSearch(text: $query, label: sidecarText("bot_sessions_search_field"))
                }
            }
            KitRead(
                shown: screen.shown,
                words: TeamWords.read(
                    screen.shown,
                    empty: sidecarText("agent_access_empty") + "\n" + sidecarText("agent_access_empty_line"),
                    failed: sidecarText("team_failed")
                ),
                skeletonCount: 4,
                onRetry: { controller?.refresh() }
            ) {
                if screen.hasNoMatch {
                    KitPageNote(sidecarText("repo_access_no_match"))
                }
                ForEach(screen.groups) { group in
                    KitSection(title: group.sessions.first.flatMap(place)) {
                        if let person = group.sessions.first?.personName, !person.isEmpty {
                            KitPlainNote(text: sidecarAddress(person))
                                .padding(.bottom, KitSpace.gap(.tight))
                                .privacySensitive()
                        }
                        KitRows(rows: group.sessions, content: row)
                    }
                }
                if screen.hasMore {
                    KitButton(
                        action: KitAction(label: sidecarText("bot_run_show_more")) { controller?.loadMore() },
                        weight: .text
                    )
                }
            }
            .padding(.top, KitSpace.gap(.block))
        }
        .onChange(of: query) { controller?.search($0) }
        // the row that led here is gone too
        .kitOnChange(of: screen.isGone) { isGone in
            if isGone {
                onGone()
            }
        }
        // over a session that is open its page asks
        .modifier(TeamSessionQuestions(screen: screen, controller: controller, isShown: screen.use == nil))
    }

    private func place(_ session: TeamSessionsScreen.Session) -> String? {
        TeamSessionsWords.place(harnessName: session.harnessName, deviceName: session.deviceName)
    }

    private func row(_ session: TeamSessionsScreen.Session) -> some View {
        KitRow(
            title: sidecarName(session.name),
            supporting: TeamSessionsWords.row(session),
            end: end(of: session),
            isSelected: besideId != nil && screen.use?.session.id == session.id,
            titleLines: 2,
            action: action(of: session)
        )
        .privacySensitive()
    }

    private func action(of session: TeamSessionsScreen.Session) -> (() -> Void)? {
        if session.isOwn {
            return { onOwn(session) }
        }
        return session.canOpen ? { controller?.openUse(session) } : nil
    }

    private func end(of session: TeamSessionsScreen.Session) -> KitEnd {
        if session.isTakingBack {
            return .busy
        }
        if session.canTakeBack {
            return .act(KitAction(label: sidecarText("approvals_lasting_take_back")) { controller?.takeBack(session) })
        }
        if session.canAsk {
            return .act(KitAction(label: sidecarText("agent_access_ask")) { controller?.startAsk(session) })
        }
        return session.isOwn || session.canOpen ? .go() : .none
    }
}

/// The sheet that asks and the question before the person gives an access up.
private struct TeamSessionQuestions: ViewModifier {
    let screen: TeamSessionsScreen
    let controller: TeamSessionsController?
    /// one of the pages asks, and not both
    let isShown: Bool

    func body(content: Content) -> some View {
        content
            .sidecarSheet(isShown ? screen.ask : nil, id: { "\($0.id)" }, onClose: { controller?.closeAsk() }) { ask in
                TeamSessionAskSheet(ask: ask, controller: controller)
            }
            .teamSessionEnd(isShown ? screen.end : nil, controller: controller)
    }
}

extension View {
    /// The question before an access ends. The session goes on for its
    /// own person.
    func teamSessionEnd(_ end: TeamSessionsScreen.End?, controller: TeamSessionsController?) -> some View {
        sidecarSheet(end, id: { "\($0.id)" }, onClose: { controller?.cancelEnd() }) { end in
            let question = TeamSessionsWords.question(end)
            SidecarQuestion(
                title: question.title,
                message: question.message,
                confirm: KitAction(label: question.confirm, isDanger: true) { controller?.confirm(end) },
                onCancel: { controller?.cancelEnd() }
            )
        }
    }
}

/// What came of the last act, until the person puts it away.
struct TeamSessionNotice: View {
    let notice: TeamSessionsScreen.Notice?
    let onDismiss: () -> Void

    var body: some View {
        if let words = notice.flatMap(TeamSessionsWords.notice) {
            KitSection {
                KitMessage(
                    text: words, action: KitAction(label: sidecarText("dismiss"), run: onDismiss), isInCard: true
                )
                .onAppear { KitAnnouncement.say(words) }
                // one that nobody was sure of becomes the done one by itself
                .kitOnChange(of: words) { KitAnnouncement.say($0) }
            }
        }
    }
}

/// What to ask for: to do what, for how long, up to what limit, and why. It
/// says what a yes would take the place of, and what it never gives.
private struct TeamSessionAskSheet: View {
    let ask: TeamSessionsScreen.Ask
    let controller: TeamSessionsController?

    private var isIdle: Bool { !ask.isSending && ask.session != nil && controller != nil }

    var body: some View {
        KitSheet(heading: TeamSessionsWords.title(ask)) {
            if let session = ask.session {
                KitPlainText(text: sidecarName(session.name))
                    .privacySensitive()
                if let answered = TeamSessionsWords.answeredBy(session.personName) {
                    KitPageNote(answered)
                }
            }
            KitSection(title: sidecarText("approval_field_access")) {
                KitGroup {
                    ForEach(levels) { level in
                        KitRow(
                            title: level.label, end: .choice(isChosen: level.id == ask.levelId), isEnabled: isIdle,
                            isWhole: true, action: { controller?.setLevel(level.id, of: ask) }
                        )
                    }
                }
            }
            KitSection(title: sidecarText("repo_access_how_long")) {
                KitGroup {
                    ForEach(times) { time in
                        KitRow(
                            title: time.label, end: .choice(isChosen: time.id == ask.hours), isEnabled: isIdle,
                            action: { controller?.setHours(time.id, of: ask) }
                        )
                    }
                }
            }
            if !ask.limitChoices.isEmpty {
                KitSection(title: sidecarText("agent_access_limit"), note: sidecarText("agent_access_limit_note")) {
                    KitGroup {
                        ForEach(ask.limitChoices, id: \.self) { usd in
                            KitRow(
                                title: TeamSessionsWords.limit(usd), end: .choice(isChosen: usd == ask.limitUsd),
                                isEnabled: isIdle, action: { controller?.setLimit(usd, of: ask) }
                            )
                        }
                    }
                }
            }
            KitSection {
                BotFormField(
                    label: sidecarText("repo_access_reason"), value: ask.reason, kind: .words,
                    note: ask.isReasonTooLong ? sidecarText("repo_access_reason_long") : nil, isEnabled: isIdle
                ) { controller?.setReason($0, of: ask) }
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                // both directly over Send, and never folded away
                if let replaces = TeamSessionsWords.replaces(ask) {
                    KitNote(text: replaces, tone: .caution)
                }
                if ask.isPrompt {
                    if let session = ask.session, session.isOfOtherHarness {
                        KitNote(text: sidecarText(
                            "agent_access_way_asked", TeamSessionsWords.person(session.personName)
                        ))
                    }
                    KitNote(text: TeamSessionsWords.cannot(ask.session?.personName ?? ""))
                }
                if !ask.errorId.isEmpty {
                    let words = TeamSessionsWords.error(ask.errorId, answeredOnName: "")
                    KitNote(text: words, tone: .caution)
                        .onAppear { KitAnnouncement.say(words) }
                }
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !ask.isSending) {
                        controller?.closeAsk()
                    },
                    primary: KitAction(label: String(localized: "Send"), isEnabled: ask.canSend && isIdle) {
                        controller?.send(ask)
                    },
                    isBusy: ask.isSending
                )
            }
        }
    }

    private var levels: [KitOption<String>] {
        ask.levelIds.compactMap { id in TeamSessionsWords.level(id).map { KitOption(id: id, label: $0) } }
    }

    private var times: [KitOption<Int64>] {
        ask.hourChoices.compactMap { hours in TeamProjectsWords.hours(hours).map { KitOption(id: hours, label: $0) } }
    }
}

/// A teammate's session: how it is, a task for it, and the newest task's
/// answer once its person sent it. There is no list of earlier ones.
private struct TeamSessionUsePage: View {
    @EnvironmentObject private var fields: SidecarFields

    let screen: TeamSessionsScreen
    let use: TeamSessionsScreen.Use
    let controller: TeamSessionsController?

    private var session: TeamSessionsScreen.Session { use.session }
    /// What is typed is of one task: the next one's field is a new one, once
    /// this was taken and never at the press.
    private var draft: Binding<String> { fields.binding("task \(use.sentCount)", "") }
    private var isEmpty: Bool { draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        KitScreen(title: sidecarName(session.name)) {
            TeamSessionNotice(notice: screen.notice) { controller?.dismissNotice() }
            KitSection {
                KitGroup {
                    KitRow(
                        title: TeamSessionsWords.place(harnessName: session.harnessName, deviceName: session.deviceName)
                            ?? TeamSessionsWords.person(session.personName),
                        supporting: whose,
                        end: use.stateId == SdkSidecarAgentUseLoading ? .busy : .none,
                        titleLines: 2
                    )
                    .privacySensitive()
                    if let state = TeamSessionsWords.use(use.stateId) {
                        KitRow(title: state, end: stateEnd, isWhole: true)
                            .kitOnChange(of: state) { KitAnnouncement.say($0) }
                    }
                }
            }
            if let held = TeamSessionsWords.held(use.heldId, way: use.way) {
                KitSection {
                    KitNote(text: held, tone: .caution)
                        .onAppear { KitAnnouncement.say(held) }
                }
            }
            answer
            if use.isPrompt, use.takesTasks {
                task
            }
            more
        }
        .modifier(TeamSessionQuestions(screen: screen, controller: controller, isShown: true))
    }

    /// Whose it is, and what the person may do with it.
    private var whose: String? {
        let lines = [
            session.personName.isEmpty ? nil : sidecarAddress(session.personName), TeamSessionsWords.given(session),
            use.isPrompt ? TeamSessionsWords.tasks(use.way) : nil,
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private var stateEnd: KitEnd {
        if use.stateId == SdkSidecarAgentUseEnded, session.canAsk {
            return .act(KitAction(label: sidecarText("agent_access_ask")) { controller?.startAsk(session) })
        }
        guard use.isPrompt else { return .none }
        if use.isStopping {
            return .busy
        }
        return use.canStop
            ? .act(KitAction(label: sidecarText("bot_run_stop")) { controller?.stopTask(use) })
            : .none
    }

    @ViewBuilder
    private var answer: some View {
        if let answer = use.answer {
            if answer.stateId == SdkSidecarAgentAnswerSent {
                KitSection(
                    title: sidecarText("agent_access_answer"),
                    action: KitAction(label: String(localized: "Copy")) { KitCopy.copy(answer.text) }
                ) {
                    // another person's session wrote it: no link, no command
                    // and no picture in it does anything
                    KitCode(text: answer.text, isWords: true)
                }
                .privacySensitive()
            } else if let words = TeamSessionsWords.answer(answer, personName: session.personName) {
                KitSection {
                    KitPlainText(text: words)
                        .kitOnChange(of: words) { KitAnnouncement.say($0) }
                }
            }
        }
    }

    private var task: some View {
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                BotFormField(
                    label: sidecarText("bot_agent_task"), value: draft.wrappedValue, kind: .words,
                    isEnabled: controller != nil && !use.isSending
                ) { draft.wrappedValue = $0 }
                    .id(use.sentCount)
                KitButton(
                    action: KitAction(
                        label: String(localized: "Send"),
                        isEnabled: use.canSend && !use.isSending && !isEmpty && controller != nil
                    ) { controller?.sendTask(draft.wrappedValue, to: use) },
                    weight: .primary, isBusy: use.isSending
                )
                KitNote(text: TeamSessionsWords.cannot(session.personName))
            }
        }
    }

    /// Asking for more, or for a new limit, and giving up what there is. One that
    /// ended has its button beside that.
    @ViewBuilder
    private var more: some View {
        if use.stateId != SdkSidecarAgentUseEnded, session.canAsk || session.canOpen {
            KitSection {
                KitGroup {
                    if session.canAsk {
                        KitRow(title: sidecarText("agent_access_ask"), isEnabled: controller != nil) {
                            controller?.startAsk(session)
                        }
                    }
                    if session.canOpen {
                        KitRow(
                            title: sidecarText("agent_access_give_up"), isEnabled: controller != nil, isDanger: true,
                            action: { controller?.askGiveUp(session) }
                        )
                    }
                }
            }
        }
    }
}
