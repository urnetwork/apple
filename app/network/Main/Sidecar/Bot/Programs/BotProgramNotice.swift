//
//  BotProgramNotice.swift
//  URnetwork
//
//  The system's notification of a program that finished, for a person who
//  asked to be told of it (DESIGN-UI T14 "Tell me when it finishes"), and of
//  a schedule that failed or paused on this device (owner decision 1256). The
//  sdk's controller gives each finish until it was told. A notification names
//  the program and says how it went, and nothing of what it did. While the
//  app isn't running nothing is told: it is on the next time the app runs.
//

import SwiftUI
import URnetworkSdk
import UserNotifications

struct BotProgramNoticesScreen: SidecarScreenValue {
    struct Notice: Identifiable {
        let id: String
        let programId: String
        let name: String
        /// an SdkSidecarProgramNotice*
        let reasonId: String
    }

    let version: Int64
    let notices: [Notice]
}

final class BotProgramNoticesController: SidecarScreenController {
    private let notices: SdkSidecarProgramNoticesViewController

    init?(_ source: SidecarSource) {
        guard let notices = source.sidecar.openProgramNoticesViewController(source.api) else { return nil }
        self.notices = notices
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = notices.add(BotProgramNoticesChanges(changed))
        return { sub?.close() }
    }

    func start() { notices.start() }
    func stop() { notices.stop() }
    func close() { notices.close() }

    func read(after held: BotProgramNoticesScreen?) -> BotProgramNoticesScreen? {
        guard let snapshot = notices.getSnapshot() else { return nil }
        return BotProgramNoticesScreen(
            version: snapshot.version,
            notices: sidecarValues(snapshot.notices?.len(), { snapshot.notices?.get($0) }) {
                .init(id: $0.key, programId: $0.programId, name: $0.name, reasonId: $0.reason)
            }
        )
    }

    /// The system has it, or the person turned its kind off: it isn't given
    /// again.
    func told(_ notice: BotProgramNoticesScreen.Notice) { notices.told(notice.id) }
}

private final class BotProgramNoticesChanges: NSObject, SdkSidecarProgramNoticesListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func programNoticesChanged() {
        changed()
    }
}

enum BotProgramNotice {
    private static let programKey = "bot_program_id"
    private static let ownerKey = "bot_notice_owner"
    /// before the notice's own key, so that all of them can be told from the
    /// app's others
    private static let prefix = "network.ur.bot.program."

    /// How a run ended, as its status says it, or what became of the schedule:
    /// the program's page says why.
    static func ending(_ reasonId: String) -> String {
        switch reasonId {
        case SdkSidecarProgramNoticeDone: return sidecarText("program_status_completed")
        case SdkSidecarProgramNoticeStopped: return sidecarText("program_status_stopped")
        case SdkSidecarProgramNoticeScheduleFailed: return sidecarText("programs_schedule_notice_failed")
        case SdkSidecarProgramNoticeSchedulePaused: return sidecarText("programs_schedule_notice_paused")
        default: return sidecarText("program_status_failed")
        }
    }

    /// `ownerId` is its member's (BotNoticeOwner).
    static func content(_ notice: BotProgramNoticesScreen.Notice, ownerId: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = notice.name.isEmpty ? sidecarText("bot_programs_title") : notice.name
        content.body = ending(notice.reasonId)
        content.sound = .default
        content.userInfo[programKey] = notice.programId
        content.userInfo[ownerKey] = ownerId
        return content
    }

    /// True once the system has it, and where it shows none of this app's:
    /// then there is nothing to wait for.
    static func show(_ notice: BotProgramNoticesScreen.Notice, ownerId: String) async -> Bool {
        guard await LocalNotificationScheduler.notificationsPermitted() else { return true }
        do {
            // the same one again replaces itself
            try await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: prefix + notice.id, content: content(notice, ownerId: ownerId), trigger: nil)
            )
            return true
        } catch {
            return false
        }
    }

    /// The program of one that was tapped or comes while the app is in front;
    /// nil for any other notification.
    static func programId(_ notification: UNNotification) -> String? {
        notification.request.content.userInfo[programKey] as? String
    }

    /// They name the programs of whoever was signed in: all of them go, but
    /// for those of the member to keep.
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

    // MARK: the switch on a program's page

    /// Asks once: later it answers with what the person chose before.
    static func ask() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// The system shows none of this app's notifications, and won't ask.
    static func isBlocked() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// The app's own page in the system's settings.
    @MainActor
    static func openSystemSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #elseif os(macOS)
        let bundleId = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(bundleId)") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}

/// A tap on one, held until a window is there to open the program.
@MainActor
final class BotProgramTaps: ObservableObject {
    static let shared = BotProgramTaps()

    @Published private(set) var programId: String?

    func tapped(_ programId: String) {
        self.programId = programId
    }

    func consume() -> String? {
        guard let tapped = programId else { return nil }
        programId = nil
        return tapped
    }
}

extension View {
    /// Tells of the programs that finish while this window's app runs, and
    /// opens the one whose notification was tapped.
    func tellsOfPrograms() -> some View {
        modifier(BotProgramTelling())
    }
}

private struct BotProgramTelling: ViewModifier {
    @EnvironmentObject private var sidecarShell: SidecarShell
    @EnvironmentObject private var host: SidecarHost
    @EnvironmentObject private var deepLinkRouter: DeepLinkRouter
    @EnvironmentObject private var deviceManager: DeviceManager
    @ObservedObject private var taps = BotProgramTaps.shared
    @StateObject private var notices = BotHolder(BotProgramNoticesController.init)
    @State private var owner = BotNoticeOwner { BotProgramNotice.withdraw(keeping: $0) }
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
                followMember()
                follow()
            }
            .kitOnChange(of: sidecarShell.screen.isOpen) { _ in
                follow()
                openTapped()
            }
            .kitOnChange(of: notices.screen?.version) { _ in tell() }
            .kitOnChange(of: taps.programId) { _ in openTapped() }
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

    /// Whether or not the app is in front: it is told of what was asked for.
    private func follow() {
        notices.follow(
            host.source, id: host.ready.map { AnyHashable($0.id) }, isShown: isOnScreen && sidecarShell.screen.isOpen
        )
    }

    private func tell() {
        guard let controller = notices.controller, let screen = notices.screen else { return }
        Task { @MainActor in
            for notice in screen.notices {
                // another person's by now
                guard controller === notices.controller else { return }
                if await BotProgramNotice.show(notice, ownerId: owner.id) {
                    controller.told(notice)
                }
            }
        }
    }

    private func openTapped() {
        // the link waits in the router for nothing: a closed shell has no such
        // page
        guard isOnScreen, sidecarShell.screen.isOpen, let programId = taps.consume() else { return }
        deepLinkRouter.open(.place(.bot([.programs, .programPage(.program(programId))])))
    }
}
