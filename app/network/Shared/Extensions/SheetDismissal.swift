//
//  SheetDismissal.swift
//  URnetwork
//
//  On the Mac a sheet closes on a click outside it and on Escape, and that
//  means what its own Cancel, Close or x means: nothing is confirmed, sent or
//  deleted. Every sheet gets it from sheetOffTheFold.
//  - SheetGesture decides, on plain values. SheetDismissalWatcher feeds it the
//    app's events and closes the sheet.
//  - A sheet that shows a secret once, or a card payment page, stays until its
//    button closes it (sheetHeld). One whose answer has nowhere else to show
//    waits for it (sheetWaits).
//  - A sheet whose x does more than close names that work (onSheetClose).
//  iPhone and iPad keep the system's own gestures: there sheetHeld and
//  sheetWaits are interactiveDismissDisabled, and nothing else applies.
//

import SwiftUI
#if os(macOS)
import AppKit
#if DIRECT_DOWNLOAD
import WebKit
#endif
#endif

extension View {

    /// Only the sheet's own buttons close it while `held`.
    func sheetHeld(_ held: Bool) -> some View {
        #if os(macOS)
        return interactiveDismissDisabled(held).modifier(SheetHolding(hold: held ? .held : .free))
        #else
        return interactiveDismissDisabled(held)
        #endif
    }

    /// The sheet stays while it waits for an answer that only it can show: on
    /// the Mac for a minute at most.
    func sheetWaits(_ waiting: Bool) -> some View {
        #if os(macOS)
        return interactiveDismissDisabled(waiting).modifier(SheetHolding(hold: waiting ? .waiting : .free))
        #else
        return interactiveDismissDisabled(waiting)
        #endif
    }

    /// What a click outside and Escape do on the Mac in place of a plain
    /// dismiss: the action of the sheet's own close button. A part of the sheet
    /// with a close button of its own names that one, which then counts.
    func onSheetClose(_ close: @escaping () -> Void) -> some View {
        #if os(macOS)
        return modifier(SheetCloseAction(close: close))
        #else
        return self
        #endif
    }
}

#if os(macOS)

/// Whether a sheet may close without its own buttons.
enum SheetHold: Int {
    case free
    case waiting
    case held

    /// The stricter of the two: a sheet's parts can disagree.
    func joined(_ other: SheetHold) -> SheetHold {
        rawValue < other.rawValue ? other : self
    }
}

/// The sheet as an event finds it. Times are system uptime, as an event's are.
struct SheetStanding {
    /// it has the keyboard
    var isKey = true
    /// since when; a click from before that opened the sheet or brought the
    /// app back from a wallet or a browser
    var keySince: TimeInterval = 0
    /// nothing of its own is open over it: a sheet, an alert, a popover, a
    /// bank's window
    var isTop = true
    var hold = SheetHold.free
    var waitingSince: TimeInterval = 0
}

/// A press of the left button.
struct SheetPress {
    /// it landed on a window under the sheet
    var isUnder = true
    /// on that window's title bar, which still moves the window
    var isTitleBar = false
    /// Control is down, which makes it a right click
    var isRightClick = false
    var clickCount = 1
    var time: TimeInterval = 1
}

/// Escape, as the sheet's window receives it.
struct SheetEscape {
    /// it ends an input method's composition
    var isComposing = false
    /// an embedded page has the keyboard
    var isInPage = false
    /// the key is held down: the press that closed the layer above
    var isRepeat = false
    var time: TimeInterval = 1
}

/// The rules for closing a sheet, with the state they need: a press that began
/// outside and hasn't ended, and a click that closed a sheet.
struct SheetGesture {

    enum Answer {
        /// the event goes on as if there were no rule
        case pass
        /// nothing else gets the event
        case swallow
        /// as swallow, and the sheet closes
        case close
    }

    static let longestWait: TimeInterval = 60

