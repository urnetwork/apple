//
//  ComputeChangeTests.swift
//  networkTests
//
//  Another monthly plan (DESIGN-UI T7): each part of the page with its field on
//  and off, and the question in each of its states. The controller is a fake:
//  nothing is sent, bought or opened.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct ComputeChangeTests {
    private final class Acts: ComputeChangeActs {
        var made: [String] = []

        func openChange() { made.append("open") }
        func closeChange() { made.append("close") }
        func askChange(_ planId: String) { made.append("ask " + planId) }
        func sendChange(_ revision: String) { made.append("send " + revision) }
        func openPlan(_ planId: String) { made.append("plan " + planId) }
        func manageRenewal(_ marketId: String) { made.append("manage " + marketId) }
        func refresh() { made.append("refresh") }
    }

    private static let mini = ComputePlansScreen.ChangePlan(
        id: "compute_mini", name: "Mini", monthNanoUsd: 10_000_000_000, storePrice: "", credits: 10
    )
    private static let ultra = ComputePlansScreen.ChangePlan(
        id: "compute_ultra", name: "Ultra", monthNanoUsd: 100_000_000_000, storePrice: "109,99 €", credits: 100
    )
    private static let end: Int64 = 1_766_600_000_000

    private func change(_ stateId: String = SdkSidecarComputeChangeRenews) -> ComputePlansScreen.Change {
        var change = ComputePlansScreen.Change()
        change.isOpen = true
        change.stateId = stateId
        change.plan = Self.mini
        change.endMillis = Self.end
        change.whereId = SdkSidecarComputeChangeHere
        return change
    }

    private func asking(
        _ kindId: String, _ lineId: String, _ stateId: String = "", errorId: String = "", revision: String = "now"
    ) -> ComputePlansScreen.ChangeAsk {
        .init(
            kindId: kindId, revision: revision, lineId: lineId, from: Self.mini, to: Self.ultra, leaves: Self.mini,
            startMillis: Self.end, stateId: stateId, errorId: errorId
        )
    }

    // MARK: the page

    @Test func thePlanInForceAndWhatFollowsItAreSaid() {
        let date = ComputePlanWords.date(Self.end)
        let renews = ComputeChangePage(change(), acts: nil).state
        #expect(renews == sidecarText("compute_change_renews", "Mini", date, ComputePlanWords.money(10_000_000_000)))
        var waiting = change(SdkSidecarComputeChangeWaits)
        waiting.next = Self.ultra
        waiting.nextMillis = Self.end
        #expect(ComputeChangePage(waiting, acts: nil).state == sidecarText(
            "compute_change_waits", "Mini", date, "Ultra", "109,99 €"
        ))
        #expect(ComputeChangePage(change(SdkSidecarComputeChangeEnds), acts: nil).state
            == sidecarText("compute_change_ends", "Mini", date))
        // before it was read, and a state of a newer sdk
        #expect(ComputeChangePage(.init(), acts: nil).state == nil)
        #expect(ComputeChangePage(change("new"), acts: nil).state == nil)
    }

    /// A way there only where the sdk names one.
    @Test func wherePlansAreChangedElsewhereItIsSaid() {
        let places = [
            SdkSidecarComputeChangeInAppStore, SdkSidecarComputeChangeInPlay, SdkSidecarComputeChangeInPlayPage,
            SdkSidecarComputeChangeElsewhere,
        ]
        let words = places.compactMap { id -> String? in
            var there = change()
            there.whereId = id
            return ComputeChangePage(there, acts: nil).place
        }
        #expect(Set(words).count == places.count)
        #expect(ComputeChangePage(change(), acts: nil).place == nil)

        let acts = Acts()
        var store = change()
        store.whereId = SdkSidecarComputeChangeInAppStore
        #expect(ComputeChangePage(store, acts: acts).manage == nil)
        store.manageMarketId = "app_store"
        ComputeChangePage(store, acts: acts).manage?.run()
        #expect(acts.made == ["manage app_store"])
    }

    /// Each button is there by its own field, and does no more than ask or open.
    @Test func aPlanHasTheButtonsThatTheSdkGivesIt() {
        let acts = Acts()
        var offered = change()
        offered.rows = [
            .init(plan: Self.mini, isCurrent: true, reasonId: SdkSidecarComputeReasonCurrentPlan),
            .init(
                plan: Self.ultra, canStartNow: true, nowNanoUsd: 45_000_000_000,
                atRenewalId: SdkSidecarComputeChangeToOther
            ),
        ]
        let rows = ComputeChangePage(offered, acts: acts).rows
        #expect(rows[0].mark == sidecarText("compute_plan_yours"))
        #expect(rows[0].now == nil && rows[0].atRenewal == nil && rows[0].reason == nil)
        #expect(rows[1].mark == nil && rows[1].line.contains("109,99 €"))
        #expect(rows[1].nowNote?.contains(ComputePlanWords.money(45_000_000_000)) == true)
        rows[1].now?.run()
        rows[1].atRenewal?.run()
        #expect(acts.made == ["plan compute_ultra", "ask compute_ultra"])

        offered.rows = [
            .init(plan: Self.ultra, isNext: true, reasonId: SdkSidecarComputeReasonMayNotBuy),
            .init(plan: Self.mini, isCurrent: true, atRenewalId: SdkSidecarComputeChangeKeep),
        ]
        let waiting = ComputeChangePage(offered, acts: nil).rows
        #expect(waiting[0].mark == sidecarText("compute_change_next"))
        #expect(waiting[0].reason == sidecarText("compute_may_not_buy"))
        #expect(waiting[1].atRenewal?.label == sidecarText("compute_change_keep_plan"))
        // no controller to tell
        #expect(waiting[1].atRenewal?.isEnabled == false)
    }

    @Test func thePageOpensAndClosesIt() {
        let acts = Acts()
        ComputeChangeVisit.shown(change(), acts: acts)
        #expect(acts.made.isEmpty)
        ComputeChangeVisit.shown(.init(), acts: acts)
        ComputeChangeVisit.left(acts: acts)
        #expect(acts.made == ["open", "close"])
    }

    // MARK: the question

    @Test func everyLineHasItsWords() {
        let lines = [
            SdkSidecarComputeChangeLineChange, SdkSidecarComputeChangeLineChangeInstead, SdkSidecarComputeChangeLineKeep,
            SdkSidecarComputeChangeLineRenew, SdkSidecarComputeChangeLineChanged,
            SdkSidecarComputeChangeLineChangedLater, SdkSidecarComputeChangeLineKept,
            SdkSidecarComputeChangeLineKeptLater, SdkSidecarComputeChangeLineStoreHasIt,
            SdkSidecarComputeChangeLineStoreAsksOthers,
        ]
        let words = lines.compactMap {
            ComputeChangeQuestion(asking(SdkSidecarComputeChangeToOther, $0), acts: nil)?.line
        }
        #expect(Set(words).count == lines.count)
        #expect(words.allSatisfy { !$0.isEmpty && !$0.contains("%") })
        // the price is of the plan that renews then
        #expect(words[0].contains("109,99 €") && words[1].contains("Mini") && words[1].contains("Ultra"))
    }

    /// What is sent is what was on the screen.
    /// The screen's own press (owner decision 1724).
    @Test func aPlanChangeIsSentByItsPressAndARefusalIsSaid() {
        let acts = Acts()
        let kind = SdkSidecarComputeChangeKeep
        let line = SdkSidecarComputeChangeLineKeep
        ComputeChangeQuestion(asking(kind, line), acts: acts)?.send?.run()
        #expect(acts.made == ["send now"])
        let refused = ComputeChangeQuestion(
            asking(kind, line, SdkSidecarComputeActionFailed, errorId: SdkSidecarComputeErrorPlanPayer), acts: acts
        )
        #expect(refused?.failed == sidecarText("compute_change_payer"))
    }

    @Test func theAnswerNamesWhatWasSeen() {
        let acts = Acts()
        let kind = SdkSidecarComputeChangeToOther
        let line = SdkSidecarComputeChangeLineChange
        let question = ComputeChangeQuestion(asking(kind, line), acts: acts)
        #expect(question?.send?.isEnabled == true)
        question?.send?.run()
        question?.close.run()
        #expect(acts.made == ["send now", "ask "])
        #expect(ComputeChangeQuestion(asking(kind, line, revision: ""), acts: acts)?.send?.isEnabled == false)
        // no sentence, no yes
        #expect(ComputeChangeQuestion(asking(kind, "new"), acts: acts)?.send?.isEnabled == false)
        #expect(ComputeChangeQuestion(.init(), acts: acts) == nil)
    }

    @Test func eachStateSaysWhatCameOfIt() {
        func question(_ stateId: String, errorId: String = "") -> ComputeChangeQuestion? {
            ComputeChangeQuestion(
                asking(SdkSidecarComputeChangeKeep, SdkSidecarComputeChangeLineKeep, stateId, errorId: errorId),
                acts: Acts()
            )
        }
        #expect(question(SdkSidecarComputeActionSending)?.close.isEnabled == false)
        let failed = question(SdkSidecarComputeActionFailed, errorId: SdkSidecarComputeErrorPlanPayer)
        #expect(failed?.failed == sidecarText("compute_change_payer"))
        #expect(failed?.send != nil)
        #expect(question(SdkSidecarComputeActionFailed, errorId: "new")?.failed != nil)
        let done = question(SdkSidecarComputeActionDone)
        #expect(done?.send == nil && done?.close.label == String(localized: "Close"))
        let unknown = question(SdkSidecarComputeActionUnknown, errorId: SdkSidecarComputeErrorOffline)
        #expect(unknown?.send == nil && unknown?.note == sidecarText("compute_pay_offline"))
        #expect(unknown?.failed == nil)
    }
}
