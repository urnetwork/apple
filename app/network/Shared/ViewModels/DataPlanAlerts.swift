//
//  DataPlanAlerts.swift
//  URnetwork
//
//  The data and plan alerts (owner 2026-12-15, SPEC D4): the connect screen's
//  banner when little of today's free data is left (free only) or when a year
//  of Pro that does not renew is about to end (DataPlanAlert), and at most one
//  local notification for each: low data at most once a UTC day, Pro ending
//  once, at the 14-day mark. When each is due is decided in OutOfDataUpsell.
//
//  The Settings switch "Data and plan alerts" (on by default) turns these two
//  notifications off, never the banners; turned off, it withdraws them, shown
//  or still to come. It does not cover the sdk's low-data warning
//  (LowDataWarningNotice), which only Pro gets, since a free user's low data
//  is this alert's. The app asks for notification permission only from
//  Settings, so nothing here prompts: without permission no notification is
//  posted or scheduled, quietly, and the next balance tries again. A
//  dismissed banner stays away for the rest of the UTC day.
//

import Foundation
import UserNotifications
import URnetworkSdk

/// The switch (on unless the user turned it off) and what the notifications
/// and the banners have done, in this app's defaults.
enum DataPlanAlertsSetting {

    static let enabledKey = "network.ur.data-plan-alerts.enabled"
    /// the UTC day the low-data notification was last posted
    static let lowDataPostedDayKey = "network.ur.data-plan-alerts.low-data-posted-day"
    /// the end (unix seconds) the Pro-ending notification was scheduled for
    static let proEndingScheduledKey = "network.ur.data-plan-alerts.pro-ending-scheduled"

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    static func setEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: enabledKey)
    }

    static func dismissedDayKey(_ kind: DataPlanAlertKind) -> String {
        "network.ur.data-plan-alerts.\(kind.rawValue).dismissed-day"
    }

    static func shownDayKey(_ kind: DataPlanAlertKind) -> String {
        "network.ur.data-plan-alerts.\(kind.rawValue).shown-day"
    }
}

/// The switch as Settings shows it (DataPlanAlertsToggle), and the banners'
/// dismissals, which the connect screens read. Main thread only.
final class DataPlanAlertsPreference: ObservableObject {

    static let shared = DataPlanAlertsPreference()

    @Published private(set) var enabled: Bool
    /// kind -> the UTC day it was dismissed
    @Published private(set) var dismissedDays: [DataPlanAlertKind: String]

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = DataPlanAlertsSetting.isEnabled(in: defaults)
        var days: [DataPlanAlertKind: String] = [:]
        for kind in DataPlanAlertKind.allCases {
            if let day = defaults.string(forKey: DataPlanAlertsSetting.dismissedDayKey(kind)) {
                days[kind] = day
            }
        }
        dismissedDays = days
    }

    /// Saved before it publishes. Off withdraws the alerts' notifications,
    /// still to come and already shown (SPEC P13); on schedules the
    /// Pro-ending one again for the end last read, and the next balance posts
    /// low data when it is due.
    func setEnabled(_ enabled: Bool) {
        guard enabled != self.enabled else {
            return
        }
        DataPlanAlertsSetting.setEnabled(enabled, in: defaults)
        self.enabled = enabled
        if enabled {
            Task { @MainActor in
                DataPlanAlertsModel.shared.applyNotification()
            }
        } else {
            DataPlanAlertNotice.withdrawAll(defaults: defaults)
        }
    }

    func isDismissedToday(_ kind: DataPlanAlertKind, now: Date = Date()) -> Bool {
        dismissedDays[kind] == utcDayKey(now)
    }

    /// The banner's close: away until the next UTC day.
    func dismissToday(_ kind: DataPlanAlertKind, now: Date = Date()) {
        let day = utcDayKey(now)
        defaults.set(day, forKey: DataPlanAlertsSetting.dismissedDayKey(kind))
        dismissedDays[kind] = day
    }

    /// The banner showed: its event goes out once per UTC day.
    func bannerShown(_ kind: DataPlanAlertKind, now: Date = Date()) {
        let day = utcDayKey(now)
        let key = DataPlanAlertsSetting.shownDayKey(kind)
        guard defaults.string(forKey: key) != day else {
            return
        }
        defaults.set(day, forKey: key)
        Task { @MainActor in
            ClientEvents.shared.dataPlanAlertShown(kind)
        }
    }
}

/// The alerts' notifications.
enum DataPlanAlertNotice {

