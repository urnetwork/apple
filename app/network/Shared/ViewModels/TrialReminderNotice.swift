//
//  TrialReminderNotice.swift
//  URnetwork
//
//  The trial reminder (owner 2026-11-30): a local notification 2 days before
//  a free trial ends, with the date and the price, while the Settings switch
//  "Trial reminder" is on (on by default). The sdk's tracker plans it
//  (SubscriptionStateTracker.trialReminderPlan: schedule, move, cancel or
//  leave it, and when it fires); this file applies the plan to the
//  notification center and keeps the id of the reminder scheduled last, which
//  the next plan is made against. Never a push: the notification is
//  scheduled on the device.
//
//  The app asks for notification permission only from Settings, so this
//  never prompts: without permission no reminder is scheduled, quietly, and
//  the next plan tries again. The reminder shows while the app is in front
//  too, since it fires once (AppNotificationDelegate), and a tap opens the
//  Account screen, whose plan card shows the trial (TrialReminderTaps).
//
//  A reminder stays scheduled across a sign-out, since the store still
//  charges the account then. Deleting the account cancels its subscription,
//  and the reminder is withdrawn with it (withdraw).
//

import Foundation
import URnetworkSdk
import UserNotifications

/// The switch (on unless the user turned it off) and the id of the reminder
/// scheduled last ("" for none), in this app's defaults.
enum TrialReminderSetting {

    static let enabledKey = "network.ur.trial-reminder.enabled"
    static let scheduledReminderIdKey = "network.ur.trial-reminder.scheduled-id"

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    static func setEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: enabledKey)
    }

    static func scheduledReminderId(in defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: scheduledReminderIdKey) ?? ""
    }

    static func setScheduledReminderId(_ id: String, in defaults: UserDefaults = .standard) {
        defaults.set(id, forKey: scheduledReminderIdKey)
    }
}

/// The switch as Settings shows it (TrialReminderToggle). Each session's view
/// model applies the reminder plan when it changes. Main thread only.
final class TrialReminderPreference: ObservableObject {

    static let shared = TrialReminderPreference()

    @Published private(set) var enabled: Bool

    private init() {
        enabled = TrialReminderSetting.isEnabled()
    }

    /// Saved before it publishes, so a plan made on the change reads it.
    func setEnabled(_ enabled: Bool) {
        guard enabled != self.enabled else {
            return
        }
        TrialReminderSetting.setEnabled(enabled)
        self.enabled = enabled
    }
}

/// Where the reminder is posted (a protocol so tests see what would be).
protocol TrialReminderPosting {
    /// Removes the reminder `id`, scheduled or shown.
    func cancel(_ id: String)
    /// Schedules `reminder` when notifications are allowed, and answers on
    /// the main actor whether it was scheduled.
    func schedule(_ reminder: TrialReminder, done: @escaping @Sendable @MainActor (Bool) -> Void)
}

/// The reminder in the notification center: titled by the sdk's title key
/// with the trial's end, the body by its body key with the price.
struct TrialReminderNotice: TrialReminderPosting {

    /// Marks the reminder's notifications, whose ids are the sdk's.
    static let category = "network.ur.trial-reminder"

    static func isReminder(_ notification: UNNotification) -> Bool {
        notification.request.content.categoryIdentifier == category
    }

    /// The account is gone, and its subscription with it: the reminder goes.
    static func withdraw(defaults: UserDefaults = .standard) {
        let id = TrialReminderSetting.scheduledReminderId(in: defaults)
        if !id.isEmpty {
            TrialReminderNotice().cancel(id)
        }
        TrialReminderSetting.setScheduledReminderId("", in: defaults)
    }

