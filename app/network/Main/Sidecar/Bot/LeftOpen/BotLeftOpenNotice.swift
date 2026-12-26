//
//  BotLeftOpenNotice.swift
//  URnetwork
//
//  The weekly notice of open work, for a person who turned it on in Settings
//  (DESIGN-UI T72, T35; owner decision 1447): two counts and never a title,
//  since it can be read on a locked screen. The sdk gives one a week until it
//  was told. The system shows it; where it shows none of this app's, a row in
//  the Bot does.
//

import SwiftUI
import URnetworkSdk
import UserNotifications

struct BotLeftOpenNoticeScreen: SidecarScreenValue {
    struct Notice: Equatable {
        /// names the notification
        let key: String
        /// since the last one
        let newCount: Int
        /// what began to wait on the person for more than a week
        let waitingCount: Int
    }

    let version: Int64
    /// nil for none
    let notice: Notice?
}

final class BotLeftOpenNoticeController: SidecarScreenController {
    private let notices: SdkSidecarLeftOpenNoticeViewController

    init?(_ source: SidecarSource) {
        guard let notices = source.sidecar.openLeftOpenNoticeViewController(source.api) else { return nil }
        self.notices = notices
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = notices.add(BotLeftOpenNoticeChanges(changed))
        return { sub?.close() }
    }

    func start() { notices.start() }
    func stop() { notices.stop() }
    func close() { notices.close() }

    func read(after held: BotLeftOpenNoticeScreen?) -> BotLeftOpenNoticeScreen? {
        guard let snapshot = notices.getSnapshot() else { return nil }
        return BotLeftOpenNoticeScreen(
            version: snapshot.version,
            notice: snapshot.notice.map {
                .init(key: $0.key, newCount: Int($0.newCount), waitingCount: Int($0.waitingCount))
            }
        )
    }

    /// The system has it, or the person saw the row: it isn't given again.
    func told(_ notice: BotLeftOpenNoticeScreen.Notice) { notices.told(notice.key) }
}

/// On an sdk thread.
private final class BotLeftOpenNoticeChanges: NSObject, SdkSidecarLeftOpenNoticeListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func leftOpenNoticeChanged() { changed() }
}

enum BotLeftOpenNotice {
    enum Outcome {
        /// the system has it
        case told
        /// the system shows none of this app's: the Bot's row says it
        case notPermitted
        /// it is given again
        case failed
    }

    /// before the notice's own key, so that all of them can be told from the
    /// app's others
    private static let prefix = "network.ur.bot.left-open."
    private static let markKey = "bot_left_open"

    static var title: String { sidecarText("agent_prefs_digest") }

    static func body(_ notice: BotLeftOpenNoticeScreen.Notice) -> String {
        KitRules.facts([
            notice.newCount == 0 ? nil : sidecarText("bot_thr_weekly_new", notice.newCount),
            notice.waitingCount == 0 ? nil : sidecarText("bot_thr_weekly_waiting", notice.waitingCount),
        ]) ?? ""
    }

    /// `ownerId` is its member's (BotNoticeOwner).
    static func content(_ notice: BotLeftOpenNoticeScreen.Notice, ownerId: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body(notice)
        content.sound = .default
        content.userInfo = [markKey: true, BotNoticeOwner.key: ownerId]
        return content
    }

    static func show(_ notice: BotLeftOpenNoticeScreen.Notice, ownerId: String) async -> Outcome {
        guard await LocalNotificationScheduler.notificationsPermitted() else { return .notPermitted }
        do {
            // the same one again replaces itself
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(
                identifier: prefix + notice.key, content: content(notice, ownerId: ownerId), trigger: nil
            ))
            return .told
        } catch {
            return .failed
        }
    }

    /// Whether it is one of these.
    static func isOne(_ notification: UNNotification) -> Bool {
        notification.request.content.userInfo[markKey] != nil
    }

    static func withdraw(keeping ownerId: String = "") {
        BotNoticeOwner.withdraw(prefix: prefix, keeping: ownerId)
    }
}