    private(set) var isPressed = false
    /// The last click closed a sheet. The rest of a double click isn't for what
    /// lay under it.
    private var hasClosed = false
    private var isRest = false

    /// Whether only the sheet's buttons close it at `time`.
    static func stays(_ sheet: SheetStanding, at time: TimeInterval) -> Bool {
        switch sheet.hold {
        case .free:
            return false
        case .waiting:
            return time - sheet.waitingSince < longestWait
        case .held:
            return true
        }
    }

    /// `sheet` is the one with the keyboard; nil while none has it.
    mutating func press(_ press: SheetPress, on sheet: SheetStanding?) -> Answer {
        isRest = hasClosed && press.clickCount > 1
        if isRest {
            return .swallow
        }
        hasClosed = false
        guard let sheet else {
            isPressed = false
            return .pass
        }
        isPressed = sheet.isKey && sheet.isTop
            && sheet.keySince < press.time
            && press.isUnder && !press.isTitleBar && !press.isRightClick
            && press.clickCount == 1
            && !Self.stays(sheet, at: press.time)
        return isPressed ? .swallow : .pass
    }

    /// The left button came up, over the sheet or not. The press was taken
    /// from the window below, so its end is too.
    mutating func release(overSheet: Bool, at time: TimeInterval, on sheet: SheetStanding) -> Answer {
        if isRest {
            isRest = false
            return .swallow
        }
        guard isPressed else {
            return .pass
        }
        isPressed = false
        hasClosed = !overSheet && sheet.isTop && !Self.stays(sheet, at: time)
        return hasClosed ? .close : .swallow
    }

    func escape(_ escape: SheetEscape, on sheet: SheetStanding) -> Answer {
        guard sheet.isKey, sheet.isTop, !escape.isComposing, !escape.isInPage else {
            return .pass
        }
        return escape.isRepeat || Self.stays(sheet, at: escape.time) ? .swallow : .close
    }
}

/// One open sheet: its window, what holds it and how it closes.
@MainActor
final class SheetCloser: ObservableObject {

    private(set) weak var window: NSWindow?
    /// the presentation's own dismiss
    var dismiss: () -> Void = {}
    /// what the shown parts of the sheet do to close it, each at its depth in
    /// the others
    private var closeActions: [(owner: UUID, depth: Int, close: () -> Void)] = []
    /// what the shown parts of the sheet ask for
    private var holds: [UUID: SheetHold] = [:]
    private(set) var waitingSince: TimeInterval = 0
    private var keySince: TimeInterval = .infinity
    private var keyObserver: NSObjectProtocol?

    /// The strictest of them.
    var hold: SheetHold {
        holds.values.reduce(.free) { $0.joined($1) }
    }

    /// `owner` shows and asks for `hold`.
    func addHold(_ hold: SheetHold, owner: UUID, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        setHold(hold, owner: owner, at: time)
    }

    /// `owner` rendered again. Nothing for one that doesn't show.
    func updateHold(_ hold: SheetHold, owner: UUID, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        if holds[owner] != nil {
            setHold(hold, owner: owner, at: time)
        }
    }

    func removeHold(owner: UUID, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        setHold(nil, owner: owner, at: time)
    }

    private func setHold(_ hold: SheetHold?, owner: UUID, at time: TimeInterval) {
        let before = self.hold
        holds[owner] = hold
        if self.hold == .waiting && before != .waiting {
            waitingSince = time
        }
    }

    /// `owner` shows, `depth` parts inside the outermost.
    func addCloseAction(_ close: @escaping () -> Void, owner: UUID, depth: Int) {
        removeCloseAction(owner: owner)
        closeActions.append((owner, depth, close))
    }

    /// `owner` rendered again. Nothing for one that doesn't show.
    func updateCloseAction(_ close: @escaping () -> Void, owner: UUID) {
        if let index = closeActions.firstIndex(where: { $0.owner == owner }) {
            closeActions[index].close = close
        }
    }

