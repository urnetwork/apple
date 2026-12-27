//
//  SidecarLinks.swift
//  URnetwork
//
//  Links to the sidecar's screens: from a notification or a widget by name,
//  and from one area's screen to another's. DeepLinkRouter holds one until the
//  tab view is there to land it.
//

import SwiftUI

/// A screen of any area, with the ones under it, for a screen that opens
/// another area's: the Bot's plan banner opens Account's Plans.
enum SidecarPlace: Hashable {
    case burner([BurnerRoute])
    case bot([BotRoute])
    /// one of this device's sessions, on the Bot's first page
    case session(agentId: String)
    case support([SupportRoute])
    case account([AccountNavigationPath])
}

enum SidecarLink: Hashable {
    /// a name for a place that came from outside the app, such as
    /// "needs_you": the sdk's shell knows where it lands
    case named(String)
    /// the survey: the Support tab's, or Settings' while the conversation has
    /// that tab
    case survey
    /// the leaderboard: a tab, or Account's while the sidecar's shell is open
    case leaderboard
    case place(SidecarPlace)
}

/// Where each tab's area stands. Held over the tabs, one for each window: the
/// Mac's sidebar builds a tab's screens again on each visit, and they are to
/// be where the person left them.
@MainActor
final class SidecarNavigators: ObservableObject {
    let burner = SidecarNavigator<BurnerRoute>()
    let bot = SidecarNavigator<BotRoute>()
    let support = SidecarNavigator<SupportRoute>()
    /// the session that the Bot tab shows, and its draft
    let botRun = BotRunKept()

    func isAtHome(_ tab: MainNavigationTab) -> Bool {
        switch tab {
        case .burner:
            return burner.path.isEmpty
        case .bot:
            return bot.path.isEmpty
        case .support:
            return support.path.isEmpty
        default:
            return true
        }
    }

    func popToHome(_ tab: MainNavigationTab) {
        switch tab {
        case .burner:
            burner.popToHome()
        case .bot:
            bot.popToHome()
        case .support:
            support.popToHome()
        default:
            break
        }
    }

    /// Puts the landing's screens on its tab. One without screens shows the
    /// tab as it was left. Account's go through the router, since its path is
    /// its own.
    func land(_ landing: SidecarShellLanding) {
        guard !landing.screenIds.isEmpty else { return }
        switch landing.tab {
        case .burner:
            burner.land(landing.screenIds, itemId: landing.itemId, isOnce: landing.isOnce)
        case .bot:
            bot.land(landing.screenIds, itemId: landing.itemId, isOnce: landing.isOnce)
        case .support:
            support.land(landing.screenIds, itemId: landing.itemId, isOnce: landing.isOnce)
        default:
            break
        }
    }
}

extension View {
    /// Lands the router's sidecar links in this window. `select` shows a tab;
    /// its second argument says to reach it as a tap on it does.
    func landsSidecarLinks(
        _ navigators: SidecarNavigators,
        select: @escaping (MainNavigationTab, Bool) -> Void
    ) -> some View {
        modifier(SidecarLinkLanding(navigators: navigators, select: select))
    }
}

private struct SidecarLinkLanding: ViewModifier {
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject private var sidecarShell: SidecarShell
    @ObservedObject private var noticeTaps = SidecarNoticeTaps.shared

    let navigators: SidecarNavigators
    let select: (MainNavigationTab, Bool) -> Void

    func body(content: Content) -> some View {
        content
            // a link to a section, once the tabs are known: it may have come
            // before the sign-in, or before the sdk's shell settled
            .onAppear {
                landSection()
                landComputeBalance()
                landNotice()
            }
            .kitOnChange(of: deepLinkRouter.pendingSection) { _ in
                landSection()
            }
            .kitOnChange(of: deepLinkRouter.pendingComputeBalance) { _ in
                landComputeBalance()
            }
            .kitOnChange(of: sidecarShell.screen) { _ in
                landSection()
                landComputeBalance()
                landNotice()
            }
            .kitOnChange(of: noticeTaps.link) { _ in
                landNotice()
            }
            .onReceive(deepLinkRouter.$pendingSidecarLink) { link in
                guard link != nil, let link = deepLinkRouter.consumeSidecarLink() else { return }
                switch link {
                case .named(let name):
                    land(sidecarShell.land(name))
                case .survey:
                    land(sidecarShell.landSurvey())
                case .leaderboard:
                    if sidecarShell.screen.has(.leaderboard) {
                        select(.leaderboard, false)
                    } else {
                        open(.account([.sidecar(.leaderboard)]))
                    }
                case .place(let place):
                    // a closed shell has no such screen
                    guard sidecarShell.screen.isOpen else { return }
                    open(place)
                }
            }
            // over every tab, as a link is
            .asksForHumanInput()
            #if os(macOS)
            .asksForBrowsers()
            #endif
            .tellsOfPrograms()
            .tellsOfLeftOpen()
            .tellsOfModelProviders()
            // what an earlier start shared or exported and left behind
            .onAppear {
                FileEditorShares.cleanUp()
                FileLinkFiles.cleanUp()
            }
    }

    private func landSection() {
        guard deepLinkRouter.pendingSection != nil, sidecarShell.isSettled,
              let sectionId = deepLinkRouter.consumeSection() else { return }
        land(sidecarShell.land(section: sectionId))
    }

    /// A tapped notice of what waits: the approval or the mail. It may have
    /// started the app, so it waits for the shell.
    private func landNotice() {
        guard noticeTaps.link != nil, sidecarShell.isSettled, let link = noticeTaps.consume() else { return }
        land(sidecarShell.land(link))
    }

    /// A widget's compute balance bar: its page, or where a link to any closed
    /// page goes. The widget can be of before the shell closed.
    private func landComputeBalance() {
        guard deepLinkRouter.pendingComputeBalance, let isThere = sidecarShell.hasComputeBalance(),
              deepLinkRouter.consumeComputeBalance() else { return }
        if isThere {
            open(.account([.sidecar(.computeBalance(.home))]))
        } else {
            land(sidecarShell.land("connect"))
        }
    }

    private func land(_ landing: SidecarShellLanding?) {
        guard let landing else { return }
        if let tab = landing.tab {
            select(tab, landing.isTap)
        }
        if landing.tab == .account {
            let paths = landing.screenIds.compactMap { AccountNavigationPath(screenId: $0, itemId: landing.itemId) }
            if !paths.isEmpty {
                deepLinkRouter.landAccount(paths)
            }
        } else {
            navigators.land(landing)
        }
    }

    private func open(_ place: SidecarPlace) {
        switch place {
        case .burner(let path):
            select(.burner, false)
            navigators.burner.set(path)
        case .bot(let path):
            select(.bot, false)
            navigators.bot.set(path)
        case .session(let agentId):
            navigators.botRun.ask(agentId: agentId)
            select(.bot, false)
        case .support(let path):
            select(.support, false)
            navigators.support.set(path)
        case .account(let path):
            select(.account, false)
            deepLinkRouter.landAccount(path)
        }
    }
}
