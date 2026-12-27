//
//  ComputePlansController.swift
//  URnetwork
//
//  The plan sheets over the sdk's SidecarComputePlansViewController (DESIGN-UI
//  T63 to T68): the plans, credits, asking who may buy, an enclave, and what
//  is said of a payment. The controller decides which sheet shows, what its
//  one button does and whether a payment can be made again. An app draws it.
//

import Foundation
import URnetworkSdk

struct ComputePlansScreen: SidecarScreenValue {
    struct Plan: Identifiable, Equatable {
        /// "mini" and the like
        let id: String
        let name: String
        /// one of those that renew compute credits
        let isCompute: Bool
        /// an SdkSidecarComputePrice*: it has a price, is free, or the service
        /// did not say
        let priceStateId: String
        let monthNanoUsd: Int64
        /// the store's own price, "" where no store sells it
        let storePrice: String
        let credits: Int64
        /// included with URnetwork without credit, on "team" for each paid seat, 0
        /// for none
        var storageByteCount: Int64 = 0
        let isCurrent: Bool
        let isChosen: Bool
        /// the store's product, "" where no store sells it
        let productId: String
    }

    /// UR Pro goes on renewing in a store, beside the plan that includes it.
    struct ProRenewal: Identifiable {
        let marketId: String
        let renewMillis: Int64

        var id: String { marketId }
    }

    /// A plan that another store bills.
    struct OtherPlan {
        let name: String
        let marketId: String
        /// what becomes of its renewal, an SdkSidecarComputeRenewal*
        let renewalId: String
        let endMillis: Int64
    }

    /// The one button of a sheet.
    struct Button {
        /// an SdkSidecarComputeAct*, "" for no button
        var actId = ""
        var isReady = false
        var isBusy = false
        /// why it is off, an SdkSidecarComputeReason*
        var reasonId = ""
        /// what pressing it agrees to, handed back with the press
        var offerId = ""
        /// the price on it, 0 for none, and the store's own words for it
        var nanoUsd: Int64 = 0
        var storePrice = ""
        /// pressing it charges at once
        var chargesNow = false
        /// a guest adds a sign-in first
        var signsInFirst = false
        /// the person signs in to the account again first: no agent on this device
        /// can buy
        var signsInToAccountFirst = false
    }

    /// The last payment.
    struct Purchase {
        var id: Int64 = 0
        /// an SdkSidecarComputePurchase*
        var stateId = ""
        /// whether it took money, an SdkSidecarComputeMoney*
        var moneyMovedId = ""
        /// an SdkSidecarComputeError*
        var errorId = ""
        var planId = ""
        var credits: Int64 = 0
        /// the checkout page, while it is open
        var url = ""
        /// past a limit, the most dollars that work now, or when something
        /// works again
        var limitCredits: Int64 = 0
        var limitMillis: Int64 = 0
        /// why the last look at it did not answer
        var checkErrorId = ""
        /// from when one that nobody can tell of can be paid again, and
        /// whether the person may say so now
        var againMillis: Int64 = 0
        var canPayAgain = false
        /// the balance as it is now, where that is what there is to say
        var balanceNanoUsd: Int64?
        /// another payment's page may still be open, and takes money
        var isPageOpen = false
        /// its page or its invoice can be left for another choice, an
        /// SdkSidecarComputeButton*: busy while a press reads whether it was paid,
        /// "" for nothing to leave
        var otherChoiceId = ""
    }

    /// Credits by themselves, in dollars.
    struct Credits {
        var amount: Int64 = 0
        var least: Int64 = 0
        var most: Int64 = 0
        var step: Int64 = 0
        /// the way to pay sells less at once
        var isLowered = false
        /// "card", or a coin's id
        var methodId = ""
        var methodIds: [String] = []

        var isSold: Bool { !methodIds.isEmpty }
    }

    /// What a coin's payment is sent to.
    struct Invoice {
        let credits: Int64
        let assetId: String
        let network: String
        let networkWarning: String
        let amount: String
        let address: String
        let memo: String
        /// "" where they did not check out
        let walletUri: String
        let qrText: String
        let expiresMillis: Int64
        let isExpired: Bool
    }

