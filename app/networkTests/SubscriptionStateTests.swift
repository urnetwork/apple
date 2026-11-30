//
//  SubscriptionStateTests.swift
//  networkTests
//
//  The subscription state the plan cards and the trial reminder show (owner
//  2026-11-30). The sdk decides the notice, the trial's status line and the
//  reminder plan; the app words them by key, with {date} and {price} in the
//  reader's locale, and applies the reminder plan at start, on every change
//  and when the switch changes (TrialReminderScheduler). That is safe at
//  start because the sdk leaves the reminder as it is until the trial is
//  known (TrialKnown): a cancel then dropped a reminder that had already
//  shown, and the sdk's catch-up showed it again.
//
//  No device and no notification center: gomobile values, the sdk's own
//  rules, a recording poster and a private defaults suite.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Records what the scheduler asks of the notification center, and answers
/// each schedule at once, or when the test says.
private final class RecordingPoster: TrialReminderPosting {
    /// Notifications are allowed.
    var allowed = true
    /// Schedules wait for answerHeld.
    var holdsAnswers = false
    private(set) var canceledIds: [String] = []
    private(set) var scheduledIds: [String] = []
    private var heldAnswers: [@Sendable @MainActor (Bool) -> Void] = []

    func cancel(_ id: String) {
        canceledIds.append(id)
    }

    func schedule(_ reminder: TrialReminder, done: @escaping @Sendable @MainActor (Bool) -> Void) {
        scheduledIds.append(reminder.id)
        if holdsAnswers {
            heldAnswers.append(done)
        } else {
            let allowed = self.allowed
            // the scheduler asks on the main actor, where the tests run
            MainActor.assumeIsolated {
                done(allowed)
            }
        }
    }

    @MainActor
    func answerHeld() {
        let answers = heldAnswers
        heldAnswers = []
        for answer in answers {
            answer(allowed)
        }
    }
}

/// The plans the fake tracker answers, and what it was asked.
@MainActor
private final class Plans {
    var next: TrialReminderPlan = .unchanged
    private(set) var asked: [(enabled: Bool, scheduledReminderId: String)] = []

    func plan(_ enabled: Bool, _ scheduledReminderId: String) -> TrialReminderPlan {
        asked.append((enabled: enabled, scheduledReminderId: scheduledReminderId))
        return next
    }
}

@MainActor
struct SubscriptionStateTests {

    /// 2026-12-12T12:00:00Z
    private static let endTimeMillis: Int64 = 1_797_076_800_000
    /// two days before it
    private static let fireTimeMillis: Int64 = 1_796_904_000_000
    /// two weeks before it
    private static let nowMillis: Int64 = 1_795_867_200_000

    private static let trial = TrialStatus(
        store: "stripe",
        cadence: "yearly",
        endTimeMillis: endTimeMillis,
        renews: true,
        hasPrice: true,
        priceAmountMicros: 39_990_000,
        priceCurrency: "USD",
        messageKey: SdkTrialStatusMessageThenYearly
    )

    private static let reminder = TrialReminder(
        id: "trial-0000000000000001",
        fireTimeMillis: fireTimeMillis,
        trial: trial,
        titleKey: SdkTrialReminderTitle,
        bodyKey: SdkTrialReminderBodyYearly
    )

    private static func schedule(_ reminder: TrialReminder, cancelId: String = "") -> TrialReminderPlan {
        TrialReminderPlan(action: SdkTrialReminderActionSchedule, reminder: reminder, cancelId: cancelId)
    }

    private static func cancel(_ id: String) -> TrialReminderPlan {
        TrialReminderPlan(action: SdkTrialReminderActionCancel, reminder: nil, cancelId: id)
    }

    /// A balance that shows a Stripe plan.
    private static func planBalance() -> SdkSubscriptionBalanceResult {
        let plan = SdkSubscription()
        plan.store = "stripe"
        plan.plan = "supporter"
        let balance = SdkSubscriptionBalanceResult()
        balance.currentSubscription = plan
        return balance
    }

    /// The details of a yearly Stripe plan in its free trial, which renews at
    /// 39.99 USD on 2026-12-12.
    private static func trialDetails() -> SdkSubscriptionDetailsResult {
        let price = SdkSubscriptionPrice()
        price.amountMicros = 39_990_000
        price.currency = "usd"
        let trial = SdkSubscriptionTrial()
        trial.endTime = "2026-12-12T12:00:00Z"
        trial.price = price
        let detail = SdkSubscriptionDetail()
        detail.store = "stripe"
        detail.plan = "supporter"
        detail.cadence = "yearly"
        detail.autoRenew = true
        detail.autoRenewKnown = true
        detail.trial = trial
        let details = SdkSubscriptionDetailsResult()
        details.subscriptions = SdkNewSubscriptionDetailList()
        details.subscriptions?.add(detail)
        return details
    }

