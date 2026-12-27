//
//  ComputeBalanceController.swift
//  URnetwork
//
//  The compute balance over the sdk's SidecarComputeViewController (DESIGN-UI
//  T7): what is there, what is set aside, the plan, where it was spent and
//  each charge. It sells nothing: that is ComputePlansController's.
//

import Foundation
import URnetworkSdk

struct ComputeBalanceScreen: SidecarScreenValue {
    /// The month set aside for an enclave.
    struct Reserve: Identifiable {
        /// the enclave's
        let id: String
        /// names the row that the person saw
        let revision: String
        /// "" where this device can't name it
        let name: String
        let endMillis: Int64
        let leftNanoUsd: Int64
        /// as it is set, and at once as it is switched
        let isRenewed: Bool
        let canChange: Bool
        /// an SdkSidecarComputeAction* of the last switch
        let stateId: String
        /// what was missing for the month, 0 for nothing
        let needNanoUsd: Int64
    }

    /// Pay as you go: how it stands, what it adds at a time, and how much of
    /// its limit it added this month.
    struct Paygo {
        /// an SdkSidecarComputePaygo*: on, off or suspended
        let stateId: String
        let blockNanoUsd: Int64
        let addedNanoUsd: Int64
        let capNanoUsd: Int64
    }

    struct Day: Identifiable {
        /// YYYY-MM-DD, in UTC
        let id: String
        let nanoUsd: Int64
    }

    struct Service: Identifiable {
        /// an SdkSidecarComputeService*
        let id: String
        let nanoUsd: Int64
        let refundedNanoUsd: Int64
        let modelCount: Int
        let searchCount: Int64
    }

    /// What an agent or a model cost.
    struct Spender: Identifiable {
        let id: String
        /// "" where this device can't name it
        let name: String
        let nanoUsd: Int64
        /// the share of input from a cache, 0 to 1, nil for nothing to say
        let cachedShare: Double?
        let cacheWriteTokens: Int64
    }

    struct Spend {
        /// an SdkSidecarComputeWindow*
        var windowId = ""
        var shown = KitShown.loading
        /// the days that the recent window has, 30, or 7 of an older server
        var dayCount = 0
        /// the UTC day that the totals run from, "" before any charge
        var firstChargeDay = ""
        var nanoUsd: Int64 = 0
        var refundedNanoUsd: Int64 = 0
        /// what work that waited for this device didn't cost
        var savedNanoUsd: Int64 = 0
        var days: [Day] = []
        var services: [Service] = []
        var agents: [Spender] = []
        /// the agents' amounts are of the recent days in the other window too
        var isAgentsRecentOnly = false
        var models: [Spender] = []

        var isRecent: Bool { windowId != SdkSidecarComputeWindowAll }
    }

    struct Charge: SidecarRow {
        let id: String
        let version: Int64
        /// the UTC day it started in
        let day: String
        let startMillis: Int64
        /// an SdkSidecarComputeService*
        let serviceId: String
        /// below 0 for a refund
        let nanoUsd: Int64
        let modelName: String
        let agentName: String
        let memberName: String
        let enclaveName: String
        let providerName: String
        /// what of it ran past a budget
        let overrunNanoUsd: Int64
        /// the model asked for where another served, else ""
        let askedModel: String
    }

    /// Something that was added to the balance.
    struct Credit: SidecarRow {
        let id: String
        let version: Int64
        /// the UTC day it was added in
        let day: String
        /// an SdkSidecarComputeCredit*: bought, plan, promotion, adjustment, paygo;
        /// extended has no amount and no state, only its days
        let kindId: String
        let extendedDays: Int
        /// an SdkSidecarComputeCredit*: open, used, expired, refunded, reversed
        let stateId: String
        let nanoUsd: Int64
        let leftNanoUsd: Int64
        let expireMillis: Int64
        /// what was left of it as it expired
        let expiredNanoUsd: Int64
        let refundedNanoUsd: Int64
        /// who gives the rest of it back, an SdkSidecarComputeRefundBy*, ""
        /// for nobody, and until when the card can be asked
        let refundById: String
        let refundUntilMillis: Int64
    }

