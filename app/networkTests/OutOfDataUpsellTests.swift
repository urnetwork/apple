//
//  OutOfDataUpsellTests.swift
//  networkTests
//
//  When the data runs out, Pro first, then data packs, and the data and plan
//  alerts before it does (owner 2026-12-15, SPEC D1 to D4): what each build
//  offers, when each banner and notification is due, and the events' wire
//  form.
//

import Foundation
import Testing
@testable import URnetwork

struct OutOfDataUpsellTests {

    private static let gib = 1024 * 1024 * 1024
    private static let day: TimeInterval = 24 * 60 * 60
    private static let now = Date(timeIntervalSince1970: 1_797_000_000)

    // MARK: D2 and D3: what the moment offers

    @Test func proGetsDataPacksNeverPro() {
        #expect(OutOfDataUpsell.offer(isPro: true, welcomeOfferShows: true) == .data)
        #expect(OutOfDataUpsell.offer(isPro: true, welcomeOfferShows: false) == .data)
    }

    @Test func theFreePlanGetsTheWelcomeOfferWhenItShowsElseTheTrial() {
        #expect(OutOfDataUpsell.offer(isPro: false, welcomeOfferShows: true) == .welcome)
        #expect(OutOfDataUpsell.offer(isPro: false, welcomeOfferShows: false) == .trial)
    }

    @Test func theOfferIsIssuedOnlyOnceAndOnlyOutsideTheHoldout() {
        #expect(OutOfDataUpsell.issuesOffer(isPro: false, offerEverIssued: false, offerScreenEnabled: true))
        // an expired, redeemed or refused offer is never issued again
        #expect(!OutOfDataUpsell.issuesOffer(isPro: false, offerEverIssued: true, offerScreenEnabled: true))
        // the in-app offer test's holdout gets the trial
        #expect(!OutOfDataUpsell.issuesOffer(isPro: false, offerEverIssued: false, offerScreenEnabled: false))
        #expect(!OutOfDataUpsell.issuesOffer(isPro: true, offerEverIssued: false, offerScreenEnabled: true))
    }

    /// The tap opens the plans at once: it used to wait up to 4 s for the
    /// server to issue the offer. The upgrade sheet reads the offer live, so
    /// one that lands goes on the plans showing.
    @Test func theTapNeverWaitsForTheOffer() throws {
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let views = try String(contentsOf: app.appendingPathComponent("network/Shared/Views/OutOfDataUpsellViews.swift"), encoding: .utf8)
        let route = try #require(views.range(of: "private func route(_ request: OutOfDataUpsellRequest) {"))
        let body = views[route.upperBound...]
        let issue = try #require(body.range(of: "await balance.issueOnboardingOffer(surface: OutOfDataUpsell.offerSurface)"))
        let opens = try #require(body.range(of: "openUpgradeSheet(.outOfData, outOfData)"))
        #expect(issue.upperBound < opens.lowerBound)
        #expect(body.components(separatedBy: "await ").count - 1 == 1, "only the issue in the background waits")
        let sheet = try String(contentsOf: app.appendingPathComponent("network/Shared/Views/UpgradeSubscriptionSheet.swift"), encoding: .utf8)
        #expect(sheet.contains("subscriptionBalanceViewModel.onboardingOffer"))
    }

    @Test func theOfferSurfaceIsOutOfData() {
        #expect(OutOfDataUpsell.offerSurface == "out_of_data")
        #expect(IntroductionOfferView.paywallEntry(surface: OutOfDataUpsell.offerSurface) == .outOfData)
    }

    // MARK: D1: where data is sold

    @Test func onlyTheDirectDownloadLinksToBuyData() {
        #expect(BillingDistribution.appStore.buyDataLink == nil)
        #expect(BillingDistribution.direct.buyDataLink?.absoluteString == "https://ur.io/buy-data")
        #if DIRECT_DOWNLOAD
        #expect(BillingDistribution.current.buyDataLink != nil)
        #else
        #expect(BillingDistribution.current.buyDataLink == nil)
        #endif
    }

    // MARK: D4: low data

