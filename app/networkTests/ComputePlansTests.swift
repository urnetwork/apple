//
//  ComputePlansTests.swift
//  networkTests
//
//  What the plan sheets say of a payment and what the store is asked
//  (DESIGN-UI T63 to T68).
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct ComputePlansTests {
    private func screen(_ change: (inout ComputePlansScreen.Purchase) -> Void) -> ComputePlansScreen {
        var screen = ComputePlansScreen()
        change(&screen.purchase)
        return screen
    }

    private func plan(_ id: String, name: String) -> ComputePlansScreen.Plan {
        .init(
            id: id, name: name, isCompute: true, priceStateId: SdkSidecarComputePriceMonth, monthNanoUsd: 5_000_000_000,
            storePrice: "", credits: 5, isCurrent: false, isChosen: false, productId: ""
        )
    }

    @Test func aCancelledPlanEndsAndDoesNotRenew() {
        let date = ComputePlanWords.date(1_800_000_000_000)
        #expect(ComputePlanWords.monthEnd(0, isLast: true) == nil)
        #expect(ComputePlanWords.monthEnd(1_800_000_000_000, isLast: false) == sidecarText("compute_tier_renews", date))
        #expect(ComputePlanWords.monthEnd(1_800_000_000_000, isLast: true) == sidecarText("site_sub_ends_on", date))
    }

    // MARK: what is said of a payment

    @Test func aPaymentNobodyCanTellOfIsNeverSaidToHaveFailed() {
        let unknown = screen {
            $0.stateId = SdkSidecarComputePurchaseFailed
            $0.moneyMovedId = SdkSidecarComputeMoneyUnknown
            $0.errorId = SdkSidecarComputeErrorOffline
        }
        #expect(ComputePlanWords.said(unknown) == .init(money: sidecarText("compute_pay_unknown")))
        var later = unknown
        later.purchase.canPayAgain = true
        #expect(ComputePlanWords.said(later).money == sidecarText("compute_pay_unknown_still"))
    }

    @Test func aPaymentThatTookNoMoneySaysSoFirst() {
        let said = ComputePlanWords.said(screen {
            $0.stateId = SdkSidecarComputePurchaseFailed
            $0.moneyMovedId = SdkSidecarComputeMoneyNo
            $0.errorId = SdkSidecarComputeErrorOfferChanged
        })
        #expect(said.money == sidecarText("compute_pay_not_charged"))
        #expect(said.why == sidecarText("compute_pay_offer_changed"))
    }

    /// Nobody can buy a plan yet, which isn't a payment that went wrong.
    @Test func plansThatNobodyCanBuyYetAreNotAvailableYet() {
        let closed = sidecarText("compute_plans_closed")
        #expect(ComputePlanWords.reason(SdkSidecarComputeReasonPlansClosed) == closed)
        #expect(ComputePlanWords.said(screen {
            $0.stateId = SdkSidecarComputePurchaseFailed
            $0.moneyMovedId = SdkSidecarComputeMoneyNo
            $0.errorId = SdkSidecarComputeErrorPlansClosed
        }) == .init(why: closed))
        // whether money moved goes first, whatever the error
        #expect(ComputePlanWords.said(screen {
            $0.stateId = SdkSidecarComputePurchaseFailed
            $0.moneyMovedId = SdkSidecarComputeMoneyUnknown
            $0.errorId = SdkSidecarComputeErrorPlansClosed
        }).money == sidecarText("compute_pay_unknown"))
    }

    /// Neither "paid" nor "failed" nor "not charged": nothing was sent.
    @Test func theAccountsSignInIsAskedForWithoutAWordOfMoney() {
        var asked = screen { $0.stateId = SdkSidecarComputePurchaseAccountSignIn }
        #expect(ComputePlanWords.said(asked) == .init(why: sidecarText("compute_buy_sign_in")))
        asked.purchase.errorId = SdkSidecarComputeErrorSignInAgain
        let again = ComputePlanWords.said(asked)
        #expect(again.money == nil)
        #expect(again.why?.hasPrefix(String(localized: "Sign in again, then try once more.")) == true)
        #expect(again.why?.hasSuffix(sidecarText("compute_buy_sign_in")) == true)

        var button = ComputePlansScreen.Button()
        button.actId = SdkSidecarComputeActAccountSignIn
        #expect(ComputePlanWords.button(button, sheetId: SdkSidecarComputeSheetPlans) == String(localized: "Sign in"))
    }

    @Test func aPaymentThatWasTakenIsNeverSaidToBeFree() {
        for errorId in [SdkSidecarComputeErrorPaidNotAccepted, SdkSidecarComputeErrorPaidOtherNetwork, ""] {
            let said = ComputePlanWords.said(screen {
                $0.stateId = SdkSidecarComputePurchaseFailed
                $0.moneyMovedId = SdkSidecarComputeMoneyYes
                $0.errorId = errorId
            })
            #expect(said.money != sidecarText("compute_pay_not_charged"))
            #expect(said.money != nil)
        }
    }

    @Test func aDonePaymentNamesWhatItBought() {
        var done = screen {
            $0.stateId = SdkSidecarComputePurchaseDone
            $0.planId = "mini"
        }
        done.plans = [plan("mini", name: "Mini")]
        #expect(ComputePlanWords.said(done).money == sidecarText("compute_pay_on", "Mini"))
        // another payment's page can still take money
        done.purchase.isPageOpen = true
        #expect(ComputePlanWords.said(done).why == sidecarText("compute_pay_close_page"))
    }

    /// While a page or an invoice waits, the choices are one press away, and only
    /// then.
    @Test func aPageThatWaitsCanBeLeftForAnotherChoice() {
        var purchase = ComputePlansScreen.Purchase(stateId: SdkSidecarComputePurchaseBrowser, planId: "mini")
        #expect(ComputePlanWords.otherChoice(purchase) == nil)
        purchase.otherChoiceId = SdkSidecarComputeButtonReady
        #expect(ComputePlanWords.otherChoice(purchase) == sidecarText("compute_pay_other_plan"))
        purchase.credits = 20
        #expect(ComputePlanWords.otherChoice(purchase) == sidecarText("compute_pay_other_credit"))
    }

    @Test func aLimitSaysWhatWorksNow() {
        let said = ComputePlanWords.said(screen {
            $0.stateId = SdkSidecarComputePurchaseFailed
            $0.moneyMovedId = SdkSidecarComputeMoneyNo
            $0.errorId = SdkSidecarComputeErrorDailyLimit
            $0.limitCredits = 20
        })
        #expect(said.why == sidecarText("compute_limit_up_to", ComputePlanWords.dollars(20)))
    }

    // MARK: the button

    @Test func theButtonHasThePriceItCharges() {
        var button = ComputePlansScreen.Button()
        button.actId = SdkSidecarComputeActCredits
        button.nanoUsd = 20_000_000_000
        #expect(ComputePlanWords.button(button, sheetId: SdkSidecarComputeSheetCredits)
            .contains(ComputePlanWords.money(20_000_000_000)))
        // a store's price is said in its own words
        button.actId = SdkSidecarComputeActPlan
        button.storePrice = "5,49 €"
        let words = ComputePlanWords.button(button, sheetId: SdkSidecarComputeSheetUpgrade)
        #expect(words.contains(sidecarText("compute_per_month", "5,49 €")))
        #expect(!words.contains(ComputePlanWords.money(20_000_000_000)))
    }

    @Test func aPriceThatIsNotKnownIsNotFree() {
        func plan(_ priceStateId: String) -> ComputePlansScreen.Plan {
            .init(
                id: "mini", name: "Mini", isCompute: true, priceStateId: priceStateId, monthNanoUsd: 0, storePrice: "",
                credits: 0, isCurrent: false, isChosen: false, productId: ""
            )
        }
        #expect(ComputePlanWords.price(plan(SdkSidecarComputePriceMissing)) == sidecarText("compute_plan_no_price"))
        #expect(ComputePlanWords.price(plan(SdkSidecarComputePriceFree)) == String(localized: "Free"))
    }

    /// Pro's counts only once it was moved, a Team's is for each seat, and
    /// where nothing is included there is no line.
    @Test func eachPlanSaysWhatStorageItIncludes() {
        func storage(_ id: String, isCompute: Bool, _ byteCount: Int64) -> String? {
            ComputePlanWords.storage(.init(
                id: id, name: id, isCompute: isCompute, priceStateId: SdkSidecarComputePriceMonth, monthNanoUsd: 0,
                storePrice: "", credits: 0, storageByteCount: byteCount, isCurrent: false, isChosen: false,
                productId: ""
            ))
        }
        let size = sidecarSize(10_000_000_000)
        #expect(storage("mini", isCompute: true, 10_000_000_000) == sidecarText("plan_storage_included", size))
        #expect(storage("network_pro", isCompute: false, 10_000_000_000) == sidecarText("plan_storage_pro", size))
        #expect(storage("team", isCompute: false, 10_000_000_000) == sidecarText("plan_storage_seat", size))
        #expect(storage("mini", isCompute: true, 0) == nil)
        #expect(storage("network_pro", isCompute: false, 0) == nil)
        // one of a newer sdk, whose terms this app doesn't know
        #expect(storage("other", isCompute: false, 10_000_000_000) == nil)
    }

    /// A network that keeps its own storage is told what it can have, which "no
    /// seller right now" doesn't say.
    @Test func aNetworkThatRentsNoneIsToldWhatItCanHave() {
        #expect(ComputePlanWords.reason(SdkSidecarComputeReasonNoRoom) == sidecarText("compute_launch_no_room"))
        #expect(ComputePlanWords.reason(SdkSidecarComputeReasonNoSellers) == sidecarText("compute_launch_no_sellers"))
        #expect(ComputePlanWords.reason("") == nil)
    }

    // MARK: a payment that the device can't keep

    /// It isn't begun, and the person hears why under "nothing was charged".
    @Test func aDeviceThatCannotKeepAPaymentSaysSo() {
        #expect(ComputePlanWords.error(SdkSidecarComputeErrorNotKept) == sidecarText("compute_pay_not_kept"))
    }

    @Test func aPlanThatWasJustPaidForElsewhereIsSaid() {
        #expect(ComputePlanWords.error(SdkSidecarComputeErrorPlanPaid) == sidecarText("compute_pay_plan_paid"))
    }

    @Test func whatWasAskedOpensOnceAndOnlySoon() {
        let asked = Date(timeIntervalSince1970: 1_000)
        var held = ComputeAsked()
        #expect(held.take(now: asked) == nil)
        held.ask(at: asked) { _ in }
        #expect(held.take(now: asked.addingTimeInterval(4)) != nil)
        #expect(held.take(now: asked.addingTimeInterval(4)) == nil)
        held.ask(at: asked) { _ in }
        #expect(held.take(now: asked.addingTimeInterval(6)) == nil)
    }
}