    /// A defaults suite of the test's own, empty, and its removal.
    private static func defaults(_ name: String) -> (UserDefaults, () -> Void) {
        let suite = "SubscriptionStateTests.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, { defaults.removePersistentDomain(forName: suite) })
    }

    private static func scheduler(_ plans: Plans, _ poster: RecordingPoster, _ defaults: UserDefaults) -> TrialReminderScheduler {
        TrialReminderScheduler(
            makePlan: { enabled, scheduledReminderId in
                plans.plan(enabled, scheduledReminderId)
            },
            poster: poster,
            defaults: defaults
        )
    }

    // MARK: the reminder plan

    /// What makes applying at start safe: until the trial is known the sdk
    /// leaves the reminder as it is. Before the first balance, and with a
    /// plan whose details are not read yet; a switch turned off still
    /// cancels, and a balance with no plan is known.
    @Test func theSdkLeavesTheReminderUntilTheTrialIsKnown() {
        let start = TrialReminderPlan(SdkTrialReminderPlanFor(SdkSubscriptionState(), true, Self.reminder.id, Self.nowMillis))
        #expect(start == .unchanged)

        let unread = SdkSubscriptionStateFor(Self.planBalance(), nil, false, Self.nowMillis)
        #expect(unread?.trialKnown == false)
        #expect(TrialReminderPlan(SdkTrialReminderPlanFor(unread, true, Self.reminder.id, Self.nowMillis)) == .unchanged)
        #expect(TrialReminderPlan(SdkTrialReminderPlanFor(unread, false, Self.reminder.id, Self.nowMillis)) == Self.cancel(Self.reminder.id))

        // no plan: no trial, so no charge is coming
        let noPlan = SdkSubscriptionStateFor(SdkSubscriptionBalanceResult(), nil, false, Self.nowMillis)
        #expect(noPlan?.trialKnown == true)
        #expect(TrialReminderPlan(SdkTrialReminderPlanFor(noPlan, true, Self.reminder.id, Self.nowMillis)) == Self.cancel(Self.reminder.id))
    }

    /// At start the scheduler applies the sdk's plan for the state the
    /// tracker starts with: a reminder that showed stays scheduled, and is
    /// not shown again.
    @Test func atStartAReminderThatShowedStays() {
        let (defaults, remove) = Self.defaults("start")
        defer { remove() }
        TrialReminderSetting.setScheduledReminderId(Self.reminder.id, in: defaults)
        let poster = RecordingPoster()
        let scheduler = TrialReminderScheduler(
            makePlan: { enabled, scheduledReminderId in
                TrialReminderPlan(SdkTrialReminderPlanFor(SdkSubscriptionState(), enabled, scheduledReminderId, Self.nowMillis))
            },
            poster: poster,
            defaults: defaults
        )

        scheduler.apply()
        #expect(poster.canceledIds.isEmpty)
        #expect(poster.scheduledIds.isEmpty)
        #expect(TrialReminderSetting.scheduledReminderId(in: defaults) == Self.reminder.id)
    }

    @Test func aScheduleIsPostedAndItsIdKept() {
        let (defaults, remove) = Self.defaults("schedule")
        defer { remove() }
        let plans = Plans()
        plans.next = Self.schedule(Self.reminder)
        let poster = RecordingPoster()

        Self.scheduler(plans, poster, defaults).apply()
        // asked with the switch on by default, and nothing scheduled yet
        #expect(plans.asked.first?.enabled == true)
        #expect(plans.asked.first?.scheduledReminderId == "")
        #expect(poster.scheduledIds == [Self.reminder.id])
        #expect(poster.canceledIds.isEmpty)
        #expect(TrialReminderSetting.scheduledReminderId(in: defaults) == Self.reminder.id)
    }

    @Test func aMovedReminderCancelsTheOldOneFirst() {
        let (defaults, remove) = Self.defaults("moved")
        defer { remove() }
        TrialReminderSetting.setScheduledReminderId("trial-old", in: defaults)
        let plans = Plans()
        plans.next = Self.schedule(Self.reminder, cancelId: "trial-old")
        let poster = RecordingPoster()

        Self.scheduler(plans, poster, defaults).apply()
        #expect(plans.asked.first?.scheduledReminderId == "trial-old")
        #expect(poster.canceledIds == ["trial-old"])
        #expect(poster.scheduledIds == [Self.reminder.id])
        #expect(TrialReminderSetting.scheduledReminderId(in: defaults) == Self.reminder.id)
    }

    @Test func aCancelForgetsTheId() {
        let (defaults, remove) = Self.defaults("cancel")
        defer { remove() }
        TrialReminderSetting.setScheduledReminderId(Self.reminder.id, in: defaults)
        let plans = Plans()
        // converted, cancelled or refunded
        plans.next = Self.cancel(Self.reminder.id)
        let poster = RecordingPoster()

        Self.scheduler(plans, poster, defaults).apply()
        #expect(poster.canceledIds == [Self.reminder.id])
        #expect(poster.scheduledIds.isEmpty)
        #expect(TrialReminderSetting.scheduledReminderId(in: defaults) == "")
    }