    /// What a member asked those who may buy for.
    struct Request: Identifiable {
        let id: String
        /// "" where this device can't name them
        let memberName: String
        let actionId: String
        let planId: String
    }

    /// What keeping a file costs.
    struct StorageCost {
        let byteCount: Int64
        let monthNanoUsd: Int64
        let retentionNanoUsd: Int64
    }

    /// Pay as you go, on the page that T7 opens. What may be done about it
    /// here is the controller's to say, for each part by itself.
    struct Paygo {
        /// the balance's page has a row of it while it is off too
        var showsOff = false
        /// how it works, what a block costs and the limits, which a store's build
        /// doesn't say
        var showsTerms = false
        var isOpen = false
        var shown = KitShown.loading
        /// an SdkSidecarComputePaygo*, "" until it was read
        var stateId = ""
        var blockNanoUsd: Int64 = 0
        var addedNanoUsd: Int64 = 0
        var thresholdNanoUsd: Int64 = 0
        var billAtNanoUsd: Int64 = 0
        var capNanoUsd: Int64 = 0
        var canTurnOn = false
        var canTurnOff = false
        /// what is pressed opens once the person signed in to the account again
        var signsInToAccountFirst = false
        /// where else it is set, an SdkSidecarComputeWeb*, "" for nowhere to name
        var webId = ""
        /// why nothing can be changed, an SdkSidecarComputeError*
        var reasonId = ""
        /// why the setup finished last isn't used, an SdkSidecarComputePaygoSetup*,
        /// "" for no such setup
        var setupRefusedId = ""
        var canOpenBilling = false
        /// of the page that opens, an SdkSidecarComputeAction*, and why it failed
        var pageStateId = ""
        var pageErrorId = ""
        var ask = PaygoAsk()
    }

    /// The question to turn it on, with its limits, or off.
    struct PaygoAsk {
        /// an SdkSidecarComputePaygo*, on or off, "" for no question
        var kindId = ""
        /// names what the person saw, "" while nothing can be sent
        var revision = ""
        /// the limits in dollars as the question began, by their
        /// SdkSidecarComputePaygo*
        var texts: [String: String] = [:]
        /// the limit that isn't taken, why, and the amount of the reason
        var limitId = ""
        var limitReasonId = ""
        var limitNanoUsd: Int64 = 0
        /// an SdkSidecarComputeAction*, and why it failed
        var stateId = ""
        var errorId = ""
    }

    /// Another monthly plan, on the page that T7 opens.
    struct Change {
        /// the balance's page has the row that opens it
        var isOffered = false
        var isOpen = false
        /// an SdkSidecarComputeChange*, "" until it was read
        var stateId = ""
        /// the plan in force, and when the month that was paid for ends
        var plan: ChangePlan?
        var endMillis: Int64 = 0
        /// the plan that starts at the renewal, nil for none
        var next: ChangePlan?
        var nextMillis: Int64 = 0
        /// an SdkSidecarComputeChange*: here, or the place where it is changed
        var whereId = ""
        /// the market whose page can be opened for it, "" for none
        var manageMarketId = ""
        /// what is pressed is asked once the person signed in to the account again
        var signsInToAccountFirst = false
        var rows: [ChangeRow] = []
        var ask = ChangeAsk()
    }

    struct ChangePlan {
        let id: String
        let name: String
        let monthNanoUsd: Int64
        /// as the store writes it, "" for ours
        let storePrice: String
        let credits: Int64
    }

    struct ChangeRow {
        let plan: ChangePlan
        var isCurrent = false
        var isNext = false
        /// it can start today, and what that charges at most
        var canStartNow = false
        var nowNanoUsd: Int64 = 0
        /// what a change from the renewal does, an SdkSidecarComputeChange*, ""
        /// where there is none
        var atRenewalId = ""
        /// an SdkSidecarComputeReason*
        var reasonId = ""
    }

