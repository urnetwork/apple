//
//  SidecarDetailScreen.swift
//  URnetwork
//
//  A page that is a list and what the person opened from it, such as the
//  approvals and one of them (plan/UI-KIT.md "List beside detail"). In a
//  narrow pane the detail is pushed over the list. In a wide one the list
//  stands alone in its column, and what opens stands beside it. Both are drawn
//  from one controller, which runs while either shows.
//

import SwiftUI
import URnetworkSdk

struct SidecarDetailScreen<
    Controller: SidecarScreenController, Content: View, Detail: View, Inner: View
>: View {
    @Environment(\.sidecarPages) private var pages
    @StateObject private var taken = SidecarTaken<SidecarDetailState<Controller>>()

    private let open: SidecarPageOpen<Controller>
    private let parts: SidecarDetailParts<Controller, Content, Detail, Inner>

    /// For a controller that also opens one thing from the detail, such as one
    /// endpoint of a device's: it covers the detail, and Back closes it first.
    init(
        open: @escaping (SidecarSource) -> Controller?,
        detailId: @escaping (Controller.Screen) -> String?,
        onCloseDetail: @escaping (Controller) -> Void,
        innerId: @escaping (Controller.Screen) -> String?,
        onCloseInner: @escaping (Controller) -> Void,
        @ViewBuilder content: @escaping (Controller.Screen?, Controller?) -> Content,
        @ViewBuilder detail: @escaping (Controller.Screen, Controller?) -> Detail,
        @ViewBuilder inner: @escaping (Controller.Screen, Controller?) -> Inner
    ) {
        self.open = .sidecar(open)
        parts = SidecarDetailParts(
            detailId: { screen, _ in detailId(screen) },
            innerId: innerId,
            canClose: { _ in true },
            asksToLeave: { _ in false },
            onCloseDetail: onCloseDetail,
            onCloseInner: onCloseInner,
            content: { screen, controller, _ in content(screen, controller) },
            detail: { screen, _, controller in detail(screen, controller) },
            inner: inner
        )
    }

    /// The same, for a page that opens its details by keys of its own, and a
    /// controller that opens one thing over a detail, such as the change of a
    /// rule over the rule. While `asksToLeave` is true, Back and the list only
    /// set `sidecarIsLeaving`, and the page that is open asks.
    init(
        open: @escaping (SidecarSource) -> Controller?,
        detailId: @escaping (Controller.Screen, String?) -> String?,
        canClose: @escaping (Controller.Screen) -> Bool,
        asksToLeave: @escaping (Controller.Screen) -> Bool,
        onCloseDetail: @escaping (Controller) -> Void,
        innerId: @escaping (Controller.Screen) -> String?,
        onCloseInner: @escaping (Controller) -> Void,
        @ViewBuilder content: @escaping (Controller.Screen?, Controller?, @escaping (String?) -> Void) -> Content,
        @ViewBuilder detail: @escaping (Controller.Screen, String?, Controller?) -> Detail,
        @ViewBuilder inner: @escaping (Controller.Screen, Controller?) -> Inner
    ) {
        self.open = .sidecar(open)
        parts = SidecarDetailParts(
            detailId: detailId,
            innerId: innerId,
            canClose: canClose,
            asksToLeave: asksToLeave,
            onCloseDetail: onCloseDetail,
            onCloseInner: onCloseInner,
            content: content,
            detail: detail,
            inner: inner
        )
    }

    var body: some View {
        let state = taken.take(from: pages) { SidecarDetailState() }
        SidecarDetailPanes(state: state, holder: state.holder, open: open, parts: parts)
    }
}

extension SidecarDetailScreen where Inner == EmptyView {
    /// For a controller that opens and closes the detail itself. `detailId`
    /// names what is open, nil for nothing; `onCloseDetail` runs when the
    /// person goes back from it, and again at each change while the controller
    /// still holds it, as it may while an act of it is out. `canClose` is false
    /// while there is no way back. The rest is SidecarScreen's.
    init(
        open: @escaping (SidecarSource) -> Controller?,
        detailId: @escaping (Controller.Screen) -> String?,
        canClose: @escaping (Controller.Screen) -> Bool = { _ in true },
        onCloseDetail: @escaping (Controller) -> Void,
        @ViewBuilder content: @escaping (Controller.Screen?, Controller?) -> Content,
        @ViewBuilder detail: @escaping (Controller.Screen, Controller?) -> Detail
    ) {
        self.init(
            on: .sidecar(open), detailId: detailId, canClose: canClose, onCloseDetail: onCloseDetail,
            content: content, detail: detail
        )
    }