    @Test func withoutPermissionNoIdIsKeptAndTheNextPlanTriesAgain() {
        let (defaults, remove) = Self.defaults("permission")
        defer { remove() }
        let plans = Plans()
        plans.next = Self.schedule(Self.reminder)
        let poster = RecordingPoster()
        poster.allowed = false
        let scheduler = Self.scheduler(plans, poster, defaults)

        scheduler.apply()
        #expect(poster.scheduledIds == [Self.reminder.id])
        #expect(TrialReminderSetting.scheduledReminderId(in: defaults) == "")

        // allowed from Settings later: the next plan schedules it
        poster.allowed = true
        scheduler.apply()
        #expect(poster.scheduledIds == [Self.reminder.id, Self.reminder.id])
        #expect(TrialReminderSetting.scheduledReminderId(in: defaults) == Self.reminder.id)
    }

    @Test func theSwitchIsOnByDefaultAndTheSdkHearsItOff() {
        let (defaults, remove) = Self.defaults("switch")
        defer { remove() }
        #expect(TrialReminderSetting.isEnabled(in: defaults))
        #expect(TrialReminderSetting.scheduledReminderId(in: defaults) == "")

        TrialReminderSetting.setScheduledReminderId(Self.reminder.id, in: defaults)
        TrialReminderSetting.setEnabled(false, in: defaults)
        #expect(!TrialReminderSetting.isEnabled(in: defaults))
        let plans = Plans()
        plans.next = Self.cancel(Self.reminder.id)
        let poster = RecordingPoster()

        Self.scheduler(plans, poster, defaults).apply()
        #expect(plans.asked.first?.enabled == false)
        #expect(poster.canceledIds == [Self.reminder.id])
        #expect(TrialReminderSetting.scheduledReminderId(in: defaults) == "")
    }

    @Test func anApplyWhileSchedulingRunsAfterItAgainstTheKeptId() {
        let (defaults, remove) = Self.defaults("serial")
        defer { remove() }
        let plans = Plans()
        plans.next = Self.schedule(Self.reminder)
        let poster = RecordingPoster()
        poster.holdsAnswers = true
        let scheduler = Self.scheduler(plans, poster, defaults)

        scheduler.apply()
        // a change while the schedule is being added waits for its answer
        scheduler.apply()
        #expect(plans.asked.count == 1)

        plans.next = .unchanged
        poster.answerHeld()
        #expect(TrialReminderSetting.scheduledReminderId(in: defaults) == Self.reminder.id)
        #expect(plans.asked.count == 2)
        #expect(plans.asked.last?.scheduledReminderId == Self.reminder.id)
        #expect(poster.scheduledIds == [Self.reminder.id])
    }

    // MARK: the sdk's values

    @Test func theSdksTrialAndReminderComeThrough() throws {
        let sdkState = SdkSubscriptionStateFor(Self.planBalance(), Self.trialDetails(), false, Self.nowMillis)
        #expect(sdkState?.trialKnown == true)
        let state = SubscriptionState(sdkState)
        #expect(state.paymentPastDue == nil)
        #expect(state.trial == Self.trial)

        let plan = TrialReminderPlan(SdkTrialReminderPlanFor(sdkState, true, "", Self.nowMillis))
        #expect(plan.action == SdkTrialReminderActionSchedule)
        #expect(plan.cancelId == "")
        let reminder = try #require(plan.reminder)
        #expect(!reminder.id.isEmpty)
        #expect(reminder.fireTimeMillis == Self.fireTimeMillis)
        #expect(reminder.trial == Self.trial)
        #expect(reminder.titleKey == SdkTrialReminderTitle)
        #expect(reminder.bodyKey == SdkTrialReminderBodyYearly)

        // scheduled: nothing more
        #expect(TrialReminderPlan(SdkTrialReminderPlanFor(sdkState, true, reminder.id, Self.nowMillis)) == .unchanged)

        // without a plan there is no trial, whatever the details say
        #expect(SubscriptionState(SdkSubscriptionStateFor(SdkSubscriptionBalanceResult(), Self.trialDetails(), false, Self.nowMillis)) == SubscriptionState())
        #expect(SubscriptionState(nil) == SubscriptionState())
        #expect(TrialReminderPlan(nil) == .unchanged)
    }

    // MARK: the words