    /// The question to change it from the renewal.
    struct ChangeAsk {
        /// an SdkSidecarComputeChange*, "" for no question
        var kindId = ""
        /// names what the person saw, "" while nothing can be sent
        var revision = ""
        /// an SdkSidecarComputeChangeLine*
        var lineId = ""
        /// the plan in force, the one that then renews, and the one that waited
        /// and starts no more
        var from: ChangePlan?
        var to: ChangePlan?
        var leaves: ChangePlan?
        var startMillis: Int64 = 0
        /// an SdkSidecarComputeAction*, and why it failed
        var stateId = ""
        var errorId = ""
    }

    /// What only an app can do.
    struct Handoff: Identifiable {
        let id: Int64
        /// an SdkSidecarComputeHandoff*
        let kindId: String
        let productId: String
        /// the network that it is bought for
        let accountId: String
        let url: String
        let proofId: String
    }

    /// A saved enclave of the person's, which can be started again.
    struct Enclave: Identifiable {
        let id: String
        let name: String
        let isRunning: Bool
        /// its month is set aside until then, with what is left of it
        let reservedUntil: Date?
        let reserveLeftNanoUsd: Int64
        let isChosen: Bool
        /// an SdkSidecarModelTier*, and whether it is off, so that the enclave
        /// gets no new work
        let tierId: String
        let isTierOff: Bool
    }

    /// Someone who sells the machine by the hour, or a cloud the person
    /// connected.
    struct Seller: Identifiable {
        let id: String
        /// "" for a cloud of the person's own
        let provider: String
        /// what the screens call it
        let providerName: String
        let label: String
        /// where the seller says it is, which proves nothing
        let regionClaim: String
        let hourNanoUsd: Int64
        /// how much a month is above the cheapest
        let moreNanoUsd: Int64
        let isChosen: Bool
        /// aws or gcp, "" for a seller; whose it is, and what its holder could
        /// do, an SdkSidecarComputeCloud*
        let cloud: String
        let cloudHolder: String
        let cloudLineId: String
        let tierId: String
        /// its tier is off, so nothing can be started on it
        let isTierOff: Bool
    }

    /// What the device would start.
    struct Terms {
        let name: String
        let shape: String
        let provider: String
        let providerName: String
        let label: String
        let regionClaim: String
        let hourNanoUsd: Int64
        let isReserved: Bool
        let reserveNanoUsd: Int64
        /// for the network's mail and search, which its holder could read
        let isIndexer: Bool
        let tierId: String
        /// who can read the network's mail there, an SdkSidecarMailReaders*, "" for
        /// a computer that receives none
        var mailReadersId = ""
    }

