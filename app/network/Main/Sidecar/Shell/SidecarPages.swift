//
//  SidecarPages.swift
//  URnetwork
//
//  What a page holds apart from its views: its controller, whether it runs,
//  what is open, and what was chosen there. A window that grows or shrinks, or
//  a phone that is turned, can build the page anew in another column, and the
//  new view goes on with it.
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

    private struct Key: Hashable {
        let kind: ObjectIdentifier
        let id: AnyHashable?
    }

    private var held: [Key: Held] = [:]

    fileprivate func state<State: AnyObject>(_ id: AnyHashable?, _ make: () -> State) -> State {
        let key = Key(kind: ObjectIdentifier(State.self), id: id)
        if let state = held[key]?.state as? State {
            return state
        }
        held = held.filter { $0.value.state != nil }
        let state = make()
        held[key] = Held(state: state)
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

    /// `id` tells pages of one kind apart, such as the sign-ins of two names.
    func take(from pages: SidecarPages?, id: AnyHashable? = nil, _ make: () -> State) -> State {
        if let state {
            return state
        }
        let taken = pages?.state(id, make) ?? make()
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
    /// the sidecar, or the sign-in alone where none runs: a page of the
    /// account that a sidecar adds to
    case account((SidecarAccountSource) -> Controller?)
    /// a sidecar that isn't in its network yet, too: the pages that bring it
    /// in, which say by themselves why there is none
    case opened((SidecarSource) -> Controller?)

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
        case .account(let open):
            guard let now = host.accountSource else { return nil }
            return ({ open(now.source) }, now.id)
        case .opened(let open):
            guard let id = host.opened?.id, let source = host.openedSource else { return nil }
            return ({ open(source) }, AnyHashable(id))
        }
    }

    /// Whether the page says why there is no sidecar, in the place of its list.
    @MainActor
    func isMissing(_ host: SidecarHost) -> Bool {
        switch self {
        case .sidecar:
            return host.ready == nil && !host.state.isWorking
        case .account:
            return host.accountSource == nil && !host.state.isWorking
        case .signIn, .opened:
            return false
        }
    }
}

/// A page's state, whose controller runs while one of the page's views is on
/// the screen.
@MainActor
protocol SidecarPageState: AnyObject {
    associatedtype Controller: SidecarScreenController

    /// its source is the opener on what there is now (SidecarPageOpen)
    var holder: SidecarScreenHolder<() -> Controller?, Controller> { get }
    var presence: SidecarScreenPresence { get }

    func follow(_ open: (() -> Controller?)?, id: AnyHashable?, isShown: Bool)
}

/// The state of a page without a detail.
@MainActor
final class SidecarScreenState<Controller: SidecarScreenController>: SidecarPageState {
    let holder = SidecarScreenHolder<() -> Controller?, Controller> { $0() }
    let presence = SidecarScreenPresence()

    init() {
        presence.follows(holder)
    }

    func follow(_ open: (() -> Controller?)?, id: AnyHashable?, isShown: Bool) {
        holder.follow(open, id: id, isShown: isShown)
    }
}

@MainActor
final class SidecarDetailState<Controller: SidecarScreenController>: ObservableObject, SidecarPageState {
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
    /// the person wants to go back, and the page that is open asks first
    @Published var isLeaving = false
    /// the detail has room beside the list. Written while the page is drawn
    var isBeside = false

    /// the sidecar, or the sign-in, that all of it is of
    private var sourceId: AnyHashable?

    init() {
        presence.follows(holder)
    }

    /// The holder's, whose controller goes with its source. The next one may
    /// be another person's, so what was open and typed goes too.
    func follow(_ open: (() -> Controller?)?, id: AnyHashable?, isShown: Bool) {
        if sourceId != nil, id != sourceId {
            openKey = nil
            leftId = nil
            leftInnerId = nil
            isLeaving = false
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

/// Which views of a page are on the screen: its list, its detail, a sheet over
/// it, and for a moment both the old and the new one of any. The page's
/// controller runs by it.
@MainActor
final class SidecarScreenPresence {
    /// How long a page with a secret that is given once may be without a view:
    /// its controller's stop would take the secret away, and a resize may need
    /// more than one turn to build the page in the other layout.
    static let onceGivenGrace = 0.5

    private var viewIds: Set<UUID> = []
    private var isActive = false
    private var run: ((Bool) -> Void)?

    var isOnScreen: Bool { !viewIds.isEmpty }

    /// The app is in front too, or what the page holds stays without that
    /// (SidecarOnceGiven).
    var isRunning: Bool { isOnScreen && isActive }

    func follows<Source, Controller>(_ holder: SidecarScreenHolder<Source, Controller>) {
        run = { [weak holder] isShown in
            holder?.setShown(isShown)
        }
    }

    /// A sheet over the page, which runs on as it did.
    func enter(_ viewId: UUID) {
        viewIds.insert(viewId)
        run?(isRunning)
    }

    /// A view of the page itself, which follows its source next.
    func enter(_ viewId: UUID, isActive: Bool) {
        viewIds.insert(viewId)
        self.isActive = isActive
    }

    func set(isActive: Bool) {
        self.isActive = isActive
    }

    /// The view is gone, and the page only if none has come by the next turn
    /// of the main loop: one view may leave before the other comes. `page` is
    /// kept until then, for the view that is built anew to find.
    func leave(_ viewId: UUID, of page: AnyObject? = nil, holdsOnceGiven: Bool = false) {
        viewIds.remove(viewId)
        if holdsOnceGiven {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.onceGivenGrace) { [self] in
                settle(page)
            }
        } else {
            DispatchQueue.main.async { [self] in
                settle(page)
            }
        }
    }

    private func settle(_ page: AnyObject?) {
        withExtendedLifetime(page) {
            run?(isRunning)
        }
    }
}

private struct SidecarPresenceKey: EnvironmentKey {
    static let defaultValue: SidecarScreenPresence? = nil
}

extension EnvironmentValues {
    /// The page's, for a sheet over it, which may take the page itself off the
    /// screen, as on a phone on its side.
    var sidecarPresence: SidecarScreenPresence? {
        get { self[SidecarPresenceKey.self] }
        set { self[SidecarPresenceKey.self] = newValue }
    }
}