    /// The same, for a page that may open on the sign-in alone.
    init(
        on open: SidecarPageOpen<Controller>,
        detailId: @escaping (Controller.Screen) -> String?,
        canClose: @escaping (Controller.Screen) -> Bool = { _ in true },
        onCloseDetail: @escaping (Controller) -> Void,
        @ViewBuilder content: @escaping (Controller.Screen?, Controller?) -> Content,
        @ViewBuilder detail: @escaping (Controller.Screen, Controller?) -> Detail
    ) {
        self.open = open
        parts = SidecarDetailParts(
            detailId: { screen, _ in detailId(screen) },
            innerId: { _ in nil },
            canClose: canClose,
            asksToLeave: { _ in false },
            onCloseDetail: onCloseDetail,
            onCloseInner: { _ in },
            content: { screen, controller, _ in content(screen, controller) },
            detail: { screen, _, controller in detail(screen, controller) },
            inner: { _, _ in EmptyView() }
        )
    }

    /// For a page that opens a detail by itself, by a key of its own: it gives
    /// the key, or nil, to the last argument of `content`, and has it back in
    /// `detailId` and `detail`. Going back takes it away.
    init(
        open: @escaping (SidecarSource) -> Controller?,
        detailId: @escaping (Controller.Screen, String?) -> String?,
        onCloseDetail: @escaping (Controller) -> Void = { _ in },
        @ViewBuilder content: @escaping (Controller.Screen?, Controller?, @escaping (String?) -> Void) -> Content,
        @ViewBuilder detail: @escaping (Controller.Screen, String?, Controller?) -> Detail
    ) {
        self.open = .sidecar(open)
        parts = SidecarDetailParts(
            detailId: detailId,
            innerId: { _ in nil },
            canClose: { _ in true },
            asksToLeave: { _ in false },
            onCloseDetail: onCloseDetail,
            onCloseInner: { _ in },
            content: content,
            detail: detail,
            inner: { _, _ in EmptyView() }
        )
    }
}

/// The person wants to go back from what is open, and would lose something.
private struct SidecarIsLeavingKey: EnvironmentKey {
    static let defaultValue = Binding<Bool>.constant(false)
}

extension EnvironmentValues {
    var sidecarIsLeaving: Binding<Bool> {
        get { self[SidecarIsLeavingKey.self] }
        set { self[SidecarIsLeavingKey.self] = newValue }
    }
}

/// Back for a page that asks first. The system's own, and its swipe, would
/// leave at once.
struct SidecarAskingBack: ViewModifier {
    let isAsking: Bool
    /// there is no way back at all
    let isClosed: Bool
    let onBack: () -> Void

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(isAsking || isClosed)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    if isAsking, !isClosed {
                        Button(action: onBack) {
                            Label("Back", systemImage: "chevron.backward")
                        }
                    }
                }
            }
    }
}

private struct SidecarDetailParts<Controller: SidecarScreenController, Content: View, Detail: View, Inner: View> {
    let detailId: (Controller.Screen, String?) -> String?
    let innerId: (Controller.Screen) -> String?
    let canClose: (Controller.Screen) -> Bool
    let asksToLeave: (Controller.Screen) -> Bool
    let onCloseDetail: (Controller) -> Void
    let onCloseInner: (Controller) -> Void
    @ViewBuilder let content: (Controller.Screen?, Controller?, @escaping (String?) -> Void) -> Content
    @ViewBuilder let detail: (Controller.Screen, String?, Controller?) -> Detail
    @ViewBuilder let inner: (Controller.Screen, Controller?) -> Inner
}

private struct SidecarDetailPanes<
    Controller: SidecarScreenController, Content: View, Detail: View, Inner: View
