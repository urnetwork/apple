//
//  SubscriptionState.swift
//  URnetwork
//
//  What the plan cards show about the subscription, and the trial reminder
//  (owner 2026-11-30): the sdk's SubscriptionStateTracker decides all of it,
//  the same on every platform, and this app only feeds it, shows it and
//  schedules from it.
//
//  - The payment failed notice (PaymentPastDue, PaymentPastDueNotice), while
//    a store retries a payment that did not go through: a free trial's first
//    charge or a renewal.
//  - The other-plan notice (OtherPlan, OtherPlanNotice), after a crypto
//    payment arrived beside another plan: its renewal is off, or the user
//    still has to cancel it.
//  - The button that sells Pro beside the plan (BuyProOffer), on the Account
//    screen, and the line under a plan's button on the plans.
//  - The request to a guest that has paid to add a sign-in, and the question
//    before it signs out (GuestPaidSignIn).
//  - The free trial's status line (TrialStatusLine), while the network is in
//    a store's free trial: when it ends, and what the store charges then per
//    period, or that it won't renew.
//  - The trial reminder (TrialReminderScheduler), a local notification 2 days
//    before the trial ends while the Settings switch is on.
//
//  The tracker lives with the signed-in session's SubscriptionBalanceViewModel,
//  which feeds it every balance it reads. The tracker reads GET
//  /subscription/details itself when due. Which notice, which words and when
//  the reminder fires are the sdk's (its MessageKey, TitleKey and BodyKey, and
//  its reminder plan); this file holds the words for its keys, with the date
//  and the price formatted in the reader's locale.
//

import Foundation
import URnetworkSdk

/// The free trial's status (the sdk's TrialStatus).
struct TrialStatus: Equatable {
    /// stripe | apple | google
    var store: String
    /// yearly | monthly | "" when the store did not say
    var cadence: String
    /// When the free period ends, unix milliseconds.
    var endTimeMillis: Int64
    /// The store charges at the end.
    var renews: Bool
    /// `priceAmountMicros` of `priceCurrency` (ISO 4217) is what the store
    /// charges then.
    var hasPrice: Bool
    var priceAmountMicros: Int64
    var priceCurrency: String
    /// The status line's key (SdkTrialStatusMessage*).
    var messageKey: String
}

extension TrialStatus {

    /// The sdk's value; nil for none.
    init?(_ trial: SdkTrialStatus?) {
        guard let trial else {
            return nil
        }
        self.init(
            store: trial.store,
            cadence: trial.cadence,
            endTimeMillis: trial.endTimeMillis,
            renews: trial.renews,
            hasPrice: trial.hasPrice,
            priceAmountMicros: trial.priceAmountMicros,
            priceCurrency: trial.priceCurrency,
            messageKey: trial.messageKey
        )
    }
}

/// What the plan cards show about the subscription (the sdk's
/// SubscriptionState). Each part is nil when it has nothing to show.
struct SubscriptionState: Equatable {
    /// The sdk's PaymentFailed notice.
    var paymentPastDue: PaymentPastDue? = nil
    /// The sdk's OtherPlan notice; nil too once the user closed it.
    var otherPlan: OtherPlan? = nil
    var trial: TrialStatus? = nil
    /// When a guest is asked to add a sign-in (SdkGuestSignIn*): before a
    /// payment, or now, after one; "" for not now.
    var guestSignIn: String = ""
}

extension SubscriptionState {

    /// The sdk's value; nil is the state with nothing to show.
    init(_ state: SdkSubscriptionState?) {
        self.init(
            paymentPastDue: PaymentPastDue(state?.paymentFailed),
            otherPlan: OtherPlan(state?.otherPlan),
            trial: TrialStatus(state?.trial),
            guestSignIn: state?.guestSignIn ?? ""
        )
    }
}

/// The trial reminder the sdk plans: a local notification.
struct TrialReminder: Equatable {
    /// The notification's identifier. A new id is a new notification.
    var id: String
    /// When it shows, unix milliseconds.
    var fireTimeMillis: Int64
    /// The trial it reminds of, for the date and the price.
    var trial: TrialStatus
    /// The keys of the title, with {date}, and of the body (SdkTrialReminder*).
    var titleKey: String
    var bodyKey: String
}

extension TrialReminder {

    /// The sdk's value; nil for none, or without its trial.
    init?(_ reminder: SdkTrialReminder?) {
        guard let reminder, let trial = TrialStatus(reminder.trial) else {
            return nil
        }
        self.init(
            id: reminder.id_,
            fireTimeMillis: reminder.fireTimeMillis,
            trial: trial,
            titleKey: reminder.titleKey,
            bodyKey: reminder.bodyKey
        )
    }
}

