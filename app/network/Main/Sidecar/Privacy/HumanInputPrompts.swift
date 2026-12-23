//
//  HumanInputPrompts.swift
//  URnetwork
//
//  T42 over whatever the signed-in app shows, a sheet too: a window of its own
//  over the scene's, since a sheet can't open while another is open. Neither a
//  tap beside it nor a swipe answers for the person. On the Mac the sidecar is
//  the ur program, which asks by itself, so the app has none.
//

import SwiftUI
import URnetworkSdk

extension View {
    /// Shows what agents ask the person to type in private, while the
    /// sidecar's tabs show.
    func asksForHumanInput() -> some View {
        #if os(iOS)
        modifier(HumanInputPrompts())
        #else
        self
        #endif
    }
}

#if os(iOS)
import UIKit

private struct HumanInputPrompts: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var sidecarShell: SidecarShell
    @EnvironmentObject private var host: SidecarHost

    @StateObject private var requests = SidecarScreenHolder(HumanInputController.init)
    @StateObject private var over = HumanInputWindow()
    @State private var hostingWindow = HostingWindow()
    @State private var isOnScreen = false

    func body(content: Content) -> some View {
        content
            .readsHostingWindow(hostingWindow)
            .onAppear {
                isOnScreen = true
                follow(scenePhase)
            }
            .onDisappear {
                isOnScreen = false
                follow(scenePhase)
                over.hide()
            }
            // a password app over this one, or the system's own check, makes it
            // inactive: what was typed stays
            .onChange(of: scenePhase) { follow($0) }
            .onChange(of: host.ready?.id) { _ in follow(scenePhase) }
            .onChange(of: sidecarShell.screen.isOpen) { _ in follow(scenePhase) }
            .onChange(of: requests.screen?.version) { _ in show() }
    }

    private func follow(_ phase: ScenePhase) {
        requests.follow(
            host.source,
            id: host.ready.map { AnyHashable($0.id) },
            isShown: isOnScreen && sidecarShell.screen.isOpen && phase != .background
        )
        show()
    }

    private func show() {
        guard isOnScreen, sidecarShell.screen.isOpen, let request = requests.screen, request.isShown else {
            over.hide()
            return
        }
        over.show(request, controller: requests.controller, over: hostingWindow.window)
    }
}

/// The window over the scene's. It is there only while it shows.
@MainActor
private final class HumanInputWindow: ObservableObject {
    private var window: UIWindow?
    private weak var under: UIWindow?
    private var page: UIHostingController<AnyView>?
    private var request: HumanInputScreen?
    /// whose request it is: a controller is one person's
    private weak var controller: HumanInputController?

    func show(_ request: HumanInputScreen, controller: HumanInputController?, over under: UIWindow?) {
        let view = AnyView(
            HumanInputPage(request: request, controller: controller).environmentObject(ThemeManager.sheet)
        )
        let shown = self.controller === controller ? self.request : nil
        self.request = request
        self.controller = controller
        if let page, let shown, request == shown || request.isSameRequest(as: shown) {
            // the fields keep what was typed, and Submit answers the version of
            // now
            page.rootView = view
            return
        }
        // another request has fields of its own: what was typed for the one
        // before is never sent with it
        show(view, over: under)
    }

    private func show(_ view: AnyView, over under: UIWindow?) {
        guard let scene = under?.windowScene else { return }
        let window = self.window ?? UIWindow(windowScene: scene)
        window.windowLevel = .alert
        window.backgroundColor = .clear
        window.overrideUserInterfaceStyle = under?.overrideUserInterfaceStyle ?? .unspecified
        // a screen reader stays in it
        window.accessibilityViewIsModal = true
        let page = UIHostingController(rootView: view)
        page.view.backgroundColor = .clear
        window.rootViewController = page
        self.page = page
        self.window = window
        self.under = under
        window.makeKeyAndVisible()
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    func hide() {
        request = nil
        page = nil
        guard let window else { return }
        window.endEditing(true)
        window.isHidden = true
        window.rootViewController = nil
        self.window = nil
        under?.makeKey()
    }
}

/// The card in the middle of the window, which scrolls where it is higher.
private struct HumanInputPage: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let request: HumanInputScreen
    let controller: HumanInputController?

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                Group {
                    if request.canSubmit {
                        HumanInputForm(request: request, controller: controller)
                    } else {
                        ended
                    }
                }
                .padding(KitSpace.l)
                .background(
                    ThemePalette.sheetColor, in: RoundedRectangle(cornerRadius: KitRadius.group)
                )
                .padding(KitSpace.edge)
                .frame(maxWidth: TabletLayout.contentWidth)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
        .background(ThemeManager.shared.currentTheme.backgroundColor.opacity(0.75).ignoresSafeArea())
    }

    /// A request that ended without the person's word: nothing was sent, and
    /// it says why.
    private var ended: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            Text(verbatim: sidecarText("private_ended"))
                .font(themeManager.currentTheme.kitHeadingFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .accessibilityAddTraits(.isHeader)
            KitNote(text: Self.why(request.endedId))
            KitButton(
                action: KitAction(label: String(localized: "Close")) { controller?.dismissEnded() },
                weight: .primary, isFullWidth: true
            )
        }
    }

    static func why(_ endedId: String) -> String {
        switch endedId {
        case SdkSidecarHumanInputNotConfirmed: return sidecarText("private_ended_check")
        case SdkSidecarHumanInputExpired: return sidecarText("private_ended_late")
        default: return sidecarText("private_ended_run")
        }
    }
}
#endif