    func removeCloseAction(owner: UUID) {
        closeActions.removeAll { $0.owner == owner }
    }

    /// The innermost part's action; while one part replaces another, the new
    /// one's.
    func close() {
        let depth = closeActions.map(\.depth).max()
        (closeActions.last { $0.depth == depth }?.close ?? dismiss)()
    }

    /// The sheet's content entered `window`, or left its window (nil).
    func attach(to window: NSWindow?) {
        guard window !== self.window else {
            return
        }
        if let keyObserver {
            NotificationCenter.default.removeObserver(keyObserver)
        }
        keyObserver = nil
        self.window = window
        guard let window else {
            SheetDismissalWatcher.shared.remove(self)
            return
        }
        keySince = window.isKeyWindow ? ProcessInfo.processInfo.systemUptime : .infinity
        keyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.keySince = ProcessInfo.processInfo.systemUptime
            }
        }
        SheetDismissalWatcher.shared.add(self)
    }

    var standing: SheetStanding {
        guard let window else {
            return SheetStanding(isKey: false, isTop: false)
        }
        let hasLayerAbove = window.attachedSheet != nil
            || (window.childWindows ?? []).contains { $0.isVisible && $0.canBecomeKey }
        return SheetStanding(
            isKey: window.isKeyWindow,
            keySince: keySince,
            isTop: !hasLayerAbove,
            hold: hold,
            waitingSince: waitingSince
        )
    }

    /// Whether the sheet hangs from `other`, directly or through the sheets
    /// between.
    func isOver(_ other: NSWindow) -> Bool {
        var parent = window?.sheetParent
        while let current = parent {
            if current === other {
                return true
            }
            parent = current.sheetParent
        }
        return false
    }
}

/// Watches the app's own events from the first sheet on: the rest of a double
/// click arrives after the sheet it closed is gone. Other apps' events never
/// arrive here, and an open menu tracks its own, so it closes first.
@MainActor
final class SheetDismissalWatcher {

    static let shared = SheetDismissalWatcher()

    private static let escapeKeyCode: UInt16 = 53

    private var closers: [SheetCloser] = []
    private var gesture = SheetGesture()
    /// the sheet the press in `gesture` began outside of
    private weak var pressed: SheetCloser?
    private var monitor: Any?

    func add(_ closer: SheetCloser) {
        if !closers.contains(where: { $0 === closer }) {
            closers.append(closer)
        }
        guard monitor == nil else {
            return
        }
        monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseUp, .keyDown]
        ) { event in
            let taken = MainActor.assumeIsolated {
                SheetDismissalWatcher.shared.takes(event)
            }
            return taken ? nil : event
        }
    }

    func remove(_ closer: SheetCloser) {
        closers.removeAll { $0 === closer }
    }

    /// Whether the event stops here.
    private func takes(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            return pressStarted(event)
        case .leftMouseUp:
            return pressEnded(event)
        case .keyDown where event.keyCode == Self.escapeKeyCode:
            return escapePressed(event)
        default:
            return false
        }
    }

    private func pressStarted(_ event: NSEvent) -> Bool {
        pressed = closers.last { $0.window?.isKeyWindow == true }
        let window = event.window
        let press = SheetPress(
            isUnder: window.map { pressed?.isOver($0) ?? false } ?? false,
            isTitleBar: window.map { $0.contentLayoutRect.maxY < event.locationInWindow.y } ?? false,
            isRightClick: event.modifierFlags.contains(.control),
            clickCount: event.clickCount,
            time: event.timestamp
        )
        return gesture.press(press, on: pressed?.standing) != .pass
    }

    private func pressEnded(_ event: NSEvent) -> Bool {
        let closer = pressed
        let place = event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
        let answer = gesture.release(
            overSheet: closer?.window?.frame.contains(place) ?? true,
            at: event.timestamp,
            on: closer?.standing ?? SheetStanding(isTop: false)
        )
        if answer == .close {
            closer?.close()
        }
        return answer != .pass
    }

    private func escapePressed(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
              let window = event.window,
              let closer = closers.last(where: { $0.window === window }) else {
            return false
        }
        let escape = SheetEscape(
            isComposing: (window.firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false,
            isInPage: Self.isInPage(window.firstResponder),
            isRepeat: event.isARepeat,
            time: event.timestamp
        )
        let answer = gesture.escape(escape, on: closer.standing)
        if answer == .close {
            closer.close()
        }
        return answer != .pass
    }

    /// Only the direct download embeds a page (StripeCheckoutView).
    private static func isInPage(_ responder: NSResponder?) -> Bool {
        #if DIRECT_DOWNLOAD
        var view = responder as? NSView
        while let current = view {
            if current is WKWebView {
                return true
            }
            view = current.superview
        }
        #endif
        return false
    }
}