/// What the controller asks of the store and the browser: each is answered.
struct ComputeHandoffsTests {
    private static let proof = ComputeStoreProof(id: "7", marketId: "app_store", productId: "mini.month", json: "{}")

    private func handoff(_ kindId: String, url: String = "", proofId: String = "") -> ComputePlansScreen.Handoff {
        .init(id: 3, kindId: kindId, productId: "mini.month", accountId: "network", url: url, proofId: proofId)
    }

    private func app(opens: Bool = true, reaches: Bool = true) -> ComputePlans.App {
        .init(
            openPage: { _ in opens },
            checkGuest: {},
            reachingStore: { run in if reaches { await run() } }
        )
    }

    private func run(
        _ handoff: ComputePlansScreen.Handoff, store: FakeStore?, app: ComputePlans.App
    ) async -> [String] {
        let target = FakeTarget()
        await ComputeHandoffs(target: target, store: store, productIds: ["mini.month"], app: app).run(handoff)
        return target.calls
    }

    /// Only the handoff opens a sign-in, and it says what it is for.
    @Test func aSignInIsAskedForByItsHandoffAlone() throws {
        let buying = SdkSidecarComputePurchaseAccountSignIn
        for kindId in [
            SdkSidecarComputeHandoffReadStore, SdkSidecarComputeHandoffBuyInStore, SdkSidecarComputeHandoffOpenUrl,
            SdkSidecarComputeHandoffCheckGuest, SdkSidecarComputeHandoffFinish,
        ] {
            #expect(ComputeSignInStep(handoff(kindId), purchaseStateId: buying) == nil)
        }
        let account = handoff(SdkSidecarComputeHandoffAccountSignIn)
        #expect(ComputeSignInStep(account, purchaseStateId: buying)?.why == sidecarText("compute_buy_sign_in"))
        #expect(ComputeSignInStep(account, purchaseStateId: "")?.why == sidecarText("compute_paygo_sign_in"))
        let guest = try #require(ComputeSignInStep(handoff(SdkSidecarComputeHandoffAddSignIn), purchaseStateId: ""))
        #expect(guest.why.isEmpty)
    }

