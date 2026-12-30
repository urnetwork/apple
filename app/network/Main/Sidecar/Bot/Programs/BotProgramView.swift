//
//  BotProgramView.swift
//  URnetwork
//
//  One program (DESIGN-UI T14): what it does now, its agents, its runs, how a
//  run of it goes, what amplifies it (T31), and where it came from.
//

import SwiftUI
import URnetworkSdk

struct BotProgramView: View {
    @StateObject private var memory = BotHolder(MemoryController.init)

    let programId: String
    let links: BotProgramLinks

    var body: some View {
        SidecarScreen(open: { BotProgramController($0, programId: programId) }) { screen, controller in
            BotProgramBody(programId: programId, screen: screen, controller: controller, memory: memory, links: links)
        }
        .modifier(BotPlaceFollowing { host, isShown, _ in
            memory.follow(host.source, id: host.ready.map { AnyHashable($0.id) }, isShown: isShown)
        })
    }
}

private struct BotProgramBody: View {
    @State private var asked: KitConfirmation?
    /// every run and not the last three
    @State private var isEveryRunShown = false
    /// the drawing over the page, where it has no room in it
    @State private var isDrawingShown = false
    @State private var isChoosingRefineModel = false
    /// the model that was chosen, until its list has gone
    @State private var refineModel: String?
    /// the run that was started here opens once
    @State private var openedRunId = ""

    let programId: String
    let screen: BotProgramScreen?
    let controller: BotProgramController?
    @ObservedObject var memory: BotHolder<MemoryController>
    let links: BotProgramLinks

    var body: some View {
        TimelineView(.everyMinute) { clock in
            content(now: clock.date)
        }
        .kitPage(title: screen?.page?.program.name ?? sidecarText("bot_programs_title"), menu: menu)
        .kitFoot(isShown: screen?.page.map { $0.canStop || $0.canRun || !$0.importName.isEmpty } ?? false) { foot }
        .kitConfirmation($asked)
        .modifier(BotProgramSheets(programId: programId, screen: screen, controller: controller, links: links))
        .signedInSheet(isPresented: $isDrawingShown) { drawing }
        .signedInSheet(isPresented: $isChoosingRefineModel, onDismiss: {
            // its review opens over the page, once the list has gone from it
            if let model = refineModel {
                refineModel = nil
                controller?.reviewRefine(true, model: model)
            }
        }) {
            BotModelChoiceSheet(onCancel: { isChoosingRefineModel = false }) { model in
                refineModel = model
                isChoosingRefineModel = false
            }
        }
        .onChange(of: screen?.startedRunId ?? "") { runId in
            guard !runId.isEmpty, runId != openedRunId else { return }
            openedRunId = runId
            links.run(runId, screen?.page?.program.name ?? "")
        }
    }

    private func content(now: Date) -> some View {
        KitColumn {
            KitRead(
                shown: screen?.shown ?? .loading,
                words: .page(empty: sidecarText("programs_failed"), failed: sidecarText("programs_failed")),
                skeletonCount: 6,
                onRetry: { controller?.retry() }
            ) {
                if let screen, let page = screen.page {
                    if !screen.failedId.isEmpty {
                        KitOutcome(sidecarText(
                            screen.failedId == SdkSidecarProgramActKeep
                                ? "programs_keep_failed" : "connected_apps_unconfirmed"
                        ))
                    }
                    if let notChecked = page.notChecked {
                        BotProgramOff(
                            notChecked: notChecked,
                            keepingId: screen.makingId == SdkSidecarProgramActKeep ? screen.makingKey : "",
                            onKeep: askKeep
                        )
                    }
                    if page.isPartial || screen.hasStatusFailed {
                        KitPageNote(sidecarText("programs_partial"))
                    }
                    BotProgramNow(page: page, now: now, links: links)
                    BotProgramAgents(
                        page: page, graph: screen.graph, controller: controller, isDrawingShown: isDrawingShown,
                        onDraw: { isDrawingShown = true }, onAgent: { links.open(.agent(name: $0)) }
                    )
                    BotProgramRuns(
                        screen: screen, now: now, isEveryRunShown: $isEveryRunShown,
                        onMore: { controller?.loadOlderRuns() },
                        onRun: { links.run($0.id, page.program.name) }
                    )
                    BotProgramHow(
                        screen: screen, page: page, controller: controller, links: links,
                        onRefineModel: { isChoosingRefineModel = true }
                    )
                    BotProgramAmplifiers(
                        page: page, isMaking: screen.makingId == SdkSidecarProgramActAttempts, memory: memory,
                        links: links, onParallel: askParallel
                    )
                    BotProgramAbout(screen: screen, page: page, links: links, onRevoke: askRevoke, onNarrow: askNarrow)
                }
            }
            .padding(.top, screen?.page == nil ? KitSpace.gap(.block) : 0)
        }
    }

