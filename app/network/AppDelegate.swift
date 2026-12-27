//
//  AppDelegate.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/30.
//

import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
import URnetworkSdk
#if os(iOS)
import BackgroundTasks
#endif

import UserNotifications

/// A tap on the payout key's one reminder, held until a window's router takes
/// it, so a cold launch from the notification lands on the Key screen too.
@MainActor
final class BittensorKeyReminderTaps: ObservableObject {

    static let shared = BittensorKeyReminderTaps()

    @Published private(set) var pending = false

    func tapped() {
        pending = true
    }

    func consume() -> Bool {
        guard pending else { return false }
        pending = false
        return true
    }
}

/// The app's local notifications: the payout key's reminder opens the Key
/// screen when tapped, the claim's the Top 200 screen, the trial reminder the
/// Account screen, a hotspot proxy join notification Settings > Hotspot proxy,
/// and a re-engagement reminder that opens the app is recorded (Reengagement).
/// Only the trial reminder and the hotspot proxy's join notification show
/// while the app is in front, since each fires once, at its time
/// (TrialReminderNotice) or as the device joins (HotspotProxyJoinNotice), and
/// that of a program that finished, which opens the program
/// (BotProgramNotice), the week's open work, which opens its list
/// (BotLeftOpenNotice), and of a model provider that charged past a budget
/// (ModelProviderNotice); the others don't, as before there was a delegate.
/// The notice of an approval or a mail that waits opens it, and shows only
/// while the app is closed (SidecarNotices).
final class AppNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {

    static let shared = AppNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.notification.request.identifier == BittensorKeyReminderNotice.identifier {
            Task { @MainActor in
                BittensorKeyReminderTaps.shared.tapped()
            }
        } else if response.notification.request.identifier == Top200ClaimNotice.identifier {
            Task { @MainActor in
                Top200ClaimReminderTaps.shared.tapped()
            }
        } else if TrialReminderNotice.isReminder(response.notification) {
            Task { @MainActor in
                TrialReminderTaps.shared.tapped()
            }
        } else if response.notification.request.identifier == DataPlanAlertNotice.proEndingIdentifier {
            // a year of Pro that does not renew ends soon: Account, with the plan
            Task { @MainActor in
                ProEndingRenewTaps.shared.tapped()
            }
        } else if let link = Self.hotspotProxyLink(response.notification) {
            // posted by the tunnel extension on iPhone and iPad, by the app on
            // the Mac: the devices screen, on the device
            Task { @MainActor in
                HotspotProxyLinks.shared.open(link)
            }
        } else if let programId = BotProgramNotice.programId(response.notification) {
            Task { @MainActor in
                BotProgramTaps.shared.tapped(programId)
            }
        } else if BotLeftOpenNotice.isOne(response.notification) {
            Task { @MainActor in
                BotLeftOpenTaps.shared.tapped()
            }
        } else if let tap = ModelProviderNotice.tap(response) {
            Task { @MainActor in
                ModelProviderTaps.shared.tapped(tap)
            }
        }
        #if os(macOS)
        if BrowserNotice.isOne(response.notification) {
            // the question stands over the window's page
            Task { @MainActor in
                MacBrowsers.shared.showWindow()
            }
        }
        #endif
        #if os(iOS)
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let link = SidecarNotices.link(response.notification) {
            Task { @MainActor in
                SidecarNoticeTaps.shared.tapped(link)
            }
        }
        #endif
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let opened = LocalNotificationScheduler.Opened(userInfo: response.notification.request.content.userInfo),
           opened.kind == SdkLocalNotificationKindReengageReminder {
            Task { @MainActor in
                Reengagement.shared.reminderOpened(day: opened.day, highlight: opened.highlight)
            }
        }
        completionHandler()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // the Pro-ending notification is scheduled 14 days ahead like the
        // trial reminder, and shows the same way when the app is in front;
        // so does the low-data alert, whose day is used once it is posted
        // (SPEC P11). The sdk's own low-data warning, which shares its
        // identifier, shows in the app instead (LowDataWarningAlert).
        let shown = TrialReminderNotice.isReminder(notification)
            || notification.request.identifier == DataPlanAlertNotice.proEndingIdentifier
            || DataPlanAlertNotice.isLowDataAlert(notification.request.content.userInfo)
            || Self.hotspotProxyLink(notification) != nil
            || BotProgramNotice.programId(notification) != nil
            || BotLeftOpenNotice.isOne(notification)
            || ModelProviderNotice.providerId(notification) != nil
        completionHandler(shown ? [.banner, .list] : [])
    }

    /// A hotspot proxy join notification's link, the devices screen on its
    /// device; nil for any other notification. A link only opens the screen
    /// and names a device; it never acts on one.
    private static func hotspotProxyLink(_ notification: UNNotification) -> String? {
        guard let link = HotspotProxyJoinNotice.link(userInfo: notification.request.content.userInfo),
              SdkParseHotspotProxyDevicesLink(link) != nil else {
            return nil
        }
        return link
    }
}