/// A tap on one, held until a window is there to open the list.
@MainActor
final class BotLeftOpenTaps: ObservableObject {
    static let shared = BotLeftOpenTaps()

    @Published private(set) var isTapped = false

    func tapped() { isTapped = true }

    func consume() -> Bool {
        defer { isTapped = false }
        return isTapped
    }
}

extension View {
    /// Tells of the week's open work while this window's app runs, and opens
    /// the list as its notification is tapped.
    func tellsOfLeftOpen() -> some View {
        modifier(BotLeftOpenTelling())
    }
}

private struct BotLeftOpenTelling: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var sidecarShell: SidecarShell
    @EnvironmentObject private var host: SidecarHost
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject private var deviceManager: DeviceManager
    @ObservedObject private var taps = BotLeftOpenTaps.shared
    @StateObject private var notices = BotHolder(BotLeftOpenNoticeController.init)
    @State private var owner = BotNoticeOwner { BotLeftOpenNotice.withdraw(keeping: $0) }
    @State private var isOnScreen = false
    /// the notice that the system has, or is given now
    @State private var shownKey = ""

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
                followMember()
                follow()
            }
            .kitOnChange(of: sidecarShell.screen.isOpen) { _ in
                follow()
                openTapped()
            }
            .kitOnChange(of: notices.screen?.version) { _ in tell() }
            // it may be allowed since
            .kitOnChange(of: scenePhase) { phase in
                if phase == .active {
                    tell()
                }
            }
            .kitOnChange(of: taps.isTapped) { _ in openTapped() }
    }

    /// Those of another member go, whoever put them there.
    private func followMember() {
        guard let ready = host.ready else { return }
        // in a personal network its one person is its owner
        let claims = deviceManager.parsedJwt
        owner.follow(
            networkId: ready.account.networkId, memberId: (claims?.memberId ?? claims?.userId)?.idStr ?? ""
        )
    }

    /// Whether or not the app is in front.
    private func follow() {
        notices.follow(
            host.source, id: host.ready.map { AnyHashable($0.id) }, isShown: isOnScreen && sidecarShell.screen.isOpen
        )
    }

    private func tell() {
        guard let controller = notices.controller, let notice = notices.screen?.notice,
              notice.key != shownKey else { return }
        shownKey = notice.key
        Task { @MainActor in
            let outcome = await BotLeftOpenNotice.show(notice, ownerId: owner.id)
            // another person's by now
            guard controller === notices.controller else { return }
            switch outcome {
            case .told: controller.told(notice)
            case .notPermitted, .failed: shownKey = ""
            }
        }
    }

    private func openTapped() {
        // a closed shell has no such page
        guard isOnScreen, sidecarShell.screen.isOpen, taps.consume() else { return }
        deepLinkRouter.open(.place(.bot([.everythingLeftOpen])))
    }
}

/// The same in the Bot, where the system shows none of this app's
/// notifications.
struct BotLeftOpenNoticeRow: View {
    @Environment(\.scenePhase) private var scenePhase

    @ObservedObject var notices: BotHolder<BotLeftOpenNoticeController>
    let onOpen: () -> Void

    /// nil until it is known
    @State private var isPermitted: Bool?

    var body: some View {
        Group {
            if isPermitted == false, let notice = notices.screen?.notice {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: BotLeftOpenNotice.title, supporting: BotLeftOpenNotice.body(notice), end: .go(),
                            isWhole: true
                        ) {
                            notices.controller?.told(notice)
                            onOpen()
                        }
                        KitRow(title: String(localized: "Got it")) { notices.controller?.told(notice) }
                    }
                }
            }
        }
        // read again on the way back from the system's settings, and with each
        // notice
        .task(id: Look(phase: scenePhase, key: notices.screen?.notice?.key)) {
            isPermitted = await LocalNotificationScheduler.notificationsPermitted()
        }
    }

    private struct Look: Equatable {
        let phase: ScenePhase
        let key: String?
    }
}
