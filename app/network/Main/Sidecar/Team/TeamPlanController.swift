//
//  TeamPlanController.swift
//  URnetwork
//
//  Buying the Team plan and its seats (DESIGN-UI A4, TM1), as the sdk's
//  controller has it (sidecar_team_plan_view_controller.go). What is for sale
//  here and at what price, what a press buys and what became of it are the
//  controller's; the store and the browser are reached as for a compute plan.
//

import Foundation
import URnetworkSdk

struct TeamPlanScreen: SidecarScreenValue {
    /// One way to pay for the plan here.
    struct Term: Identifiable, Equatable {
        /// an SdkSidecarTeamTerm*
        let id: String
        let isChosen: Bool
        /// how many seats the first price is for
        /// 0 where a store bills the first seats, and only further ones are sold
        let firstSeats: Int64
        /// the store's own words, "" where no store sells it here
        let storePrice: String
        let firstSeatsNanoUsd: Int64
        let seatNanoUsd: Int64
    }

    /// What the person should know before they pay.
    struct Note: Identifiable, Equatable {
        /// an SdkSidecarTeamNote*
        let noteId: String
        let nanoUsd: Int64
        /// who bills the UR Pro that it is about
        let marketId: String

        var id: String { noteId + "/" + marketId }

        /// The person alone can end that UR Pro.
        var isEndedByPerson: Bool {
            noteId == SdkSidecarTeamNoteProGoesOn || noteId == SdkSidecarTeamNoteProBeside
        }
    }

    /// What bills the Team now.
    struct Subscription: Equatable {
        /// stripe, apple, google or x402
        let marketId: String
        let termId: String
        let seats: Int64
        /// 0 where it doesn't renew
        let nextSeats: Int64
        let isRenewing: Bool
        let endMillis: Int64
    }

    struct Seats: Equatable {
        /// Joined while every seat was taken, and has no access until one is free.
        struct Waiting: Identifiable, Equatable {
            let id: String
            /// "" for a person the service has no address of
            let email: String
            let since: Date?
        }

        var paid: Int64 = 0
        var used: Int64 = 0
        /// those of the next period
        var next: Int64 = 0
        var waitingCount: Int64 = 0
        /// the longest first
        var waiting: [Waiting] = []
        /// with so many, everybody who waits has one
        var neededSeats: Int64 = 0
        /// why none can be added or removed, "" where one can
        var addReasonId = ""
        var removeReasonId = ""
        var least: Int64 = 0
        var most: Int64 = 0
        /// included now with URnetwork without credit, 0 for none
        var storageByteCount: Int64 = 0
    }

    /// A change of the seats, from the question what it costs to its end.
    struct Change: Equatable {
        /// an SdkSidecarTeamStep*
        var stateId = SdkSidecarTeamStepEdit
        var seats: Int64 = 0
        /// handed back with the press, so that only what was shown is made
        var quoteId = ""
        var fromSeats: Int64 = 0
        /// in the currency's smallest unit
        var amountNow: Int64 = 0
        var currency = ""
        var renewMillis: Int64 = 0
        var refusal: TeamRefusal?
        /// the fewest seats that a refusal says have to stay
        var minSeats: Int64 = 0
        /// included with `seats`: at once for one added, from the renewal on for
        /// one removed
        var storageByteCount: Int64 = 0

        var isAdding: Bool { fromSeats < seats }
        var isSending: Bool { stateId == SdkSidecarTeamStepSending }

        /// It has something to say or to ask, on a sheet of its own.
        var isOnSheet: Bool {
            switch stateId {
            case SdkSidecarTeamStepConfirm, SdkSidecarTeamStepSending, SdkSidecarTeamStepDone,
                 SdkSidecarTeamStepFailed:
                return true
            default:
                return false
            }
        }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var isTeam = false
    /// something bills the Team's seats
    var isPlanOn = false
    /// the last payment failed
    var isPaymentDue = false
    var subscriptions: [Subscription] = []
    /// nil for a network that is no team
    var seats: Seats?
    /// what can be bought here, none for nothing
    var terms: [Term] = []
    var notes: [Note] = []
    /// the seats to buy in all, and between what they can be set
    var buySeats: Int64 = 0
    var buySeatsLeast: Int64 = 0
    var buySeatsMost: Int64 = 0
    /// the storage with URnetwork that each seat adds without credit, and that
    /// of all the seats to buy, 0 where seats add none
    var seatStorageByteCount: Int64 = 0
    var storageByteCount: Int64 = 0
    var button = ComputePlansScreen.Button()
    var purchase = ComputePlansScreen.Purchase()
    /// the service's own words for why the last payment didn't go through
    var purchaseMessage = ""
    var change = Change()
    /// of the page where a subscription is ended, an SdkSidecarComputeAction*
    var manageStateId = ""
    var handoffs: [ComputePlansScreen.Handoff] = []

