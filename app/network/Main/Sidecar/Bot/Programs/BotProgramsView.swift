//
//  BotProgramsView.swift
//  URnetwork
//
//  Every program of the person (DESIGN-UI T13), what works or waits first, and
//  one of them beside the list where there is room. A row opens the program,
//  its bar the plan, and Needs you the run that asked.
//

import SwiftUI
import URnetworkSdk

struct BotProgramsView: View {
    let links: BotProgramLinks

    var body: some View {
        SidecarDetailScreen(
            open: BotProgramsController.init,
            detailId: { _, programId in programId }
        ) { screen, controller, open in
            BotProgramsList(screen: screen, controller: controller, links: links, open: open)
        } detail: { _, programId, _ in
            if let programId {
                BotProgramView(programId: programId, links: links)
            }
        }
        .environment(\.sidecarPages, nil)
    }
}

private struct BotProgramsList: View {
    @Environment(\.sidecarBesideId) private var besideId
    @State private var query = ""
    @State private var asked: KitConfirmation?
    /// the person's Go apps, a group of their own under the programs
    @StateObject private var goApps = BotHolder(GoAppsController.init)
    @State private var isMakingGoApp = false

    let screen: BotProgramsScreen?
    let controller: BotProgramsController?
    let links: BotProgramLinks
    let open: (_ programId: String?) -> Void

    private var shown: KitShown { screen?.shown ?? .loading }
    private var rows: SidecarRows<BotProgram> {
        shown.body == .content ? screen?.rows ?? SidecarRows() : SidecarRows()
    }

    var body: some View {
        list
            .kitPage(
                title: sidecarText("bot_programs_title"),
                action: KitAction(label: sidecarText("programs_new_template"), systemImage: "plus") {
                    links.open(.templates)
                },
                menu: [
                    KitAction(label: sidecarText("programs_import_file")) { links.open(.programPage(.importFile)) },
                    KitAction(label: sidecarText("skills_featured")) { links.open(.skills) },
                    KitAction(label: sidecarText("skills_link")) { links.open(.programPage(.skillLink(""))) },
                    goApps.screen?.canMake == true
                        ? KitAction(label: sidecarText("go_app_new")) { isMakingGoApp = true } : nil,
                ].compactMap { $0 }
            )
            .kitConfirmation($asked)
            .modifier(GoAppMaking(
                isAsking: $isMakingGoApp, screen: goApps.screen, controller: goApps.controller, onOpen: openGoApp
            ))
            .modifier(BotPlaceFollowing { host, isShown, _ in
                goApps.follow(host.source, id: host.ready.map { AnyHashable($0.id) }, isShown: isShown)
            })
            .onChange(of: query) { controller?.search($0) }
            .task(id: controller.map(ObjectIdentifier.init)) {
                if !query.isEmpty {
                    controller?.search(query)
                }
            }
    }

    // a list of over a hundred comes in pages, and any other is whole
    @ViewBuilder
    private var list: some View {
        if screen?.isLarge == true {
            KitWindowList(
                rows: rows,
                newest: .first,
                failed: sidecarText("programs_failed"),
                group: { BotProgramWords.group($0.groupId) },
                onOlder: { controller?.loadOlder() },
                onNewer: { controller?.loadNewer() },
                onAtNewest: { controller?.setAtNewest($0) },
                content: row,
                head: {
                    VStack(alignment: .leading, spacing: KitSpace.m) {
                        head
                        // under a hundred programs nobody would find them
                        if let goApps = goApps.screen, goApps.isShown {
                            KitGroup {
                                KitRow(
                                    title: sidecarText("go_apps_title"),
                                    supporting: goApps.needsYouCount == 0
                                        ? nil : sidecarText("program_status_needs_you", goApps.needsYouCount.formatted()),
                                    end: .go(goApps.count.formatted())
                                ) { links.open(.programPage(.goApps)) }
                            }
                        }
                    }
                    .padding(.top, KitSpace.gap(.block))
                }
            )
        } else {
            KitColumn {
                head
                    .padding(.top, KitSpace.gap(.block))
                if let screen, shown.body == .content {
                    KitFolds(
                        groups: screen.groups.map { group in
                            KitFoldGroup(
                                id: group.id, title: BotProgramWords.group(group.id),
                                rows: rows.rows.filter { $0.groupId == group.id }, isUrgent: group.isUrgent
                            )
                        },
                        totalCount: screen.count,
                        selectedId: besideId,
                        content: row
                    )
                    external(screen.external)
                }
                if let screen = goApps.screen, screen.isShown {
                    GoAppsGroup(screen: screen, controller: goApps.controller, onOpen: openGoApp)
                }
            }
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            if let screen, screen.canSearch {
                KitSearch(text: $query, label: sidecarText("programs_search"))
                KitFilters(
                    options: BotProgramWords.filters(screen),
                    selected: [
                        .activity(screen.activityId), .kind(screen.kindId), .place(screen.placeId),
                    ],
                    onToggle: { narrow(screen, $0) }
                )
            }
            KitRead(
                shown: shown,
                words: .page(
                    empty: sidecarText("programs_empty"),
                    failed: sidecarText("programs_failed"),
                    emptyAction: KitAction(label: sidecarText("programs_new_template")) { links.open(.templates) }
                ),
                skeletonCount: 5,
                onRetry: { controller?.retry() }
            ) {
                if let screen {
                    if screen.isPartial {
                        KitNote(text: sidecarText("programs_partial"))
                    }
                    if screen.foundCount == 0, 0 < screen.count {
                        KitNote(
                            text: screen.query.isEmpty
                                ? sidecarText("bot_agents_no_match")
                                : sidecarText("programs_none_found", sidecarName(screen.query))
                        )
                    }
                }
            }
        }
    }