    private var drawing: some View {
        KitSheet(heading: sidecarText("bot_agents_title")) {
            if let page = screen?.page {
                BotProgramGraphView(
                    graph: screen?.graph, nodes: page.nodes, edges: page.edges,
                    onColumns: { controller?.setGraphColumns($0) },
                    onFold: { controller?.openGraphFold($0) },
                    onAgent: {
                        isDrawingShown = false
                        links.open(.agent(name: $0))
                    }
                )
                .padding(.top, KitSpace.gap(.block))
            }
        } foot: {
            KitButton(
                action: KitAction(label: String(localized: "Close")) { isDrawingShown = false }, isFullWidth: true
            )
        }
    }

    // MARK: what the person does with it

    private var menu: [KitAction] {
        guard let page = screen?.page else { return [] }
        return [
            page.isOwner
                ? KitAction(
                    label: page.program.isFavorite
                        ? String(localized: "Remove from favorites") : String(localized: "Add to favorites")
                ) { controller?.setFavorite(!page.program.isFavorite) } : nil,
            page.canExport
                ? KitAction(label: sidecarText("programs_export")) {
                    links.open(.programPage(.export(programId: programId)))
                } : nil,
            page.canShare
                ? KitAction(label: String(localized: "Share")) {
                    links.open(.programPage(.share(programId: programId)))
                } : nil,
            page.canSchedule
                ? KitAction(label: sidecarText("programs_schedule")) {
                    links.open(.programPage(.schedule(programId: programId)))
                } : nil,
            page.canTrust
                ? KitAction(label: sidecarText("programs_trust")) { controller?.reviewTrust() } : nil,
            page.canUnschedule
                ? KitAction(label: sidecarText("programs_unschedule"), isDanger: true) { askUnschedule(page) } : nil,
        ].compactMap { $0 }
    }

    @ViewBuilder
    private var foot: some View {
        if let screen, let page = screen.page {
            if !page.importName.isEmpty {
                // where it is talked to, stopped and started again
                VStack(alignment: .leading, spacing: KitSpace.s) {
                    KitButton(
                        action: KitAction(label: sidecarText("programs_open_import")) {
                            links.open(.programPage(.skillImport(page.importName)))
                        },
                        weight: .primary,
                        isFullWidth: true
                    )
                    KitPlainNote(text: sidecarText("programs_import_runs_apart"))
                }
            } else if page.canStop {
                KitButton(
                    action: KitAction(label: sidecarText("bot_run_stop"), isDanger: true) {
                        asked = BotProgramWords.stop(page.program) { controller?.stopProgram() }
                    },
                    isFullWidth: true,
                    isBusy: screen.makingId == SdkSidecarProgramActStop
                )
            } else {
                KitButton(
                    action: KitAction(label: sidecarText("programs_run_again")) { controller?.openRun() },
                    weight: .primary,
                    isFullWidth: true,
                    isBusy: screen.makingId == SdkSidecarProgramActRun
                )
            }
        }
    }

