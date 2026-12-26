//
//  BuyProOfferTests.swift
//  networkTests
//
//  The Account screen's button that sells Pro beside the plan (owner,
//  2026-12-22: people with Pro can buy more, and a plan that is not known yet
//  never hides the way to buy), and the line under a plan's button on the
//  plans. The sdk decides (its own tests hold the rule); here: that the app
//  asks it with the plan it shows, says its words, opens the right screen in
//  each build, and draws it on the Account screen alone.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Answers what it is told to, and keeps what it was asked.
@MainActor
private final class OfferingSubscriptionState: SubscriptionStateTracking {
    var onChange: (() -> Void)?
    var state = SubscriptionState()
    var offer: BuyProOffer?
    var note = ""
    private(set) var plansAsked: [String] = []
    private(set) var notesAsked: [[Bool]] = []

    func updateBalance(_ balance: SdkSubscriptionBalanceResult) {}
    func refresh() {}
    func closeOtherPlanNotice() {}

    func buyProOffer(shownPlan: String) -> BuyProOffer? {
        plansAsked.append(shownPlan)
        return offer
    }

    func canBuyPro() -> Bool { true }

    func planNote(yearly: Bool, card: Bool) -> String {
        notesAsked.append([yearly, card])
        return note
    }

    let asksBeforeSignOut = false
    func putOffGuestSignIn() {}
    func guestSignInCodeUserAuth(_ user: SdkNetworkUser?) -> String { "" }

    func trialReminderPlan(enabled: Bool, scheduledReminderId: String) -> TrialReminderPlan {
        .unchanged
    }
}

@MainActor
struct BuyProOfferTests {

