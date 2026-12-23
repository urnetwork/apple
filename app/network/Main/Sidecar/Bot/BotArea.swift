//
//  BotArea.swift
//  URnetwork
//
//  The Bot tab: its screens and where each opens (DESIGN-UI T1 to T72). The
//  run is its first page, and every other one opens over it.
//

import SwiftUI
import URnetworkSdk

struct BotArea: View {
    /// A page is one thing's, on one Sidecar.
    private struct PageId: Hashable {
        let route: BotRoute
        let sourceId: AnyHashable?
    }

    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var host: SidecarHost

    @ObservedObject private var navigator: SidecarNavigator<BotRoute>
    @StateObject private var pages: BotRunPages

    init(navigator: SidecarNavigator<BotRoute>, kept: BotRunKept) {
        self.navigator = navigator
        _pages = StateObject(wrappedValue: BotRunPages(kept: kept))
    }

    var body: some View {
        NavigationStack(path: Binding(get: { navigator.path }, set: { navigator.set($0) })) {
            BotRunView(pages: pages) { navigator.open($0, from: nil) }
                .navigationDestination(for: BotRoute.self) { route in
                    page(route, SidecarOpen(navigator: navigator, origin: route, selected: nil))
                        // another thing in the same place is another screen,
                        // with a controller of its own
                        .id(PageId(route: route, sourceId: host.ready.map { AnyHashable($0.id) }))
                }
        }
        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
    }

    /// T1 with another session, "" for a new one, over whatever is open.
    private func run(agentId: String) {
        pages.show(agentId: agentId)
        navigator.popToHome()
    }

    /// T1 with what one of its commands opens there.
    private func run(command: String) {
        pages.command(command)
        navigator.popToHome()
    }

    @ViewBuilder
    private func page(_ route: BotRoute, _ open: SidecarOpen<BotRoute>) -> some View {
        switch route {
        case .sessions(let query):
            BotSessionsView(
                words: query,
                currentAgentId: pages.agentId,
                onOpen: run(agentId:),
                onNew: { run(command: SdkSidecarBotCommandNew) },
                onCompact: { run(command: SdkSidecarBotCommandCompact) }
            )
        case .needsYou:
            SidecarComing(title: sidecarText("programs_group_needs_you"))
        case .harnesses:
            SidecarComing(title: sidecarText("bot_harnesses_title"))
        case .agents:
            SidecarComing(title: sidecarText("support_agents"))
        case .leftOpen:
            SidecarComing(title: sidecarText("bot_thr_title"))
        // drawn by the tracks that have them (PORTING-BOT.md)
        case .models:
            SidecarComing(title: sidecarText("models_title"))
        case .fallback:
            SidecarComing(title: sidecarText("amp_fallback"))
        case .programs:
            SidecarComing(title: sidecarText("bot_programs_title"))
        case .skills:
            SidecarComing(title: sidecarText("skills_kind_skills"))
        case .templates:
            SidecarComing(title: sidecarText("templates"))
        case .amplifiers:
            SidecarComing(title: sidecarText("amp_title"))
        case .plan:
            SidecarComing(title: sidecarText("programs_plan_steps"))
        }
    }
}

/// The picker of a model for one thing alone (T4), which hands the choice
/// back: the one place it is opened from inside a sheet. The models' track
/// draws it.
struct BotModelChoice: View {
    let onChoose: (String) -> Void

    var body: some View {
        SidecarComing(title: sidecarText("models_title"))
    }
}
