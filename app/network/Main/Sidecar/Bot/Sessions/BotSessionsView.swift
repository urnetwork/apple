//
//  BotSessionsView.swift
//  URnetwork
//
//  Every session newest first (DESIGN-UI T9), with search over what was said
//  in them, going on with one here (T10), watching one that another device
//  runs, Compact on the current one, and New session.
//

import SwiftUI
import URnetworkSdk

struct BotSessionsView: View {
    /// what is looked for as it opens, "" for all
    let words: String
    /// T1's session, "" for none
    let currentAgentId: String
    /// T1 shows the session of this agent
    let onOpen: (String) -> Void
    /// a file that a search found named in a session
    let onFile: (_ path: String, _ agentId: String) -> Void
    let onNew: () -> Void
    let onCompact: () -> Void

    var body: some View {
        SidecarScreen(open: BotSessionsController.init) { screen, controller in
            BotSessionsPage(
                screen: screen, controller: controller, words: words, currentAgentId: currentAgentId,
                onFile: onFile, onNew: onNew, onCompact: onCompact
            )
            .modifier(BotSessionOpening(screen: screen, controller: controller, onOpen: onOpen))
        }
    }
}

private struct BotSessionsPage: View {
    /// What the controller is told, again for each new one.
    private struct Told: Equatable {
        let controller: ObjectIdentifier?
        let currentAgentId: String
    }

    let screen: BotSessionsScreen?
    let controller: BotSessionsController?
    let currentAgentId: String
    let onFile: (_ path: String, _ agentId: String) -> Void
    let onNew: () -> Void
    let onCompact: () -> Void

    @State private var query: String
    /// the clock the rows' times and headings are drawn against
    @State private var now = Date()

    init(
        screen: BotSessionsScreen?,
        controller: BotSessionsController?,
        words: String,
        currentAgentId: String,
        onFile: @escaping (_ path: String, _ agentId: String) -> Void,
        onNew: @escaping () -> Void,
        onCompact: @escaping () -> Void
    ) {
        self.screen = screen
        self.controller = controller
        self.currentAgentId = currentAgentId
        self.onFile = onFile
        self.onNew = onNew
        self.onCompact = onCompact
        _query = State(initialValue: words)
    }

    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        ZStack {
            // the list stands where the person left it when they leave the
            // joined session
            list
                .botPage(
                    title: sidecarText("bot_sessions_title"),
                    primary: KitAction(label: sidecarText("bot_run_new_session"), run: onNew)
                )
                .opacity(screen?.joined == nil ? 1 : 0)
                .accessibilityHidden(screen?.joined != nil)
                .allowsHitTesting(screen?.joined == nil)
            if let screen, let joined = screen.joined {
                BotSessionJoinedView(joined: joined, rows: screen.joinedRows, controller: controller)
                    .id(joined.key)
            }
        }
        #if os(iOS)
        .navigationBarBackButtonHidden(screen?.joined != nil)
        #endif
        .task(id: Told(controller: controller.map(ObjectIdentifier.init), currentAgentId: currentAgentId)) {
            controller?.setCurrentAgent(currentAgentId)
            if !query.isEmpty {
                controller?.setQuery(query)
            }
            while !Task.isCancelled {
                now = Date()
                controller?.setDays(now: now)
                let minute: TimeInterval = 60
                let left = minute - now.timeIntervalSince1970.truncatingRemainder(dividingBy: minute)
                try? await Task.sleep(nanoseconds: UInt64((left + 0.01) * 1_000_000_000))
            }
        }
        .onChange(of: query) { controller?.setQuery($0) }
    }

    private var list: some View {
        KitWindowList(
            rows: shown.body == .content ? screen?.rows ?? SidecarRows() : SidecarRows(),
            newest: .first,
            failed: sidecarText("bot_sessions_list_failed"),
            group: { session in
                screen?.counts[session.periodId].map { BotSessionWords.group(session.periodId, count: $0) } ?? ""
            },
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) }
        ) { session in
            BotSessionRow(
                session: session, now: now, isJoinDenied: screen?.joinDeniedById.isEmpty == false,
                controller: controller, onFile: onFile, onCompact: onCompact
            )
        } head: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if let screen, shown.body == .content {
                    narrow(screen)
                }
                KitRead(
                    shown: shown,
                    words: .page(
                        empty: sidecarText("bot_sessions_empty"),
                        failed: sidecarText("bot_sessions_list_failed"),
                        unavailable: BotSessionWords.refusal(shown.errorId)
                            ?? sidecarText("bot_sessions_history_unavailable"),
                        notAllowed: sidecarText("bot_sessions_refused")
                    ),
                    skeletonCount: 5,
                    onRetry: { controller?.retry() }
                ) {}
            }
            .padding(.top, KitSpace.gap(.block))
        }
    }

    /// The search and the devices, over the rows and scrolling with them.
    @ViewBuilder
    private func narrow(_ screen: BotSessionsScreen) -> some View {
        if 0 < screen.sessionCount {
            KitSearch(text: $query, label: sidecarText("bot_sessions_search_field"))
                .onSubmit { controller?.search() }
        }
        if screen.canFilter {
            KitFilters(
                options: screen.devices.map { device in
                    KitOption(id: device.id, label: KitRules.facts([
                        device.name.isEmpty ? BotSessionWords.unnamed(isHere: device.isHere) : device.name,
                        device.count.formatted(),
                    ]) ?? "")
                },
                selected: [screen.deviceId],
                onToggle: { controller?.setDevice($0 == screen.deviceId ? "" : $0) }
            )
        }
        // it stands once, over the rows that offer nothing for it
        if screen.rows.rows.contains(where: { $0.actionId == SdkSidecarSessionActionUnavailable }),
           let denied = BotHarnessWords.denied(screen.joinDeniedById) {
            KitNote(text: denied)
        }
        if let line = BotSessionWords.search(screen) {
            let act = screen.canRetrySearch
                ? KitAction(label: String(localized: "Retry")) { controller?.search() }
                : KitAction(label: String(localized: "Clear")) { query = "" }
            if screen.rows.rows.isEmpty {
                KitMessage(text: line, action: act)
            } else {
                HStack(spacing: KitSpace.s) {
                    KitNote(text: line)
                    KitButton(action: act, weight: .text)
                }
            }
        }
    }
}