    private func askUnschedule(_ page: BotProgramScreen.Page) {
        guard let times = page.times else { return }
        asked = KitConfirmation(
            title: sidecarText("programs_unschedule_title", sidecarName(page.program.name)),
            message: sidecarText("programs_unschedule_body"),
            action: KitAction(label: sidecarText("programs_unschedule"), isDanger: true) {
                controller?.unschedule(times)
            }
        )
    }

    private func askKeep(_ text: BotProgramScreen.NotChecked.Text) {
        asked = KitConfirmation(
            title: sidecarText("programs_keep_title"),
            message: BotProgramWords.keepQuestion(text),
            action: KitAction(label: sidecarText("programs_keep")) { controller?.keepText(text.id) }
        )
    }

    private func askRevoke(_ link: BotProgramScreen.Link) {
        asked = KitConfirmation(
            title: sidecarText("programs_revoke_title"),
            message: sidecarText("programs_revoke_body", sidecarAddress(link.host)),
            action: KitAction(label: sidecarText("programs_revoke"), isDanger: true) { controller?.revoke(link) }
        )
    }

    private func askNarrow(_ link: BotProgramScreen.Link) {
        asked = KitConfirmation(
            title: sidecarText("programs_share_narrow_title"),
            message: sidecarText("programs_share_narrow_body"),
            action: KitAction(label: sidecarText("programs_share_narrow")) { controller?.narrow(link) }
        )
    }

    private func askParallel(_ models: BotProgramScreen.Models, _ isParallel: Bool) {
        asked = KitConfirmation(
            title: sidecarText("amp_parallel"),
            message: sidecarText("amp_future_runs"),
            action: KitAction(label: isParallel ? sidecarText("turn_on") : sidecarText("turn_off")) {
                controller?.setParallel(models, isParallel)
            }
        )
    }
}

// MARK: off, after a device was removed

/// Why the program is off, and the texts that it can go on with. Nothing is
/// chosen for the person.
private struct BotProgramOff: View {
    let notChecked: BotProgramScreen.NotChecked
    /// the version that is being kept, "" for none
    let keepingId: String
    let onKeep: (BotProgramScreen.NotChecked.Text) -> Void

    var body: some View {
        KitSection(title: sidecarText("programs_not_checked_title")) {
            KitGroup {
                KitCardText(
                    text: sidecarText("programs_not_checked_body", BotProgramWords.removed(notChecked.deviceName))
                )
                if notChecked.texts.isEmpty {
                    KitCardText(text: sidecarText("programs_not_checked_elsewhere"), isMuted: true)
                }
                ForEach(notChecked.texts) { text in
                    KitRow(
                        title: text.name,
                        supporting: BotProgramWords.lines(of: text),
                        end: keepingId == text.id
                            ? .busy
                            : .act(KitAction(label: sidecarText("programs_keep"), isEnabled: keepingId.isEmpty) {
                                onKeep(text)
                            }),
                        isWhole: true
                    )
                }
            }
        }
    }
}

// MARK: what it does now

