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
    @EnvironmentObject private var host: SidecarHost
    @StateObject private var holder = SidecarScreenHolder<() -> Controller?, Controller> { $0() }

    private let open: SidecarPageOpen<Controller>
    private let content: (Controller.Screen?, Controller?) -> Content

    /// `open` is the sdk's opener, wrapped in the screen's controller; it runs
    /// off the main actor. The content gets nil for the screen until the
    /// controller first answers, which it draws as KitShown.loading, and nil
    /// for the controller while there is none to act on.
    init(
        open: @escaping (SidecarSource) -> Controller?,
        @ViewBuilder content: @escaping (Controller.Screen?, Controller?) -> Content
    ) {
        self.init(on: .sidecar(open), content: content)
    }

    /// The same, for a page that may open on the sign-in alone.
    init(
        on open: SidecarPageOpen<Controller>,
        @ViewBuilder content: @escaping (Controller.Screen?, Controller?) -> Content
    ) {
        self.open = open
        self.content = content
    }

    var body: some View {
        Group {
            if open.isMissing(host) {
                SidecarHostStateView()
            } else {
                content(holder.screen, holder.controller)
            }
        }
        .modifier(SidecarScreenFollowing(open: open, host: host, holder: holder))
    }
}

/// Runs a screen's controller while the screen shows: not under another
/// screen, not behind another tab, and not with the app in the background.
private struct SidecarScreenFollowing<Controller: SidecarScreenController>: ViewModifier {
    @Environment(\.presentationActive) private var presentationActive
    @State private var isOnScreen = false

    let open: SidecarPageOpen<Controller>
    @ObservedObject var host: SidecarHost
    let holder: SidecarScreenHolder<() -> Controller?, Controller>

    func body(content: Content) -> some View {
        content
            .onAppear {
                isOnScreen = true
                follow(isOnScreen: true, isActive: presentationActive)
            }
            .onDisappear {
                isOnScreen = false
                follow(isOnScreen: false, isActive: presentationActive)
            }
            .onChange(of: presentationActive) { isActive in
                follow(isOnScreen: isOnScreen, isActive: isActive)
            }
            .onChange(of: open.now(host)?.id) { _ in
                follow(isOnScreen: isOnScreen, isActive: presentationActive)
            }
    }

    private func follow(isOnScreen: Bool, isActive: Bool) {
        let now = open.now(host)
        holder.follow(now?.open, id: now?.id, isShown: isOnScreen && isActive)
    }
}

/// Why there is no sidecar to show, in the place of a screen: one sentence,
/// and the button that helps where one does.
struct SidecarHostStateView: View {
    @EnvironmentObject private var host: SidecarHost
    @State private var confirmation: KitConfirmation?

    var body: some View {
        KitColumn {
            KitSection {
                if host.state.isWorking {
                    KitSkeleton(count: 4)
                } else {
                    KitMessage(
                        text: [host.state.words, host.state.message]
                            .filter { !$0.isEmpty }
                            .joined(separator: "\n"),
                        action: host.state.action.map(action(for:))
                    )
                }
            }
        }
        .kitConfirmation($confirmation)
    }

    private func action(for action: SidecarHostAction) -> KitAction {
        switch action {
        case .retry:
            return KitAction(label: String(localized: "Retry")) { host.perform(.retry) }
        case .pair:
            return KitAction(label: sidecarText("ur_set_up_computer")) { host.perform(.pair) }
        case .restart:
            let restart = KitAction(label: sidecarText("ur_restart")) { host.perform(.restart) }
            return KitAction(label: restart.label) {
                confirmation = KitConfirmation(
                    title: sidecarText("ur_restart_title"),
                    message: sidecarText("ur_restart_text"),
                    action: restart
                )
            }
        }
    }
}
