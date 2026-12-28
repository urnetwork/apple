//
//  MacBrowsers.swift
//  URnetwork
//
//  The web browsers and Burner for as long as this Mac's app runs, with a
//  window or without: one controller of the sdk's, whose question whether a
//  browser may ask Burner stands over any page. While another app is in front a
//  notification says so, and a click on it brings the question.
//

#if os(macOS)
import AppKit
import Combine
import SwiftUI
import URnetworkSdk
import UserNotifications

@MainActor
final class MacBrowsers: ObservableObject {
    static let shared = MacBrowsers()

    @Published private(set) var screen: BrowsersScreen?

    var controller: BrowsersController? { holder.controller }

    /// Shows the app's window, which may be hidden (NetworkApp).
    var showWindow: () -> Void = {}

    private let holder = SidecarScreenHolder(BrowsersController.init)
    private var subs: Set<AnyCancellable> = []
    /// the browser that was last brought before the person, "" for none
    private var toldId = ""

    /// Follows the one Sidecar of the app, for the app's life.
    func follow(_ host: SidecarHost) {
        subs = []
        host.$ready
            // published before the host has it
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak host] _ in
                MainActor.assumeIsolated {
                    guard let self, let host else { return }
                    self.holder.follow(host.source, id: host.ready.map { AnyHashable($0.id) }, isShown: true)
                }
            }
            .store(in: &subs)
        holder.$screen
            .sink { [weak self] screen in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.screen = screen
                    self.tell(screen?.asking)
                }
            }
            .store(in: &subs)
    }

    /// Once for each browser that asks: in the window where the app is in
    /// front, else as a notification.
    private func tell(_ browser: BrowsersScreen.Browser?) {
        guard browser?.id ?? "" != toldId else { return }
        toldId = browser?.id ?? ""
        BrowserNotice.withdraw()
        guard let browser else { return }
        if NSApp.isActive {
            showWindow()
        } else {
            let id = browser.id
            Task { [weak self] in
                await BrowserNotice.show(browser)
                // it may have been answered in the meantime
                if self?.toldId != id {
                    BrowserNotice.withdraw()
                }
            }
        }
    }
}

/// The notification of a browser that asks. It says no number and answers
/// nothing.
enum BrowserNotice {
    private static let identifier = "network.ur.burner.browser"

    static func content(_ browser: BrowsersScreen.Browser) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = sidecarText("browsers_ask_title", sidecarName(browser.name))
        content.sound = .default
        return content
    }

    static func show(_ browser: BrowsersScreen.Browser) async {
        guard await LocalNotificationScheduler.notificationsPermitted() else { return }
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: identifier, content: content(browser), trigger: nil)
        )
    }

    static func withdraw() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    static func isOne(_ notification: UNNotification) -> Bool { notification.request.identifier == identifier }
}

// MARK: the question

extension View {
    /// Asks whether a browser may ask Burner, over whatever this window shows.
    func asksForBrowsers() -> some View {
        modifier(BrowserQuestions())
    }
}

private struct BrowserQuestions: ViewModifier {
    @ObservedObject private var browsers = MacBrowsers.shared

    @State private var cover = HumanInputCover()
    @State private var hostingWindow = HumanInputUnder()
    /// the browser that the card on the screen asks about
    @State private var askedId = ""

    func body(content: Content) -> some View {
        content
            .modifier(HumanInputUnderReader(under: hostingWindow))
            .onAppear(perform: show)
            .onDisappear {
                askedId = ""
                cover.hide()
            }
            .kitOnChange(of: browsers.screen?.version) { _ in show() }
            // a question that came while the window was hidden
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
                if askedId.isEmpty, notification.object as? NSWindow === hostingWindow.window {
                    show()
                }
            }
    }

    private func show() {
        guard let browser = browsers.screen?.asking, let window = hostingWindow.window, window.isVisible else {
            askedId = ""
            cover.hide()
            return
        }
        let page = AnyView(
            BrowserQuestionPage(
                browser: browser,
                onAllow: { browsers.controller?.allow(browser.id) },
                onRefuse: { browsers.controller?.refuse(browser.id) }
            )
            .environmentObject(ThemeManager.sheet)
        )
        if askedId == browser.id, cover.update(page) {
            return
        }
        askedId = browser.id
        cover.show(page, over: window)
    }
}

/// The number is what the person compares, so it is the largest thing here.
/// Neither button is chosen from the start, and no key presses one.
struct BrowserQuestionPage: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let browser: BrowsersScreen.Browser
    let onAllow: () -> Void
    let onRefuse: () -> Void

    private var isEnabled: Bool { browser.canAct && !browser.task.isRunning }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: KitSpace.m) {
                    Text(verbatim: sidecarText("browsers_ask_title", sidecarName(browser.name)))
                        .font(themeManager.currentTheme.kitHeadingFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: sidecarAddress(browser.code))
                        .font(themeManager.currentTheme.kitFigureFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        .frame(maxWidth: .infinity)
                    KitPlainText(text: sidecarText("browsers_ask_body", sidecarAddress(browser.code)))
                    if let said = BrowsersWords.task(browser.task) {
                        BurnerLine(text: said, tone: .caution)
                    }
                    KitDecision(
                        refuse: KitAction(
                            label: sidecarText("go_app_dont_allow"), isEnabled: isEnabled, run: onRefuse
                        ),
                        accept: KitAction(label: sidecarText("browsers_allow"), isEnabled: isEnabled, run: onAllow)
                    )
                }
                .padding(KitSpace.l)
                .background(ThemePalette.sheetColor, in: RoundedRectangle(cornerRadius: KitRadius.group))
                .padding(KitSpace.edge)
                .frame(maxWidth: TabletLayout.contentWidth)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
        .kitType()
        .background(
            ThemeManager.shared.currentTheme.backgroundColor.opacity(KitColor.veilOpacity).ignoresSafeArea()
        )
    }
}
#endif