    struct Launch {
        var shown = KitShown.loading
        /// for the network's mail and search, else for the person's agents
        var isIndexer = false
        /// an SdkSidecarComputeLaunch*
        var stateId = ""
        /// an SdkSidecarComputeError*
        var errorId = ""
        /// how many devices the plan lets connect at once, where that is why; 0 for
        /// not known
        var deviceLimit: Int64 = 0
        var name = ""
        var shape = ""
        /// the saved enclave that is started again, "" for a new one
        var restartId = ""
        /// "" until the person chose one
        var provider = ""
        var isReserved = false
        var reserveNanoUsd: Int64 = 0
        /// what the shape costs a month above the smallest one
        var shapeMoreNanoUsd: Int64 = 0
        var isLarge = false
        var search = ""
        var sellerCount = 0
        /// why the shape has no seller at all, "" while it has one
        var sellersReasonId = ""
        var terms: Terms?
        /// the page of who can read the work comes first
        var needsTiers = false
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarComputeSheet*, "" for none
    var sheetId = ""
    /// what needed compute: model, enclave, search or storage
    var actionId = ""
    var canDismiss = true
    /// The sheet tells of the payment alone, with nothing to choose or buy beside
    /// it: from when its page, its invoice or the store's sheet opened until the
    /// service knows, or the person goes back to the choices.
    var isPaymentOnly = false
    /// a payment page that was left for another choice can still be paid
    var hasPageLeft = false
    /// pay as you go reached its limit, which is raised on the web
    var raisesCap = false
    var currentPlanId = ""
    var canBuy = false
    /// who bills the plan being paid for, and when its month ends
    var paidMarketId = ""
    var paidEndMillis: Int64 = 0
    /// its renewal is off: it ends then
    var isPaidEnding = false
    /// the device that a store's plan is changed on, "" where nobody can name it
    var paidDeviceName = ""
    var proRenewals: [ProRenewal] = []
    /// the plan of another store that a plan bought here takes over from, and
    /// the one still there once that is paid
    var takesOver: OtherPlan?
    var otherPlan: OtherPlan?
    /// of the page where a renewal is ended, an SdkSidecarComputeAction*
    var manageStateId = ""
    var plans: [Plan] = []
    /// those to choose from
    var choices: [Plan] = []
    var chosenPlanId = ""
    /// the most that a change to the chosen plan adds to this month
    var changeNanoUsd: Int64 = 0
    /// the prices beside the plans, 0 for one that isn't known
    var enclaveMonthNanoUsd: Int64 = 0
    var storageGbMonthNanoUsd: Int64 = 0
    var searchNanoUsd: Int64 = 0
    var button = Button()
    var purchase = Purchase()
    var credits = Credits()
    var invoice: Invoice?
    /// an SdkSidecarComputeRequest*, and why it was not sent
    var requestStateId = ""
    var requestErrorId = ""
    /// what the plan is asked for, as the person named it, "" where the action
    /// says it
    var requestName = ""
    var requests: [Request] = []
    /// T67, nil while its sheet isn't open
    var launch: Launch?
    var enclaves: [Enclave] = []
    var shapes: [String] = []
    /// the cheapest first
    var sellers: [Seller] = []
    var storage: StorageCost?
    /// an SdkSidecarComputeSuggestion*
    var suggestionId = ""
    var paygo = Paygo()
    var change = Change()
    var handoffs: [Handoff] = []

    func plan(_ id: String) -> Plan? {
        plans.first { $0.id == id }
    }

    var currentPlan: Plan? { plan(currentPlanId) }
}

final class ComputePlansController: SidecarScreenController {
    private let plans: SdkSidecarComputePlansViewController
    /// the network's, to report a store's purchase with
    private let api: SdkApi

    /// What this person's sheets were left with is there by itself.
    init?(_ source: SidecarAccountSource, isBeta: Bool) {
        let opened: SdkSidecarComputePlansViewController?
        switch source {
        case .sidecar(let source):
            opened = source.sidecar.openComputePlansViewController(source.api)
        case .signIn(let api):
            // it starts no enclave
            opened = api.openSidecarComputePlansViewController()
        }
        guard let plans = opened else { return nil }
        self.plans = plans
        api = source.api
        plans.setBuild(AppClientInfo.buildDistribution, beta: isBeta)
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = plans.add(ComputePlansChanges(changed))
        return { sub?.close() }
    }

    func start() { plans.start() }
    func stop() { plans.stop() }
    func close() { plans.close() }

    func read(after held: ComputePlansScreen?) -> ComputePlansScreen? {
        plans.getSnapshotSince(held?.version ?? 0).map(ComputePlansScreen.init)
    }

    // MARK: what the person does. Each returns at once

