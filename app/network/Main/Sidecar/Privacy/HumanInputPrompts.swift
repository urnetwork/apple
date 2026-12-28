//
//  HumanInputPrompts.swift
//  URnetwork
//
//  T42 over whatever the signed-in app shows, a sheet too: a window of its own
//  over the app's, since a sheet can't open while another is open. Neither a
//  tap beside it nor a swipe answers for the person.
//

import SwiftUI
import URnetworkSdk

extension View {
    /// Shows what agents ask the person to type in private, while the
    /// sidecar's tabs show.
    func asksForHumanInput() -> some View {
        modifier(HumanInputPrompts())
    }
}

private struct HumanInputPrompts: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var sidecarShell: SidecarShell
    @EnvironmentObject private var host: SidecarHost

    @StateObject private var requests = SidecarScreenHolder(HumanInputController.init)
    @StateObject private var over = HumanInputWindow()
    @State private var hostingWindow = HumanInputUnder()
    @State private var isOnScreen = false

    func body(content: Content) -> some View {
        content
            .modifier(HumanInputUnderReader(under: hostingWindow))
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
            .kitOnChange(of: host.ready?.id) { _ in follow(scenePhase) }
            .kitOnChange(of: sidecarShell.screen.isOpen) { _ in follow(scenePhase) }
            .kitOnChange(of: requests.screen?.version) { _ in show() }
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

/// What shows a request, and which one it shows.
@MainActor
private final class HumanInputWindow: ObservableObject {
    private let cover = HumanInputCover()
    private var request: HumanInputScreen?
    /// whose request it is: a controller is one person's
    private weak var controller: HumanInputController?

    func show(_ request: HumanInputScreen, controller: HumanInputController?, over under: HumanInputUnder.Window?) {
        let view = AnyView(
            HumanInputPage(request: request, controller: controller).environmentObject(ThemeManager.sheet)
        )
        let shown = self.controller === controller ? self.request : nil
        self.request = request
        self.controller = controller
        if let shown, request == shown || request.isSameRequest(as: shown), cover.update(view) {
            // the fields keep what was typed, and Submit answers the version of
            // now
            return
        }
        // another request has fields of its own: what was typed for the one
        // before is never sent with it
        cover.show(view, over: under)
    }

    func hide() {
        request = nil
        cover.hide()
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
                    if request.isAsked {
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
        .kitType()
        .background(
            ThemeManager.shared.currentTheme.backgroundColor.opacity(KitColor.veilOpacity).ignoresSafeArea()
        )
    }

    /// A request that ended without the person's word: nothing was sent, and
    /// it says why.
    private var ended: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            Text(verbatim: sidecarText("private_ended"))
                .font(themeManager.currentTheme.kitHeadingFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .accessibilityAddTraits(.isHeader)
            KitNote(text: Self.why(request.endedId, presenceId: request.endedPresenceId))
            KitButton(
                action: KitAction(label: String(localized: "Close")) { controller?.dismissEnded() },
                weight: .primary, isFullWidth: true
            )
        }
    }

    static func why(_ endedId: String, presenceId: String = "") -> String {
        switch endedId {
        case SdkSidecarHumanInputNotConfirmed:
            return [sidecarText("private_ended_check"), PresenceWords.text(presenceId)]
                .compactMap { $0 }.joined(separator: " ")
        case SdkSidecarHumanInputExpired: return sidecarText("private_ended_late")
        default: return sidecarText("private_ended_run")
        }
    }
}