/// What the app does with its trial reminder now (the sdk's TrialReminderPlan).
struct TrialReminderPlan: Equatable {
    /// SdkTrialReminderAction*: none, schedule `reminder`, or cancel.
    var action: String
    /// Set for schedule.
    var reminder: TrialReminder?
    /// The reminder to cancel first; "" for none.
    var cancelId: String

    /// Action none: the scheduled reminder, or none, is right.
    static let unchanged = TrialReminderPlan(action: SdkTrialReminderActionNone, reminder: nil, cancelId: "")
}

extension TrialReminderPlan {

    /// The sdk's value; nil is unchanged.
    init(_ plan: SdkTrialReminderPlan?) {
        guard let plan else {
            self = .unchanged
            return
        }
        self.init(
            action: plan.action,
            reminder: TrialReminder(plan.reminder),
            cancelId: plan.cancelId
        )
    }
}

// MARK: - the words

/// The words for the sdk's keys. {date} is a day in the reader's locale, the
/// date alone in medium style; {price} is the amount in its currency, in the
/// reader's locale. A key this app has no words for shows nothing, except the
/// payment failed notice, which falls back to the renewal's words.
enum SubscriptionStateText {

    /// {date}: "Dec 12, 2026" in English.
    static func date(_ millis: Int64, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        formatter.locale = locale
        formatter.timeZone = timeZone
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(millis) / 1000))
    }

    /// {price}: millionths of the currency's unit, exactly ("$39.99" for
    /// 39990000 USD in English).
    static func price(amountMicros: Int64, currency: String, locale: Locale = .current) -> String {
        let amount = Decimal(amountMicros) / Decimal(1_000_000)
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        formatter.locale = locale
        return formatter.string(from: NSDecimalNumber(decimal: amount)) ?? "\(amount) \(currency)"
    }

    /// The trial's {price}; nil when the store did not give one.
    private static func price(_ trial: TrialStatus) -> String? {
        guard trial.hasPrice else {
            return nil
        }
        return price(amountMicros: trial.priceAmountMicros, currency: trial.priceCurrency)
    }

    /// The status line.
    static func trialLine(_ trial: TrialStatus) -> String? {
        let date = Self.date(trial.endTimeMillis)
        switch trial.messageKey {
        case SdkTrialStatusMessageThenYearly:
            guard let price = Self.price(trial) else {
                return nil
            }
            return String(localized: "Free trial ends \(date). Then \(price) per year.")
        case SdkTrialStatusMessageThenMonthly:
            guard let price = Self.price(trial) else {
                return nil
            }
            return String(localized: "Free trial ends \(date). Then \(price) per month.")
        case SdkTrialStatusMessageRenews:
            return String(localized: "Free trial ends \(date). Your plan renews then.")
        case SdkTrialStatusMessageNoRenew:
            return String(localized: "Free trial ends \(date). It won't renew, so you won't be charged.")
        default:
            return nil
        }
    }

    /// The payment failed notice's message: a free trial's first charge, or a
    /// renewal. An App Store build says what happened alone, and asks for no
    /// payment that isn't the store's.
    static func paymentFailedMessage(_ pastDue: PaymentPastDue, distribution: BillingDistribution = .current) -> String {
        guard distribution.leadsToOtherBilling else {
            return String(localized: "Your payment didn't go through")
        }
        switch pastDue.messageKey {
        case SdkPaymentFailedMessageFirstCharge:
            return String(localized: "Your free trial has ended, but the first payment didn't go through. Retry the payment to keep Pro.")
        default:
            return String(localized: "Your UR Pro payment didn't go through. Update your payment method to keep Pro.")
        }
    }

    /// The words of the button that sells Pro beside the plan.
    static func buyProLabel(_ labelKey: String) -> String? {
        switch labelKey {
        case SdkBuyProLabelGetPro:
            return String(localized: "Get Pro")
        case SdkBuyProLabelRenew:
            return String(localized: "Renew")
        case SdkBuyProLabelAddYear:
            return String(localized: "Add a year")
        case SdkBuyProLabelChangeToYearly:
            return String(localized: "Change to yearly")
        default:
            return nil
        }
    }

    /// The line under that button, or under the button that buys a plan; nil
    /// for none.
    static func buyProNote(_ noteKey: String) -> String? {
        switch noteKey {
        case SdkBuyProNoteNewYear:
            return String(localized: "Your new year starts when your current time ends.")
        case SdkBuyProNoteDifference:
            return String(localized: "You pay only the difference today.")
        case SdkBuyProNoteNewPlan:
            // on the plans, under the button that buys a month by card
            return String(localized: "Your new plan starts when your current time ends.")
        default:
            return nil
        }
    }

    /// The other-plan notice's message: its renewal is off, or it still renews
    /// at its store, a sentence per store; after a crypto payment, or after a
    /// card payment.
    static func otherPlanMessage(_ otherPlan: OtherPlan) -> String? {
        switch otherPlan.messageKey {
        case SdkOtherPlanMessageRenewalOff:
            return String(localized: "Your crypto payment arrived. We turned off the renewal of your other Pro plan, so you won't be charged for it again.")
        case SdkOtherPlanMessageRenewsApple:
            return String(localized: "You have two active payments for Pro. Your crypto payment arrived, but your App Store plan still renews. Cancel it so you aren't charged again.")
        case SdkOtherPlanMessageRenewsGoogle:
            return String(localized: "You have two active payments for Pro. Your crypto payment arrived, but your Google Play plan still renews. Cancel it so you aren't charged again.")
        case SdkOtherPlanMessageRenewsCard:
            return String(localized: "You have two active payments for Pro. Your crypto payment arrived, but your card plan still renews. Cancel it so you aren't charged again.")
        case SdkOtherPlanMessageRenewsGamma:
            return String(localized: "You have two active payments for Pro. Your crypto payment arrived, but your Gamma plan still renews. Cancel it so you aren't charged again.")
        case SdkOtherPlanCardMessageRenewalOff:
            return String(localized: "Your card payment arrived. We turned off the renewal of your other Pro plan, so you won't be charged for it again.")
        case SdkOtherPlanCardMessageRenewsApple:
            return String(localized: "You have two active payments for Pro. Your card payment arrived, but your App Store plan still renews. Cancel it so you aren't charged again.")
        case SdkOtherPlanCardMessageRenewsGoogle:
            return String(localized: "You have two active payments for Pro. Your card payment arrived, but your Google Play plan still renews. Cancel it so you aren't charged again.")
        case SdkOtherPlanCardMessageRenewsGamma:
            return String(localized: "You have two active payments for Pro. Your card payment arrived, but your Gamma plan still renews. Cancel it so you aren't charged again.")
        default:
            return nil
        }
    }

    /// The reminder's title, with the trial's end.
    static func reminderTitle(_ reminder: TrialReminder) -> String? {
        switch reminder.titleKey {
        case SdkTrialReminderTitle:
            let date = Self.date(reminder.trial.endTimeMillis)
            return String(localized: "Your free trial ends \(date)")
        default:
            return nil
        }
    }

    /// The reminder's body, with the price when its key names one.
    static func reminderBody(_ reminder: TrialReminder) -> String? {
        switch reminder.bodyKey {
        case SdkTrialReminderBodyYearly:
            guard let price = Self.price(reminder.trial) else {
                return nil
            }
            return String(localized: "UR Pro then renews at \(price) per year. You can cancel anytime before then.")
        case SdkTrialReminderBodyMonthly:
            guard let price = Self.price(reminder.trial) else {
                return nil
            }
            return String(localized: "UR Pro then renews at \(price) per month. You can cancel anytime before then.")
        case SdkTrialReminderBody:
            return String(localized: "UR Pro renews then. You can cancel anytime before then.")
        default:
            return nil
        }
    }
}