/// One session: its name, who has it in use or where it last ran, when, and
/// the one thing to do with it. Under it are the files that a search found
/// named in it, by their exact paths.
private struct BotSessionRow: View {
    let session: BotSessionsScreen.Session
    let now: Date
    /// the network, or this computer, lets no session of another device be
    /// joined. The page says why
    let isJoinDenied: Bool
    let controller: BotSessionsController?
    let onFile: (_ path: String, _ agentId: String) -> Void
    let onCompact: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            KitRow(
                title: BotSessionWords.name(session.label, key: session.id),
                supporting: BotSessionWords.facts(session, now: now, isJoinDenied: isJoinDenied),
                supportingShort: session.isCurrent ? BotSessionWords.facts(session, now: now, hasTime: false) : nil,
                end: end
            )
            ForEach(Array(session.files.enumerated()), id: \.offset) { _, file in
                KitRow(
                    title: BotSessionWords.fileName(file.path), supporting: sidecarAddress(file.path), end: .go()
                ) { onFile(file.path, file.agentId) }
            }
        }
    }

    private var end: KitEnd {
        switch session.actionId {
        case SdkSidecarSessionActionWorking:
            return .status(.working, sidecarText("bot_harnesses_working"))
        case SdkSidecarSessionActionCompact:
            return .act(KitAction(label: sidecarText("bot_run_compact"), run: onCompact))
        case SdkSidecarSessionActionJoin:
            return .act(KitAction(label: sidecarText("bot_sessions_join")) { controller?.choose(session) })
        case SdkSidecarSessionActionOpen, SdkSidecarSessionActionSwitch:
            return .act(KitAction(label: sidecarText("bot_sessions_switch")) { controller?.choose(session) })
        case SdkSidecarSessionActionUnavailable where !isJoinDenied:
            return .act(KitAction(label: String(localized: "Retry")) { controller?.retry() })
        default:
            return .none
        }
    }
}

enum BotSessionWords {
    /// as much of a run's id as tells two apart
    private static let idCount = 8

    static func name(_ label: String, key: String) -> String {
        label.isEmpty ? sidecarText("bot_sessions_run_id", String(key.prefix(idCount))) : label
    }

