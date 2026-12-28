//
//  SidecarScreen.swift
//  URnetwork
//
//  What every screen of a sidecar area stands in. It opens the screen's Go
//  view controller on the app's one Sidecar, runs it while the screen shows,
//  and hands its newest value to the content. Where there is no Sidecar it
//  says so instead.
//

import SwiftUI
import URnetworkSdk

struct SidecarScreen<Controller: SidecarScreenController, Content: View>: View {
    @Environment(\.sidecarPages) private var pages
    @StateObject private var taken = SidecarTaken<SidecarScreenState<Controller>>()

    private let pageId: AnyHashable?
    private let isPart: Bool
    private let open: SidecarPageOpen<Controller>
    private let content: (Controller.Screen?, Controller?) -> Content

    /// `open` is the sdk's opener, wrapped in the screen's controller; it runs
    /// off the main actor. The content gets nil for the screen until the
    /// controller first answers, which it draws as KitShown.loading, and nil
    /// for the controller while there is none to act on.
    ///
    /// `pageId` names the page among those of its controller. With it, a resize
    /// that builds the page anew in the other layout goes on with the same
    /// controller, which a page with a secret that is given once needs.
    ///
    /// `isPart` is for a part of another page, which says nothing of a sidecar
    /// that is missing. Its content has to draw a view at all times, nil given
    /// or not: without one it never appears, and nothing starts.
    init(
        pageId: AnyHashable? = nil,
        isPart: Bool = false,
        open: @escaping (SidecarSource) -> Controller?,
        @ViewBuilder content: @escaping (Controller.Screen?, Controller?) -> Content
    ) {
        self.init(pageId: pageId, isPart: isPart, on: .sidecar(open), content: content)
    }

    /// The same, for a page that may open on the sign-in alone.
    init(
        pageId: AnyHashable? = nil,
        isPart: Bool = false,
        on open: SidecarPageOpen<Controller>,
        @ViewBuilder content: @escaping (Controller.Screen?, Controller?) -> Content
    ) {
        self.pageId = pageId
        self.isPart = isPart
        self.open = open
        self.content = content
    }

    var body: some View {
        let state = taken.take(from: pageId == nil ? nil : pages, id: pageId) { SidecarScreenState() }
        SidecarScreenBody(state: state, holder: state.holder, isPart: isPart, open: open, content: content)
    }
}

private struct SidecarScreenBody<Controller: SidecarScreenController, Content: View>: View {
    @EnvironmentObject private var host: SidecarHost

    let state: SidecarScreenState<Controller>
    @ObservedObject var holder: SidecarScreenHolder<() -> Controller?, Controller>
    let isPart: Bool
    let open: SidecarPageOpen<Controller>
    @ViewBuilder let content: (Controller.Screen?, Controller?) -> Content

    var body: some View {
        Group {
            if open.isMissing(host), !isPart {
                SidecarHostStateView()
            } else {
                content(holder.screen, holder.controller)
            }
        }
        .modifier(SidecarPageFollowing(
            state: state, open: open, host: host, holdsOnceGiven: holder.screen?.holdsOnceGiven == true
        ))
    }
}

private struct SidecarOnceGivenKey: EnvironmentKey {
    static let defaultValue = SidecarOnceGiven.stops
}

extension EnvironmentValues {
    /// What becomes of a page with a secret that is given once, while the app
    /// isn't in front.
    var sidecarOnceGiven: SidecarOnceGiven {
        get { self[SidecarOnceGivenKey.self] }
        set { self[SidecarOnceGivenKey.self] = newValue }
    }
}

/// Runs a page's controller while one of its views shows: not under another
/// screen, not behind another tab, and not with the app in the background,
/// save for a secret that the person is about to paste (SidecarOnceGiven).
struct SidecarPageFollowing<Page: SidecarPageState>: ViewModifier {
    @Environment(\.presentationActive) private var presentationActive
    @Environment(\.sidecarOnceGiven) private var onceGiven
    @State private var viewId = UUID()

    let state: Page
    let open: SidecarPageOpen<Page.Controller>
    @ObservedObject var host: SidecarHost
    let holdsOnceGiven: Bool

    func body(content: Content) -> some View {
        let isActive = onceGiven.runs(isActive: presentationActive, holdsOne: holdsOnceGiven)
        content
            .environment(\.sidecarPresence, state.presence)
            .onAppear {
                state.presence.enter(viewId, isActive: isActive)
                follow()
            }
            .onDisappear {
                state.presence.leave(viewId, of: state, holdsOnceGiven: holdsOnceGiven)
            }
            .onChange(of: isActive) { isActive in
                state.presence.set(isActive: isActive)
                follow()
            }
            .kitOnChange(of: open.now(host)?.id) { _ in
                follow()
            }
    }