    /// A payment took money, or may have, and did not go through: nothing is
    /// sold beside it.
    var isUnsettled: Bool {
        purchase.stateId == SdkSidecarComputePurchaseFailed && !purchase.moneyMovedId.isEmpty
            && purchase.moneyMovedId != SdkSidecarComputeMoneyNo
    }

    /// A payment runs or is waited for, and what is bought stays as it is.
    var isBuying: Bool {
        switch purchase.stateId {
        case SdkSidecarComputePurchaseChecking, SdkSidecarComputePurchaseStore, SdkSidecarComputePurchaseBrowser,
             SdkSidecarComputePurchaseStorePending, SdkSidecarComputePurchaseCrediting:
            return true
        default:
            return isUnsettled
        }
    }

    /// how often what is chosen is paid, "" where nothing is sold
    var termId: String { terms.first(where: \.isChosen)?.id ?? "" }

    /// The button takes money, or opens where money is taken.
    var isOffer: Bool {
        button.actId == SdkSidecarComputeActPlan || button.actId == SdkSidecarTeamActSeats
            || button.actId == SdkSidecarComputeActSignIn
    }
}

final class TeamPlanController: SidecarScreenController {
    private let plan: SdkSidecarTeamPlanViewController
    /// the network's, to report a store's purchase with
    private let api: SdkApi
    let store: ComputeStore?

    /// It opens on the sign-in alone: a network has no sidecar before its
    /// first device.
    init?(_ api: SdkApi, isBeta: Bool, guestId: String, store: ComputeStore? = TeamPlanController.buildStore) {
        guard let plan = api.openSidecarTeamPlanViewController() else { return nil }
        self.plan = plan
        self.api = api
        self.store = store
        plan.setBuild(AppClientInfo.buildDistribution, beta: isBeta)
        plan.setGuest(guestId)
    }

    /// The store of a build that sells through one.
    static var buildStore: ComputeStore? {
        #if DIRECT_DOWNLOAD
        return nil
        #else
        return ComputeAppStore(family: .team)
        #endif
    }

    /// The products that the store is asked about.
    static var productIds: [String] {
        SdkSidecarTeamStoreProductIds().map(sidecarStrings) ?? []
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = plan.add(TeamPlanChanges(changed))
        return { sub?.close() }
    }

    /// A stop drops the reports that are on their way, so each start hands
    /// over the purchases that the server hasn't answered for. Off the page
    /// AppStoreTransactionMonitor reports them, at each launch.
    func start() {
        plan.start()
        if let store {
            Task { [weak self] in
                for proof in await store.proofs() {
                    self?.report(proof)
                }
            }
        }
    }

    func stop() { plan.stop() }
    func close() { plan.close() }

    func read(after held: TeamPlanScreen?) -> TeamPlanScreen? {
        plan.getSnapshot().map(TeamPlanScreen.init)
    }

    // MARK: what the app knows

    func setGuest(_ guestId: String) { plan.setGuest(guestId) }

    // MARK: what the person does. Each returns at once