    /// The low-data notification shares the sdk warning's identifier
    /// (LowDataWarningNotice): one low-data notification at a time, and new
    /// data takes either away.
    static var lowDataIdentifier: String { LowDataWarningNotice.identifier }
    static let proEndingIdentifier = "network.ur.pro-ending"
    /// The userInfo key that marks a notification as one of these alerts,
    /// with its DataPlanAlertKind: the low-data alert shares its identifier
    /// with the sdk's warning, and only the alert shows in front (SPEC P11)
    /// or goes when the switch turns off (SPEC P13).
    static let kindKey = "network.ur.data-plan-alert"

    /// Whether a notification's userInfo marks the low-data alert.
    static func isLowDataAlert(_ userInfo: [AnyHashable: Any]) -> Bool {
        userInfo[kindKey] as? String == DataPlanAlertKind.lowData.rawValue
    }

    static var lowDataTitle: String {
        String(localized: "Most of today's free data is used")
    }

    /// The banner's body, with its Get Pro line:
    /// "{remaining} left. Free data refreshes in {time}. UR Pro adds 10 TiB a month."
    static func lowDataBody(availableByteCount: Int, now: Date = Date()) -> String {
        let remaining = formatBalanceBytes(availableByteCount)
        let time = freeRefreshCountdownLabel(now: now)
        return String(localized: "\(remaining) left. Free data refreshes in \(time). UR Pro adds 10 TiB a month.")
    }

    /// The notification's body: the balance and the refresh only, "{remaining}
    /// left. Free data refreshes in {time}." Get Pro is the banner's, which the
    /// tap opens (owner decision 12, 2026-12-16).
    static func lowDataNotificationBody(availableByteCount: Int, now: Date = Date()) -> String {
        let remaining = formatBalanceBytes(availableByteCount)
        let time = freeRefreshCountdownLabel(now: now)
        return String(localized: "\(remaining) left. Free data refreshes in \(time).")
    }

    static func proEndingTitle(_ end: Date) -> String {
        // the localized medium date style, no time (SPEC P16)
        let date = DateFormatter.localizedString(from: end, dateStyle: .medium, timeStyle: .none)
        return String(localized: "Your year of Pro ends \(date)")
    }

    static var proEndingBody: String {
        String(localized: "It doesn't renew on its own. Renew to keep Pro.")
    }

    /**
     * Low data is due on a balance just read: posts the notification once
     * per UTC day, while the switch is on and notifications are already
     * allowed. A day without permission posts nothing and marks nothing.
     */
    static func lowDataDue(availableByteCount: Int, now: Date = Date(), defaults: UserDefaults = .standard) {
        guard DataPlanAlertsSetting.isEnabled(in: defaults) else {
            return
        }
        let day = utcDayKey(now)
        guard defaults.string(forKey: DataPlanAlertsSetting.lowDataPostedDayKey) != day else {
            return
        }
        let title = lowDataTitle
        let body = lowDataNotificationBody(availableByteCount: availableByteCount, now: now)
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard permitted(settings.authorizationStatus) else {
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.userInfo = [kindKey: DataPlanAlertKind.lowData.rawValue]
            let request = UNNotificationRequest(identifier: lowDataIdentifier, content: content, trigger: nil)
            center.add(request) { error in
                if let error {
                    print("[DataPlanAlertNotice]low data failed: \(error.localizedDescription)")
                    return
                }
                defaults.set(day, forKey: DataPlanAlertsSetting.lowDataPostedDayKey)
            }
        }
    }