    func cancel(_ id: String) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    func schedule(_ reminder: TrialReminder, done: @escaping @Sendable @MainActor (Bool) -> Void) {
        let answer: @Sendable (Bool) -> Void = { scheduled in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    done(scheduled)
                }
            }
        }
        guard let title = SubscriptionStateText.reminderTitle(reminder),
              let body = SubscriptionStateText.reminderBody(reminder) else {
            // keys this app has no words for: nothing to show
            answer(false)
            return
        }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional:
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.categoryIdentifier = Self.category
                let fireTime = Date(timeIntervalSince1970: TimeInterval(reminder.fireTimeMillis) / 1000)
                // a trigger's interval must be positive: a time already
                // passed shows at once
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, fireTime.timeIntervalSinceNow), repeats: false)
                // the same id replaces rather than stacks
                let request = UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)
                center.add(request) { error in
                    if let error {
                        print("[TrialReminderNotice]schedule failed: \(error.localizedDescription)")
                    }
                    answer(error == nil)
                }
            default:
                answer(false)
            }
        }
    }
}

/// Applies the tracker's reminder plan to the notification and keeps the
/// scheduled id: at start, on each change of the state, and when the switch
/// changes. One for each SubscriptionBalanceViewModel, so on macOS one per
/// window; they agree through the persisted id.
///
/// Applying at start is safe: until the tracker has read the trial (the sdk's
/// TrialKnown: the balance shows no plan, or the details are read too), its
/// plan leaves the reminder as it is. A plan that canceled then would drop a
/// reminder that had already shown, and the sdk's catch-up would show it
/// again once the details came.
///
/// One apply at a time: one asked for while a schedule is being added runs
/// when it answers, against the id it persisted. Main actor only.
@MainActor
final class TrialReminderScheduler {

    private let makePlan: @MainActor (_ enabled: Bool, _ scheduledReminderId: String) -> TrialReminderPlan
    private let poster: TrialReminderPosting
    private let defaults: UserDefaults

    /// A schedule is being added; its id is persisted when it answers.
    private var scheduling = false
    /// An apply asked for while scheduling.
    private var applyAgain = false

    /// `makePlan` is the tracker's plan for the switch and the scheduled id.
    init(
        makePlan: @escaping @MainActor (_ enabled: Bool, _ scheduledReminderId: String) -> TrialReminderPlan,
        poster: TrialReminderPosting = TrialReminderNotice(),
        defaults: UserDefaults = .standard
    ) {
        self.makePlan = makePlan
        self.poster = poster
        self.defaults = defaults
    }

    /// Applies the plan for the switch and the id scheduled last.
    func apply() {
        guard !scheduling else {
            applyAgain = true
            return
        }
        let plan = makePlan(
            TrialReminderSetting.isEnabled(in: defaults),
            TrialReminderSetting.scheduledReminderId(in: defaults)
        )
        if !plan.cancelId.isEmpty {
            poster.cancel(plan.cancelId)
            TrialReminderSetting.setScheduledReminderId("", in: defaults)
        }
        switch plan.action {
        case SdkTrialReminderActionSchedule:
            guard let reminder = plan.reminder else {
                return
            }
            scheduling = true
            poster.schedule(reminder) { [weak self] scheduled in
                self?.scheduleAnswered(id: reminder.id, scheduled: scheduled)
            }
        case SdkTrialReminderActionCancel:
            TrialReminderSetting.setScheduledReminderId("", in: defaults)
        default:
            // none: the scheduled reminder, or none, is right
            break
        }
    }

    /// Not scheduled (no permission, or the center refused it): no id is
    /// kept, so the next plan schedules it again.
    private func scheduleAnswered(id: String, scheduled: Bool) {
        if scheduled {
            TrialReminderSetting.setScheduledReminderId(id, in: defaults)
        }
        scheduling = false
        if applyAgain {
            applyAgain = false
            apply()
        }
    }
}

/// A tap on the trial reminder, held until a tab view takes it
/// (MainTabView, MainNavigationSplitView), so a cold launch from the
/// notification lands on the Account screen too.
@MainActor
final class TrialReminderTaps: ObservableObject {

    static let shared = TrialReminderTaps()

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
