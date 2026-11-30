//
//  LocalNotificationScheduler.swift
//  URnetwork
//
//  The platform half of the sdk's local notification plans
//  (LocalNotificationPlan). The sdk decides each family of notifications (the
//  re-engagement reminder, and any other family with keys of its own); here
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
        let now = Date()
        for i in 0..<notifications.len() {
            guard let notification = notifications.get(i),
                  !notification.key.isEmpty,
                  let notificationContent = content(notification) else {
                continue
            }
            notificationContent.userInfo[kindKey] = notification.kind
            notificationContent.userInfo[dayKey] = notification.day
            notificationContent.userInfo[highlightKey] = notification.highlight
            let fireAt = Date(timeIntervalSince1970: TimeInterval(notification.fireAtUnixMillis) / 1000)
            // the trigger needs a positive interval; a time already past
            // fires at once
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, fireAt.timeIntervalSince(now)),
                repeats: false
            )
            let key = notification.key
            let request = UNNotificationRequest(identifier: key, content: notificationContent, trigger: trigger)
            center.add(request) { error in
                if let error {
                    print("[LocalNotificationScheduler]schedule \(key) failed: \(error.localizedDescription)")
                }
            }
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
