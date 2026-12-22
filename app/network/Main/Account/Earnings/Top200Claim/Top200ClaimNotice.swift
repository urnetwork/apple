//
//  Top200ClaimNotice.swift
//  URnetwork
//
//  The claim's one local notification: when it can next go on with this device
//  (sdk SnFleetClaimSnapshot RemindAtMillis). The system shows it at that
//  moment, the app closed or not; in front, the app goes on by itself and shows
//  nothing (AppNotificationDelegate). One identifier, so a new moment replaces
//  the old one. A tap opens the Top 200 screen.
//

import Foundation
import UserNotifications
import URnetworkSdk

/// A tap on the claim's notification, held until a window's tab view takes it,
/// so a cold launch from it lands on the Top 200 screen too.
@MainActor
final class Top200ClaimReminderTaps: ObservableObject {

    static let shared = Top200ClaimReminderTaps()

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

/// The notification center's calls the notice makes, so its order is tested
/// without one. The answers come on any thread.
protocol Top200ClaimNoticeCenter {
    /// Whether a notification may be posted, asking the user when they were
    /// never asked.
    func allowed(_ answer: @escaping @Sendable (Bool) -> Void)
    func add(_ request: UNNotificationRequest, _ added: @escaping @Sendable (Bool) -> Void)
    func removePending(_ identifier: String)
    func removeDelivered(_ identifier: String)
}

struct SystemTop200ClaimNoticeCenter: Top200ClaimNoticeCenter {

    func allowed(_ answer: @escaping @Sendable (Bool) -> Void) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    answer(granted)
                }
            case .denied:
                answer(false)
            default:
                answer(true)
            }
        }
    }

    func add(_ request: UNNotificationRequest, _ added: @escaping @Sendable (Bool) -> Void) {
        UNUserNotificationCenter.current().add(request) { error in
            added(error == nil)
        }
    }

    func removePending(_ identifier: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }

    func removeDelivered(_ identifier: String) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
    }
}

/// Keeps the posted notification what the newest snapshot says. Permission is
/// asked for with the first moment to remind of, never before. Without it, or
/// when a post fails, the next snapshot tries again.
@MainActor
final class Top200ClaimNotice {

    // read by the notification delegate, off the main actor
    nonisolated static let identifier = "network.ur.top200-claim"

    private let center: Top200ClaimNoticeCenter
    private let nowMillis: () -> Int64

    /// the moment last asked for, 0 for none; nil until the first answer
    private var atMillis: Int64?
    /// `atMillis` is posted, or was past, so nothing is left to do for it
    private var settled = false
    private var posting = false
    // each change advances it, so an answer for an earlier moment posts nothing
    private var generation = 0

    init(
        center: Top200ClaimNoticeCenter = SystemTop200ClaimNoticeCenter(),
        nowMillis: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
    ) {
        self.center = center
        self.nowMillis = nowMillis
    }

    /// What a snapshot says: not known leaves what is posted alone, 0 takes it
    /// back, and a moment is posted in place of any earlier one.
    func follow(known: Bool, atMillis: Int64) {
        guard known else {
            return
        }
        guard atMillis != 0 else {
            takeBack()
            return
        }
        if atMillis == self.atMillis, settled || posting {
            return
        }
        generation += 1
        self.atMillis = atMillis
        guard nowMillis() < atMillis else {
            // this launch's first answer names a moment the system has shown
            // already: it isn't shown twice, and no other one stays scheduled
            settled = true
            posting = false
            center.removePending(Self.identifier)
            return
        }
        settled = false
        posting = true
        let generation = self.generation
        center.allowed { [weak self] allowed in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.post(allowed: allowed, generation: generation)
                }
            }
        }
    }

    /// The claim needs no reminder, or its account signed out.
    func takeBack() {
        guard atMillis != 0 else {
            return
        }
        generation += 1
        atMillis = 0
        settled = true
        posting = false
        center.removePending(Self.identifier)
        center.removeDelivered(Self.identifier)
    }

    // The add is handed over here, on the main actor, right after the check: a
    // take-back that comes later reaches the center later.
    private func post(allowed: Bool, generation: Int) {
        guard generation == self.generation, let atMillis else {
            return
        }
        guard allowed,
              let title = Top200ClaimText.text(SdkSnFleetClaimReminderTitleId),
              let body = Top200ClaimText.text(SdkSnFleetClaimReminderBodyId) else {
            posting = false
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let delay = max(1, TimeInterval(atMillis - nowMillis()) / 1000)
        let request = UNNotificationRequest(
            identifier: Self.identifier,
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        )
        // one shown for an earlier moment is out of date
        center.removeDelivered(Self.identifier)
        center.add(request) { [weak self] added in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, generation == self.generation else {
                        return
                    }
                    self.posting = false
                    self.settled = added
                }
            }
        }
    }
}