#if os(iOS)
class AppDelegate: UIResponder, UIApplicationDelegate {
    
    var window: UIWindow?
    var deviceManager: DeviceManager?
    /// whose search iOS gives time in the background
    var sidecarHost: SidecarHost?
    
    override init() {
        SdkSetMemoryLimit(48 * 1024 * 1024)
        // the location searches find a country by the name the list shows
        SdkSetCountryNamer(LocationListCountryNamer())
    }
    
    // the supported orientations are the Info.plist's: all of them, on
    // iPhone as on iPad (apple/DUO.md item 9)
    
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil
    ) -> Bool {
        #if os(iOS)
        BGTaskScheduler.shared.register(forTaskWithIdentifier: "network.ur.update-tunnel", using: nil) { task in
            // it asks iOS for a time of its own, so it isn't cut as the task ends
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.sidecarHost?.look() }
            }
            guard let deviceManager = self.deviceManager else {
                task.setTaskCompleted(success: false)
                return
            }
            deviceManager.handleBackgroundUpdate(task: task)
        }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: SidecarSearchSchedule.taskId, using: .main) { task in
            MainActor.assumeIsolated {
                guard let sidecarHost = self.sidecarHost else {
                    task.setTaskCompleted(success: false)
                    return
                }
                task.expirationHandler = {
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { sidecarHost.stopSearchWindow() }
                    }
                }
                sidecarHost.runSearchWindow { task.setTaskCompleted(success: true) }
            }
        }
        #endif
        UNUserNotificationCenter.current().delegate = AppNotificationDelegate.shared
        return true
    }
    
    // MARK: pushes, which wake the closed app for its sidecar

    func application(
        _ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        sidecarHost?.setPushToken(deviceToken)
    }

    func application(
        _ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error
    ) {
        // asked for again with the next sidecar. Until then the app looks by
        // itself, from the refresh task
        print("[push]no token: \(error.localizedDescription)")
    }

    func application(
        _ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        guard let sidecarHost, let hint = SidecarWakeHint(userInfo: userInfo) else {
            completionHandler(.noData)
            return
        }
        sidecarHost.wake(hint) { completionHandler($0 == .found ? .newData : .noData) }
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        SdkFreeMemory()
    }
}

#elseif os(macOS)

class AppDelegate: NSObject, NSApplicationDelegate {

    var deviceManager: DeviceManager?
    // its queued connect and disconnect commands reach the sdk before the
    // process exits (QuitSequence)
    var connectViewModel: ConnectViewModel?
    // the sidecar in this process closes with it
    var sidecarHost: SidecarHost?

    override init() {
        SdkSetMemoryLimit(64 * 1024 * 1024 + SidecarAppConnection.memoryByteCount)
        // the location searches find a country by the name the list shows
        SdkSetCountryNamer(LocationListCountryNamer())
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // the Appearance setting, before the first window draws
        ThemeManager.shared.applyAppearance()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = AppNotificationDelegate.shared
        StartAtSignIn.shared.launched(atSignIn: StartAtSignIn.isOpenedAtSignIn)
    }