    // …/apple/app/networkTests/BuyProOfferTests.swift -> …/apple/app/network
    private static let network = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("network")

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: network.appendingPathComponent(path), encoding: .utf8)
    }

    private static func english(_ words: String) -> String {
        Bundle.main.localizedString(forKey: words, value: nil, table: nil)
    }

    private static let labels = [
        SdkBuyProLabelGetPro: "Get Pro",
        SdkBuyProLabelRenew: "Renew",
        SdkBuyProLabelAddYear: "Add a year",
        SdkBuyProLabelChangeToYearly: "Change to yearly",
    ]
    private static let notes = [
        SdkBuyProNoteNewYear: "Your new year starts when your current time ends.",
        SdkBuyProNoteDifference: "You pay only the difference today.",
        SdkBuyProNoteNewPlan: "Your new plan starts when your current time ends.",
    ]

    private static func offer(_ kind: String, cryptoOnly: Bool = false) -> BuyProOffer {
        BuyProOffer(kind: kind, labelKey: SdkBuyProLabelAddYear, noteKey: "", cryptoOnly: cryptoOnly)
    }

    // MARK: its words

    @Test func everyKeyHasItsWords() {
        #expect(Self.labels.count == 4)
        for (key, words) in Self.labels {
            #expect(SubscriptionStateText.buyProLabel(key) == Self.english(words))
        }
        #expect(Self.notes.count == 3)
        for (key, words) in Self.notes {
            #expect(SubscriptionStateText.buyProNote(key) == Self.english(words))
        }
        #expect(SubscriptionStateText.buyProLabel("buy_pro_from_a_newer_sdk") == nil)
        #expect(SubscriptionStateText.buyProNote("") == nil)
    }

    @Test func theSdksValuesAreTakenAsTheyAre() throws {
        let sdkOffer = SdkBuyProOffer()
        sdkOffer.kind = SdkBuyProKindAddYear
        sdkOffer.labelKey = SdkBuyProLabelRenew
        sdkOffer.noteKey = SdkBuyProNoteNewYear
        sdkOffer.cryptoOnly = true
        let offer = try #require(BuyProOffer(sdkOffer))
        #expect(offer == BuyProOffer(kind: SdkBuyProKindAddYear, labelKey: SdkBuyProLabelRenew, noteKey: SdkBuyProNoteNewYear, cryptoOnly: true))
        #expect(BuyProOffer(nil) == nil)
    }

    // MARK: what it opens

    @Test func theDirectDownloadChangesAMonthlyPlanAndPaysAYearWithACoin() {
        #expect(Self.offer(SdkBuyProKindGetPro).destination(.direct) == .plans)
        #expect(Self.offer(SdkBuyProKindAddYear).destination(.direct) == .plans)
        #expect(Self.offer(SdkBuyProKindAddYear, cryptoOnly: true).destination(.direct) == .plansWithCoin)
        #expect(Self.offer(SdkBuyProKindChangeToYearly).destination(.direct) == .changeToYearly)
    }

    /// The App Store changes its own monthly plan, and says what it charges.
    @Test func anAppStoreBuildAlwaysOpensTheAppStoresPlans() {
        for kind in [SdkBuyProKindGetPro, SdkBuyProKindAddYear, SdkBuyProKindChangeToYearly] {
            for cryptoOnly in [false, true] {
                #expect(Self.offer(kind, cryptoOnly: cryptoOnly).destination(.appStore) == .plans)
            }
        }
    }

    // MARK: when it shows

    @Test func theSdkIsAskedWithThePlanShown() {
        let tracker = OfferingSubscriptionState()
        tracker.offer = Self.offer(SdkBuyProKindAddYear)
        let viewModel = Self.viewModel(tracker)
        for (plan, sdkPlan) in [
            (ShownPlan.pro, SdkShownPlanPro),
            (.free, SdkShownPlanFree),
            (.loading, SdkShownPlanUnknown),
            (.unreachable, SdkShownPlanUnknown),
        ] {
            #expect(viewModel.buyProOffer(plan) == tracker.offer)
            #expect(tracker.plansAsked.last == sdkPlan)
        }
        tracker.offer = nil
        #expect(viewModel.buyProOffer(.pro) == nil)
    }

    /// While nothing is read, or a read failed, Get Pro is there.
    @Test func aPlanThatIsNotKnownOffersGetPro() {
        let viewModel = Self.viewModel(nil)
        for plan in [ShownPlan.loading, .unreachable, .free] {
            #expect(viewModel.buyProOffer(plan)?.labelKey == SdkBuyProLabelGetPro)
            #expect(viewModel.buyProOffer(plan)?.noteKey == "")
        }
    }

    /// A state the sdk takes in draws the views that ask it again.
    @Test func aChangedStateDrawsTheButtonAgain() {
        let tracker = OfferingSubscriptionState()
        let viewModel = Self.viewModel(tracker)
        let before = viewModel.subscriptionStateRevision
        tracker.onChange?()
        #expect(before < viewModel.subscriptionStateRevision)
    }

    private static func viewModel(_ tracker: SubscriptionStateTracking?) -> SubscriptionBalanceViewModel {
        SubscriptionBalanceViewModel(
            urApiService: MockUrApiService(),
            refreshJwt: {},
            balanceController: FakeSubscriptionBalanceController(),
            subscriptionState: tracker
        )
    }

    // MARK: the plans' line

    @Test func thePlansLineIsTheSdksForThePlanAndTheMethod() {
        let tracker = OfferingSubscriptionState()
        let viewModel = Self.viewModel(tracker)
        #expect(viewModel.planNote(.yearly, card: true) == nil)
        tracker.note = SdkBuyProNoteNewPlan
        #expect(viewModel.planNote(.monthly, card: true) == Self.english("Your new plan starts when your current time ends."))
        tracker.note = SdkBuyProNoteNewYear
        #expect(viewModel.planNote(.yearly, card: false) == Self.english("Your new year starts when your current time ends."))
        #expect(tracker.notesAsked == [[true, true], [false, true], [true, false]])
    }

    // MARK: where it shows

    /// The Account screen draws the sdk's button; the connect screen keeps Get
    /// Pro for Free alone, and offers nothing to someone with Pro.
    @Test func onlyTheAccountScreenOffersMore() throws {
        let account = try Self.source("Main/Account/AccountRootView.swift")
        #expect(account.contains("subscriptionBalanceViewModel.buyProOffer(shownPlan)"))
        #expect(!account.contains("shownPlan.offersUpgrade"))
        let connect = try Self.source("Main/Connect/ConnectActions/ConnectActions.swift")
        #expect(connect.contains("if shownPlan.offersUpgrade {"))
        #expect(!connect.contains("buyProOffer("))
    }

    /// Every surface with the plans shows the line.
    @Test func thePlansShowTheLine() throws {
        for path in ["Shared/Views/UpgradeSubscriptionSheet.swift", "Shared/Views/Introduction/IntroductionView.swift"] {
            #expect(try Self.source(path).contains("planNote: { subscriptionBalanceViewModel.planNote($0, card: $1) }"), "\(path)")
        }
        let picker = try Self.source("Shared/Views/SubscriptionPlanPicker.swift")
        #expect(picker.contains("planNote(selectedPaymentOption, !methodRow.selected.isCoin)"))
    }

    // MARK: the copy

    @Test func theCopyIsTranslatedIntoEveryLanguage() throws {
        try CatalogCopy.expectTranslated(Array(Self.labels.values) + Array(Self.notes.values))
    }
}