    /**
     * Keeps the Pro-ending notification for the Pro that ends without
     * renewal: one, at the 14-day mark (proEndingPromptStart; at once when
     * the mark has passed), scheduled once per end and start. A new end
     * moves it; no end (renewal on, a failed lookup, or no Pro) or a crypto
     * year (proEndingNotifies: its notice is in the app only) takes it away,
     * shown or still to come; the switch off keeps none.
     */
    static func applyProEnding(
        _ ending: ProEnding?,
        now: Date = Date(),
        defaults: UserDefaults = .standard
    ) {
        guard let ending, proEndingNotifies(ending),
              let start = proEndingPromptStart(ending, cryptoTermEnd: nil) else {
            withdrawProEnding(defaults: defaults)
            return
        }
        guard now < ending.end else {
            return
        }
        guard DataPlanAlertsSetting.isEnabled(in: defaults) else {
            // the switch off keeps none, shown or still to come (SPEC P13)
            withdrawProEnding(defaults: defaults)
            return
        }
        let scheduledKey = "\(Int64(ending.end.timeIntervalSince1970)):\(Int64(start.timeIntervalSince1970))"
        if defaults.string(forKey: DataPlanAlertsSetting.proEndingScheduledKey) == scheduledKey {
            return
        }
        let fireAt = max(now, start)
        let title = proEndingTitle(ending.end)
        let body = proEndingBody
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard permitted(settings.authorizationStatus) else {
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.userInfo = [kindKey: DataPlanAlertKind.proEnding.rawValue]
            // the trigger needs a positive interval; a mark already past fires at once
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, fireAt.timeIntervalSinceNow),
                repeats: false
            )
            // the same identifier replaces one scheduled for an earlier end
            let request = UNNotificationRequest(identifier: proEndingIdentifier, content: content, trigger: trigger)
            center.add(request) { error in
                if let error {
                    print("[DataPlanAlertNotice]pro ending failed: \(error.localizedDescription)")
                    return
                }
                defaults.set(scheduledKey, forKey: DataPlanAlertsSetting.proEndingScheduledKey)
            }
        }
    }

    /// The switch went off (SPEC P13): both alerts' notifications go, still
    /// to come and already shown. The low-data one goes only when it is the
    /// alert (kindKey), never the sdk's warning that shares its identifier.
    static func withdrawAll(defaults: UserDefaults = .standard) {
        withdrawProEnding(defaults: defaults)
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
            let identifiers = lowDataAlertIdentifiers(delivered.map { ($0.request.identifier, $0.request.content.userInfo) })
            if !identifiers.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: identifiers)
            }
        }
    }

    /// Of the delivered notifications (identifier, userInfo), the
    /// identifiers of the low-data alert's.
    static func lowDataAlertIdentifiers(_ delivered: [(String, [AnyHashable: Any])]) -> [String] {
        delivered.filter { isLowDataAlert($0.1) }.map { $0.0 }
    }

    /// Pro renews again, or is gone (a sign-out included): the notification
    /// goes, shown or still to come.
    static func withdrawProEnding(defaults: UserDefaults = .standard) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [proEndingIdentifier])
        center.removeDeliveredNotifications(withIdentifiers: [proEndingIdentifier])
        defaults.removeObject(forKey: DataPlanAlertsSetting.proEndingScheduledKey)
    }

    private static func permitted(_ status: UNAuthorizationStatus) -> Bool {
        switch status {
        case .authorized, .provisional:
            return true
        default:
            return false
        }
    }
}

/// The Pro windows of GET /subscription/details: every store billing the
/// network, its end and whether it renews.
enum ProWindowReading {

    static func windows(_ result: SdkSubscriptionDetailsResult) -> [ProWindow] {
        guard let list = result.subscriptions else {
            return []
        }
        var windows: [ProWindow] = []
        for i in 0..<list.len() {
            guard let detail = list.get(i) else {
                continue
            }
            windows.append(ProWindow(
                storeClass: CryptoPaymentSdk.storeClass(detail.store),
                end: parseRfc3339(detail.endTime),
                renews: ProWindow.renews(
                    store: detail.store,
                    autoRenew: detail.autoRenew,
                    autoRenewKnown: detail.autoRenewKnown,
                    cancelAtPeriodEnd: detail.cancelAtPeriodEnd
                ),
                store: detail.store.lowercased(),
                cadence: detail.cadence,
                inTrial: detail.trial != nil
            ))
        }
        return windows
    }

    /// Reads the details through the sdk; nil when the read fails.
    static func read(api: SdkApi) async -> [ProWindow]? {
        await withCheckedContinuation { continuation in
            api.subscriptionDetails(SubscriptionDetailsReadCallback { result, error in
                guard error == nil, let result else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: windows(result))
            })
        }
    }
}

private class SubscriptionDetailsReadCallback: SdkCallback<SdkSubscriptionDetailsResult, SdkSubscriptionDetailsCallbackProtocol>, SdkSubscriptionDetailsCallbackProtocol {
    func result(_ result: SdkSubscriptionDetailsResult?, err: Error?) {
        handleResult(result, err: err)
    }
}

/**
 * The Pro end the banner and its notification read: GET /subscription/details
 * (the balance carries no end or renewal), read while the plan card shows Pro,
 * at most every `readInterval`, again after the upgrade sheet closes (a renew
 * may have happened), and dropped on the free plan and at sign-out. A failed
 * read counts as renewing: no banner and no notification until a read
 * succeeds, tried again at the next change (SPEC D4 addendum). A crypto
 * year's banner also reads the balance's crypto term (cryptoTermRead); a
 * crypto year has no notification.
 * Main actor.
 */
@MainActor
final class DataPlanAlertsModel: ObservableObject {

    static let shared = DataPlanAlertsModel()

    static let readInterval: TimeInterval = 6 * 60 * 60

    /// When Pro ends with nothing to renew it; nil while it renews, on the
    /// free plan, or before a read.
    @Published private(set) var proEnding: ProEnding?
    /// The balance's crypto term (SubscriptionBalanceViewModel.cryptoTerm):
    /// a crypto year's prompts never start before its paid term ends.
    @Published private(set) var cryptoTerm: CryptoTerm?

