//
//  TransportDelaySharedState.swift
//  URnetwork
//
//  What crosses between the app, the packet tunnel extension and the widgets
//  for the slow internet notice (apple/DELAY.md §5.6, §6):
//
//    - the extension publishes `Widgets/transport-delay.json`: its latest
//      reading and what its dwell policy has the notice show. The dashboard
//      widget's pill shows the same content (§5.7).
//    - the app keeps the "Notify me when my internet is slow" toggle in the
//      App Group defaults, and posts a Darwin notification when it flips,
//      the one channel that reaches a running extension.
//
//  Compiled into the app, the packet tunnel extension and the widget
//  extension. No SDK import.
//

import Foundation

/// The extension's slow internet state, as it last published it.
struct TransportDelaySnapshot: Codable, Equatable {
    var updatedAt: Date
    /// false once the tunnel stopped: nothing below is live
    var tunnelActive: Bool
    var reading: TransportDelayReading
    /// what the notice shows, nil when the policy has it hidden
    var activity: TransportDelayAttributes.ContentState?

    /// A snapshot older than this is from an extension that stopped writing
    /// (killed): it no longer says what to show. The extension rewrites it at
    /// least every refresh interval while the notice is up.
    static let freshInterval: TimeInterval = 90

    func isFresh(now: Date = Date()) -> Bool {
        now.timeIntervalSince(updatedAt) < Self.freshInterval
    }

    /// The notice's content as the dashboard widget's pill shows it
    /// (apple/DELAY.md §5.7): while the notice is up on a running tunnel, but
    /// not its recovered state, which a widget cannot hold for 3 s. The widget
    /// also needs the snapshot fresh (SlowInternetWidgetPill).
    var dashboardActivity: TransportDelayAttributes.ContentState? {
        guard tunnelActive, let activity, !activity.recovered else {
            return nil
        }
        return activity
    }

    /// Whether the dashboard's pill draws `next` other than `previous`, the
    /// numbers aside: it appears or leaves, or its level or its label
    /// changes. The extension reloads the widget then, and not for a refresh
    /// of the numbers, which keeps it inside WidgetKit's reload budget.
    static func dashboardChanged(from previous: TransportDelaySnapshot?, to next: TransportDelaySnapshot) -> Bool {
        let shown = previous?.dashboardActivity
        let showing = next.dashboardActivity
        return shown?.level != showing?.level || shown?.fallback != showing?.fallback
    }
}

enum TransportDelaySnapshotStore {

    static let fileName = "transport-delay.json"

    static func load() -> TransportDelaySnapshot? {
        guard let url = WidgetSnapshotStore.directoryURL?.appendingPathComponent(fileName),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? WidgetSnapshotStore.decoder.decode(TransportDelaySnapshot.self, from: data)
    }

    /// Writes the snapshot whole and atomically.
    @discardableResult
    static func save(_ snapshot: TransportDelaySnapshot) -> Bool {
        guard let directory = WidgetSnapshotStore.directoryURL else {
            return false
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try WidgetSnapshotStore.encoder.encode(snapshot)
            try data.write(to: directory.appendingPathComponent(fileName), options: .atomic)
        } catch {
            return false
        }
        return true
    }
}

/// "Notify me when my internet is slow": on by default (apple/DELAY.md §13
/// decision 3), in the App Group defaults so the extension reads it. The
/// key keeps the name it was first saved under, so nobody's choice is lost.
/// In the extension it gates only the notification (TransportDelayNotice),
/// not the dwell.
enum TransportDelayLiveActivitySetting {

    static let key = "network.ur.transport-delay.live-activity"
    static let darwinNotificationName = "network.ur.transport-delay.live-activity-setting"

    /// Nil when this build was not granted the group: the setting is then
    /// this process's alone, at its default.
    static var defaults: UserDefaults? {
        UserDefaults(suiteName: DiagnosticsLogContract.appGroupIdentifier)
    }

    static func isEnabled(in defaults: UserDefaults? = TransportDelayLiveActivitySetting.defaults) -> Bool {
        guard let value = defaults?.object(forKey: key) as? Bool else {
            return true
        }
        return value
    }

    static func setEnabled(_ enabled: Bool, in defaults: UserDefaults? = TransportDelayLiveActivitySetting.defaults) {
        defaults?.set(enabled, forKey: key)
        post()
    }

    private static func post() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(darwinNotificationName as CFString),
            nil, nil, true
        )
    }
}