    func refresh() { plan.refresh() }
    func choose(_ term: TeamPlanScreen.Term) { plan.chooseTerm(term.id) }
    func setSeats(_ seats: Int64) { plan.setSeats(seats) }
    /// Does what the button said as it was shown. What it stands for having
    /// moved, nothing is bought and the new offer shows.
    func proceed(_ button: ComputePlansScreen.Button) { plan.proceed(button.offerId) }
    /// Back from the payment page to what is for sale.
    func cancelPurchase() { plan.cancelPurchase() }
    /// The person says to pay a second time. The page then sells again, and
    /// this buys nothing.
    func payAgain(_ purchase: ComputePlansScreen.Purchase) { plan.payAgain(purchase.id) }
    /// Opens the page where a subscription is ended. It ends nothing by itself.
    func manageRenewal(_ marketId: String) { plan.manageRenewal(marketId) }
    /// Asks what the Team having so many seats costs. It changes nothing.
    func ask(seats: Int64) { plan.askSeats(seats) }
    func confirm(_ change: TeamPlanScreen.Change) { plan.confirmSeats(change.quoteId) }
    func closeChange() { plan.cancelSeats() }
}

// MARK: the handoffs

extension TeamPlanController: ComputeHandoffTarget {
    func take(_ handoffId: Int64) -> Bool { plan.takeHandoff(handoffId) }
    func done(_ handoffId: Int64, kindId: String, outcomeId: String) {
        plan.handoffDone(handoffId, kind: kindId, outcome: outcomeId)
    }
    func product(_ handoffId: Int64, id: String, price: String) {
        plan.storeProduct(handoffId, productId: id, price: price)
    }
    /// What the store has is the server's to say, for a Team.
    func subscription(_ handoffId: Int64, productId: String, accountId: String) {}
    func report(_ proof: ComputeStoreProof) {
        plan.reportPurchase(
            api, market: proof.marketId, proofId: proof.id, productId: proof.productId, purchaseJson: proof.json
        )
    }
}

/// The controller's listener, on an sdk thread.
private final class TeamPlanChanges: NSObject, SdkSidecarTeamPlanViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func teamPlanChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension TeamPlanScreen {
    init(_ snapshot: SdkSidecarTeamPlanSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        isTeam = snapshot.team
        isPlanOn = snapshot.planOn
        isPaymentDue = snapshot.paymentDue
        subscriptions = sidecarValues(snapshot.subscriptions?.len(), { snapshot.subscriptions?.get($0) }) {
            Subscription(
                marketId: $0.market, termId: $0.termId, seats: $0.seats, nextSeats: $0.nextSeats,
                isRenewing: $0.renews, endMillis: $0.endMillis
            )
        }
        seats = snapshot.seats.map { seats in
            Seats(
                paid: seats.paid, used: seats.used, next: seats.next, waitingCount: seats.waitingCount,
                waiting: sidecarValues(seats.waiting?.len(), { seats.waiting?.get($0) }) {
                    Seats.Waiting(id: $0.memberId, email: $0.email, since: sidecarDate(millis: $0.waitMillis))
                },
                neededSeats: seats.neededSeats, addReasonId: seats.addReasonId, removeReasonId: seats.removeReasonId,
                least: seats.least, most: seats.most, storageByteCount: seats.storageByteCount
            )
        }
        terms = sidecarValues(snapshot.terms?.len(), { snapshot.terms?.get($0) }) {
            Term(
                id: $0.termId, isChosen: $0.chosen, firstSeats: $0.firstSeats, storePrice: $0.storePrice,
                firstSeatsNanoUsd: $0.firstSeatsNanoUsd, seatNanoUsd: $0.seatNanoUsd
            )
        }
        notes = sidecarValues(snapshot.notes?.len(), { snapshot.notes?.get($0) }) {
            Note(noteId: $0.noteId, nanoUsd: $0.nanoUsd, marketId: $0.market)
        }
        buySeats = snapshot.buySeats
        buySeatsLeast = snapshot.buySeatsLeast
        buySeatsMost = snapshot.buySeatsMost
        seatStorageByteCount = snapshot.seatStorageByteCount
        storageByteCount = snapshot.storageByteCount
        button = snapshot.button.map(ComputePlansScreen.Button.init) ?? .init()
        if let bought = snapshot.purchase {
            purchase = .init(
                id: bought.purchaseId, stateId: bought.stateId, moneyMovedId: bought.moneyMoved, errorId: bought.errorId,
                url: bought.url
            )
            purchaseMessage = bought.errorMessage
        }
        if let asked = snapshot.change {
            change = Change(
                stateId: asked.stateId, seats: asked.seats, quoteId: asked.quoteId, fromSeats: asked.fromSeats,
                amountNow: asked.amountNow, currency: asked.currency, renewMillis: asked.renewMillis,
                refusal: TeamRefusal(id: asked.errorId, message: asked.errorMessage), minSeats: asked.minSeats,
                storageByteCount: asked.storageByteCount
            )
        }
        manageStateId = snapshot.manageState
        handoffs = sidecarValues(snapshot.handoffs?.len(), { snapshot.handoffs?.get($0) }) {
            ComputePlansScreen.Handoff($0)
        }
    }
}