    @Test func lowDataIsAFifthOrLessOfTheDayOnTheFreePlan() {
        let start = 5 * Self.gib
        #expect(lowDataAlertDue(planKnownFree: true, startBalanceByteCount: start, availableByteCount: Self.gib))
        #expect(lowDataAlertDue(planKnownFree: true, startBalanceByteCount: start, availableByteCount: Self.gib / 2))
        #expect(!lowDataAlertDue(planKnownFree: true, startBalanceByteCount: start, availableByteCount: Self.gib + 1))
    }

    @Test func lowDataIsNeitherProNorOutNorUnknown() {
        let start = 5 * Self.gib
        // Pro, or a plan not known yet
        #expect(!lowDataAlertDue(planKnownFree: false, startBalanceByteCount: start, availableByteCount: 1))
        // out of data: the out-of-balance notice and the upsell take over
        #expect(!lowDataAlertDue(planKnownFree: true, startBalanceByteCount: start, availableByteCount: 0))
        // no day's grant read
        #expect(!lowDataAlertDue(planKnownFree: true, startBalanceByteCount: 0, availableByteCount: 1))
    }

    @Test func theUtcDayKeyTurnsAtMidnightUtc() {
        let midnight = Date(timeIntervalSince1970: 1_797_033_600) // 2026-12-12T00:00:00Z
        #expect(utcDayKey(midnight) == "2026-12-12")
        #expect(utcDayKey(midnight.addingTimeInterval(-1)) == "2026-12-11")
        #expect(utcDayKey(midnight.addingTimeInterval(Self.day - 1)) == "2026-12-12")
    }

    // MARK: D4: a year of Pro that does not renew

    @Test func theOutOfDataButtonIsGetProElseTheBuildsDataPacks() {
        // SPEC P17: never "Insufficient balance"
        #expect(OutOfDataUpsell.action(isPro: false, distribution: .appStore) == .getPro)
        #expect(OutOfDataUpsell.action(isPro: false, distribution: .direct) == .getPro)
        // Pro at its limit: the D3 action, by where the build may sell (D1)
        #expect(OutOfDataUpsell.action(isPro: true, distribution: .direct) == .buyData)
        #expect(OutOfDataUpsell.action(isPro: true, distribution: .appStore) == .redeemBalanceCode)
    }

    @Test func storesRenewByTheirOwnAnswerElseTheyRenew() {
        // an unknown answer is a failed store lookup: renewing, for every
        // store (SPEC P5), gamma and the rest included
        for store in ["apple", "stripe", "google", "gamma", "manual", "x402", "gift", "solana"] {
            #expect(ProWindow.renews(store: store, autoRenew: false, autoRenewKnown: false, cancelAtPeriodEnd: false), "\(store)")
        }
        #expect(ProWindow.renews(store: "stripe", autoRenew: true, autoRenewKnown: true, cancelAtPeriodEnd: false))
        #expect(!ProWindow.renews(store: "stripe", autoRenew: false, autoRenewKnown: true, cancelAtPeriodEnd: false))
        #expect(!ProWindow.renews(store: "gamma", autoRenew: false, autoRenewKnown: true, cancelAtPeriodEnd: false))
        #expect(!ProWindow.renews(store: "stripe", autoRenew: true, autoRenewKnown: true, cancelAtPeriodEnd: true))
        // a family member's Pro renews with the organizer's, whatever the
        // server answers for the member
        #expect(ProWindow.renews(store: "apple_family", autoRenew: false, autoRenewKnown: true, cancelAtPeriodEnd: false))
        #expect(ProWindow.renews(store: "Apple_Family", autoRenew: false, autoRenewKnown: true, cancelAtPeriodEnd: true))
    }

