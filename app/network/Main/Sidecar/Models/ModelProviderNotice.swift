//
//  ModelProviderNotice.swift
//  URnetwork
//
//  The system's notification of a model provider that charged past a budget
//  (DESIGN-UI T60). A provider can do that while any page shows, so the
//  controller runs while the window's app does. A notification goes with the
//  notice it stands for. A tap opens the provider, or the question whether to
//  stop it, and answers nothing.
//

import SwiftUI
import URnetworkSdk
import UserNotifications

struct ModelProviderNoticesScreen: SidecarScreenValue {
    struct Notice: Identifiable {
        /// the controller's own, for taking it back
        let id: String
        let providerId: String
        let name: String
        let isPaused: Bool
        /// it was kept, and did it again
        let isAgain: Bool
        let canStop: Bool
        /// the person decides, else the network's admins were asked
        let canAnswer: Bool
        let overrun: ModelProvidersScreen.Overrun?
    }

    let version: Int64
    let notices: [Notice]
}

final class ModelProviderNoticesController: SidecarScreenController {
    private let providers: SdkSidecarModelProvidersViewController

    init?(_ source: SidecarSource) {
        guard let providers = source.sidecar.openModelProvidersViewController(source.api) else { return nil }
        self.providers = providers
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = providers.add(ModelProvidersChanges(changed))
        return { sub?.close() }
    }

    func start() { providers.start() }
    func stop() { providers.stop() }
    func close() { providers.close() }

    func read(after held: ModelProviderNoticesScreen?) -> ModelProviderNoticesScreen? {
        guard let snapshot = providers.getSnapshotSince(held?.version ?? 0) else { return nil }
        return ModelProviderNoticesScreen(
            version: snapshot.version,
            notices: sidecarValues(snapshot.notices?.len(), { snapshot.notices?.get($0) }) {
                .init(
                    id: $0.key, providerId: $0.provider, name: $0.name, isPaused: $0.paused, isAgain: $0.again,
                    canStop: $0.canStop, canAnswer: $0.canAnswer,
                    overrun: $0.overrun.map(ModelProvidersScreen.Overrun.init)
                )
            }
        )
    }

    /// The person looks at the provider: its notice is taken back.
    func opened(_ notice: ModelProviderNoticesScreen.Notice) {
        providers.openNotice(notice.id, stop: false)
        // its page has a controller of its own
        providers.closeProvider()
    }
}

/// What a tap opens.
struct ModelProviderTap: Hashable {
    let providerId: String
    /// at the question whether to stop it
    let isStop: Bool
}

enum ModelProviderNotice {
    private static let providerKey = "model_provider_id"
    private static let ownerKey = "bot_notice_owner"
    private static let prefix = "network.ur.model.provider."
    private static let stopCategory = "network.ur.model.provider.stop"
    private static let stopAction = "stop"

    static func title(_ notice: ModelProviderNoticesScreen.Notice) -> String {
        if notice.isAgain {
            return sidecarText("overrun_again", notice.name)
        }
        if notice.isPaused {
            return sidecarText("overrun_pause_title", notice.name)
        }
        return notice.canAnswer
            ? sidecarText("overrun_title_admin", notice.name) : sidecarText("overrun_title_member", notice.name)
    }

    /// The call's price and what its budget had left, then what is asked of
    /// the person or of the admins.
    static func body(_ notice: ModelProviderNoticesScreen.Notice) -> String {
        [notice.overrun.map(ModelProviderWords.notice), ask(notice)].compactMap { $0 }.joined(separator: " ")
    }

    private static func ask(_ notice: ModelProviderNoticesScreen.Notice) -> String? {
        if !notice.canAnswer {
            return sidecarText("overrun_asked", notice.name)
        }
        if notice.canStop {
            return sidecarText("overrun_stop_ask", notice.name)
        }
        // it was answered already, and there is nothing to stop from here
        return notice.isAgain ? nil : sidecarText("overrun_question", notice.name)
    }

    static func identifier(_ providerId: String) -> String { prefix + providerId }

    static func content(_ notice: ModelProviderNoticesScreen.Notice, ownerId: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title(notice)
        content.body = body(notice)
        content.sound = .default
        content.userInfo = [providerKey: notice.providerId, ownerKey: ownerId]
        if notice.canStop {
            content.categoryIdentifier = stopCategory
        }
        return content
    }

    /// Nothing where the system shows none of this app's: the page and the
    /// cards say it.
    static func show(_ notice: ModelProviderNoticesScreen.Notice, ownerId: String) async {
        guard await LocalNotificationScheduler.notificationsPermitted() else { return }
        let center = UNUserNotificationCenter.current()
        if notice.canStop {
            // Stop opens the app, and only the question
            let stop = UNNotificationAction(
                identifier: stopAction, title: sidecarText("overrun_stop"), options: [.foreground]
            )
            let others = await center.notificationCategories().filter { $0.identifier != stopCategory }
            center.setNotificationCategories(others.union([
                UNNotificationCategory(identifier: stopCategory, actions: [stop], intentIdentifiers: []),
            ]))
        }
        // one for each provider, however many windows tell of it
        try? await center.add(UNNotificationRequest(
            identifier: identifier(notice.providerId), content: content(notice, ownerId: ownerId), trigger: nil
        ))
    }

