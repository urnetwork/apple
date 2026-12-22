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
    @StateObject private var holder: SidecarScreenHolder<SidecarSource, Controller>

    private let content: (Controller.Screen?, Controller?) -> Content

    /// `open` is the sdk's opener, wrapped in the screen's controller; it runs
    /// off the main actor. The content gets nil for the screen until the
    /// controller first answers, which it draws as KitShown.loading, and nil
    /// for the controller while there is none to act on.
    init(
        open: @escaping (SidecarSource) -> Controller?,
        @ViewBuilder content: @escaping (Controller.Screen?, Controller?) -> Content
    ) {
        _holder = StateObject(wrappedValue: SidecarScreenHolder(open))
        self.content = content
    }

    var body: some View {
        Group {
            if host.ready == nil, !host.state.isWorking {
                SidecarHostStateView()
            } else {
                content(holder.screen, holder.controller)
            }
        }
        .modifier(SidecarScreenFollowing(host: host, holder: holder))
    }
}

/// Runs a screen's controller while the screen shows: not under another
/// screen, not behind another tab, and not with the app in the background.
private struct SidecarScreenFollowing<Controller: SidecarScreenController>: ViewModifier {
    @Environment(\.presentationActive) private var presentationActive
    @State private var isOnScreen = false

    @ObservedObject var host: SidecarHost
    let holder: SidecarScreenHolder<SidecarSource, Controller>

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
            .onChange(of: host.ready?.id) { _ in
                follow(isOnScreen: isOnScreen, isActive: presentationActive)
            }
    }

    private func follow(isOnScreen: Bool, isActive: Bool) {
        holder.follow(host.source, id: host.ready.map { AnyHashable($0.id) }, isShown: isOnScreen && isActive)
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
