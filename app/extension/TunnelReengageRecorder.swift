//
//  TunnelReengageRecorder.swift
//  URnetworkVPN
//
//  The tunnel's half of in-app re-engagement (the sdk's ReengageInApp; the
//  app's Reengagement). Connect On Demand keeps the tunnel up with the app
//  closed, so the connections only this process sees are recorded here, in
//  the state the app shares through the app group
//  (DiagnosticsLogContract.reengageDirectoryURL): no reminder fires while
//  the tunnel holds a connection, and the app's next start after it shows no
//  false welcome-back sheet. A connection is the tunnel up with a location
//  set, as the app's macOS menu bar reads one with its window hidden. It is
//  recorded when it starts, every few hours while it holds, and when it
//  ends; the reminders the sdk plans from each record are kept pending as the
//  app keeps them. This instance has no event queue, so it never reports the
//  schedule: the app reports it when it next runs.
//
//  iOS only: on macOS a quit removes the VPN profiles, so the tunnel does not
//  outlive the app there.
//
//  All work happens on one serial queue; the device's listener hops onto it,
//  and nothing here runs on a packet path or waits on a notification.
//

#if os(iOS)
import Foundation
import UserNotifications
import URnetworkExtensionSdk

final class TunnelReengageRecorder {

    /// How often a connection that holds is recorded again: a tunnel the
    /// system ends without a stop leaves the quiet stretch at most this old.
    static let recordInterval: TimeInterval = 3 * 60 * 60
    /// How late each of those records may come, so the system can batch the
    /// wake with others.
    static let recordLeeway: DispatchTimeInterval = .seconds(5 * 60)

    private let device: SdkDeviceLocal
    private let reengage: SdkReengageInApp
    private let queue = DispatchQueue(label: "network.ur.reengage-recorder", qos: .utility)

    // owned by `queue`
    private var running = false
    private var tunnelUp = false
    private var locationSet = false
    // the notification permission as last read; nil until the first read
    private var notificationsPermitted: Bool?
    private var sub: SdkSubProtocol?
    private var recordTimer: DispatchSourceTimer?

    /// Nil without the app group, or when the sdk cannot open the state.
    init?(device: SdkDeviceLocal) {
        guard let directory = DiagnosticsLogContract.reengageDirectoryURL,
              let reengage = SdkNewReengageInAppInDir(directory.path, SdkEventPlatformIos, nil) else {
            return nil
        }
        self.device = device
        self.reengage = reengage
    }

    // MARK: Lifecycle

    /// Follows the device's location. A connection is recorded once the
    /// tunnel is up (`tunnelStarted`).
    func start() {
        queue.async { [self] in
            guard !running else { return }
            running = true
            // registration first: it does not replay the current value, so
            // the read after it misses nothing
            sub = device.add(TunnelReengageLocationListener { [weak self] location in
                let hasLocation = location != nil
                self?.queue.async {
                    guard let self, self.running, hasLocation != self.locationSet else { return }
                    self.locationSet = hasLocation
                    // a connection started or ended with the tunnel up
                    if self.tunnelUp {
                        self.recordAfterReadingPermission()
                    }
                }
            })
            locationSet = device.getConnectLocation() != nil
        }
    }

    /// The tunnel is up: a connection it holds is recorded now and every
    /// `recordInterval`.
    func tunnelStarted() {
        queue.async { [self] in
            guard running, !tunnelUp else { return }
            tunnelUp = true
            if locationSet {
                recordAfterReadingPermission()
            }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            // on the wall clock, so a phone asleep past a deadline records at wake
            timer.schedule(
                wallDeadline: .now() + Self.recordInterval,
                repeating: Self.recordInterval,
                leeway: Self.recordLeeway
            )
            timer.setEventHandler { [weak self] in
                guard let self, self.running, self.tunnelUp, self.locationSet else { return }
                self.recordAfterReadingPermission()
            }
            timer.resume()
            recordTimer = timer
        }
    }

    /// The tunnel is going down: a connection it held ends now. Synchronous,
    /// since the process may be reaped right after stopTunnel returns; the
    /// permission is the one last read, and nothing waits on the scheduler.
    func tunnelStopped() {
        queue.sync { [self] in
            guard running else { return }
            if tunnelUp && locationSet {
                // unread, a reminder the system refuses is only dropped
                record(notificationsPermitted: notificationsPermitted ?? true)
            }
            finish()
        }
    }

    /// Releases the listener and the timer, recording nothing (a superseded
    /// start, a sign-out, the session closing).
    func close() {
        queue.sync { [self] in
            finish()
        }
    }

