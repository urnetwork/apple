//
//  BotFirstPassNotice.swift
//  URnetwork
//

import Foundation
import UserNotifications

/// Tells the person that a run's first result is ready (DESIGN-UI T33), where
/// they allowed notifications: this never asks. It has only this app's own
/// words: nothing of the run, its name or its text, and nothing to approve.
/// In front of them the run itself says it, so nothing is shown over it.
enum BotFirstPassNotice {
    /// its own, so that a delivery's notice doesn't replace it
    private static let identifier = "network.ur.bot.first-pass"

    static func show() {
        Task {
            guard await LocalNotificationScheduler.notificationsPermitted() else { return }
            let content = UNMutableNotificationContent()
            content.title = sidecarText("bot_deadline_ready")
            content.sound = .default
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            )
        }
    }
}