/// Its goal and plan, what it waits on, and when it must end.
private struct BotProgramNow: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let page: BotProgramScreen.Page
    let now: Date
    let links: BotProgramLinks

    private var status: BotWorkStatus { page.program.status }

    var body: some View {
        KitSection {
            KitGroup {
                if status.isRun {
                    VStack(alignment: .leading, spacing: 0) {
                        BotWorkButton(status: status, isPage: true) {
                            links.open(.programPage(.plan(programId: page.program.id, runId: page.program.runId)))
                        } head: {
                            if !status.goal.isEmpty {
                                Text(verbatim: status.goal)
                                    .font(themeManager.currentTheme.kitBodyFont)
                                    .foregroundColor(themeManager.currentTheme.textColor)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .padding(.top, KitSpace.m)
                        BotWorkNotes(status: status, now: now)
                        if 0 < status.needsYouCount {
                            BotNeedsYou(count: status.needsYouCount) {
                                links.run(page.program.runId, page.program.name)
                            }
                        }
                    }
                } else {
                    KitRow(title: BotWorkWords.progress(status), isWhole: true)
                }
                deadline
            }
        }
    }

    /// The run's own page has Extend, Change and Stop, while one goes on here.
    @ViewBuilder
    private var deadline: some View {
        let title = sidecarText("programs_deadline")
        let value = BotProgramWords.deadline(page)
        if page.hereRunId.isEmpty {
            KitRow(title: title, end: .value(value))
        } else {
            KitRow(title: title, end: .go(value)) { links.run(page.hereRunId, page.program.name) }
        }
    }
}

/// What a run waits on, and the devices of it that are away, under its lines.
struct BotWorkNotes: View {
    let status: BotWorkStatus
    let now: Date

    var body: some View {
        let notes = status.waits.map { BotWorkWords.wait($0, now: now) } + (status.devicesOfflineCount == 0 ? [] : [
            sidecarText("programs_devices_offline", Int(status.devicesOfflineCount)),
        ])
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                    KitNote(text: note)
                }
            }
            .padding(.bottom, 0 < status.needsYouCount ? 0 : KitSpace.m)
        }
    }
}

// MARK: its agents and its runs

/// The agents: drawn where there is room, and else a row for each and the way
/// to the drawing. One agent alone is no drawing.
private struct BotProgramAgents: View {
    @Environment(\.kitIsWidePane) private var isWidePane

    let page: BotProgramScreen.Page
    let graph: BotProgramGraph?
    let controller: BotProgramController?
    let isDrawingShown: Bool
    let onDraw: () -> Void
    let onAgent: (_ name: String) -> Void

    var body: some View {
        let isDrawn = 1 < page.nodes.count
        if !page.nodes.isEmpty {
            KitSection(
                title: sidecarText("bot_agents_title"),
                action: isDrawn && !isWidePane ? KitAction(label: sidecarText("programs_graph"), run: onDraw) : nil
            ) {
                if isDrawn, isWidePane {
                    BotProgramGraphView(
                        graph: graph, nodes: page.nodes, edges: page.edges,
                        onColumns: { controller?.setGraphColumns($0) },
                        onFold: { controller?.openGraphFold($0) },
                        onAgent: onAgent
                    )
                } else {
                    KitRows(rows: page.nodes) { node in
                        KitRow(
                            title: node.name,
                            supporting: KitRules.facts(
                                [node.role, node.model, node.place.map(BotProgramWords.place)]
                                    + BotProgramGraph.lines(of: node.name, in: page.edges)
                            ),
                            end: BotWorkWords.end(node.activityId)
                        ) { onAgent(node.name) }
                    }
                    // nothing is laid out that nobody sees
                    .onAppear {
                        if !isDrawingShown {
                            controller?.setGraphColumns(0)
                        }
                    }
                }
            }
            .onChange(of: isDrawingShown) { isShown in
                if !isShown, !isWidePane {
                    controller?.setGraphColumns(0)
                }
            }
        }
    }
}

/// The last three runs, and every one on request.
private struct BotProgramRuns: View {
    let screen: BotProgramScreen
    let now: Date
    @Binding var isEveryRunShown: Bool
    let onMore: () -> Void
    let onRun: (BotProgramScreen.Run) -> Void

    private static let lastCount = 3

    var body: some View {
        if 0 < screen.runCount {
            KitSection(title: sidecarText("bot_runs")) {
                if isEveryRunShown {
                    KitRows(rows: screen.runs.rows, content: row)
                    BotMoreRows(edge: screen.runs.edges.older, hasMore: screen.runs.edges.hasOlder, onMore: onMore)
                } else {
                    let last = screen.runs.rows.prefix(Self.lastCount)
                    KitGroup {
                        ForEach(last) { row($0) }
                        if last.count < screen.runCount {
                            KitRow(title: sidecarText("bot_agents_show_all"), end: .go(screen.runCount.formatted())) {
                                isEveryRunShown = true
                            }
                        }
                    }
                }
            }
        }
    }