    private func follow() {
        let now = open.now(host)
        state.follow(now?.open, id: now?.id, isShown: state.presence.isRunning)
    }
}

/// Why there is no sidecar to show, in the place of a screen: one sentence,
/// and the button that helps where one does.
struct SidecarHostStateView: View {
    @EnvironmentObject private var host: SidecarHost
    @Environment(\.sidecarSignIn) private var signIn
    @Environment(\.sidecarEnter) private var enter
    @State private var confirmation: KitConfirmation?
    @State private var isShowingStorage = false

    var body: some View {
        KitColumn {
            KitSection {
                if host.state.isWorking {
                    KitSkeleton(count: 4)
                } else if host.state.isTeamUnpaid {
                    SidecarScreen(isPart: true, on: .opened(TeamController.init)) { team, _ in
                        message(first: team?.buysPlan == true ? buyTeamPlan : nil)
                    }
                } else if host.signedOutStorage {
                    KitMessage(text: words)
                } else {
                    message()
                }
            }
            if !host.state.isWorking, host.signedOutStorage {
                keptStorage
            }
        }
        .kitConfirmation($confirmation)
        .signedInSheet(isPresented: $isShowingStorage) {
            NavigationStack {
                StorageExportView(isAfterRemoval: true)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(String(localized: "Close")) { isShowingStorage = false }
                        }
                    }
            }
            #if os(macOS)
            .frame(minWidth: 400, idealWidth: TabletLayout.contentWidth, minHeight: 480)
            #endif
        }
        .kitOnChange(of: host.signedOutStorage) { _ in isShowingStorage = false }
        // the question is about a state that went
        .kitOnChange(of: host.state.action) { _ in confirmation = nil }
    }

    private var words: String {
        [host.state.words, host.state.message, host.state.comesFirst(signIn)]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// A device that is out of its network and still keeps the storage, which
    /// may be the only copy of what was saved there: the row to it, above
    /// Sign out, which asks what becomes of it. A guest adds a way to sign in
    /// first.
    @ViewBuilder
    private var keptStorage: some View {
        KitSection {
            KitGroup {
                KitRow(title: sidecarText("account_storage"), end: .go(), action: { isShowingStorage = true })
            }
        }
        if let signIn {
            KitSection {
                if host.state.action == .addSignIn {
                    KitButton(action: KitAction(label: String(localized: "Add sign-in method"), run: signIn.addSignIn))
                } else {
                    KitButton(
                        action: KitAction(label: String(localized: "Sign out"), isDanger: true) {
                            host.signOut.begin(signedOut: signIn.signOut)
                        },
                        isFullWidth: true
                    )
                }
            }
        }
    }

    /// `first` stands over the state's own action.
    private func message(first: KitAction? = nil) -> some View {
        let own = host.state.action.flatMap(action(for:))
        return KitMessage(
            text: words,
            action: first ?? own,
            other: first == nil ? nil : own
        )
    }

    private var buyTeamPlan: KitAction? {
        signIn.map { signIn in KitAction(label: sidecarText("team_plan_buy"), run: signIn.openTeamPlan) }
    }

    /// Nil for a new sign-in, or a page, where nothing here leads to one.
    private func action(for action: SidecarHostAction) -> KitAction? {
        switch action {
        case .retry:
            return KitAction(label: String(localized: "Retry")) { host.retry() }
        case .addSignIn:
            return signIn.map { signIn in
                KitAction(label: String(localized: "Add sign-in method"), run: signIn.addSignIn)
            }
        case .signInAgain:
            return signIn.map { signIn in
                KitAction(label: String(localized: "Sign in")) { confirmation = signIn.again }
            }
        case .setUp:
            return enter.map { enter in KitAction(label: sidecarText("set_up_action")) { enter(.setUp) } }
        case .showWaiting:
            return enter.map { enter in KitAction(label: String(localized: "Continue")) { enter(.waiting) } }
        case .showRestore:
            return enter.map { enter in KitAction(label: String(localized: "Continue")) { enter(.restore) } }
        case .showLostKeys:
            return enter.map { enter in KitAction(label: String(localized: "Continue")) { enter(.lostKeys) } }
        }
    }
}