    @Test func theDateAndThePriceAreInTheReadersLocale() throws {
        let english = Locale(identifier: "en_US")
        let utc = try #require(TimeZone(identifier: "UTC"))
        #expect(SubscriptionStateText.date(Self.endTimeMillis, locale: english, timeZone: utc) == "Dec 12, 2026")
        #expect(SubscriptionStateText.price(amountMicros: 39_990_000, currency: "USD", locale: english) == "$39.99")
        #expect(SubscriptionStateText.price(amountMicros: 4_990_000, currency: "USD", locale: english) == "$4.99")
    }

    @Test func theStatusLineIsTheWordsOfItsKey() {
        let date = SubscriptionStateText.date(Self.endTimeMillis)
        let price = SubscriptionStateText.price(amountMicros: 39_990_000, currency: "USD")
        var trial = Self.trial
        #expect(SubscriptionStateText.trialLine(trial) == String(localized: "Free trial ends \(date). Then \(price) per year."))
        trial.messageKey = SdkTrialStatusMessageThenMonthly
        #expect(SubscriptionStateText.trialLine(trial) == String(localized: "Free trial ends \(date). Then \(price) per month."))
        trial.messageKey = SdkTrialStatusMessageRenews
        #expect(SubscriptionStateText.trialLine(trial) == String(localized: "Free trial ends \(date). Your plan renews then."))
        trial.messageKey = SdkTrialStatusMessageNoRenew
        #expect(SubscriptionStateText.trialLine(trial) == String(localized: "Free trial ends \(date). It won't renew, so you won't be charged."))
        // a key this app has no words for shows nothing
        trial.messageKey = "trial_status_later"
        #expect(SubscriptionStateText.trialLine(trial) == nil)
        // nor does a price key without the price, rather than a wrong one
        trial.messageKey = SdkTrialStatusMessageThenYearly
        trial.hasPrice = false
        #expect(SubscriptionStateText.trialLine(trial) == nil)
    }

    @Test func theReminderNamesTheDateAndThePrice() {
        let date = SubscriptionStateText.date(Self.endTimeMillis)
        let price = SubscriptionStateText.price(amountMicros: 39_990_000, currency: "USD")
        var reminder = Self.reminder
        #expect(SubscriptionStateText.reminderTitle(reminder) == String(localized: "Your free trial ends \(date)"))
        #expect(SubscriptionStateText.reminderBody(reminder) == String(localized: "UR Pro then renews at \(price) per year. You can cancel anytime before then."))
        reminder.bodyKey = SdkTrialReminderBodyMonthly
        #expect(SubscriptionStateText.reminderBody(reminder) == String(localized: "UR Pro then renews at \(price) per month. You can cancel anytime before then."))
        reminder.bodyKey = SdkTrialReminderBody
        #expect(SubscriptionStateText.reminderBody(reminder) == String(localized: "UR Pro renews then. You can cancel anytime before then."))
        reminder.bodyKey = "trial_reminder_body_later"
        #expect(SubscriptionStateText.reminderBody(reminder) == nil)
    }

    // MARK: the copy

    /// The localizations store's sources (trial_status_*, trial_reminder_*,
    /// settings_trial_reminder*): the keys the Swift literals make.
    private static let copy = [
        "Free trial ends %@. Then %@ per year.",
        "Free trial ends %@. Then %@ per month.",
        "Free trial ends %@. Your plan renews then.",
        "Free trial ends %@. It won't renew, so you won't be charged.",
        "Your free trial ends %@",
        "UR Pro then renews at %@ per year. You can cancel anytime before then.",
        "UR Pro then renews at %@ per month. You can cancel anytime before then.",
        "UR Pro renews then. You can cancel anytime before then.",
        "Trial reminder",
        "Notify me 2 days before my free trial ends",
    ]

    // …/apple/app/networkTests/SubscriptionStateTests.swift -> …/apple/app/network
    private static let network = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("network")

    @Test func theCopyIsTranslatedIntoEveryLanguage() throws {
        let data = try Data(contentsOf: Self.network.appendingPathComponent("Shared/Resources/Localizable.xcstrings"))
        let catalog = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: Any])
        var locales = Set<String>()
        for case let entry as [String: Any] in strings.values {
            if let localizations = entry["localizations"] as? [String: Any] {
                locales.formUnion(localizations.keys)
            }
        }
        #expect(locales.contains("zh-Hans"))

        for key in Self.copy {
            let entry = try #require(strings[key] as? [String: Any], "\(key.debugDescription) is not in the catalog")
            #expect(entry["extractionState"] as? String != "stale", "\(key.debugDescription) is stale")
            let translations = try #require(entry["localizations"] as? [String: Any])
            for locale in locales.sorted() where locale != "en" {
                let unit = (translations[locale] as? [String: Any])?["stringUnit"] as? [String: Any]
                let value = unit?["value"] as? String
                #expect(value?.isEmpty == false, "\(key.debugDescription) has no \(locale)")
                #expect(value != key, "\(key.debugDescription): \(locale) is English")
            }
        }
    }
}