    /// Opens a sheet, or with "" the one that `actionId` needs.
    func open(_ sheetId: String, actionId: String) { plans.open(sheetId, action: actionId) }
    func openEnclave(isIndexer: Bool) {
        plans.openEnclave(isIndexer ? SdkSidecarComputeSheetIndexer : SdkSidecarComputeSheetTask)
    }
    func open(_ request: ComputePlansScreen.Request) { plans.openRequest(request.id) }
    func dismiss() { plans.dismiss() }
    /// Not now, where an enclave waits for the page of the privacy tiers. What
    /// was chosen stays.
    func cancelStart() { plans.cancelStart() }
    func refresh() { plans.refresh() }
    /// The person came back, from the page where they pay or from anywhere else.
    func returned() { plans.returned() }
    /// Does what the button said as it was shown. What it stands for having
    /// moved, nothing is bought and the new offer shows.
    func proceed(_ button: ComputePlansScreen.Button) { plans.proceed(button.offerId) }
    /// The person says to pay a second time. The sheet then sells again, and
    /// this buys nothing.
    func payAgain(_ purchase: ComputePlansScreen.Purchase) { plans.payAgain(purchase.id) }
    /// Back to the choices from a page or an invoice that waits. It is read first
    /// whether that was paid, and one that was is told instead.
    func chooseAnother(_ purchase: ComputePlansScreen.Purchase) { plans.chooseAnother(purchase.id) }
    func choose(_ plan: ComputePlansScreen.Plan) { plans.choose(plan.id) }
    func setCredits(_ amount: Int64) { plans.setCredits(amount) }
    func setMethod(_ methodId: String) { plans.setMethod(methodId) }
    /// Opens the page where a renewal is ended. It ends nothing by itself.
    func manageRenewal(_ marketId: String) { plans.manageRenewal(marketId) }
    func advanceSuggestion(_ suggestionId: String, isUsed: Bool) {
        plans.advanceSuggestion(suggestionId, used: isUsed)
    }