    @Test func onlyAYearEndsWithTheBanner() {
        let end = Self.now.addingTimeInterval(10 * Self.day)
        let yearly = ProWindow(storeClass: "apple", end: end, renews: false, store: "apple", cadence: "yearly")
        #expect(nonRenewingProEnd([yearly], now: Self.now)?.end == end)
        // "Your year of Pro": a monthly window that ends last is not one (SPEC P6)
        let monthly = ProWindow(storeClass: "stripe", end: end.addingTimeInterval(Self.day), renews: false, store: "stripe", cadence: "monthly")
        #expect(nonRenewingProEnd([monthly], now: Self.now) == nil)
        #expect(nonRenewingProEnd([yearly, monthly], now: Self.now) == nil)
        // a monthly window that ends first leaves the year's end
        let earlierMonthly = ProWindow(storeClass: "stripe", end: end.addingTimeInterval(-Self.day), renews: false, store: "stripe", cadence: "monthly")
        #expect(nonRenewingProEnd([yearly, earlierMonthly], now: Self.now)?.end == end)
        // a store's free trial: its own reminder speaks for it
        let trial = ProWindow(storeClass: "apple", end: end, renews: false, store: "apple", cadence: "yearly", inTrial: true)
        #expect(nonRenewingProEnd([trial], now: Self.now) == nil)
        let gift = ProWindow(storeClass: "gift", end: end.addingTimeInterval(Self.day), renews: false, store: "gift")
        #expect(nonRenewingProEnd([gift, trial], now: Self.now) == nil)
    }

    @Test func severalWindowsEndAtTheLatestOnlyWhenNoneInForceRenews() {
        let end = Self.now.addingTimeInterval(10 * Self.day)
        let gift = ProWindow(storeClass: "gift", end: end, renews: false, store: "gift")
        // SPEC P21: a renewing window in force keeps Pro going
        let renewing = ProWindow(storeClass: "stripe", end: Self.now.addingTimeInterval(3 * Self.day), renews: true, store: "stripe", cadence: "yearly")
        #expect(nonRenewingProEnd([gift, renewing], now: Self.now) == nil)
        // one that has already ended does not
        let ended = ProWindow(storeClass: "stripe", end: Self.now.addingTimeInterval(-Self.day), renews: true, store: "stripe", cadence: "yearly")
        #expect(nonRenewingProEnd([gift, ended], now: Self.now)?.end == end)
        // the latest end among the windows in force
        let laterGift = ProWindow(storeClass: "gift", end: end.addingTimeInterval(30 * Self.day), renews: false, store: "gift")
        #expect(nonRenewingProEnd([gift, laterGift, ended], now: Self.now)?.end == laterGift.end)
        // every window over: nothing ends ahead
        #expect(nonRenewingProEnd([gift], now: end) == nil)
    }

    @Test func theNotificationIsForGiftManualAndStoreYearsOnly() {
        let end = Self.now.addingTimeInterval(10 * Self.day)
        func ending(_ store: String) -> ProEnding? {
            nonRenewingProEnd([ProWindow(storeClass: CryptoPaymentSdk.storeClass(store), end: end, renews: false, store: store)], now: Self.now)
        }
        // SPEC P7: gift, manual, google, apple, stripe and gamma
        for store in ["gift", "manual", "google", "apple", "stripe", "gamma"] {
            #expect(ending(store).map(proEndingNotifies) == true, "\(store)")
        }
        // coins and x402 never
        for store in ["x402", "solana", "zcash", "monero", "bitcoin"] {
            #expect(ending(store).map(proEndingNotifies) == false, "\(store)")
        }
        // gamma's Renew is a new purchase, a store subscription's its store
        #expect(ending("gamma")?.renewsInStore == false)
        #expect(ending("stripe")?.renewsInStore == true)
    }

    @Test func proEndsAtTheLatestEndWhenNothingRenews() {
        let crypto = ProWindow(storeClass: "crypto", end: Self.now.addingTimeInterval(10 * Self.day), renews: false)
        let gift = ProWindow(storeClass: "gift", end: Self.now.addingTimeInterval(20 * Self.day), renews: false)
        #expect(nonRenewingProEnd([crypto, gift], now: Self.now) == ProEnding(end: gift.end!, renewsInStore: false))
        // anything renewing keeps Pro going
        let apple = ProWindow(storeClass: "apple", end: Self.now.addingTimeInterval(5 * Self.day), renews: true)
        #expect(nonRenewingProEnd([crypto, apple], now: Self.now) == nil)
        #expect(nonRenewingProEnd([], now: Self.now) == nil)
        #expect(nonRenewingProEnd([ProWindow(storeClass: "crypto", end: nil, renews: false)], now: Self.now) == nil)
    }

