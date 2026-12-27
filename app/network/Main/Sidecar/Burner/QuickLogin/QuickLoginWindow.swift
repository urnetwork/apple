//
//  QuickLoginWindow.swift
//  URnetwork
//
//  Find a login: a small window in the middle of the screen, over any program.
//  The person types a few letters, chooses with the arrows, and Return copies
//  the password. It takes the keys without bringing this app to the front, so
//  the program they came from has them again once it closes. It is in no
//  recording and on no shared screen.
//

#if os(macOS)
import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI
import URnetworkSdk

@MainActor
final class QuickLogin: ObservableObject {
    static let shared = QuickLogin()

    /// somebody is signed in whose logins it finds
    @Published private(set) var isAvailable = false

    private weak var host: SidecarHost?
    private var sub: AnyCancellable?
    private var window: QuickLoginWindow?

    /// Follows the one Sidecar of the app, for the app's life.
    func follow(_ host: SidecarHost) {
        self.host = host
        QuickLoginShortcut.shared.pressed = { [weak self] in self?.toggle() }
        sub = host.$ready
            // published before the host has it
            .receive(on: DispatchQueue.main)
            .sink { [weak self] ready in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    // the logins were the one's before
                    self.close()
                    self.isAvailable = ready != nil
                    QuickLoginShortcut.shared.setOn(ready != nil)
                }
            }
    }

    func open() {
        guard window == nil, let host, let source = host.source, let id = host.ready?.id else { return }
        let model = QuickLoginModel(source: source, id: AnyHashable(id)) { [weak self] in self?.close() }
        let window = QuickLoginWindow(model: model)
        self.window = window
        window.show()
    }

    func close() {
        guard let window else { return }
        self.window = nil
        window.end()
    }

    private func toggle() {
        if window == nil {
            open()
        } else {
            close()
        }
    }
}

/// What the window holds between a key and the sdk's answer to it.
@MainActor
final class QuickLoginModel: ObservableObject {
    let logins = SidecarScreenHolder(QuickLoginController.init)
    let close: () -> Void

    @Published private(set) var chosenId = ""
    /// what was copied, once it is on the clipboard
    @Published private(set) var said = ""

    /// The system's prompt is up, which takes the keys from the window.
    private(set) var isUnlocking = false
    /// gives them back to it
    var focus: () -> Void = {}

    /// what was last asked for, for the words of the prompt
    private var asked: (login: QuickLoginScreen.Login, secret: String)?
    private var answeredUnlock: Int64 = 0
    /// a copy whose text wasn't taken yet
    private var isUseDue = false
    private var sub: AnyCancellable?

    /// how long the words stand before the window goes
    static let saidSeconds: TimeInterval = 1.5

    init(source: SidecarSource, id: AnyHashable, close: @escaping () -> Void) {
        self.close = close
        logins.follow(source, id: id, isShown: true)
        sub = logins.$screen.sink { [weak self] screen in
            MainActor.assumeIsolated { self?.follow(screen) }
        }
    }

    func end() {
        sub = nil
        logins.follow(nil, id: nil, isShown: false)
    }

    // MARK: keys

    func choose(_ id: String) { chosenId = id }

    func move(by step: Int) {
        guard let rows = logins.screen?.logins else { return }
        chosenId = Self.moved(chosenId, by: step, in: rows.map(\.id))
    }

    nonisolated static func moved(_ id: String, by step: Int, in ids: [String]) -> String {
        guard let first = ids.first else { return "" }
        guard let index = ids.firstIndex(of: id) else { return first }
        return ids[min(max(index + step, 0), ids.count - 1)]
    }

    /// Return: the password of the chosen login, where it has one.
    func copyPassword() {
        guard let login = logins.screen?.logins.first(where: { $0.id == chosenId }), login.hasPassword else { return }
        copy(SdkSidecarMailSecretPassword, of: login)
    }