    /// The question whether to give a credit back to its card, and what came
    /// of it.
    struct Refund: Identifiable {
        /// the credit's
        let id: String
        /// names the amount that the person saw, "" while nothing can be sent
        let revision: String
        /// what would go back, and once it is done what did
        let nanoUsd: Int64
        /// what of the credit stays in the balance
        let staysNanoUsd: Int64
        /// what is left to spend after it, nil where the balance wasn't read
        let afterNanoUsd: Int64?
        /// an SdkSidecarComputeAction*, and why it failed
        let stateId: String
        let errorId: String
    }

    /// The terms of web search.
    struct Terms {
        /// "" with no text
        let version: String
        let text: String
        let canAccept: Bool
        let isAccepted: Bool
        /// the version accepted is this one
        let isCurrent: Bool
        let acceptedMillis: Int64
        /// an SdkSidecarComputeAction*, and why it failed
        let stateId: String
        let errorId: String
    }

    struct Redeem {
        /// an SdkSidecarComputeAction*, and why it failed
        var stateId = ""
        var errorId = ""
        var nanoUsd: Int64 = 0
        var expireMillis: Int64 = 0
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// active, low, grace, suspended, closed or another word
    var stateId = ""
    var balanceNanoUsd: Int64 = 0
    var availableNanoUsd: Int64 = 0
    /// held for work under way, apart from the available
    var heldNanoUsd: Int64 = 0
    /// the part of the balance that is promotional and pays no web search
    var promoNanoUsd: Int64 = 0
    var creditExpireMillis: Int64 = 0
    /// the settlement time that the amounts are exact to
    var updateMillis: Int64 = 0
    /// what a suspension would stop
    var atRiskEnclaveCount = 0
    /// the hosted files are deleted then, with 0 days for no warning
    var storageDeleteMillis: Int64 = 0
    var storageDaysLeft: Int64 = 0
    var reserves: [Reserve] = []
    /// set aside to keep deleted files their last days
    var storageKeptNanoUsd: Int64 = 0
    var isStorageFunded = true
    var planName = ""
    var planCredits: Int64 = 0
    /// who bills the plan and when it renews, "" and 0 for none
    var planMarketId = ""
    var planRenewMillis: Int64 = 0
    /// its renewal is off: it ends then
    var isPlanEnding = false
    var paygo: Paygo?
    /// what the payment's button opens (SdkSidecarComputePay*)
    var payActId = ""
    var spend = Spend()
    var chargesShown = KitShown.loading
    var charges = SidecarRows<Charge>()
    var creditsShown = KitShown.loading
    var credits = SidecarRows<Credit>()
    /// nil for no question
    var refund: Refund?
    /// nil with no text to accept
    var terms: Terms?
    var redeem = Redeem()
}

final class ComputeBalanceController: SidecarScreenController, ComputeRefundActs {
    private let compute: SdkSidecarComputeViewController

    /// `isBeta` is whether a store's test build runs, which sells nothing.
    init?(_ source: SidecarAccountSource, isBeta: Bool) {
        let opened: SdkSidecarComputeViewController?
        switch source {
        case .sidecar(let source): opened = source.sidecar.openComputeViewController(source.api)
        case .signIn(let api): opened = api.openSidecarComputeViewController()
        }
        guard let compute = opened else { return nil }
        self.compute = compute
        compute.setBuild(AppClientInfo.buildDistribution, beta: isBeta)
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = compute.add(ComputeBalanceChanges(changed))
        return { sub?.close() }
    }

    func start() { compute.start() }
    func stop() { compute.stop() }
    func close() { compute.close() }