    /// The person who leaves it bought nothing.
    @Test func aSignInThatIsKeptGoesOnAndOneThatIsLeftDoesNot() throws {
        var step = try #require(
            ComputeSignInStep(handoff(SdkSidecarComputeHandoffAccountSignIn), purchaseStateId: "")
        )
        #expect(step.outcomeId == SdkSidecarComputeOutcomeCancelled)
        step.isShown = false
        #expect(step.outcomeId == SdkSidecarComputeOutcomeCancelled)
        step.isDone = true
        #expect(step.outcomeId == SdkSidecarComputeOutcomeDone)
    }

    @Test func aPurchaseIsReportedBeforeItsSheetIsDone() async {
        let store = FakeStore(outcome: .bought(Self.proof))
        let calls = await run(handoff(SdkSidecarComputeHandoffBuyInStore), store: store, app: app())
        #expect(calls == ["report 7", "done 3 \(SdkSidecarComputeOutcomeDone)"])
        #expect(await store.calls == ["buy mini.month network"])
    }

    @Test func aStoreThatWasNotReachedBoughtNothing() async {
        let store = FakeStore(outcome: .bought(Self.proof))
        let calls = await run(handoff(SdkSidecarComputeHandoffBuyInStore), store: store, app: app(reaches: false))
        #expect(calls == ["done 3 \(SdkSidecarComputeOutcomeCancelled)"])
        #expect(await store.calls.isEmpty)
        let without = await run(handoff(SdkSidecarComputeHandoffBuyInStore), store: nil, app: app())
        #expect(without == ["done 3 \(SdkSidecarComputeOutcomeFailed)"])
    }

    @Test func aSheetThatWentAwayWithoutAnAnswerIsUnknown() async {
        let store = FakeStore(outcome: .unknown)
        let calls = await run(handoff(SdkSidecarComputeHandoffBuyInStore), store: store, app: app())
        #expect(calls == ["done 3 \(SdkSidecarComputeOutcomeUnknown)"])
    }

    @Test func aPaymentsPageOpensOnlyOverHttps() async {
        let page = handoff(SdkSidecarComputeHandoffOpenUrl, url: "https://pay.example/1")
        #expect(await run(page, store: nil, app: app()) == ["done 3 \(SdkSidecarComputeOutcomeDone)"])
        #expect(await run(page, store: nil, app: app(opens: false)) == ["done 3 \(SdkSidecarComputeOutcomeFailed)"])
        let other = handoff(SdkSidecarComputeHandoffOpenUrl, url: "file:///etc/hosts")
        #expect(await run(other, store: nil, app: app()) == ["done 3 \(SdkSidecarComputeOutcomeFailed)"])
    }

    @Test func aStoreThatDoesNotAnswerIsAnAnswer() async {
        let read = handoff(SdkSidecarComputeHandoffReadStore)
        #expect(await run(read, store: FakeStore(), app: app()) == ["done 3 \(SdkSidecarComputeOutcomeFailed)"])
        let store = FakeStore(read: .init(products: [.init(id: "mini.month", price: "$5")], subscriptions: []))
        #expect(await run(read, store: store, app: app())
            == ["product mini.month $5", "done 3 \(SdkSidecarComputeOutcomeDone)"])
    }

    @Test func aPageOpensAtItsOwnAddress() async {
        for page in [SdkSidecarComputeWebComputeUrl, "https://billing.example.com/p/session"] {
            let opened = Opened()
            var browser = app()
            browser.openPage = { url in
                await opened.add(url.absoluteString)
                return true
            }
            let calls = await run(handoff(SdkSidecarComputeHandoffOpenUrl, url: page), store: nil, app: browser)
            #expect(await opened.pages == [page])
            #expect(calls == ["done 3 \(SdkSidecarComputeOutcomeDone)"])
        }
    }

    @Test func theStoreIsToldOnceTheServerIsDone() async {
        let store = FakeStore()
        let calls = await run(handoff(SdkSidecarComputeHandoffFinish, proofId: "7"), store: store, app: app())
        #expect(calls.isEmpty)
        #expect(await store.calls == ["finish 7"])
    }
}