    func copy(_ secret: String, of login: QuickLoginScreen.Login) {
        guard let controller = logins.controller, logins.screen?.task.isRunning != true, said.isEmpty else { return }
        chosenId = login.id
        asked = (login, secret)
        isUseDue = true
        controller.copy(secret, of: login.id)
    }

    // MARK: the sdk's answers

    private func follow(_ screen: QuickLoginScreen?) {
        guard let screen else { return }
        if !screen.logins.contains(where: { $0.id == chosenId }) {
            chosenId = screen.logins.first?.id ?? ""
        }
        if screen.unlock != 0, screen.unlock != answeredUnlock {
            answeredUnlock = screen.unlock
            unlock(screen.unlock)
        }
        if isUseDue, screen.task.state == SdkSidecarMailTaskDone {
            isUseDue = false
            // the holder has its controller once this is over
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.take() }
            }
        }
    }

    private func unlock(_ number: Int64) {
        isUnlocking = true
        let words = asked.map { QuickLoginWords.unlock($0.login, secret: $0.secret) } ?? sidecarText("quick_login_title")
        Task { [weak self] in
            // a Mac with no password has nothing to ask for
            let isUnlocked = DeviceUnlock.isMissing ? true : await DeviceUnlock.ask(words)
            guard let self else { return }
            isUnlocking = false
            focus()
            logins.controller?.unlocked(number, isUnlocked)
        }
    }

    private func take() {
        guard let use = logins.controller?.takeUse() else { return }
        let isCopied = use.isSecret
            ? SensitivePasteboard.copy(use.text, lifetime: TimeInterval(use.clearSeconds))
            : KitCopy.copy(use.text)
        guard isCopied else { return }
        said = QuickLoginWords.copied(use)
        KitAnnouncement.say(said)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.saidSeconds) { [weak self] in
            MainActor.assumeIsolated { self?.close() }
        }
    }
}

/// In the menu bar's menu.
struct QuickLoginMenuRow: View {
    @ObservedObject private var quickLogin = QuickLogin.shared

    var body: some View {
        if quickLogin.isAvailable {
            Button {
                quickLogin.open()
            } label: {
                Text(verbatim: sidecarText("quick_login_title"))
            }
        }
    }
}

enum QuickLoginWords {
    /// In the system's prompt: whose and what.
    static func unlock(_ login: QuickLoginScreen.Login, secret: String) -> String {
        KitRules.facts([login.title, CategoryWords.secret(secret)]) ?? ""
    }

    static func act(_ secret: String) -> String {
        switch secret {
        case SdkSidecarMailSecretPassword: return sidecarText("quick_login_copy_password")
        case SdkSidecarMailSecretCode: return sidecarText("burner_copy_code")
        default: return sidecarText("quick_login_copy_name")
        }
    }

    static func copied(_ use: QuickLoginUse) -> String {
        use.isSecret && 0 < use.clearSeconds
            ? sidecarText("quick_login_copied", use.clearSeconds) : String(localized: "Copied!")
    }
}

/// The panel. Up, Down, Return and Escape are the list's while the search field
/// has the rest.
@MainActor
final class QuickLoginWindow: NSPanel {
    private let model: QuickLoginModel
    private var resigned: NSObjectProtocol?

    static let size = NSSize(width: 460, height: 380)

    init(model: QuickLoginModel) {
        self.model = model
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        // in no recording and on no shared screen
        sharingType = .none
        title = sidecarText("quick_login_title")
        contentView = NSHostingView(
            rootView: QuickLoginView(model: model, logins: model.logins).environmentObject(ThemeManager.sheet)
        )
    }

    override var canBecomeKey: Bool { true }