    private func row(_ run: BotProgramScreen.Run) -> some View {
        KitRow(
            title: KitRules.facts([run.entry, run.startedAt.map { sidecarWhen($0, now: now) }]) ?? "",
            supporting: BotProgramWords.run(run),
            end: run.isRunning ? BotWorkWords.end(run.status.activityId) : .go()
        ) { onRun(run) }
    }
}

/// The end of rows that go on: it asks for the next ones as it comes in view.
struct BotMoreRows: View {
    let edge: SidecarEdgeState
    let hasMore: Bool
    let onMore: () -> Void

    var body: some View {
        if edge == .failed {
            KitMessage(
                text: String(localized: "Couldn't load. Check your connection and try again."),
                action: KitAction(label: String(localized: "Retry"), run: onMore),
                isInCard: true
            )
            .padding(.top, KitSpace.gap(.tight))
        } else if hasMore {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, minHeight: KitSpace.target)
                .onAppear(perform: onMore)
                // the rows it asked for came, and it is still in view
                .onChange(of: edge) { edge in
                    if edge == .idle {
                        onMore()
                    }
                }
        }
    }
}

// MARK: how a run of it goes

/// What a run of it uses, each with its value and its own page.
private struct BotProgramHow: View {
    let screen: BotProgramScreen
    let page: BotProgramScreen.Page
    let controller: BotProgramController?
    let links: BotProgramLinks
    let onRefineModel: () -> Void

    private var isShown: Bool {
        page.models != nil || page.reviewer != nil || page.times != nil || page.canSchedule || page.canRefine
            || screen.isNotifying != nil
    }

    var body: some View {
        if isShown {
            KitSection(
                title: sidecarText("programs_how"),
                note: BotScheduleWords.whileOpen(isOnThisDevice: page.times?.isOnThisDevice == true)
            ) {
                KitGroup {
                    if let models = page.models {
                        KitRow(title: sidecarText("bot_run_models_title"), end: .go(models.worker)) {
                            links.open(.programPage(.model(programId: page.program.id)))
                        }
                    }
                    if let reviewer = page.reviewer {
                        KitRow(
                            title: sidecarText("programs_reviewer"),
                            supporting: BotProgramWords.reviewerPrice(reviewer),
                            end: .go(BotProgramWords.reviewer(reviewer))
                        ) { links.open(.programPage(.reviewer(programId: page.program.id))) }
                    }
                    if page.canRefine {
                        KitRow(
                            title: sidecarText("programs_refine_runs"),
                            supporting: page.refine.flatMap {
                                KitRules.facts([$0.model, BotRunWords.seen(label: $0.label, isAlone: true)])
                            },
                            // a change of it is reviewed before it is made
                            end: .toggle(isOn: page.refine?.isOn == true) { isOn in
                                if isOn {
                                    onRefineModel()
                                } else {
                                    controller?.reviewRefine(false, model: "")
                                }
                            }
                        )
                    }
                    if page.times != nil || page.canSchedule {
                        KitRow(
                            title: sidecarText("programs_schedule"),
                            supporting: page.times.flatMap(BotProgramWords.times),
                            end: .go(page.times == nil ? String(localized: "None") : nil),
                            isEnabled: page.canSchedule
                        ) { links.open(.programPage(.schedule(programId: page.program.id))) }
                    }
                    if let isNotifying = screen.isNotifying {
                        BotProgramNotifyRows(isNotifying: isNotifying) { controller?.setNotifying($0) }
                    }
                }
            }
        }
    }
}