>: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @EnvironmentObject private var host: SidecarHost
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    @ObservedObject var state: SidecarDetailState<Controller>
    @ObservedObject var holder: SidecarScreenHolder<() -> Controller?, Controller>
    let open: SidecarPageOpen<Controller>
    let parts: SidecarDetailParts<Controller, Content, Detail, Inner>

    private let settings = SidecarPaneSettings.default()

    private var holdsOnceGiven: Bool { holder.screen?.holdsOnceGiven == true }

    var body: some View {
        let openId = holder.screen.flatMap { parts.detailId($0, state.openKey) }
        let shownId = openId == state.leftId ? nil : openId
        let innerId = holder.screen.flatMap(parts.innerId)
        let shownInnerId = shownId == nil || innerId == state.leftInnerId ? nil : innerId
        let _ = state.fields.belong(to: shownId)

        GeometryReader { geometry in
            let fold = geometry.windowFold.flatMap { $0.isVertical ? $0 : nil }
            let panes = panes(size: geometry.size, fold: fold)
            let _ = state.isBeside = panes != nil
            let besideId = panes == nil ? nil : shownId
            // a half-open device: the list alone would lie across its fold
            let isHalved = besideId != nil || fold?.isActive == true

            HStack(spacing: 0) {
                // the same view alone and beside a detail, so it keeps its
                // place when one opens
                list
                    .environment(\.sidecarBesideId, besideId)
                    .frame(width: isHalved ? panes?.firstEnd : nil)
                if let panes, besideId != nil {
                    Rectangle()
                        .fill(themeManager.currentTheme.borderBaseColor)
                        .frame(width: KitSpace.hairline)
                        .ignoresSafeArea()
                        .padding(.leading, panes.secondStart - panes.firstEnd)
                    Group {
                        if shownInnerId == nil {
                            detail
                        } else {
                            inner
                        }
                    }
                    .environment(\.kitIsBesideList, true)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationDestination(isPresented: isPushed(openId: openId, shownId: panes == nil ? shownId : nil)) {
                SidecarPushedDetail(state: state, holder: holder, host: host, open: open, parts: parts)
                    .environmentObject(state.fields)
            }
            // Back closes the detail first, and then leaves the page
            .navigationBarBackButtonHidden(besideId != nil)
            .toolbar {
                if let besideId {
                    ToolbarItem(placement: .navigation) {
                        Button {
                            if asksToLeave {
                                state.isLeaving = true
                            } else if let shownInnerId {
                                state.closeInner(shownInnerId, parts.onCloseInner)
                            } else {
                                close(besideId)
                            }
                        } label: {
                            Image(systemName: "chevron.backward")
                        }
                        .disabled(!canClose)
                        .accessibilityLabel(Text("Back"))
                        .help(Text("Back"))
                    }
                }
            }
        }
        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
        .modifier(SidecarPageFollowing(state: state, open: open, host: host, holdsOnceGiven: holdsOnceGiven))
        .kitOnChange(of: openId) { _ in
            state.leftId = nil
        }
        .kitOnChange(of: asksToLeave) { _ in
            state.isLeaving = false
        }
        .kitOnChange(of: innerId) { _ in
            state.leftInnerId = nil
        }
        .kitOnChange(of: holder.screen?.version) { _ in
            if let leftId = state.leftId, leftId == openId, let controller = holder.controller {
                parts.onCloseDetail(controller)
            } else if let leftInnerId = state.leftInnerId, leftInnerId == innerId, let controller = holder.controller {
                parts.onCloseInner(controller)
            }
        }
    }

    @ViewBuilder
    private var list: some View {
        if open.isMissing(host) {
            SidecarHostStateView()
        } else {
            parts.content(holder.screen, holder.controller) { key in
                guard !asksToLeave else {
                    state.isLeaving = true
                    return
                }
                state.openKey = key
                state.leftId = nil
            }
        }
    }

    private var detail: some View {
        SidecarDetailPage(state: state, holder: holder, parts: parts)
            .environmentObject(state.fields)
    }

    private var inner: some View {
        SidecarInnerPage(state: state, holder: holder, parts: parts)
            .environmentObject(state.fields)
    }

    private var canClose: Bool {
        holder.screen.map(parts.canClose) ?? true
    }

    private var asksToLeave: Bool {
        holder.screen.map(parts.asksToLeave) ?? false
    }

    private func close(_ openId: String) {
        // the detail is gone at once, and the controller's answer comes after
        state.leftId = openId
        state.openKey = nil
        if let controller = holder.controller {
            parts.onCloseDetail(controller)
        }
    }

    private func isPushed(openId: String?, shownId: String?) -> Binding<Bool> {
        Binding(
            get: { shownId != nil },
            set: { isPresented in
                // a pane that grew takes the page back too, and closes nothing
                guard !isPresented, !state.isBeside, let openId, openId != state.leftId else { return }
                close(openId)
            }
        )
    }

    /// The list's end and the detail's start, nil for a pane with room for one
    /// of them.
    private func panes(size: CGSize, fold: WindowFold?) -> SplitPanes? {
        #if os(iOS)
        // a phone on its side is wide and still a phone
        guard horizontalSizeClass == .regular else { return nil }
        #endif
        guard settings.count(width: size.width, hasVerticalFold: fold != nil, hasLists: false) == 2 else { return nil }
        return settings.isHomeFixed
            ? SplitPanes(firstEnd: settings.homeWidth, secondStart: settings.homeWidth)
            : SplitLayout.panes(size: size, sideBySide: true, fold: fold)
    }
}

/// The detail over the list, and what was opened from it over the detail.
private struct SidecarPushedDetail<
    Controller: SidecarScreenController, Content: View, Detail: View, Inner: View
>: View {
    @ObservedObject var state: SidecarDetailState<Controller>
    @ObservedObject var holder: SidecarScreenHolder<() -> Controller?, Controller>
    let host: SidecarHost
    let open: SidecarPageOpen<Controller>
    let parts: SidecarDetailParts<Controller, Content, Detail, Inner>

    var body: some View {
        SidecarDetailPage(state: state, holder: holder, parts: parts)
            .modifier(
                SidecarAskingBack(
                    isAsking: asksToLeave, isClosed: !(holder.screen.map(parts.canClose) ?? true)
                ) { state.isLeaving = true }
            )
            .navigationDestination(isPresented: isInnerPushed) {
                SidecarInnerPage(state: state, holder: holder, parts: parts)
                    .environmentObject(state.fields)
                    .modifier(SidecarAskingBack(isAsking: asksToLeave, isClosed: false) { state.isLeaving = true })
                    .modifier(SidecarPageFollowing(state: state, open: open, host: host, holdsOnceGiven: holdsOnceGiven))
            }
            .modifier(SidecarPageFollowing(state: state, open: open, host: host, holdsOnceGiven: holdsOnceGiven))
    }

    private var holdsOnceGiven: Bool { holder.screen?.holdsOnceGiven == true }

    private var asksToLeave: Bool {
        holder.screen.map(parts.asksToLeave) ?? false
    }

    private var isInnerPushed: Binding<Bool> {
        let innerId = holder.screen.flatMap(parts.innerId)
        return Binding(
            get: { innerId != nil && innerId != state.leftInnerId },
            set: { isPresented in
                // a pane that grew takes the page back too, and closes nothing
                guard !isPresented, !state.isBeside, let innerId, innerId != state.leftInnerId else { return }
                state.closeInner(innerId, parts.onCloseInner)
            }
        )
    }
}

/// What is open. While it slides away it keeps what it showed, and it is
/// another view for another thing, which starts at its top.
private struct SidecarDetailPage<
    Controller: SidecarScreenController, Content: View, Detail: View, Inner: View
>: View {
    @ObservedObject var state: SidecarDetailState<Controller>
    @ObservedObject var holder: SidecarScreenHolder<() -> Controller?, Controller>
    let parts: SidecarDetailParts<Controller, Content, Detail, Inner>

    var body: some View {
        let now = holder.screen.flatMap { screen in
            parts.detailId(screen, state.openKey) == nil ? nil : (screen: screen, openKey: state.openKey)
        }
        let _ = state.last.keep(now)
        if let shown = now ?? state.last.value {
            parts.detail(shown.screen, shown.openKey, now == nil ? nil : holder.controller)
                .environment(\.sidecarIsLeaving, $state.isLeaving)
                .id(parts.detailId(shown.screen, shown.openKey))
        }
    }
}

/// What was opened from the detail, kept in the same way.
private struct SidecarInnerPage<
    Controller: SidecarScreenController, Content: View, Detail: View, Inner: View
>: View {
    @ObservedObject var state: SidecarDetailState<Controller>
    @ObservedObject var holder: SidecarScreenHolder<() -> Controller?, Controller>
    let parts: SidecarDetailParts<Controller, Content, Detail, Inner>

    var body: some View {
        let now = holder.screen.flatMap { parts.innerId($0) == nil ? nil : $0 }
        let _ = state.lastInner.keep(now)
        if let shown = now ?? state.lastInner.value {
            parts.inner(shown, now == nil ? nil : holder.controller)
                .environment(\.sidecarIsLeaving, $state.isLeaving)
                .id(parts.innerId(shown))
        }
    }
}
