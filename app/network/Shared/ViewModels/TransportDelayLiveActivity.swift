//
//  TransportDelayLiveActivity.swift
//  URnetwork
//
//  The app's half of the slow internet notice (apple/DELAY.md §5.5, §6): the
//  "Notify me when my internet is slow" toggle, which gates the tunnel
//  extension's notification.
//

import Foundation
import UserNotifications

/// "Notify me when my internet is slow", for Settings.
/// The value lives in the App Group defaults (TransportDelayLiveActivitySetting),
/// where the tunnel extension reads it; this mirrors it for the views.
@MainActor
final class TransportDelayLiveActivityPreference: ObservableObject {

    static let shared = TransportDelayLiveActivityPreference()

    @Published private(set) var enabled: Bool

    private init() {
        enabled = TransportDelayLiveActivitySetting.isEnabled()
    }

    /// Turned off, the extension withdraws its notification at once (the
    /// Darwin notification); turned on, it posts from the next slow episode on
    /// (TransportDelayNotice). Turning it on asks for notification permission
    /// when the user has not been asked yet: without it the extension cannot
    /// post.
    func setEnabled(_ enabled: Bool) {
        guard enabled != self.enabled else {
            return
        }
        self.enabled = enabled
        TransportDelayLiveActivitySetting.setEnabled(enabled)
        if enabled {
            let center = UNUserNotificationCenter.current()
            center.getNotificationSettings { settings in
                guard settings.authorizationStatus == .notDetermined else {
                    return
                }
                center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
            }
        }
    }
}
