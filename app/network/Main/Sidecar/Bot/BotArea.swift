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
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter

    @ObservedObject private var navigator: SidecarNavigator<BotRoute>
    @StateObject private var pages: BotRunPages
    @StateObject private var feed: BotFeedPages
    @StateObject private var agents = BotAgentsOpen()
    @State private var isFeedBeside = false

    init(navigator: SidecarNavigator<BotRoute>, kept: BotRunKept) {
        self.navigator = navigator
        _pages = StateObject(wrappedValue: BotRunPages(kept: kept))
        _feed = StateObject(wrappedValue: BotFeedPages(kept: kept))
    }

    var body: some View {
        NavigationStack(path: Binding(get: { navigator.path }, set: { navigator.set($0) })) {
            home
                .navigationDestination(for: BotRoute.self) { route in
                    page(route, SidecarOpen(navigator: navigator, origin: route, selected: nil, isHomeBeside: false))
                        .environment(\.botOpenRemote, { navigator.open(.remoteSession($0), from: route) })
                        // another thing in the same place is another screen,
                        // with a controller of its own
                        .id(PageId(route: route, sourceId: host.ready.map { AnyHashable($0.id) }))
                }
        }
        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
        .onReceive(pages.kept.$asked) { asked in
            // a page of another tab opened one of this device's sessions
            guard let asked, pages.kept.takes(asked) else { return }
            run(agentId: asked.agentId)
        }
    }

    private var home: some View {
        BotHome(isFeedBeside: $isFeedBeside) {
            BotRunView(pages: pages) { navigator.open($0, from: nil) }
        } feed: {
            BotFeedView(
                pages: feed, onAgent: { navigator.open(.agent(name: $0), from: nil) }, onSession: run(agentId:)
            )
        }
        .environment(\.botOpenRemote, { navigator.open(.remoteSession($0), from: nil) })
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
                onFile: { open(.file(FileEditorTarget(words: $0, agentId: $1))) },
                onNew: { run(command: SdkSidecarBotCommandNew) },
                onCompact: { run(command: SdkSidecarBotCommandCompact) },
                onErase: { open(.account(.privacy(.erase(.session(runId: $0))))) },
                onHiddenTexts: { open(.hiddenTexts) }
            )
        case .remoteSession(let session):
            BotRemoteSessionView(
                session: session, onLeave: open.close, onCredit: { open(.account(.computeBalance(.home))) },
                onErase: { open(.account(.privacy(.erase(.message(runId: $0, entryIds: $1))))) },
                onSupport: { deepLinkRouter.open(.place(.support([]))) }
            )
        case .harnesses(let openId):
            BotHarnessesView(openId: openId) { open(.skills) }
        case .agents:
            BotFeedView(pages: feed, onAgent: { open(.agent(name: $0)) }, onSession: run(agentId:))
        case .agent(let name):
            agent(name, part: nil, open)
        case .agentPart(let name, let part):
            agent(name, part: part, open)
        case .leftOpen(let agentId, let runId, let itemId):
            BotLeftOpenView(
                at: BotLeftOpenAt(agentId: agentId, runId: runId, itemId: itemId),
                onPrivacy: { deepLinkRouter.open(.place(.account([.sidecar(.privacy(.privacy))]))) },
                onDraft: { open(.file($0)) },
                onSession: run(agentId:),
                onUnsaved: { open(.unsavedWork) },
                onGitName: { open(.account(.agents(.git(isAskingName: true)))) }
            )
        case .unsavedWork:
            KeptView()
        case .hiddenTexts:
            HiddenTextsView(onLeave: open.close)
        case .attachedRuns(let runId):
            BotAttachedView(runId: runId)
        case .models:
            ModelPickerView(target: ModelPickerTarget(), links: ModelPickerLinks(
                settings: { open(.account(.models(.models))) },
                plans: { open(.account(.plans(.home))) },
                computers: { open(.harnesses()) },
                tiers: { open(.account(.models(.tiers))) },
                providers: { open(.account(.models(.providers))) },
                key: { open(.account(.plans($0.isEmpty ? .home : .key($0)))) },
                canSendToSessions: true
            ))
        case .fallback:
            BotModelChoice { model in
                pages.run.controller?.setFallback(model)
                open.close()
            }
        case .account(let route):
            account(route, open)
        case .amplifiers(let agentId):
            AmplifiersView(agentId: agentId) {
                deepLinkRouter.open(.place(.account([.sidecar(.memory(.memory))])))
            }
        case .file(let target):
            FileEditorView(target: target, onClose: open.close, onBuild: { path in
                open.close()
                // it goes back to the build that it was opened from
                if case .programPage(.goAppSource)? = navigator.path.last {
                    return
                }
                navigator.set(navigator.path + [.programPage(.goAppSource(key: path))])
            }, onMail: { deepLinkRouter.open(.place(.burner([.message(id: $0)]))) })
        case .programs, .plan, .templates, .skills, .programPage:
            BotProgramsArea(
                route: route,
                open: { open($0) },
                onClose: { next in
                    open.close()
                    if let next {
                        navigator.set(navigator.path + [next])
                    }
                },
                onSession: run(agentId:),
                onMemory: { deepLinkRouter.open(.place(.account([.sidecar(.memory(.memory))]))) },
                onPrivacy: { deepLinkRouter.open(.place(.account([.sidecar(.privacy(.privacy))]))) },
                onAccount: { deepLinkRouter.open(.place(.account([.sidecar($0)]))) }
            )
        }
    }

    /// The pages of Account that open over the Bot's.
    private static func isHere(_ route: SidecarAccountRoute) -> Bool {
        switch route {
        case .models, .plans, .computeBalance, .agents, .settingsToConfirm: return true
        default: return false
        }
    }

    /// A page of Account over the Bot's. What it leads to opens here too, and
    /// any other one in Account.
    @ViewBuilder
    private func account(_ route: SidecarAccountRoute, _ open: SidecarOpen<BotRoute>) -> some View {
        let links = SidecarAccountOpen(
            page: { path in
                if case .sidecar(let route) = path, Self.isHere(route) {
                    open(.account(route))
                } else {
                    deepLinkRouter.open(.place(.account([path])))
                }
            },
            back: open.close
        )
        switch route {
        case .models(let route):
            ModelsArea(route: route, open: links)
        case .plans(let route):
            PlansArea(route: route, open: links)
        case .computeBalance(let route):
            ComputeBalanceArea(route: route, open: links)
        case .agents(let route):
            AgentsArea(route: route, open: links)
        case .settingsToConfirm:
            SettingsToConfirmView()
        default:
            // nothing here leads to another
            SidecarHostStateView()
        }
    }

    private func agent(_ name: String, part: BotAgentPart?, _ open: SidecarOpen<BotRoute>) -> some View {
        BotAgentView(name: name, part: part, open: agents, links: BotAgentLinks(
            agent: { open(.agent(name: $0)) },
            part: { open(.agentPart(name: name, part: $0)) },
            message: {
                feed.message(name)
                if isFeedBeside {
                    navigator.popToHome()
                } else {
                    open(.agents)
                }
            },
            session: run(agentId:),
            reviewer: { open(.programPage(.agentReviewer(name: name))) },
            amplifiers: { open(.amplifiers(agentId: $0)) }
        ))
    }
}

/// The picker of a model for one thing alone (T4), which hands the choice
/// back and saves nothing.
struct BotModelChoice: View {
    /// the type of task it opens on, "" for Chat
    var task = ""
    /// the model there is now, "" for none
    var pick = ""
    let onChoose: (String) -> Void

    var body: some View {
        ModelPickerView(target: ModelPickerTarget(use: .choice, task: task, pick: pick), onDone: onChoose)
    }
}

/// The same over a page or another sheet, with a way out.
struct BotModelChoiceSheet: View {
    var task = ""
    var pick = ""
    let onCancel: () -> Void
    let onChoose: (String) -> Void

    var body: some View {
        NavigationStack {
            BotModelChoice(task: task, pick: pick, onChoose: onChoose)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onCancel)
                    }
                }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: TabletLayout.contentWidth, minHeight: 560)
        #endif
    }
}