    private var lastReadAt: Date?
    private var reading = false

    /// The plan as the plan card shows it changed, or a balance was read.
    func planRead(_ plan: ShownPlan, api: SdkApi, now: Date = Date()) {
        switch plan {
        case .pro:
            guard !reading else {
                return
            }
            if let lastReadAt, now.timeIntervalSince(lastReadAt) < Self.readInterval {
                return
            }
            reading = true
            Task { @MainActor [weak self] in
                let windows = await ProWindowReading.read(api: api)
                guard let self else {
                    return
                }
                self.reading = false
                // a failed lookup counts as renewing
                let ending = windows.flatMap { nonRenewingProEnd($0) }
                if windows != nil {
                    self.lastReadAt = Date()
                }
                if ending != self.proEnding {
                    self.proEnding = ending
                }
                self.applyNotification()
            }
        case .free:
            lastReadAt = nil
            if proEnding != nil {
                proEnding = nil
                DataPlanAlertNotice.withdrawProEnding()
            }
        case .loading, .unreachable:
            break
        }
    }

    /// The balance's crypto term, as read (the banner's; a crypto year has
    /// no notification).
    func cryptoTermRead(_ term: CryptoTerm?) {
        if term != cryptoTerm {
            cryptoTerm = term
        }
    }

    /// When the crypto year's paid term ends; nil without one.
    var cryptoTermEnd: Date? {
        cryptoTerm.flatMap { parseRfc3339($0.termEndTime) }
    }

    /// Schedules, moves or withdraws the notification for what is known now.
    func applyNotification() {
        DataPlanAlertNotice.applyProEnding(proEnding)
    }

    /// Something may have renewed Pro (the upgrade sheet closed): the next
    /// plan read reads the details again.
    func invalidate() {
        lastReadAt = nil
    }

    /// A sign-out: nothing of the network's stays, its notification included.
    func signedOut() {
        lastReadAt = nil
        proEnding = nil
        DataPlanAlertNotice.withdrawProEnding()
    }

    /**
     * The banner the connect screen shows now (dataPlanAlert), from the plan
     * card's plan and the usage bar's numbers. One renewal notice per screen
     * (SPEC P15): the Pro-ending banner steps aside only on a screen that
     * shows the crypto term notice (`cryptoTermNoticeOnScreen`). The notice
     * is on the Account screen (CryptoTermNotice) and the banner on Connect,
     * so on Connect a crypto Pro gets the banner from its term's end until
     * the grace ends.
     */
    func alert(
        shownPlan: ShownPlan,
        startBalanceByteCount: Int,
        availableByteCount: Int,
        preference: DataPlanAlertsPreference,
        cryptoTermNoticeOnScreen: Bool = false,
        now: Date = Date()
    ) -> DataPlanAlert? {
        dataPlanAlert(
            isPro: shownPlan == .pro,
            planKnownFree: shownPlan == .free,
            startBalanceByteCount: startBalanceByteCount,
            availableByteCount: availableByteCount,
            proEnding: proEnding,
            cryptoTermEnd: cryptoTermEnd,
            cryptoTermNoticeShowing: cryptoTermNoticeOnScreen,
            now: now,
            dismissedToday: { preference.isDismissedToday($0, now: now) }
        )
    }
}

/// The Pro-ending banner's Renew for a store subscription with renewal off,
/// and the notification's tap: the Account screen, where the plan is managed,
/// held until a tab view takes it (MainTabView, MainNavigationSplitView).
@MainActor
final class ProEndingRenewTaps: ObservableObject {

    static let shared = ProEndingRenewTaps()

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

/// The banners' actions, the same on every connect screen.
@MainActor
enum DataPlanAlertActions {

    /**
     * Get Pro on low data: the out-of-data upsell's Pro offer (the welcome
     * offer, else the trial). Renew on Pro ending: where the subscription is
     * managed when it is a store's with renewal off (the Account screen, never
     * a second purchase that would bill twice); otherwise a new year, through
     * the upgrade sheet (a crypto year, a gift, a manual grant), as the crypto
     * term notice's Renew does.
     */
    static func perform(_ alert: DataPlanAlert, connectViewModel: ConnectViewModel) {
        switch alert {
        case .lowData:
            connectViewModel.openOutOfDataUpsell(.lowData)
        case .proEnding(let ending):
            if ending.renewsInStore {
                ProEndingRenewTaps.shared.tapped()
            } else {
                connectViewModel.presentUpgradeSheet(.getPro)
            }
        }
    }
}

