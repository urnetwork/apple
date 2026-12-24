//
//  SidecarPages.swift
//  URnetwork
//
//  What a page with a detail holds apart from its views: its controller, what
//  is open, and what was chosen there. A window that grows or shrinks can
//  build the page anew in another column, and the new view goes on with it.
//

import SwiftUI
import URnetworkSdk

/// The pages of one window's Account, each by its kind. It keeps none alive:
/// a page goes with the last view of it.
@MainActor
final class SidecarPages: ObservableObject {
    private struct Held {
        weak var state: AnyObject?
    }

    private var held: [ObjectIdentifier: Held] = [:]

    fileprivate func state<State: AnyObject>(_ make: () -> State) -> State {
        let id = ObjectIdentifier(State.self)
        if let state = held[id]?.state as? State {
            return state
        }
        let state = make()
        held[id] = Held(state: state)
        return state
    }
}

private struct SidecarPagesKey: EnvironmentKey {
    static let defaultValue: SidecarPages? = nil
}

private struct SidecarBesideIdKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    /// Nil where nothing builds a page anew, such as a sheet: each page then
    /// has its own state.
    var sidecarPages: SidecarPages? {
        get { self[SidecarPagesKey.self] }
        set { self[SidecarPagesKey.self] = newValue }
    }

    /// What is open beside the list, whose row is marked; nil where it covers
    /// the list, and while nothing is open.
    var sidecarBesideId: String? {
        get { self[SidecarBesideIdKey.self] }
        set { self[SidecarBesideIdKey.self] = newValue }
    }
}

/// The state of one page, held by the view that shows it.
@MainActor
final class SidecarTaken<State: AnyObject>: ObservableObject {
    private var state: State?

    func take(from pages: SidecarPages?, _ make: () -> State) -> State {
        if let state {
            return state
        }
        let taken = pages?.state(make) ?? make()
        state = taken
        return taken
    }
}

/// What a page opens its controller on.
enum SidecarPageOpen<Controller> {
    /// the sidecar: without one there is no page, and it says why
    case sidecar((SidecarSource) -> Controller?)
    /// the sign-in alone, for what the server keeps of an account: the page is
    /// there on a device where no sidecar runs, too
    case signIn((SdkApi) -> Controller?)

    /// The opener on what there is now, nil while there is nothing to open on.
    /// `id` is another for each sidecar, or each sign-in.
    @MainActor
    func now(_ host: SidecarHost) -> (open: () -> Controller?, id: AnyHashable)? {
        switch self {
        case .sidecar(let open):
            guard let id = host.ready?.id, let source = host.source else { return nil }
            return ({ open(source) }, AnyHashable(id))
        case .signIn(let open):
            guard let signIn = host.signIn else { return nil }
            return ({ open(signIn.api) }, signIn.id)
        }
    }

    /// Whether the page says why there is no sidecar, in the place of its list.
    @MainActor
    func isMissing(_ host: SidecarHost) -> Bool {
        switch self {
        case .sidecar:
            return host.ready == nil && !host.state.isWorking
        case .signIn:
            return false
        }
    }
}

@MainActor
final class SidecarDetailState<Controller: SidecarScreenController>: ObservableObject {
    /// its source is the opener on what there is now (SidecarPageOpen)
    let holder = SidecarScreenHolder<() -> Controller?, Controller> { $0() }
    let fields = SidecarFields()
    let presence = SidecarScreenPresence()
    /// what the detail last showed, for while it slides away
    let last = SidecarLast<(screen: Controller.Screen, openKey: String?)>()
    /// the same of what was opened from the detail
    let lastInner = SidecarLast<Controller.Screen>()

    /// what the page opened by itself, for a controller that holds no such
    /// thing
    @Published var openKey: String?
    /// what the person went back from, until the controller lets go of it
    @Published var leftId: String?
    @Published var leftInnerId: String?
    /// the detail has room beside the list. Written while the page is drawn
    var isBeside = false

    /// the sidecar, or the sign-in, that all of it is of
    private var sourceId: AnyHashable?

    /// The holder's, whose controller goes with its source. The next one may
    /// be another person's, so what was open and typed goes too.
    func follow(_ open: (() -> Controller?)?, id: AnyHashable?, isShown: Bool) {
        if sourceId != nil, id != sourceId {
            openKey = nil
            leftId = nil
            leftInnerId = nil
            last.forget()
            lastInner.forget()
            fields.forget()
        }
        sourceId = id
        holder.follow(open, id: id, isShown: isShown)
    }

    /// It is gone at once, and the controller's answer comes after.
    func closeInner(_ innerId: String, _ close: (Controller) -> Void) {
        leftInnerId = innerId
        if let controller = holder.controller {
            close(controller)
        }
    }
}

/// What the person chose or typed in the open detail, and its controller has
/// not heard yet. It is that detail's own: the next one starts without it.
@MainActor
final class SidecarFields: ObservableObject {
    private var detailId: String?
    private var isOpen = false
    private var values: [String: Any] = [:]

    /// Called while the page is drawn, with what is open. A closed detail
    /// keeps its fields as it slides away, and the next one to open, the same
    /// one again too, has none of them.
    func belong(to id: String?) {
        guard let id else {
            isOpen = false
            return
        }
        if !isOpen || id != detailId {
            values = [:]
        }
        isOpen = true
        detailId = id
    }

    func forget() {
        objectWillChange.send()
        values = [:]
        detailId = nil
        isOpen = false
    }

    /// `start` stands until the person changes it.
    func binding<Value>(_ name: String, _ start: Value) -> Binding<Value> {
        Binding(
            get: {
                guard let held = self.values[name], let value = held as? Value else { return start }
                return value
            },
            set: { value in
                self.objectWillChange.send()
                self.values[name] = value
            }
        )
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

    func forget() {
        value = nil
    }
}

/// Which views of a page are on the screen: its list, its detail, and for a
/// moment both the old and the new one of either.
@MainActor
final class SidecarScreenPresence {
    private var viewIds: Set<UUID> = []

    var isOnScreen: Bool { !viewIds.isEmpty }

    func set(_ viewId: UUID, isOnScreen: Bool) {
        if isOnScreen {
            viewIds.insert(viewId)
        } else {
            viewIds.remove(viewId)
        }
    }
}