/// "Tell me when it finishes", and the way to the system's settings where it
/// shows none of this app's notifications.
private struct BotProgramNotifyRows: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var isBlocked = false

    let isNotifying: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        KitRow(
            title: sidecarText("programs_notify_finish"),
            supporting: isNotifying && isBlocked
                ? KitRules.facts([String(localized: "Notifications"), String(localized: "Off")]) : nil,
            end: .toggle(isOn: isNotifying) { isOn in
                onChange(isOn)
                if isOn {
                    Task {
                        await BotProgramNotice.ask()
                        isBlocked = await BotProgramNotice.isBlocked()
                    }
                }
            }
        )
        // read again on the way back from the system's settings
        .task(id: scenePhase) { isBlocked = await BotProgramNotice.isBlocked() }
        if isNotifying, isBlocked {
            KitRow(
                title: String(localized: "Open Settings"), end: .go(), action: BotProgramNotice.openSystemSettings
            )
        }
    }
}

// MARK: what amplifies it (T31)

/// What the person sets for it, then what always runs, each with what it does.
private struct BotProgramAmplifiers: View {
    let page: BotProgramScreen.Page
    let isMaking: Bool
    @ObservedObject var memory: BotHolder<MemoryController>
    let links: BotProgramLinks
    let onParallel: (BotProgramScreen.Models, Bool) -> Void

    var body: some View {
        KitSection(title: sidecarText("amp_title")) {
            KitGroup {
                if let models = page.models {
                    rows(models)
                }
                BotMemoryRows(screen: memory.screen, controller: memory.controller, onOpen: links.memory)
            }
        }
        BotAlwaysOn()
    }

    @ViewBuilder
    private func rows(_ models: BotProgramScreen.Models) -> some View {
        let none = String(localized: "None")
        let onModel = { links.open(.programPage(.model(programId: page.program.id))) }
        KitRow(
            title: sidecarText("amp_mentor"),
            supporting: sidecarText("amp_mentor_line"),
            end: .go(models.mentor.isEmpty ? none : models.mentor),
            action: onModel
        )
        if let isParallel = models.isParallel {
            KitRow(
                title: sidecarText("amp_parallel"),
                supporting: sidecarText("amp_parallel_line"),
                end: isMaking ? .busy : .toggle(isOn: isParallel) { onParallel(models, $0) }
            )
        }
        KitRow(
            title: sidecarText("amp_fallback"),
            end: .go(models.fallback.isEmpty ? none : models.fallback),
            action: onModel
        )
    }
}

/// Memory, on or off for every agent, and the way to what it holds (T30).
struct BotMemoryRows: View {
    let screen: MemoryScreen?
    let controller: MemoryController?
    let onOpen: () -> Void

    var body: some View {
        let body = screen?.shown.body ?? .skeleton
        if let screen, body != .skeleton {
            if !screen.hasNoVault {
                KitRow(
                    title: sidecarText("amp_memory"),
                    supporting: sidecarText("amp_memory_line"),
                    end: screen.hasSwitch
                        ? .toggle(isOn: screen.isOn) { controller?.setOn($0) }
                        : .value(sidecarText("sidecar_state_unavailable")),
                    isEnabled: screen.canAct
                )
            }
            KitRow(title: sidecarText("amp_what_it_remembers"), end: .go(), action: onOpen)
        }
    }
}

/// The amplifiers that no one turns off, each in its own words.
struct BotAlwaysOn: View {
    var body: some View {
        KitSection(title: sidecarText("amp_always")) {
            KitGroup {
                KitCardText(text: sidecarText("amp_goal"), isLarge: true)
                KitCardText(text: sidecarText("amp_checks"), isLarge: true)
                KitCardText(text: sidecarText("amp_retries"), isLarge: true)
                KitCardText(text: sidecarText("amp_guardrails"), isLarge: true)
                KitCardText(text: sidecarText("amp_tuned"), isLarge: true)
            }
        }
    }
}

// MARK: about it