// MARK: - the tracker

/// The sdk's SubscriptionStateTracker as the view model drives it (a protocol
/// so tests drive the states). Main actor only.
@MainActor
protocol SubscriptionStateTracking: AnyObject {
    /// Set by the view model; called on the main actor after the state changed.
    var onChange: (() -> Void)? { get set }
    var state: SubscriptionState { get }
    /// Every balance the app reads.
    func updateBalance(_ balance: SdkSubscriptionBalanceResult)
    /// A screen that shows the plan opened: the details are read again.
    func refresh()
    /// The user closed the other-plan notice: the state leaves it out, now and
    /// at the next start.
    func closeOtherPlanNotice()
    /// The button that sells Pro beside the plan now, nil for none. `shownPlan`
    /// is the plan the app shows (SdkShownPlan*).
    func buyProOffer(shownPlan: String) -> BuyProOffer?
    /// False for a Team, whose own plan takes the place of Pro. Asked right
    /// before anything that takes money for Pro opens.
    func canBuyPro() -> Bool
    /// The key of the line under the button that buys a plan now
    /// (SdkBuyProNote*), "" for none; `card`: it is paid for by card.
    func planNote(yearly: Bool, card: Bool) -> String
    /// A sign out would lose what the guest paid for, so it is asked about.
    var asksBeforeSignOut: Bool { get }
    /// The user put the request to add a sign-in off, until the next start.
    func putOffGuestSignIn()
    /// The email or phone of `user` whose code completes its sign-in, "" for
    /// none.
    func guestSignInCodeUserAuth(_ user: SdkNetworkUser?) -> String
    /// The reminder plan for the Settings switch and the id the app scheduled
    /// last ("" for none).
    func trialReminderPlan(enabled: Bool, scheduledReminderId: String) -> TrialReminderPlan
}