private actor Opened {
    private(set) var pages: [String] = []

    func add(_ page: String) { pages.append(page) }
}

private final class FakeTarget: ComputeHandoffTarget {
    private(set) var calls: [String] = []

    func take(_ handoffId: Int64) -> Bool { true }

    func done(_ handoffId: Int64, kindId: String, outcomeId: String) {
        calls.append("done \(handoffId) \(outcomeId)")
    }

    func product(_ handoffId: Int64, id: String, price: String) {
        calls.append("product \(id) \(price)")
    }

    func subscription(_ handoffId: Int64, productId: String, accountId: String) {
        calls.append("subscription \(productId) \(accountId)")
    }

    func report(_ proof: ComputeStoreProof) {
        calls.append("report \(proof.id)")
    }
}

private actor FakeStore: ComputeStore {
    private let answer: ComputeStoreRead?
    private let outcome: ComputeStoreOutcome
    private(set) var calls: [String] = []

    init(read: ComputeStoreRead? = nil, outcome: ComputeStoreOutcome = .cancelled) {
        answer = read
        self.outcome = outcome
    }

    func read(_ productIds: [String]) async -> ComputeStoreRead? { answer }

    func buy(_ productId: String, accountId: String) async -> ComputeStoreOutcome {
        calls.append("buy \(productId) \(accountId)")
        return outcome
    }

    func proofs() async -> [ComputeStoreProof] { [] }

    func finish(_ proofId: String) async {
        calls.append("finish \(proofId)")
    }
}