/// Makes the sheet it is applied to close on a click outside and on Escape.
/// Goes on the sheet's whole content (sheetOffTheFold).
struct SheetDismissal: ViewModifier {

    @Environment(\.dismiss) private var dismiss
    @StateObject private var closer = SheetCloser()

    func body(content: Content) -> some View {
        content
            .environment(\.sheetCloser, closer)
            .environment(\.sheetCloseDepth, 0)
            // only the dismiss: self holds the closer, which keeps the closure
            .background(SheetWindowReader(closer: closer, dismiss: { [dismiss] in dismiss() }))
    }
}

private struct SheetCloserKey: EnvironmentKey {
    static let defaultValue: SheetCloser? = nil
}

private struct SheetCloseDepthKey: EnvironmentKey {
    static let defaultValue = 0
}

private extension EnvironmentValues {

    /// The sheet this view is in; a sheet over it sets its own.
    var sheetCloser: SheetCloser? {
        get { self[SheetCloserKey.self] }
        set { self[SheetCloserKey.self] = newValue }
    }

    /// How many parts with a close action of their own this view is in.
    var sheetCloseDepth: Int {
        get { self[SheetCloseDepthKey.self] }
        set { self[SheetCloseDepthKey.self] = newValue }
    }
}

/// Tells the sheet what the part it shows asks for, for as long as it shows it.
/// Not a preference: those may end at a NavigationStack.
private struct SheetHolding: ViewModifier {

    @Environment(\.sheetCloser) private var closer
    @State private var owner = UUID()

    let hold: SheetHold

    func body(content: Content) -> some View {
        closer?.updateHold(hold, owner: owner)
        return content
            .onAppear {
                closer?.addHold(hold, owner: owner)
            }
            .onDisappear {
                closer?.removeHold(owner: owner)
            }
    }
}

/// Hands the sheet the close action of the part it shows, for as long as it
/// shows it.
private struct SheetCloseAction: ViewModifier {

    @Environment(\.sheetCloser) private var closer
    @Environment(\.sheetCloseDepth) private var depth
    @State private var owner = UUID()

    let close: () -> Void

    func body(content: Content) -> some View {
        // again on every render: the action reads the view's current values
        closer?.updateCloseAction(close, owner: owner)
        return content
            .environment(\.sheetCloseDepth, depth + 1)
            .onAppear {
                closer?.addCloseAction(close, owner: owner, depth: depth)
            }
            .onDisappear {
                closer?.removeCloseAction(owner: owner)
            }
    }
}

/// Finds the sheet's window. Draws nothing and takes no clicks.
private struct SheetWindowReader: NSViewRepresentable {

    let closer: SheetCloser
    let dismiss: () -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.closer = closer
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        closer.dismiss = dismiss
    }

    static func dismantleNSView(_ view: ReaderView, coordinator: ()) {
        view.closer?.attach(to: nil)
    }

    final class ReaderView: NSView {

        var closer: SheetCloser?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            closer?.attach(to: window)
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }
}

#endif
