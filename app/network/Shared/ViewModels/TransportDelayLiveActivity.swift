//
//  TransportDelayLiveActivity.swift
//  URnetwork
//
//  The app's half of the slow internet notice (apple/DELAY.md §5.5, §6): the
//  "Notify me when my internet is slow" toggle, which gates the tunnel
//  extension's notification, and the Developer screen's scripted episode.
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
    /// When the Developer screen's episode started (TransportDelaySimulation).
    @Published private(set) var simulationStartedAt: Date?

    private init() {
        enabled = TransportDelayLiveActivitySetting.isEnabled()
        simulationStartedAt = TransportDelayLiveActivitySetting.simulationStartedAt()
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

    /// Plays the scripted episode in the tunnel extension, `delay` seconds from
    /// now. A delay lets the app be suspended, closed or not yet launched
    /// (after a restart) when the extension's start comes.
    func playSimulation(after delay: TimeInterval = 0) {
        let start = Date().addingTimeInterval(delay)
        simulationStartedAt = start
        TransportDelayLiveActivitySetting.setSimulationStartedAt(start)
    }

    /// The seconds until a delayed episode starts, nil once it has or when
    /// none plays.
    func simulationStartsIn(now: Date) -> TimeInterval? {
        guard let simulationStartedAt, now < simulationStartedAt else {
            return nil
        }
        return simulationStartedAt.timeIntervalSince(now)
    }

    /// Stops the episode: the extension reads the device again, so an
    /// activity up recovers and ends as it would on a normal reading.
    func stopSimulation() {
        simulationStartedAt = nil
        TransportDelayLiveActivitySetting.setSimulationStartedAt(nil)
    }

    /// The seconds until the episode's activity is gone, nil when none plays.
    func simulationRemaining(now: Date) -> TimeInterval? {
        guard let simulationStartedAt else {
            return nil
        }
        let remaining = TransportDelaySimulation.duration - now.timeIntervalSince(simulationStartedAt)
        return 0 < remaining ? remaining : nil
    }
}