    func show() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            setFrameOrigin(NSPoint(x: frame.midX - Self.size.width / 2, y: frame.midY - Self.size.height / 2))
        }
        // a click elsewhere puts it away, and the system's prompt doesn't
        resigned = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: self, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.model.isUnlocking else { return }
                self.model.close()
            }
        }
        model.focus = { [weak self] in
            guard let self, isVisible else { return }
            makeKeyAndOrderFront(nil)
        }
        makeKeyAndOrderFront(nil)
    }

    func end() {
        if let resigned {
            NotificationCenter.default.removeObserver(resigned)
        }
        resigned = nil
        model.end()
        orderOut(nil)
        contentView = nil
    }

    override func sendEvent(_ event: NSEvent) {
        // an input method that is composing has the keys
        let isComposing = (firstResponder as? NSTextView)?.hasMarkedText() == true
        guard event.type == .keyDown, !isComposing else {
            super.sendEvent(event)
            return
        }
        switch Int(event.keyCode) {
        case kVK_UpArrow: model.move(by: -1)
        case kVK_DownArrow: model.move(by: 1)
        case kVK_Return, kVK_ANSI_KeypadEnter: model.copyPassword()
        case kVK_Escape: model.close()
        default: super.sendEvent(event)
        }
    }

    override func cancelOperation(_ sender: Any?) { model.close() }
}

struct QuickLoginView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @ObservedObject var model: QuickLoginModel
    @ObservedObject var logins: SidecarScreenHolder<SidecarSource, QuickLoginController>

    @State private var query = ""
    @FocusState private var isFocused: Bool

    private var screen: QuickLoginScreen? { logins.screen }
    private var shown: KitShown { screen?.shown ?? .loading }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            KitSearch(text: $query, label: sidecarText("burner_autofill_search"))
                .focused($isFocused)
                .onChange(of: query) { logins.controller?.search($0) }
            ScrollViewReader { scroll in
                ScrollView {
                    KitRead(
                        shown: shown,
                        words: burnerReadWords(shown, empty: sidecarText("quick_login_empty")),
                        isInCard: true,
                        onRetry: { logins.controller?.retry() }
                    ) {
                        if let screen {
                            list(screen)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: model.chosenId) { scroll.scrollTo($0) }
            }
            if let words {
                BurnerLine(text: words, tone: model.said.isEmpty ? .caution : .neutral)
            }
        }
        .padding(KitSpace.l)
        .frame(width: QuickLoginWindow.size.width, height: QuickLoginWindow.size.height, alignment: .top)
        .background(ThemePalette.sheetColor, in: RoundedRectangle(cornerRadius: KitRadius.group))
        .onAppear { isFocused = true }
    }

    /// What was copied, or why nothing was; nil where the person closed the
    /// system's prompt themselves.
    private var words: String? {
        model.said.isEmpty ? screen.flatMap { BrowsersWords.task($0.task) } : model.said
    }

    @ViewBuilder
    private func list(_ screen: QuickLoginScreen) -> some View {
        if screen.logins.isEmpty {
            KitNote(text: sidecarText("burner_autofill_search_none"))
        } else {
            KitRows(rows: screen.logins) { login in
                row(login, screen: screen)
                    .id(login.id)
            }
            if screen.hasMore {
                KitNote(text: sidecarText("quick_login_more"))
                    .padding(.top, KitSpace.gap(.tight))
            }
        }
    }

    private func row(_ login: QuickLoginScreen.Login, screen: QuickLoginScreen) -> some View {
        let isChosen = login.id == model.chosenId
        return VStack(alignment: .leading, spacing: 0) {
            KitRow(
                title: login.title,
                supporting: KitRules.facts([
                    login.username == login.title ? nil : login.username, login.site == login.title ? nil : login.site,
                ]),
                end: screen.usedId == login.id && screen.task.isRunning ? .busy : .none,
                isSelected: isChosen,
                action: { model.choose(login.id) }
            )
            if isChosen {
                KitFlow(gap: KitSpace.s) {
                    ForEach(login.secrets, id: \.self) { secret in
                        KitButton(
                            action: KitAction(label: QuickLoginWords.act(secret), isEnabled: !screen.task.isRunning) {
                                model.copy(secret, of: login)
                            },
                            weight: .text
                        )
                    }
                }
                .padding(.horizontal, KitSpace.s)
            }
        }
    }
}
#endif