    @Test func aStoreSubscriptionWithRenewalOffRenewsInTheStore() {
        let stripe = ProWindow(storeClass: "stripe", end: Self.now.addingTimeInterval(10 * Self.day), renews: false)
        #expect(nonRenewingProEnd([stripe], now: Self.now)?.renewsInStore == true)
    }

    @Test func theProEndingBannerShowsFromFourteenDaysToTheEnd() {
        let ending = ProEnding(end: Self.now.addingTimeInterval(14 * Self.day), renewsInStore: false)
        #expect(proEndingDue(ending, now: Self.now))
        #expect(!proEndingDue(ending, now: Self.now.addingTimeInterval(-1)))
        #expect(proEndingDue(ending, now: ending.end.addingTimeInterval(-1)))
        #expect(!proEndingDue(ending, now: ending.end))
        #expect(!proEndingDue(nil, now: Self.now))
    }

    @Test func theBannerIsProEndingOnProAndLowDataOnFree() {
        let ending = ProEnding(end: Self.now.addingTimeInterval(3 * Self.day), renewsInStore: false)
        #expect(dataPlanAlert(
            isPro: true, planKnownFree: false,
            startBalanceByteCount: 5 * Self.gib, availableByteCount: 1,
            proEnding: ending, now: Self.now
        ) == .proEnding(ending))
        #expect(dataPlanAlert(
            isPro: false, planKnownFree: true,
            startBalanceByteCount: 5 * Self.gib, availableByteCount: Self.gib,
            proEnding: nil, now: Self.now
        ) == .lowData(availableByteCount: Self.gib))
        // not known yet: nothing
        #expect(dataPlanAlert(
            isPro: false, planKnownFree: false,
            startBalanceByteCount: 5 * Self.gib, availableByteCount: Self.gib,
            proEnding: nil, now: Self.now
        ) == nil)
    }

    // MARK: D4 addendum: a crypto year

    @Test func aCryptoYearEndsAtItsGraceEnd() {
        let gift = ProWindow(storeClass: "gift", end: Self.now.addingTimeInterval(10 * Self.day), renews: false)
        let crypto = ProWindow(storeClass: "crypto", end: Self.now.addingTimeInterval(20 * Self.day), renews: false)
        // the window's end_time is the grace's end (CryptoTerm.graceEndTime)
        // and posts no local notification (cross-app rules, SPEC P7)
        #expect(nonRenewingProEnd([gift, crypto], now: Self.now) == ProEnding(end: crypto.end!, renewsInStore: false, crypto: true, notifies: false))
        #expect(nonRenewingProEnd([gift], now: Self.now)?.crypto == false)
    }

    @Test func aCryptoRenewalIsNeverPromptedBeforeItsTermEnds() {
        let end = Self.now.addingTimeInterval(20 * Self.day)
        let ending = ProEnding(end: end, renewsInStore: false, crypto: true)
        // a grace longer than the lead: the 14-day mark
        let longGraceTermEnd = end.addingTimeInterval(-30 * Self.day)
        #expect(proEndingPromptStart(ending, cryptoTermEnd: longGraceTermEnd) == end.addingTimeInterval(-proEndingLead))
        // a grace shorter than the lead: the term's end, never before it
        let shortGraceTermEnd = end.addingTimeInterval(-7 * Self.day)
        #expect(proEndingPromptStart(ending, cryptoTermEnd: shortGraceTermEnd) == shortGraceTermEnd)
        #expect(!proEndingDue(ending, cryptoTermEnd: shortGraceTermEnd, now: shortGraceTermEnd.addingTimeInterval(-1)))
        #expect(proEndingDue(ending, cryptoTermEnd: shortGraceTermEnd, now: shortGraceTermEnd))
        // the term unknown: no prompt at all
        #expect(proEndingPromptStart(ending, cryptoTermEnd: nil) == nil)
        #expect(!proEndingDue(ending, cryptoTermEnd: nil, now: end.addingTimeInterval(-1)))
        // other windows ignore a crypto term
        let gift = ProEnding(end: end, renewsInStore: false)
        #expect(proEndingPromptStart(gift, cryptoTermEnd: nil) == end.addingTimeInterval(-proEndingLead))
    }

    @Test func aCryptoYearGetsNoLocalNotification() {
        let end = Self.now.addingTimeInterval(10 * Self.day)
        // the crypto renewal notice is in the app only; the server emails
        #expect(!proEndingNotifies(ProEnding(end: end, renewsInStore: false, crypto: true)))
        // a gift, a manual window, a store subscription with renewal off
        #expect(proEndingNotifies(ProEnding(end: end, renewsInStore: false)))
        #expect(proEndingNotifies(ProEnding(end: end, renewsInStore: true)))
    }

    @Test func noProEndingBannerBesideTheCryptoTermNotice() {
        let end = Self.now.addingTimeInterval(3 * Self.day)
        let ending = ProEnding(end: end, renewsInStore: false, crypto: true)
        let termEnd = end.addingTimeInterval(-7 * Self.day)
        #expect(dataPlanAlert(
            isPro: true, planKnownFree: false,
            startBalanceByteCount: 0, availableByteCount: 0,
            proEnding: ending, cryptoTermEnd: termEnd, now: Self.now
        ) == .proEnding(ending))
        // one renewal notice per screen: none beside the notice
        #expect(dataPlanAlert(
            isPro: true, planKnownFree: false,
            startBalanceByteCount: 0, availableByteCount: 0,
            proEnding: ending, cryptoTermEnd: termEnd, cryptoTermNoticeShowing: true, now: Self.now
        ) == nil)
    }

    @MainActor
    @Test func theCryptoTermEndIsReadFromTheBalance() throws {
        let defaults = try #require(UserDefaults(suiteName: "OutOfDataUpsellTests.\(UUID().uuidString)"))
        // SPEC P15: the notice is on the Account screen and the banner on
        // Connect, which never passes cryptoTermNoticeOnScreen (scanned in
        // test-out-of-data-upsell_test.go)
        let model = DataPlanAlertsModel()
        #expect(model.cryptoTermEnd == nil)
        model.cryptoTermRead(CryptoTerm(
            market: "ZEC-USD",
            termEndTime: "2026-12-01T00:00:00Z",
            graceEndTime: "2026-12-31T00:00:00Z"
        ))
        #expect(model.cryptoTermEnd == Date(timeIntervalSince1970: 1_796_083_200))
        // no Pro read yet: no banner, notice or not
        #expect(model.alert(
            shownPlan: .pro, startBalanceByteCount: 0, availableByteCount: 0,
            preference: DataPlanAlertsPreference(defaults: defaults)
        ) == nil)
    }

    @Test func theProEndingDateIsTheMediumStyle() {
        let end = Date(timeIntervalSince1970: 1_798_502_400)
        let medium = DateFormatter.localizedString(from: end, dateStyle: .medium, timeStyle: .none)
        let long = DateFormatter.localizedString(from: end, dateStyle: .long, timeStyle: .none)
        let title = DataPlanAlertNotice.proEndingTitle(end)
        #expect(title.contains(medium))
        if medium != long {
            #expect(!title.contains(long))
        }
    }

    @Test func theLowDataNotificationLeavesGetProToTheBanner() {
        // owner decision 12 (2026-12-16): the notification states the balance
        // and the refresh; the banner the tap opens keeps the Pro line. UR Pro
        // is a product name every translation keeps, so this holds in any locale.
        let notification = DataPlanAlertNotice.lowDataNotificationBody(availableByteCount: Self.gib, now: Self.now)
        let banner = DataPlanAlertNotice.lowDataBody(availableByteCount: Self.gib, now: Self.now)
        #expect(!notification.contains("UR Pro"))
        #expect(banner.contains("UR Pro"))
    }

    @Test func onlyTheLowDataAlertIsMarkedAsOne() {
        let lowData: [AnyHashable: Any] = [DataPlanAlertNotice.kindKey: DataPlanAlertKind.lowData.rawValue]
        let proEnding: [AnyHashable: Any] = [DataPlanAlertNotice.kindKey: DataPlanAlertKind.proEnding.rawValue]
        #expect(DataPlanAlertNotice.isLowDataAlert(lowData))
        #expect(!DataPlanAlertNotice.isLowDataAlert(proEnding))
        // the sdk's own low-data warning shares the identifier, unmarked
        #expect(!DataPlanAlertNotice.isLowDataAlert([:]))
        // the switch off takes the alert, never the warning (SPEC P13)
        let identifier = DataPlanAlertNotice.lowDataIdentifier
        #expect(DataPlanAlertNotice.lowDataAlertIdentifiers([(identifier, lowData), ("other", [:])]) == [identifier])
        #expect(DataPlanAlertNotice.lowDataAlertIdentifiers([(identifier, [:])]).isEmpty)
    }

    @Test func aBannerClosedTodayStaysAwayToday() {
        let ending = ProEnding(end: Self.now.addingTimeInterval(3 * Self.day), renewsInStore: false)
        #expect(dataPlanAlert(
            isPro: true, planKnownFree: false,
            startBalanceByteCount: 0, availableByteCount: 0,
            proEnding: ending, now: Self.now,
            dismissedToday: { $0 == .proEnding }
        ) == nil)
        #expect(dataPlanAlert(
            isPro: false, planKnownFree: true,
            startBalanceByteCount: 5 * Self.gib, availableByteCount: Self.gib,
            proEnding: nil, now: Self.now,
            dismissedToday: { $0 == .lowData }
        ) == nil)
    }

    @Test func theAlertsSwitchIsOnByDefault() throws {
        let defaults = try #require(UserDefaults(suiteName: "OutOfDataUpsellTests.\(UUID().uuidString)"))
        #expect(DataPlanAlertsSetting.isEnabled(in: defaults))
        DataPlanAlertsSetting.setEnabled(false, in: defaults)
        #expect(!DataPlanAlertsSetting.isEnabled(in: defaults))
    }

    @Test func aDismissalLastsTheUtcDay() throws {
        let defaults = try #require(UserDefaults(suiteName: "OutOfDataUpsellTests.\(UUID().uuidString)"))
        let preference = DataPlanAlertsPreference(defaults: defaults)
        let midnight = Date(timeIntervalSince1970: 1_797_033_600)
        preference.dismissToday(.lowData, now: midnight.addingTimeInterval(60))
        #expect(preference.isDismissedToday(.lowData, now: midnight.addingTimeInterval(Self.day - 1)))
        #expect(!preference.isDismissedToday(.lowData, now: midnight.addingTimeInterval(Self.day)))
        #expect(!preference.isDismissedToday(.proEnding, now: midnight.addingTimeInterval(60)))
        // kept across launches
        #expect(DataPlanAlertsPreference(defaults: defaults).isDismissedToday(.lowData, now: midnight.addingTimeInterval(120)))
    }

    // MARK: events

    @MainActor
    @Test func theUpsellEventsCarryThePlanAndTheOffer() {
        #expect(ClientEvents.upsellProps(.welcome) == ["plan": "free", "offer": "welcome"])
        #expect(ClientEvents.upsellProps(.trial) == ["plan": "free", "offer": "trial"])
        #expect(ClientEvents.upsellProps(.data) == ["plan": "pro", "offer": "data"])
    }

    @MainActor
    @Test func anEventWithoutAConstructorKeepsItsNameAndProps() throws {
        let event = try #require(ClientEvents.namedEvent(
            "upsell.out_of_data.shown",
            props: ["plan": "free", "offer": "trial"]
        ))
        #expect(event.name == "upsell.out_of_data.shown")
        let props = try JSONSerialization.jsonObject(with: Data(event.propsJson().utf8)) as? [String: String]
        #expect(props == ["plan": "free", "offer": "trial"])
        let alert = try #require(ClientEvents.namedEvent("alert.data_low.shown", props: [:]))
        #expect(alert.name == "alert.data_low.shown")
        #expect(alert.propsJson() == "{}")
    }
}