    static func fileName(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    static func unnamed(isHere: Bool) -> String {
        isHere ? sidecarText("bot_run_this_device") : sidecarText("bot_sessions_another_device")
    }

    /// Without its time for the current session's row, where there is no room
    /// for all of it.
    static func facts(
        _ session: BotSessionsScreen.Session, now: Date, hasTime: Bool = true, isJoinDenied: Bool = false
    ) -> String? {
        KitRules.facts([
            session.isCurrent ? sidecarText("bot_sessions_current") : nil,
            session.actionId == SdkSidecarSessionActionUnavailable && !isJoinDenied
                ? sidecarText("remote_harnesses_state_unknown") : nil,
            place(session),
            // how full it is shows only once that is a reason to compact it
            session.isContextNearFull
                ? sidecarText("bot_sessions_context_used", BotRunWords.share(percent: session.contextPercent)) : nil,
            hasTime ? session.lastAt.map { when($0, periodId: session.periodId, now: now) } : nil,
        ])
    }

    /// Under Yesterday the hour alone: the heading says the day.
    static func when(_ at: Date, periodId: String, now: Date) -> String {
        periodId == SdkSidecarSessionPeriodYesterday
            ? at.formatted(date: .omitted, time: .shortened) : sidecarWhen(at, now: now)
    }

    private static func place(_ session: BotSessionsScreen.Session) -> String {
        // Current says that it is in use
        if !session.isCurrent && session.isHeld {
            return sidecarText(
                "bot_sessions_join_holder",
                session.holderName.isEmpty ? sidecarText("bot_sessions_another_device") : sidecarName(session.holderName)
            )
        }
        if !session.isCurrent && session.isInUseHere {
            return sidecarText("bot_sessions_in_use_here")
        }
        return session.isHere || session.deviceName.isEmpty ? unnamed(isHere: session.isHere) : session.deviceName
    }

    /// Only the device that runs a joined session has its plan.
    static func plan(of joined: BotSessionsScreen.Joined) -> String {
        joined.deviceName.isEmpty
            ? sidecarText("bot_work_on_other_device") : sidecarText("bot_work_on_device", sidecarName(joined.deviceName))
    }

    /// "Today · 8", over the sessions of that time.
    static func group(_ periodId: String, count: Int) -> String {
        let period: String
        switch periodId {
        case SdkSidecarSessionPeriodToday: period = sidecarText("burner_today")
        case SdkSidecarSessionPeriodYesterday: period = sidecarText("burner_yesterday")
        case SdkSidecarSessionPeriodPastWeek: period = sidecarText("burner_search_past_week")
        default: period = sidecarText("bot_sessions_earlier")
        }
        return sidecarText("bot_sessions_group_count", period, count)
    }

    /// What the search came to where its rows alone don't say it.
    static func search(_ screen: BotSessionsScreen) -> String? {
        switch screen.searchId {
        case SdkSidecarSessionSearchFailed: return sidecarText("bot_sessions_failed")
        case SdkSidecarSessionSearchUnavailable: return sidecarText("bot_sessions_history_unavailable")
        case SdkSidecarSessionSearchPartial: return sidecarText("bot_sessions_partial")
        case SdkSidecarSessionSearchComplete:
            return screen.rows.rows.isEmpty ? sidecarText("bot_sessions_no_matches") : nil
        default: return nil
        }
    }

    /// Why a session can't be read or gone on with; nil for a reason with no
    /// words of its own.
    /// Why a joined session shows nothing that comes: this device may not open
    /// it, or the link to it ended.
    static func ended(_ joined: BotSessionsScreen.Joined) -> String {
        if let denied = BotHarnessWords.denied(joined.errorId) {
            return denied
        }
        if joined.errorId == SdkSidecarReadNotAllowed {
            return sidecarText(
                "sidecar_thread_link_denied",
                joined.deviceName.isEmpty ? unnamed(isHere: false) : sidecarName(joined.deviceName)
            )
        }
        return sidecarText("bot_agents_live_unavailable")
    }

    static func refusal(_ errorId: String) -> String? {
        switch errorId {
        case SdkSidecarSessionErrorNoHarness: return sidecarText("bot_sessions_no_harness")
        case SdkSidecarSessionErrorLive: return sidecarText("bot_sessions_switch_live")
        case SdkSidecarSessionErrorLiveUnknown: return sidecarText("bot_sessions_switch_live_unknown")
        case SdkSidecarSessionErrorNotHeld: return sidecarText("bot_sessions_switch_not_held")
        case SdkSidecarSessionErrorContext: return sidecarText("bot_sessions_switch_context")
        case SdkSidecarSessionErrorNotFound: return sidecarText("bot_sessions_switch_not_found")
        case SdkSidecarSessionErrorHeld: return sidecarText("bot_sessions_switch_held")
        default: return nil
        }
    }
}

extension View {
    /// A kit page whose one act stands at its foot, and as words in its bar
    /// where the window is low.
    func botPage(title: String, primary: KitAction?, menu: [KitAction] = []) -> some View {
        modifier(BotPage(title: title, primary: primary, menu: menu))
    }
}

private struct BotPage: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var textScale: Double = 1
    @State private var isLow = false

    let title: String
    let primary: KitAction?
    let menu: [KitAction]

    func body(content: Content) -> some View {
        content
            .kitPage(title: title, action: isLow ? primary : nil, menu: menu, primary: isLow ? nil : primary)
            .background(
                GeometryReader { page in
                    let room = BotRoom(width: page.size.width, height: page.size.height, textScale: textScale)
                    Color.clear
                        .onAppear { isLow = room.isLow }
                        .onChange(of: room.isLow) { isLow = $0 }
                }
            )
    }
}
