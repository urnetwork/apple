//
//  SidecarDetailScreen.swift
//  URnetwork
//
//  A SidecarScreen whose Go controller also holds the one thing the person
//  opened from it, such as an approval or a disclosure. The controller opens
//  and closes that thing, and this pushes and pops its page: the page and the
//  list are drawn from one controller, which runs while either shows.
//

import SwiftUI
import URnetworkSdk

struct SidecarDetailScreen<Controller: SidecarScreenController, Content: View, Detail: View>: View {
    @EnvironmentObject private var host: SidecarHost
    @StateObject private var holder: SidecarScreenHolder<SidecarSource, Controller>
    @StateObject private var presence = SidecarScreenPresence()
    /// what the person went back from, until the controller lets go of it
    @State private var leftId: String?

    private let detailId: (Controller.Screen) -> String?
    private let onCloseDetail: (Controller) -> Void
    private let content: (Controller.Screen?, Controller?) -> Content
    private let detail: (Controller.Screen, Controller?) -> Detail

    /// `detailId` names what is open, nil for nothing; `onCloseDetail` runs
    /// when the person goes back from it, and again at each change while the
    /// controller still holds it, as it may while an act of it is out. The rest
    /// is SidecarScreen's.
    init(
        open: @escaping (SidecarSource) -> Controller?,
        detailId: @escaping (Controller.Screen) -> String?,
        onCloseDetail: @escaping (Controller) -> Void,
        @ViewBuilder content: @escaping (Controller.Screen?, Controller?) -> Content,
        @ViewBuilder detail: @escaping (Controller.Screen, Controller?) -> Detail
    ) {
        _holder = StateObject(wrappedValue: SidecarScreenHolder(open))
        self.detailId = detailId
        self.onCloseDetail = onCloseDetail
        self.content = content
        self.detail = detail
    }

    var body: some View {
        let openId = holder.screen.flatMap(detailId)
        Group {
            if host.ready == nil, !host.state.isWorking {
                SidecarHostStateView()
            } else {
                content(holder.screen, holder.controller)
            }
        }
        .modifier(SidecarPartFollowing(part: .list, presence: presence, host: host, holder: holder))
        .navigationDestination(isPresented: Binding(
            get: { openId != nil && openId != leftId },
            set: { isPresented in
                guard !isPresented, let openId, openId != leftId else { return }
                // the page is gone at once, and the controller's answer comes after
                leftId = openId
                if let controller = holder.controller {
                    onCloseDetail(controller)
                }
            }
        )) {
            SidecarDetailPage(holder: holder, detailId: detailId, detail: detail)
                .modifier(SidecarPartFollowing(part: .detail, presence: presence, host: host, holder: holder))
        }
        .onChange(of: openId) { _ in
            leftId = nil
        }
        .onChange(of: holder.screen?.version) { _ in
            if let leftId, leftId == openId, let controller = holder.controller {
                onCloseDetail(controller)
            }
        }
    }
}

/// The page of what is open. While it slides away it keeps what it showed.
private struct SidecarDetailPage<Controller: SidecarScreenController, Detail: View>: View {
    @ObservedObject var holder: SidecarScreenHolder<SidecarSource, Controller>
    let detailId: (Controller.Screen) -> String?
    let detail: (Controller.Screen, Controller?) -> Detail

    @StateObject private var last = SidecarLast<Controller.Screen>()

    var body: some View {
        let now = holder.screen.flatMap { detailId($0) == nil ? nil : $0 }
        let _ = last.keep(now)
        if let screen = now ?? last.value {
            detail(screen, now == nil ? nil : holder.controller)
        }
    }
}

/// Nobody draws from its changes: it is written while the page is drawn.
final class SidecarLast<Value>: ObservableObject {
    private(set) var value: Value?

    func keep(_ value: Value?) {
        if let value {
            self.value = value
        }
    }
}

private enum SidecarScreenPart {
    case list
    case detail
}

/// Which of the two pages is on the screen.
private final class SidecarScreenPresence: ObservableObject {
    private var parts: Set<SidecarScreenPart> = []

    var isOnScreen: Bool { !parts.isEmpty }

    func set(_ part: SidecarScreenPart, isOnScreen: Bool) {
        if isOnScreen {
            parts.insert(part)
        } else {
            parts.remove(part)
        }
    }
}

/// Runs the controller while one of the two pages shows.
private struct SidecarPartFollowing<Controller: SidecarScreenController>: ViewModifier {
    @Environment(\.presentationActive) private var presentationActive

    let part: SidecarScreenPart
    let presence: SidecarScreenPresence
    @ObservedObject var host: SidecarHost
    let holder: SidecarScreenHolder<SidecarSource, Controller>

    func body(content: Content) -> some View {
        content
            .onAppear {
                presence.set(part, isOnScreen: true)
                follow(isActive: presentationActive)
            }
            .onDisappear {
                presence.set(part, isOnScreen: false)
                // one page may leave before the other comes
                DispatchQueue.main.async {
                    follow(isActive: presentationActive)
                }
            }
            .onChange(of: presentationActive) { isActive in
                follow(isActive: isActive)
            }
            .onChange(of: host.ready?.id) { _ in
                follow(isActive: presentationActive)
            }
    }

    @MainActor
    private func follow(isActive: Bool) {
        holder.follow(
            host.source,
            id: host.ready.map { AnyHashable($0.id) },
            isShown: presence.isOnScreen && isActive
        )
    }
}
