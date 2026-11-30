//
//  LocalNotificationScheduler.swift
//  URnetwork
//
//  The platform half of the sdk's local notification plans
//  (LocalNotificationPlan). The sdk decides each family of notifications (the
//  re-engagement reminder, the trial reminder, and any other family with keys
//  of its own); here
//  a family's plan is kept pending with the system scheduler. A plan is the
//  family's complete pending set: its keys are cancelled, then each of its
//  notifications is scheduled under its key, so a key scheduled again
//  replaces what was pending under it. The words are the family's, fixed
//  when scheduled: no app code runs when a notification is delivered. The app
//  never asks for notification permission for these; without it the sdk
//  plans none. Main thread only, so plans apply in the order they were made.
//

import Foundation
import UserNotifications
import URnetworkSdk

enum LocalNotificationScheduler {

    // the userInfo keys a scheduled notification carries (SdkLocalNotification)
    static let kindKey = "kind"
    static let dayKey = "day"
    static let highlightKey = "highlight"

    /// What a scheduled notification carried, read back when it is tapped;
    /// nil for a notification no plan scheduled.
    struct Opened: Equatable {
        // SdkLocalNotificationKind*
        let kind: String
        let day: Int
        let highlight: String

        init?(userInfo: [AnyHashable: Any]) {
            guard let kind = userInfo[LocalNotificationScheduler.kindKey] as? String, !kind.isEmpty else {
                return nil
            }
            self.kind = kind
            self.day = userInfo[LocalNotificationScheduler.dayKey] as? Int ?? 0
            self.highlight = userInfo[LocalNotificationScheduler.highlightKey] as? String ?? ""
        }
    }

    /// Whether the app may notify now: authorized, provisional or ephemeral.
    /// Reads the setting and never asks for it.
    static func notificationsPermitted() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        default:
            return false
        }
    }

    /**
     * Keeps a family's plan pending: every key in the plan is cancelled, then
     * each notification is scheduled under its key at its time, with the
     * words `content` gives it (nil leaves it out). The notification's kind,
     * day and highlight go in its userInfo, for the tap (Opened).
     */
    static func apply(
        _ plan: SdkLocalNotificationPlan?,
        content: (SdkLocalNotification) -> UNMutableNotificationContent?
    ) {
        guard let plan else {
            return
        }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: strings(plan.keys))
        guard let notifications = plan.notifications else {
            return
        }
        for i in 0..<notifications.len() {
            guard let notification = notifications.get(i),
                  !notification.key.isEmpty,
                  let notificationContent = content(notification) else {
                continue
            }
            notificationContent.userInfo[dayKey] = notification.day
            notificationContent.userInfo[highlightKey] = notification.highlight
            schedule(
                key: notification.key,
                kind: notification.kind,
                fireAtUnixMillis: notification.fireAtUnixMillis,
                content: notificationContent
            )
        }
    }

    /**
     * Schedules one notification of a family whose plan the app applies
     * itself (the trial reminder: TrialReminderScheduler applies the sdk's
     * plan) under `key`, replacing what was pending there, at its time, as
     * `apply` schedules each of a plan's. Its kind goes in its userInfo, for
     * the tap (Opened). `completion` answers whether the center took it.
     */
    static func schedule(
        key: String,
        kind: String,
        fireAtUnixMillis: Int64,
        content: UNMutableNotificationContent,
        completion: (@Sendable (Error?) -> Void)? = nil
    ) {
        content.userInfo[kindKey] = kind
        let fireAt = Date(timeIntervalSince1970: TimeInterval(fireAtUnixMillis) / 1000)
        // the trigger needs a positive interval; a time already past fires at
        // once
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: max(1, fireAt.timeIntervalSinceNow),
            repeats: false
        )
        let request = UNNotificationRequest(identifier: key, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                print("[LocalNotificationScheduler]schedule \(key) failed: \(error.localizedDescription)")
            }
            completion?(error)
        }
    }

    /// Cancels the keys, pending and delivered: the account they were for
    /// signed out.
    static func withdraw(keys: SdkStringList?) {
        let identifiers = strings(keys)
        guard !identifiers.isEmpty else {
            return
        }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    private static func strings(_ list: SdkStringList?) -> [String] {
        guard let list else {
            return []
        }
        return (0..<list.len()).map { list.get($0) }
    }
}