    private func openGoApp(_ key: String) {
        links.open(.programPage(.goApp(key)))
    }

    private func narrow(_ screen: BotProgramsScreen, _ filter: BotProgramFilter) {
        var (activityId, kindId, placeId) = (screen.activityId, screen.kindId, screen.placeId)
        switch filter {
        case .activity(let id): activityId = id == activityId ? "" : id
        case .kind(let id): kindId = id == kindId ? "" : id
        case .place(let id): placeId = id == placeId ? "" : id
        }
        controller?.narrow(activityId: activityId, kindId: kindId, placeId: placeId)
    }

    private func row(_ program: BotProgram) -> some View {
        BotProgramRow(
            program: program,
            isSelected: program.id == besideId,
            actions: actions(program),
            onOpen: { open(program.id) },
            onPlan: { links.open(.programPage(.plan(programId: program.id, runId: program.runId))) },
            onRun: { links.run(program.runId, program.name) }
        )
    }

    private func actions(_ program: BotProgram) -> [KitAction] {
        [
            KitAction(
                label: program.isFavorite
                    ? String(localized: "Remove from favorites") : String(localized: "Add to favorites"),
                isEnabled: program.makingId.isEmpty
            ) { controller?.setFavorite(program, !program.isFavorite) },
            KitAction(label: sidecarText("programs_export")) { links.open(.programPage(.export(programId: program.id))) },
            KitAction(label: String(localized: "Share")) { links.open(.programPage(.share(programId: program.id))) },
            program.canSchedule
                ? KitAction(label: sidecarText("programs_schedule")) {
                    links.open(.programPage(.schedule(programId: program.id)))
                } : nil,
            program.canStop
                ? KitAction(label: sidecarText("bot_run_stop"), isDanger: true) {
                    asked = BotProgramWords.stop(program) { controller?.stopProgram(program) }
                } : nil,
        ].compactMap { $0 }
    }

    /// Agents of no program. A row opens the agent (T8).
    @ViewBuilder
    private func external(_ agents: [BotProgramsScreen.External]) -> some View {
        if !agents.isEmpty {
            KitSection(title: sidecarText("programs_external")) {
                KitRows(rows: agents) { agent in
                    KitRow(
                        title: agent.name,
                        supporting: BotProgramWords.external(agent),
                        end: agent.isRunning ? .status(.working, sidecarText("program_status_working")) : .go()
                    ) { links.open(.agent(name: agent.name)) }
                }
            }
        }
    }
}

/// One program: its name and facts, then how far its run is.
struct BotProgramRow: View {
    let program: BotProgram
    let isSelected: Bool
    let actions: [KitAction]
    let onOpen: () -> Void
    let onPlan: () -> Void
    /// the run that asks for the person
    let onRun: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            KitRow(
                title: program.name,
                supporting: BotProgramWords.row(program),
                end: program.makingId == SdkSidecarProgramActStop
                    ? .busy : .menu(actions, label: "\(sidecarText("burner_more")), \(program.name)"),
                action: onOpen
            )
            if program.status.isRun && !program.isNotChecked {
                BotWorkButton(status: program.status, onOpen: onPlan)
            }
            if 0 < program.status.needsYouCount {
                BotNeedsYou(count: program.status.needsYouCount, onOpen: onRun)
            }
        }
        // the whole program is one row of the list: chosen, all of it is marked
        .background(isSelected ? KitColor.selected : .clear)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// How far a run is, which opens its plan.
struct BotWorkButton<Head: View>: View {
    let status: BotWorkStatus
    /// on the run's own page, not in a list
    var isPage = false
    let onOpen: () -> Void
    @ViewBuilder let head: Head

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                head
                BotWorkLines(status: status, isPage: isPage)
            }
            .padding(.horizontal, KitSpace.edge)
            .padding(.bottom, 0 < status.needsYouCount ? 0 : KitSpace.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(verbatim: sidecarText("bot_work_open_plan")))
    }
}

extension BotWorkButton where Head == EmptyView {
    init(status: BotWorkStatus, onOpen: @escaping () -> Void) {
        self.init(status: status, onOpen: onOpen, head: { EmptyView() })
    }
}

/// How many things wait for the person, which opens the run that asked.
struct BotNeedsYou: View {
    let count: Int64
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            KitChip(text: sidecarText("program_status_needs_you", count.formatted()), tone: .caution)
                .padding(.horizontal, KitSpace.edge)
                .padding(.bottom, KitSpace.m)
                .frame(minHeight: KitSpace.target, alignment: .bottomLeading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