    /// What a tap on this one opens, nil for any other notification.
    static func tap(_ response: UNNotificationResponse) -> ModelProviderTap? {
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier else { return nil }
        return providerId(response.notification).map {
            ModelProviderTap(providerId: $0, isStop: response.actionIdentifier == stopAction)
        }
    }

    static func providerId(_ notification: UNNotification) -> String? {
        notification.request.content.userInfo[providerKey] as? String
    }

    static func withdraw(_ providerIds: [String]) {
        guard !providerIds.isEmpty else { return }
        UNUserNotificationCenter.current()
            .removeDeliveredNotifications(withIdentifiers: providerIds.map(identifier))
    }

    /// They name what a network spends: all of them go, but for those of the
    /// member to keep.
    static func withdraw(keeping ownerId: String = "") {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
            let identifiers = delivered.map(\.request).filter {
                $0.identifier.hasPrefix(prefix)
                    && (ownerId.isEmpty || $0.content.userInfo[ownerKey] as? String != ownerId)
            }.map(\.identifier)
            if !identifiers.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: identifiers)
            }
        }
    }
}

/// A tap on one, held until a window is there to open the provider.
@MainActor
final class ModelProviderTaps: ObservableObject {
    static let shared = ModelProviderTaps()

    @Published private(set) var tap: ModelProviderTap?

    func tapped(_ tap: ModelProviderTap) {
        self.tap = tap
    }

    func consume() -> ModelProviderTap? {
        defer { tap = nil }
        return tap
    }
}

extension View {
    /// Tells of the providers that charge past a budget while this window's
    /// app runs, and opens the one whose notification was tapped.
    func tellsOfModelProviders() -> some View {
        modifier(ModelProviderTelling())
    }
}

private struct ModelProviderTelling: ViewModifier {
    @EnvironmentObject private var sidecarShell: SidecarShell
    @EnvironmentObject private var host: SidecarHost
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject private var deviceManager: DeviceManager
    @ObservedObject private var taps = ModelProviderTaps.shared
    @StateObject private var notices = BotHolder(ModelProviderNoticesController.init)
    @State private var owner = BotNoticeOwner { ModelProviderNotice.withdraw(keeping: $0) }
    /// those the system was given, by the notice and its provider
    @State private var told: [String: String] = [:]
    @State private var isOnScreen = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                isOnScreen = true
                owner.follow(host.state)
                followMember()
                follow()
                openTapped()
            }
            .onDisappear {
                isOnScreen = false
                follow()
            }
            .onChange(of: host.state) { owner.follow($0) }
            .kitOnChange(of: host.ready?.id) { _ in
                told = [:]
                followMember()
                follow()
            }
            .kitOnChange(of: sidecarShell.screen.isOpen) { _ in
                follow()
                openTapped()
            }
            .kitOnChange(of: notices.screen?.version) { _ in tell() }
            .kitOnChange(of: taps.tap) { _ in openTapped() }
    }

    private func followMember() {
        guard let ready = host.ready else { return }
        // in a personal network its one person is its owner
        let claims = deviceManager.parsedJwt
        owner.follow(
            networkId: ready.account.networkId, memberId: (claims?.memberId ?? claims?.userId)?.idStr ?? ""
        )
    }

    private func follow() {
        notices.follow(
            host.source, id: host.ready.map { AnyHashable($0.id) }, isShown: isOnScreen && sidecarShell.screen.isOpen
        )
    }

    private func tell() {
        guard let screen = notices.screen else { return }
        let shown = Dictionary(screen.notices.map { ($0.id, $0.providerId) }, uniquingKeysWith: { $1 })
        // an answered one goes, unless the provider has a newer one
        ModelProviderNotice.withdraw(
            Array(Set(told.filter { shown[$0.key] == nil }.values).subtracting(shown.values))
        )
        let new = screen.notices.filter { told[$0.id] == nil }
        told = shown
        let ownerId = owner.id
        Task { @MainActor in
            for notice in new {
                // another person's by now, or answered
                guard owner.id == ownerId, told[notice.id] != nil else { continue }
                await ModelProviderNotice.show(notice, ownerId: ownerId)
            }
        }
    }

    private func openTapped() {
        guard isOnScreen, sidecarShell.screen.isOpen, let tap = taps.consume() else { return }
        if let notice = notices.screen?.notices.first(where: { $0.providerId == tap.providerId }) {
            notices.controller?.opened(notice)
        }
        deepLinkRouter.open(.place(.account([
            .sidecar(.models(.provider(tap.providerId, isStopAsked: tap.isStop))),
        ])))
    }
}