    func setName(_ name: String) { plans.setEnclaveName(name) }
    func setShape(_ shape: String) { plans.setEnclaveShape(shape) }
    func choose(_ seller: ComputePlansScreen.Seller) { plans.chooseSeller(seller.provider) }
    func setReserved(_ isReserved: Bool) { plans.setReserve(isReserved) }
    /// "" for a new one.
    func choose(enclaveId: String) { plans.chooseEnclave(enclaveId) }
    func search(_ text: String) { plans.searchSellers(text) }
    func showMoreSellers() { plans.moreSellers() }
}

// MARK: pay as you go

extension ComputePlansController: ComputePaygoActs {
    func openPaygo() { plans.openPaygo() }
    func closePaygo() { plans.closePaygo() }
    func askPaygo(_ kindId: String) { plans.askPaygo(kindId) }
    func setPaygoLimit(_ limitId: String, _ text: String) { plans.setPaygoLimit(limitId, text: text) }
    func sendPaygo(_ revision: String) { plans.sendPaygo(revision) }
    func openPaygoWeb() { plans.openPaygoWeb() }
    func openBilling() { plans.openBilling() }
}

// MARK: another plan

extension ComputePlansController: ComputeChangeActs {
    func openChange() { plans.openChange() }
    func closeChange() { plans.closeChange() }
    func askChange(_ planId: String) { plans.askChange(planId) }
    func sendChange(_ revision: String) { plans.sendChange(revision) }
    func openPlan(_ planId: String) { plans.openPlan(planId) }
}

// MARK: the handoffs

extension ComputePlansController: ComputeHandoffTarget {
    func take(_ handoffId: Int64) -> Bool { plans.takeHandoff(handoffId) }
    func done(_ handoffId: Int64, kindId: String, outcomeId: String) {
        plans.handoffDone(handoffId, kind: kindId, outcome: outcomeId)
    }
    func product(_ handoffId: Int64, id: String, price: String) {
        plans.storeProduct(handoffId, productId: id, price: price)
    }
    func subscription(_ handoffId: Int64, productId: String, accountId: String) {
        plans.storeSubscription(handoffId, productId: productId, accountId: accountId, pending: false)
    }
    func report(_ proof: ComputeStoreProof) {
        plans.reportPurchase(
            api, market: proof.marketId, proofId: proof.id, productId: proof.productId, purchaseJson: proof.json
        )
    }
}

/// The controller's listener, on an sdk thread.
private final class ComputePlansChanges: NSObject, SdkSidecarComputePlansListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func computePlansChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension ComputePlansScreen {
    init(_ snapshot: SdkSidecarComputePlansSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        sheetId = snapshot.sheet
        actionId = snapshot.action
        canDismiss = snapshot.canDismiss
        isPaymentOnly = snapshot.paymentOnly
        hasPageLeft = snapshot.pageLeft
        raisesCap = snapshot.raiseCap
        currentPlanId = snapshot.currentPlan
        canBuy = snapshot.mayBuy
        paidMarketId = snapshot.paidMarket
        paidEndMillis = snapshot.paidEndMillis
        isPaidEnding = snapshot.paidEnding
        paidDeviceName = snapshot.paidDeviceName
        proRenewals = sidecarValues(snapshot.proRenewals?.len(), { snapshot.proRenewals?.get($0) }) {
            ProRenewal(marketId: $0.market, renewMillis: $0.renewMillis)
        }
        takesOver = snapshot.takesOver.map(OtherPlan.init)
        otherPlan = snapshot.otherPlan.map(OtherPlan.init)
        manageStateId = snapshot.manageState
        plans = sidecarValues(snapshot.plans?.len(), { snapshot.plans?.get($0) }, Plan.init)
        choices = sidecarValues(snapshot.choices?.len(), { snapshot.choices?.get($0) }, Plan.init)
        chosenPlanId = snapshot.chosenPlan
        changeNanoUsd = snapshot.changeNanoUsd
        enclaveMonthNanoUsd = snapshot.enclaveMonthNanoUsd
        storageGbMonthNanoUsd = snapshot.storageGbMonthNanoUsd
        searchNanoUsd = snapshot.searchNanoUsd
        button = snapshot.button.map(Button.init) ?? Button()
        purchase = snapshot.purchase.map(Purchase.init) ?? Purchase()
        credits = Credits(
            amount: snapshot.credits, least: snapshot.creditsMin, most: snapshot.creditsMax, step: snapshot.creditsStep,
            isLowered: snapshot.creditsLowered, methodId: snapshot.creditsMethod,
            methodIds: snapshot.methods.map(sidecarStrings) ?? []
        )
        invoice = snapshot.invoice.map {
            Invoice(
                credits: $0.credits, assetId: $0.asset, network: $0.network, networkWarning: $0.networkWarning,
                amount: $0.amount, address: $0.address, memo: $0.memo, walletUri: $0.walletUri, qrText: $0.qrText,
                expiresMillis: $0.expiresMillis, isExpired: $0.expired
            )
        }
        requestStateId = snapshot.requestState
        requestErrorId = snapshot.requestErrorId
        requestName = snapshot.requestName
        requests = sidecarValues(snapshot.requests?.len(), { snapshot.requests?.get($0) }) {
            Request(id: $0.key, memberName: $0.memberName, actionId: $0.action, planId: $0.plan)
        }
        launch = snapshot.launch.map(Launch.init)
        enclaves = sidecarValues(snapshot.enclaves?.len(), { snapshot.enclaves?.get($0) }) {
            Enclave(
                id: $0.enclaveId, name: $0.name, isRunning: $0.running,
                reservedUntil: sidecarDate(millis: $0.reservedUntilMillis), reserveLeftNanoUsd: $0.reserveLeftNanoUsd,
                isChosen: $0.chosen, tierId: $0.tierId, isTierOff: $0.tierOff
            )
        }
        shapes = snapshot.shapes.map(sidecarStrings) ?? []
        sellers = sidecarValues(snapshot.sellers?.len(), { snapshot.sellers?.get($0) }) {
            Seller(
                id: $0.key, provider: $0.provider, providerName: $0.providerName, label: $0.label,
                regionClaim: $0.regionClaim,
                hourNanoUsd: $0.hourNanoUsd, moreNanoUsd: $0.moreNanoUsd, isChosen: $0.chosen, cloud: $0.cloud,
                cloudHolder: $0.cloudHolder, cloudLineId: $0.cloudLine, tierId: $0.tierId,
                isTierOff: $0.tierOff
            )
        }
        storage = snapshot.storageByteCount == 0 ? nil : StorageCost(
            byteCount: snapshot.storageByteCount, monthNanoUsd: snapshot.storageMonthNanoUsd,
            retentionNanoUsd: snapshot.storageRetentionNanoUsd
        )
        suggestionId = snapshot.suggestion
        paygo = snapshot.paygo.map(Paygo.init) ?? Paygo()
        change = snapshot.change.map(Change.init) ?? Change()
        handoffs = sidecarValues(snapshot.handoffs?.len(), { snapshot.handoffs?.get($0) }) {
            Handoff($0)
        }
    }
}

private extension ComputePlansScreen.Plan {
    init(_ row: SdkSidecarComputePlanRow) {
        self.init(
            id: row.plan, name: row.name, isCompute: row.compute, priceStateId: row.priceState,
            monthNanoUsd: row.monthNanoUsd, storePrice: row.storePrice, credits: row.computeCredits,
            storageByteCount: row.storageByteCount, isCurrent: row.current, isChosen: row.chosen,
            productId: row.productId
        )
    }
}

private extension ComputePlansScreen.OtherPlan {
    init(_ plan: SdkSidecarComputeOtherPlan) {
        self.init(name: plan.name, marketId: plan.market, renewalId: plan.renewal, endMillis: plan.endMillis)
    }
}

private extension ComputePlansScreen.Paygo {
    init(_ paygo: SdkSidecarComputePaygo) {
        self.init(
            showsOff: paygo.showsOff, showsTerms: paygo.showsTerms, isOpen: paygo.open, shown: KitShown(paygo.read), stateId: paygo.state,
            blockNanoUsd: paygo.blockNanoUsd, addedNanoUsd: paygo.addedNanoUsd,
            thresholdNanoUsd: paygo.thresholdNanoUsd, billAtNanoUsd: paygo.billAtNanoUsd, capNanoUsd: paygo.capNanoUsd,
            canTurnOn: paygo.canTurnOn, canTurnOff: paygo.canTurnOff,
            signsInToAccountFirst: paygo.accountSignInFirst, webId: paygo.webId, reasonId: paygo.reasonId,
            setupRefusedId: paygo.setupRefusedId, canOpenBilling: paygo.canOpenBilling, pageStateId: paygo.pageState, pageErrorId: paygo.pageErrorId,
            ask: paygo.ask.map(ComputePlansScreen.PaygoAsk.init) ?? ComputePlansScreen.PaygoAsk()
        )
    }
}

private extension ComputePlansScreen.PaygoAsk {
    init(_ ask: SdkSidecarComputePaygoAsk) {
        self.init(
            kindId: ask.kind, revision: ask.revision,
            texts: [
                SdkSidecarComputePaygoThreshold: ask.thresholdText, SdkSidecarComputePaygoBillAt: ask.billAtText,
                SdkSidecarComputePaygoCap: ask.capText,
            ],
            limitId: ask.limitId, limitReasonId: ask.limitReasonId, limitNanoUsd: ask.limitNanoUsd,
            stateId: ask.state, errorId: ask.errorId
        )
    }
}

private extension ComputePlansScreen.ChangePlan {
    init(_ plan: SdkSidecarComputeChangePlan) {
        self.init(
            id: plan.plan, name: plan.name, monthNanoUsd: plan.monthNanoUsd, storePrice: plan.storePrice,
            credits: plan.computeCredits
        )
    }
}

private extension ComputePlansScreen.Change {
    init(_ change: SdkSidecarComputeChange) {
        self.init(
            isOffered: change.shows, isOpen: change.open, stateId: change.state,
            plan: change.plan.map(ComputePlansScreen.ChangePlan.init), endMillis: change.endMillis,
            next: change.next.map(ComputePlansScreen.ChangePlan.init), nextMillis: change.nextMillis,
            whereId: change.whereId, manageMarketId: change.manageMarket,
            signsInToAccountFirst: change.accountSignInFirst,
            rows: sidecarValues(change.rows?.len(), { change.rows?.get($0) }) { row in
                row.plan.map {
                    ComputePlansScreen.ChangeRow(
                        plan: ComputePlansScreen.ChangePlan($0), isCurrent: row.current, isNext: row.next,
                        canStartNow: row.canNow, nowNanoUsd: row.nowNanoUsd, atRenewalId: row.atRenewalId,
                        reasonId: row.reasonId
                    )
                }
            }.compactMap { $0 },
            ask: change.ask.map(ComputePlansScreen.ChangeAsk.init) ?? ComputePlansScreen.ChangeAsk()
        )
    }
}

private extension ComputePlansScreen.ChangeAsk {
    init(_ ask: SdkSidecarComputeChangeAsk) {
        self.init(
            kindId: ask.kind, revision: ask.revision, lineId: ask.lineId,
            from: ask.from.map(ComputePlansScreen.ChangePlan.init), to: ask.to.map(ComputePlansScreen.ChangePlan.init),
            leaves: ask.leaves.map(ComputePlansScreen.ChangePlan.init), startMillis: ask.startMillis,
            stateId: ask.state, errorId: ask.errorId
        )
    }
}

extension ComputePlansScreen.Handoff {
    init(_ handoff: SdkSidecarComputeHandoff) {
        self.init(
            id: handoff.handoffId, kindId: handoff.kind, productId: handoff.productId, accountId: handoff.accountId,
            url: handoff.url, proofId: handoff.proofId
        )
    }
}

extension ComputePlansScreen.Button {
    init(_ button: SdkSidecarComputeButton) {
        self.init(
            actId: button.act,
            isReady: button.state == SdkSidecarComputeButtonReady,
            isBusy: button.state == SdkSidecarComputeButtonBusy || button.reason == SdkSidecarComputeReasonLoading,
            reasonId: button.reason,
            offerId: button.offerId,
            nanoUsd: button.nanoUsd,
            storePrice: button.storePrice,
            chargesNow: button.chargesNow,
            signsInFirst: button.signInFirst,
            signsInToAccountFirst: button.accountSignInFirst
        )
    }
}

private extension ComputePlansScreen.Purchase {
    init(_ purchase: SdkSidecarComputePurchase) {
        self.init(
            id: purchase.purchaseId,
            stateId: purchase.state,
            moneyMovedId: purchase.moneyMoved,
            errorId: purchase.errorId,
            planId: purchase.plan,
            credits: purchase.credits,
            url: purchase.url,
            limitCredits: purchase.limitCredits,
            limitMillis: purchase.limitMillis,
            checkErrorId: purchase.checkErrorId,
            againMillis: purchase.againMillis,
            canPayAgain: purchase.canPayAgain,
            balanceNanoUsd: purchase.hasBalance ? purchase.balanceNanoUsd : nil,
            isPageOpen: purchase.pageOpen,
            otherChoiceId: purchase.chooseAnother
        )
    }
}

private extension ComputePlansScreen.Launch {
    init(_ launch: SdkSidecarComputeLaunch) {
        shown = KitShown(launch.read)
        isIndexer = launch.role == "indexer"
        stateId = launch.state
        errorId = launch.errorId
        deviceLimit = launch.deviceLimit
        name = launch.name
        shape = launch.shape
        restartId = launch.restartId
        provider = launch.provider
        isReserved = launch.reserve
        reserveNanoUsd = launch.reserveNanoUsd
        shapeMoreNanoUsd = launch.shapeMoreNanoUsd
        isLarge = launch.layout == SdkSidecarComputeLayoutLarge
        search = launch.search
        sellerCount = Int(launch.sellerCount)
        sellersReasonId = launch.sellersReason
        terms = launch.terms.map {
            ComputePlansScreen.Terms(
                name: $0.name, shape: $0.shape, provider: $0.provider, providerName: $0.providerName,
                label: $0.label, regionClaim: $0.regionClaim, hourNanoUsd: $0.hourNanoUsd,
                isReserved: $0.reserve, reserveNanoUsd: $0.reserveNanoUsd, isIndexer: $0.role == "indexer",
                tierId: $0.tierId, mailReadersId: $0.mailReaders
            )
        }
        needsTiers = launch.needsTiers
    }
}