    /// Opened again from the Finder or the Dock: the person wants the window of
    /// an app that macOS started without one.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        StartAtSignIn.shared.windowAskedFor()
        return true
    }

    func applicationDidReceiveMemoryWarning(_ notification: Notification) {
        SdkFreeMemory()
    }

    func applicationWillTerminate(_ notification: Notification) {
        SensitivePasteboard.clearHeld()
    }

    /// Every quit: the app menu's and the menu bar's Quit (which disconnect
    /// first), the Dock's, and a logout, restart or shutdown.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let deviceManager = self.deviceManager else {
            return .terminateNow
        }
        guard QuitQuestion.shared.mayTerminate() else {
            return .terminateCancel
        }
        let connectViewModel = self.connectViewModel
        // it starts closing at once, and the quit waits for both
        let ending = DispatchGroup()
        if let sidecarHost {
            ending.enter()
            sidecarHost.close { ending.leave() }
        }
        QuitSequence(
            settleCommands: {
                await connectViewModel?.connectCommandsSettled()
            },
            close: { closed in
                ending.enter()
                deviceManager.closeOnQuit { _ in ending.leave() }
                ending.notify(queue: .main) {
                    MainActor.assumeIsolated {
                        closed()
                    }
                }
            },
            reply: {
                sender.reply(toApplicationShouldTerminate: true)
            }
        ).start()
        return .terminateLater
    }
}

/**
 * Quitting with connect and disconnect commands still queued: they reach the
 * sdk first (ConnectViewModel.connectCommandsSettled), then the device closes
 * and the vpn profiles are removed (closeOnQuit), then the app answers
 * terminate. The app's sidecar closes meanwhile, and the answer waits for it
 * too. Answered before the commands, a disconnect tapped just before a
 * quit was lost, and the next launch reconnected.
 *
 * Bounded, because a logout, restart or shutdown waits on the answer. A
 * queued command returns in well under a second while the tunnel extension
 * answers, but one the extension does not answer waits out the sdk's 60 s
 * rpc timeout, holding the device's state lock. The device starts closing
 * `commandsCap` after the quit whatever the commands do, and the app answers
 * `cap` after the quit at the latest. The cap holds only because nothing on
 * the main actor waits on that lock: closeOnQuit closes the device off the
 * main actor. Closed on it, the close waited on the held command and the
 * quit took up to the rpc timeout instead. A command still held at
 * `commandsCap` is lost, as before. `reply` runs exactly once. Main actor
 * only.
 */
@MainActor
final class QuitSequence {
    /// The longest the quit waits for queued commands before closing.
    static let commandsCap: TimeInterval = 5
    /// The longest the quit takes.
    static let cap: TimeInterval = 10

    typealias Schedule = (_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) -> Void

    private let settleCommands: @MainActor () async -> Void
    private let close: @MainActor (_ closed: @escaping @MainActor () -> Void) -> Void
    private let reply: @MainActor () -> Void
    private let schedule: Schedule
    private var closing = false
    private var replied = false

    /// `close` closes the device and calls `closed` once it has; `schedule`
    /// runs work after a delay (replaced in tests).
    init(
        settleCommands: @escaping @MainActor () async -> Void,
        close: @escaping @MainActor (_ closed: @escaping @MainActor () -> Void) -> Void,
        reply: @escaping @MainActor () -> Void,
        schedule: @escaping Schedule = QuitSequence.scheduleOnMain
    ) {
        self.settleCommands = settleCommands
        self.close = close
        self.reply = reply
        self.schedule = schedule
    }

    /// The sequence keeps itself alive until it has answered.
    func start() {
        schedule(Self.cap) {
            self.answer()
        }
        schedule(Self.commandsCap) {
            self.closeDevice()
        }
        Task { @MainActor in
            await self.settleCommands()
            self.closeDevice()
        }
    }

    private func closeDevice() {
        if closing {
            return
        }
        closing = true
        close {
            self.answer()
        }
    }

    private func answer() {
        if replied {
            return
        }
        replied = true
        reply()
    }

    nonisolated static func scheduleOnMain(_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            MainActor.assumeIsolated {
                work()
            }
        }
    }
}

#endif

//func mainImmediateBlocking(callback: ()->Void) {
//    if Thread.isMainThread {
//        callback()
//    } else {
//        DispatchQueue.main.sync {
//            callback()
//        }
//    }
//}