    func read(after held: ComputeBalanceScreen?) -> ComputeBalanceScreen? {
        sidecarRead(after: held, from: ComputeBalanceScreen(), since: compute.getSnapshotSince) { next, snapshot in
            next.version = snapshot.version
            next.shown = KitShown(snapshot.read)
            next.stateId = snapshot.state
            next.balanceNanoUsd = snapshot.balanceNanoUsd
            next.availableNanoUsd = snapshot.availableNanoUsd
            next.heldNanoUsd = snapshot.heldNanoUsd
            next.promoNanoUsd = snapshot.promoNanoUsd
            next.creditExpireMillis = snapshot.creditExpireMillis
            next.updateMillis = snapshot.updateMillis
            next.atRiskEnclaveCount = snapshot.atRiskEnclaveCount
            next.storageDeleteMillis = snapshot.storageDeleteMillis
            next.storageDaysLeft = snapshot.storageDaysLeft
            next.reserves = sidecarValues(snapshot.reserves?.len(), { snapshot.reserves?.get($0) }) {
                .init(
                    id: $0.enclaveId, revision: $0.revision, name: $0.name, endMillis: $0.endMillis,
                    leftNanoUsd: $0.leftNanoUsd, isRenewed: $0.renew, canChange: $0.canChange, stateId: $0.state,
                    needNanoUsd: $0.needNanoUsd
                )
            }
            next.storageKeptNanoUsd = snapshot.storageKeptNanoUsd
            next.isStorageFunded = snapshot.storageFunded
            next.planName = snapshot.planName
            next.planCredits = snapshot.planCredits
            next.planMarketId = snapshot.planMarket
            next.planRenewMillis = snapshot.planRenewMillis
            next.isPlanEnding = snapshot.planEnding
            next.paygo = snapshot.paygoState.isEmpty ? nil : .init(
                stateId: snapshot.paygoState, blockNanoUsd: snapshot.paygoBlockNanoUsd,
                addedNanoUsd: snapshot.paygoAddedNanoUsd, capNanoUsd: snapshot.paygoCapNanoUsd
            )
            next.payActId = snapshot.payAct
            next.spend = ComputeBalanceScreen.Spend(snapshot)
            next.terms = snapshot.termsVersion.isEmpty ? nil : .init(
                version: snapshot.termsVersion, text: snapshot.termsText, canAccept: snapshot.termsMayAccept,
                isAccepted: snapshot.searchAccepted, isCurrent: snapshot.searchCurrent,
                acceptedMillis: snapshot.termsAcceptedMillis, stateId: snapshot.acceptState,
                errorId: snapshot.acceptErrorId
            )
            next.redeem = .init(
                stateId: snapshot.redeemState, errorId: snapshot.redeemErrorId, nanoUsd: snapshot.redeemedNanoUsd,
                expireMillis: snapshot.redeemedExpireMillis
            )
            next.creditsShown = KitShown(snapshot.creditRead)
            next.refund = snapshot.refund.flatMap(ComputeBalanceScreen.Refund.init)
            // they are read only once their page shows
            let hasCredits = snapshot.creditList == nil || next.credits.apply(snapshot.creditList) { index in
                snapshot.credits?.get(index).map(ComputeBalanceScreen.Credit.init)
            }
            next.chargesShown = KitShown(snapshot.activityRead)
            return hasCredits && next.charges.apply(snapshot.chargeList) { index in
                snapshot.charges?.get(index).map {
                    .init(
                        id: $0.key, version: $0.version, day: $0.day, startMillis: $0.startMillis,
                        serviceId: $0.service, nanoUsd: $0.amountNanoUsd, modelName: $0.modelName,
                        agentName: $0.agentName, memberName: $0.memberName, enclaveName: $0.enclaveName,
                        providerName: $0.providerName, overrunNanoUsd: $0.overrunNanoUsd, askedModel: $0.askedModel
                    )
                }
            }
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { compute.refresh() }
    func setWindow(_ windowId: String) { compute.setWindow(windowId) }
    func setChargesShown(_ isShown: Bool) { compute.setActivityShown(isShown) }
    func loadOlder() { compute.loadOlder() }
    func loadNewer() { compute.loadNewer() }
    func setAtNewest(_ isAtNewest: Bool) { compute.setAtNewest(isAtNewest) }
    func setCreditsShown(_ isShown: Bool) { compute.setCreditsShown(isShown) }
    func loadOlderCredits() { compute.loadOlderCredits() }
    func loadNewerCredits() { compute.loadNewerCredits() }
    func setCreditsAtNewest(_ isAtNewest: Bool) { compute.setCreditsAtNewest(isAtNewest) }
    /// Asks whether to give the credit back to its card.
    func openRefund(_ creditId: String) { compute.openRefund(creditId) }
    /// Gives it back, by the revision that was on the screen.
    func sendRefund(_ revision: String) { compute.sendRefund(revision) }
    /// Puts the question away. A refund that was sent goes on.
    func closeRefund() { compute.closeRefund() }
    /// Redeems a code as it was typed. It is sent once.
    func redeem(_ code: String) { compute.redeem(code) }
    /// Takes back what the last acts said.
    func clearNotices() { compute.clearNotices() }
    /// Accepts the terms that were shown whole.
    func accept(_ terms: ComputeBalanceScreen.Terms) { compute.acceptTerms(terms.version) }
    func setRenewed(_ reserve: ComputeBalanceScreen.Reserve, isOn: Bool) {
        compute.setReserve(reserve.id, revision: reserve.revision, on: isOn)
    }
}

/// The controller's listener, on an sdk thread.
private final class ComputeBalanceChanges: NSObject, SdkSidecarComputeViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func computeViewChanged() {
        changed()
    }
}

private extension ComputeBalanceScreen.Spend {
    init(_ snapshot: SdkSidecarComputeViewSnapshot) {
        self.init(
            windowId: snapshot.window,
            shown: KitShown(snapshot.spendRead),
            dayCount: snapshot.spendDayCount,
            firstChargeDay: snapshot.firstChargeDay,
            nanoUsd: snapshot.spendNanoUsd,
            refundedNanoUsd: snapshot.spendRefundedNanoUsd,
            savedNanoUsd: snapshot.savedNanoUsd,
            days: sidecarValues(snapshot.days?.len(), { snapshot.days?.get($0) }) {
                .init(id: $0.day, nanoUsd: $0.amountNanoUsd)
            },
            services: sidecarValues(snapshot.services?.len(), { snapshot.services?.get($0) }) {
                .init(
                    id: $0.service, nanoUsd: $0.amountNanoUsd, refundedNanoUsd: $0.refundedNanoUsd,
                    modelCount: $0.modelCount, searchCount: $0.searchCount
                )
            },
            agents: sidecarValues(
                snapshot.agents?.len(), { snapshot.agents?.get($0) }, ComputeBalanceScreen.Spender.init
            ),
            isAgentsRecentOnly: snapshot.agentsRecentOnly,
            models: sidecarValues(
                snapshot.models?.len(), { snapshot.models?.get($0) }, ComputeBalanceScreen.Spender.init
            )
        )
    }
}

private extension ComputeBalanceScreen.Credit {
    init(_ row: SdkSidecarComputeCreditRow) {
        self.init(
            id: row.key, version: row.version, day: row.day, kindId: row.kind, extendedDays: row.extendedDays,
            stateId: row.state, nanoUsd: row.amountNanoUsd, leftNanoUsd: row.leftNanoUsd,
            expireMillis: row.expireMillis, expiredNanoUsd: row.expiredNanoUsd,
            refundedNanoUsd: row.refundedNanoUsd, refundById: row.refundBy, refundUntilMillis: row.refundUntilMillis
        )
    }
}

private extension ComputeBalanceScreen.Refund {
    init?(_ refund: SdkSidecarComputeRefund) {
        guard refund.open else { return nil }
        self.init(
            id: refund.key, revision: refund.revision, nanoUsd: refund.amountNanoUsd,
            staysNanoUsd: refund.staysNanoUsd, afterNanoUsd: refund.afterKnown ? refund.afterNanoUsd : nil,
            stateId: refund.state, errorId: refund.errorId
        )
    }
}

private extension ComputeBalanceScreen.Spender {
    init(_ row: SdkSidecarComputeSpendRow) {
        self.init(
            id: row.key, name: row.name, nanoUsd: row.amountNanoUsd,
            cachedShare: row.cachedBasisPoints < 0 ? nil : Double(row.cachedBasisPoints) / 10_000,
            cacheWriteTokens: row.cacheWriteTokens
        )
    }
}