    /**
     * A sign-out reached the tunnel (the app's logout message): the shared
     * state is cleared and the reminders withdrawn, after anything this
     * process recorded since the app cleared them (Reengagement.signedOut).
     * Close the session's recorder first, so nothing it has in flight lands
     * after the clear.
     */
    static func signedOut() {
        if let directory = DiagnosticsLogContract.reengageDirectoryURL {
            SdkNewReengageInAppInDir(directory.path, SdkEventPlatformIos, nil)?.reset()
        }
        TunnelReengageReminders.withdraw()
    }

    private func finish() {
        guard running else { return }
        running = false
        tunnelUp = false
        sub?.close()
        sub = nil
        recordTimer?.cancel()
        recordTimer = nil
    }

    // MARK: Record

    /// Reads the permission (never asks), then records on `queue`.
    private func recordAfterReadingPermission() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let permitted: Bool
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                permitted = true
            default:
                permitted = false
            }
            self?.queue.async {
                guard let self, self.running else { return }
                self.notificationsPermitted = permitted
                self.record(notificationsPermitted: permitted)
            }
        }
    }

    /// Restarts the quiet stretch from now and keeps the reminders the sdk
    /// plans from it. On `queue` only.
    private func record(notificationsPermitted: Bool) {
        TunnelReengageReminders.apply(reengage.recordConnected(
            notificationsPermitted,
            utcOffsetSeconds: TimeZone.current.secondsFromGMT()
        ))
    }
}

/**
 * The reminders as the app keeps them (its LocalNotificationScheduler.apply
 * and ReengageReminderNotice, which this target does not compile): the
 * plan's keys cancelled, then each reminder under its key, passive, with the
 * same userInfo for the app's tap. The words are the app's catalog keys,
 * which the app localizes when a reminder shows.
 */
enum TunnelReengageReminders {

    static func apply(_ plan: SdkLocalNotificationPlan?) {
        guard let plan else {
            return
        }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: strings(plan.keys))
        guard let notifications = plan.notifications else {
            return
        }
        let now = Date()
        for i in 0..<notifications.len() {
            guard let notification = notifications.get(i),
                  !notification.key.isEmpty,
                  notification.kind == SdkLocalNotificationKindReengageReminder else {
                continue
            }
            let content = UNMutableNotificationContent()
            content.body = body(highlight: notification.highlight)
            content.interruptionLevel = .passive
            // the app's LocalNotificationScheduler keys
            content.userInfo = [
                "kind": notification.kind,
                "day": notification.day,
                "highlight": notification.highlight,
            ]
            let fireAt = Date(timeIntervalSince1970: TimeInterval(notification.fireAtUnixMillis) / 1000)
            // the trigger needs a positive interval
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, fireAt.timeIntervalSince(now)),
                repeats: false
            )
            center.add(
                UNNotificationRequest(identifier: notification.key, content: content, trigger: trigger),
                withCompletionHandler: nil
            )
        }
    }

    static func withdraw() {
        let identifiers = strings(SdkReengageReminderKeys())
        guard !identifiers.isEmpty else {
            return
        }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    /// The reminder's line for the change the sdk names, or the neutral line.
    static func body(highlight: String) -> String {
        switch highlight {
        case SdkReengageHighlightConnectionFixes:
            return NSString.localizedUserNotificationString(
                forKey: "Connections on %@ got more reliable since you last connected.",
                arguments: ["iOS"]
            )
        case SdkReengageHighlightConnectionRegion:
            return NSString.localizedUserNotificationString(
                forKey: "Trouble connecting before? Try the new Connection region setting in Custom DNS.",
                arguments: nil
            )
        case SdkReengageHighlightPostQuantum:
            return NSString.localizedUserNotificationString(
                forKey: "Post Quantum Encryption is on by default. Find it under Advanced in the connection options on the Connect screen.",
                arguments: nil
            )
        default:
            return NSString.localizedUserNotificationString(
                forKey: "URnetwork is ready when you need it. One tap connects you.",
                arguments: nil
            )
        }
    }

    private static func strings(_ list: SdkStringList?) -> [String] {
        guard let list else {
            return []
        }
        return (0..<list.len()).map { list.get($0) }
    }
}

private final class TunnelReengageLocationListener: NSObject, SdkConnectLocationChangeListenerProtocol {
    private let c: (SdkConnectLocation?) -> Void
    init(c: @escaping (SdkConnectLocation?) -> Void) { self.c = c }
    func connectLocationChanged(_ location: SdkConnectLocation?) { c(location) }
}
#endif