/// Where it came from, its template, what went wrong with it, and who has its
/// link.
private struct BotProgramAbout: View {
    let screen: BotProgramScreen
    let page: BotProgramScreen.Page
    let links: BotProgramLinks
    let onRevoke: (BotProgramScreen.Link) -> Void
    let onNarrow: (BotProgramScreen.Link) -> Void

    private var programId: String { page.program.id }

    var body: some View {
        KitSection(title: sidecarText("programs_about")) {
            KitGroup {
                KitRow(
                    title: BotProgramWords.from(kindId: page.program.kindId, source: page.program.source)
                        ?? sidecarText("bot_programs_title"),
                    supporting: page.about.isEmpty ? nil : page.about,
                    isWhole: true
                )
                template
                ForEach(page.problems) { problem in
                    KitRow(
                        title: problem.title,
                        supporting: KitRules.facts([
                            sidecarText("bot_run_untrusted_text"), problem.reason,
                            sidecarText("bot_sessions_group_count", sidecarText("bot_runs"), problem.runCount),
                        ]),
                        end: .go(),
                        isWhole: true
                    ) { links.open(.programPage(.problem(programId: programId, itemId: problem.id))) }
                }
                ForEach(page.links) { link in
                    KitRow(
                        title: sidecarAddress(link.host),
                        supporting: KitRules.facts([
                            link.hasHistory ? String(localized: "History") : nil, link.createdAt.map { sidecarWhen($0) },
                            BotArchiveWords.warning(link.warningId),
                        ]),
                        end: screen.makingId == SdkSidecarProgramActRevoke && screen.makingKey == link.id
                            ? .busy
                            : .act(KitAction(label: sidecarText("programs_revoke"), isDanger: true) { onRevoke(link) }),
                        isWhole: true
                    )
                    audience(link)
                }
            }
        }
    }

    /// Whom it is for, and the way to leave it to the network's own members.
    @ViewBuilder
    private func audience(_ link: BotProgramScreen.Link) -> some View {
        // why it is shut says more than that it is
        if !link.offDeviceId.isEmpty {
            KitRow(
                title: sidecarText("programs_audience"),
                supporting: sidecarText("programs_share_off_removed", BotProgramWords.removed(link.offDeviceName)),
                isWhole: true
            )
        } else if let words = BotArchiveWords.audience(link.audienceId, now: link.audienceNowId) {
            KitRow(
                title: sidecarText("programs_audience"), supporting: words, end: narrow(link), isWhole: true
            )
        }
    }

    private func narrow(_ link: BotProgramScreen.Link) -> KitEnd {
        guard page.canShare, BotShareAudience(link.audienceId) == .anyone else { return .none }
        if screen.makingId == SdkSidecarProgramActNarrow, screen.makingKey == link.id {
            return .busy
        }
        return .act(KitAction(label: sidecarText("programs_share_narrow")) { onNarrow(link) })
    }

    @ViewBuilder
    private var template: some View {
        if let checks = screen.checks {
            KitRow(
                title: sidecarText("templates_checks"),
                supporting: KitRules.facts(checks.pulls.flatMap { [$0.name, BotProgramWords.ci($0.ciId)] }),
                end: .go(BotProgramWords.check(checks.worstId))
            ) { links.open(.programPage(.templateChecks(programId: programId))) }
            KitRow(title: sidecarText("templates_evaluation"), end: .go()) {
                links.open(.programPage(.templateReport(programId: programId)))
            }
        }
        if !page.updateVersion.isEmpty {
            KitRow(
                title: String(localized: "Update"),
                supporting: page.isUpdateProposal ? sidecarText("templates_proposal") : nil,
                end: .go(page.updateVersion)
            ) { links.open(.programPage(.templateUpdate(programId: programId))) }
        }
        if page.canSetDrafts {
            KitRow(title: sidecarText("templates_drafts"), end: .go()) {
                links.open(.programPage(.templateDrafts(programId: programId)))
            }
        }
    }
}