/// The sdk's tracker for one signed-in session, closed with this object: the
/// session's MainView goes away at a sign-out (on macOS also when its window
/// closes, and a new window has its own). Its listener fires on a Go thread,
/// and changes are hopped to the main actor in order.
@MainActor
final class SubscriptionStateTracker: SubscriptionStateTracking {

    var onChange: (() -> Void)?

    private let tracker: SdkSubscriptionStateTracker?
    private var listenerSub: SdkSubProtocol?

    /// `cryptoPaySupported`: this build sells Pro for crypto
    /// (BillingDistribution.sellsCrypto), so the notice may offer it.
    init(api: SdkApi, cryptoPaySupported: Bool) {
        tracker = SdkNewSubscriptionStateTracker(api, cryptoPaySupported)
        listenerSub = tracker?.add(SubscriptionStateChangeListener { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.onChange?()
                }
            }
        })
    }

    var state: SubscriptionState {
        SubscriptionState(tracker?.getState())
    }

    func updateBalance(_ balance: SdkSubscriptionBalanceResult) {
        tracker?.updateBalance(balance)
    }

    func refresh() {
        tracker?.refresh()
    }

    func closeOtherPlanNotice() {
        tracker?.closeOtherPlanNotice()
    }

    func buyProOffer(shownPlan: String) -> BuyProOffer? {
        guard let tracker else {
            return .unread(shownPlan: shownPlan)
        }
        return BuyProOffer(tracker.getBuyProOffer(shownPlan))
    }

    func canBuyPro() -> Bool {
        tracker?.canBuyPro() ?? false
    }

    func planNote(yearly: Bool, card: Bool) -> String {
        tracker?.getPlanNote(yearly, card: card) ?? ""
    }

    var asksBeforeSignOut: Bool {
        tracker?.asksBeforeSignOut() ?? false
    }

    func putOffGuestSignIn() {
        tracker?.putOffGuestSignIn()
    }

    func guestSignInCodeUserAuth(_ user: SdkNetworkUser?) -> String {
        tracker?.getGuestSign(inCodeUserAuth: user) ?? ""
    }

    func trialReminderPlan(enabled: Bool, scheduledReminderId: String) -> TrialReminderPlan {
        TrialReminderPlan(tracker?.trialReminderPlan(enabled, scheduledReminderId: scheduledReminderId))
    }

    deinit {
        listenerSub?.close()
        tracker?.close()
    }
}

/// No tracker: nothing to show and no reminder (the default for view models
/// that read no subscription state, as in tests).
@MainActor
final class NoSubscriptionState: SubscriptionStateTracking {

    var onChange: (() -> Void)?

    let state = SubscriptionState()

    func updateBalance(_ balance: SdkSubscriptionBalanceResult) {}

    func refresh() {}

    func closeOtherPlanNotice() {}

    func buyProOffer(shownPlan: String) -> BuyProOffer? { .unread(shownPlan: shownPlan) }

    /// Nobody can say, so nothing is sold.
    func canBuyPro() -> Bool { false }

    func planNote(yearly: Bool, card: Bool) -> String { "" }

    let asksBeforeSignOut = false

    func putOffGuestSignIn() {}

    func guestSignInCodeUserAuth(_ user: SdkNetworkUser?) -> String { "" }

    func trialReminderPlan(enabled: Bool, scheduledReminderId: String) -> TrialReminderPlan {
        .unchanged
    }
}

private class SubscriptionStateChangeListener: NSObject, SdkSubscriptionStateListenerProtocol {
    private let callback: () -> Void

    init(callback: @escaping () -> Void) {
        self.callback = callback
    }

    func subscriptionStateChanged() {
        callback()
    }
}
