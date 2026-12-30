//
//  ComputePaygoTests.swift
//  networkTests
//
//  Pay as you go over the compute balance (DESIGN-UI T7): each part with its
//  field on and off, and the questions in each of their states. The controller
//  is a fake: nothing is sent and no page opens.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct ComputePaygoTests {
    private final class Acts: ComputePaygoActs {
        var made: [String] = []

        func openPaygo() { made.append("open") }
        func closePaygo() { made.append("close") }
        func askPaygo(_ kindId: String) { made.append("ask " + kindId) }
        func setPaygoLimit(_ limitId: String, _ text: String) { made.append(limitId + " " + text) }
        func sendPaygo(_ revision: String) { made.append("send " + revision) }
        func openPaygoWeb() { made.append("web") }
        func openBilling() { made.append("billing") }
        func refresh() { made.append("refresh") }
    }

    private static let on = SdkSidecarComputePaygoOn
    private static let off = SdkSidecarComputePaygoOff
    private static let limitIds = [
        SdkSidecarComputePaygoThreshold, SdkSidecarComputePaygoBillAt, SdkSidecarComputePaygoCap,
    ]

    private func dollars(_ dollars: Int64) -> String {
        KitMoney.text(nanoUsd: dollars * 1_000_000_000, form: .balance)
    }

    /// As a store's build has it: nothing can be done.
    private func paygo(
        _ stateId: String = ComputePaygoTests.on, _ change: (inout ComputePlansScreen.Paygo) -> Void = { _ in }
    ) -> ComputePlansScreen.Paygo {
        var paygo = ComputePlansScreen.Paygo()
        paygo.isOpen = true
        paygo.shown = KitShown(body: .content)
        paygo.stateId = stateId
        paygo.blockNanoUsd = 10_000_000_000
        paygo.addedNanoUsd = 20_000_000_000
        paygo.thresholdNanoUsd = 5_000_000_000
        paygo.billAtNanoUsd = 50_000_000_000
        paygo.capNanoUsd = 100_000_000_000
        change(&paygo)
        return paygo
    }

    private func asking(
        _ kindId: String, _ stateId: String = "", errorId: String = "", revision: String = "now",
        _ change: (inout ComputePlansScreen.PaygoAsk) -> Void = { _ in }
    ) -> ComputePlansScreen.Paygo {
        paygo(kindId == Self.on ? Self.off : Self.on) {
            $0.ask.kindId = kindId
            $0.ask.stateId = stateId
            $0.ask.errorId = errorId
            $0.ask.revision = revision
            $0.ask.texts = [
                SdkSidecarComputePaygoThreshold: "5", SdkSidecarComputePaygoBillAt: "50",
                SdkSidecarComputePaygoCap: "100",
            ]
            change(&$0.ask)
        }
    }

    // MARK: the balance's row

    @Test func theRowSaysHowItStands() {
        func row(_ stateId: String, showsOff: Bool) -> String? {
            ComputeBalanceWords.paygo(
                .init(
                    stateId: stateId, blockNanoUsd: 10_000_000_000, addedNanoUsd: 20_000_000_000,
                    capNanoUsd: 100_000_000_000
                ),
                showsOff: showsOff
            )
        }
        for showsOff in [true, false] {
            #expect(row(Self.on, showsOff: showsOff)
                == sidecarText("compute_paygo_state", dollars(10), dollars(20), dollars(100)))
            #expect(row(SdkSidecarComputePaygoSuspended, showsOff: showsOff)
                == sidecarText("site_compute_paygo_failed"))
            #expect(row("", showsOff: showsOff) == nil)
        }
        // in a store's build it says what was added alone, without what a block costs
        #expect(ComputeBalanceWords.paygo(
            .init(stateId: Self.on, blockNanoUsd: 0, addedNanoUsd: 20_000_000_000, capNanoUsd: 100_000_000_000),
            showsOff: false
        ) == sidecarText("site_compute_paygo_usage", dollars(20), dollars(100)))
        #expect(row(Self.off, showsOff: true) == String(localized: "Off"))
        // a store's build has no row of it then
        #expect(row(Self.off, showsOff: false) == nil)
    }

    // MARK: the page

    @Test func aStoresBuildSaysHowItStandsAndOffersNothing() {
        for stateId in [Self.on, Self.off, SdkSidecarComputePaygoSuspended] {
            let page = ComputePaygoPage(paygo(stateId), acts: Acts())
            #expect(page.state != nil)
            #expect(page.isSuspended == (stateId == SdkSidecarComputePaygoSuspended))
            #expect(page.rule == nil)
            #expect(page.limits.isEmpty)
            #expect(page.setUp == nil)
            #expect(page.turnOff == nil)
            #expect(page.web == nil)
            #expect(page.billing == nil)
            #expect(page.pay == nil)
            #expect(page.reason == nil)
            #expect(page.pageFailed == nil)
        }
    }

    @Test func whatItCostsShowsWhereItCanBeTurnedOn() {
        let page = ComputePaygoPage(paygo { $0.showsTerms = true }, acts: Acts())
        #expect(page.rule == sidecarText("site_compute_paygo_rule", dollars(10)))
        #expect(page.limits.map(\.label) == [
            sidecarText("site_compute_paygo_threshold"), sidecarText("site_compute_paygo_bill"),
            sidecarText("site_compute_paygo_cap"),
        ])
        #expect(page.limits.map(\.value) == [dollars(5), dollars(50), dollars(100)])
    }

    /// The App Store's build tells the sdk that it is one, whatever is set, and the
    /// sdk decides by that what it may do. What it then says of a plan that no
    /// store bills names no place, and its row opens none.
    @Test func theAppStoresBuildNamesNoOtherWayToPay() {
        #if DIRECT_DOWNLOAD
        #expect(AppClientInfo.buildDistribution == SdkClientDistributionMacDirect)
        #else
        #expect(AppClientInfo.buildDistribution == SdkClientDistributionAppStore)
        #endif
        let elsewhere = SdkSidecarComputeMarketElsewhere
        let plan = ComputePlansScreen.OtherPlan(
            name: "Compute Mini", marketId: elsewhere, renewalId: SdkSidecarComputeRenewalStopping, endMillis: 1_790_000_000_000
        )
        let seats = TeamPlanScreen.Seats(
            paid: 5, used: 4, next: 5, addReasonId: SdkSidecarTeamReasonElsewhere, least: 3, most: 100
        )
        let words = [
            ComputePlanWords.market(elsewhere), TeamPlanWords.market(elsewhere), ComputePlanWords.takesOver(plan),
            TeamPlanWords.reason(SdkSidecarTeamReasonElsewhere),
        ] + TeamPlanWords.reasons(seats)
        #expect(words.count == 5)
        for word in words {
            #expect(word?.isEmpty == false)
            #expect(word?.contains("ur.io") == false)
        }
        #expect(ComputePlanWords.opening(elsewhere) {}.action == nil)
        #expect(ComputePlanWords.opening("app_store") {}.action != nil)
        // nothing on the page of it does anything but turn it off
        let page = ComputePaygoPage(paygo { $0.canTurnOff = true }, acts: Acts())
        #expect([page.setUp, page.web, page.billing, page.pay].allSatisfy { $0 == nil })
        #expect(page.turnOff != nil)
    }

    @Test func beforeItWasReadThereIsNothing() {
        let page = ComputePaygoPage(paygo("") {
            $0.canTurnOn = true
            $0.canOpenBilling = true
        }, acts: Acts())
        #expect(page.state == nil)
        #expect(page.limits.isEmpty)
        #expect(page.setUp == nil)
        #expect(page.billing == nil)
    }

    /// Each by its own field, and none with another's.
    @Test func eachPartFollowsItsOwnField() {
        func check(
            _ change: (inout ComputePlansScreen.Paygo) -> Void, label: String, does: String,
            _ part: (ComputePaygoPage) -> KitAction?
        ) {
            let acts = Acts()
            let page = ComputePaygoPage(paygo(Self.on, change), acts: acts)
            #expect([page.setUp, page.turnOff, page.web, page.billing, page.pay].compactMap { $0 }.count == 1)
            #expect(part(page)?.label == label)
            part(page)?.run()
            #expect(acts.made == [does])
        }
        check({ $0.canTurnOn = true }, label: sidecarText("site_compute_paygo_setup"), does: "ask " + Self.on, \.setUp)
        check({ $0.canTurnOff = true }, label: sidecarText("site_compute_paygo_stop"), does: "ask " + Self.off, \.turnOff)
        check({ $0.webId = SdkSidecarComputeWebCompute }, label: sidecarText("compute_paygo_on_web"), does: "web", \.web)
        check({ $0.canOpenBilling = true }, label: sidecarText("compute_billing_open"), does: "billing", \.billing)
        // a place that this version can't name
        #expect(ComputePaygoPage(paygo { $0.webId = "elsewhere" }, acts: Acts()).web == nil)
    }

    /// What is pressed stays pressable, and the sentence stands over it.
    @Test func theAccountsSignInIsSaidOverWhatIsOffered() {
        #expect(ComputePaygoPage(paygo { $0.canTurnOn = true }, acts: nil).signIn == nil)
        let words = sidecarText("compute_paygo_sign_in")
        let acts = Acts()
        let page = ComputePaygoPage(paygo { $0.signsInToAccountFirst = true; $0.canTurnOff = true }, acts: acts)
        #expect(page.signIn == words)
        #expect(page.turnOff?.isEnabled == true)
        #expect(ComputePaygoPage(paygo { $0.signsInToAccountFirst = true }, acts: acts).signIn == nil)
        #expect(acts.made.isEmpty)
    }

    @Test func anUnpaidInvoiceIsPaidWhereItsPageCanOpen() {
        let acts = Acts()
        let suspended = SdkSidecarComputePaygoSuspended
        let page = ComputePaygoPage(paygo(suspended) { $0.canOpenBilling = true }, acts: acts)
        #expect(page.pay?.label == sidecarText("compute_paygo_pay"))
        page.pay?.run()
        #expect(acts.made == ["billing"])
    }

    @Test func itSaysWhyNothingCanBeChanged() {
        func reason(_ reasonId: String) -> String? {
            ComputePaygoPage(paygo { $0.reasonId = reasonId }, acts: Acts()).reason
        }
        #expect(reason(SdkSidecarComputeErrorMayNotBuy) == sidecarText("site_compute_paygo_role"))
        #expect(reason(SdkSidecarComputeErrorSalesClosed) == sidecarText("site_compute_paygo_closed"))
        #expect(reason("") == nil)
    }

    /// Once: the question that waited for the setup says it as long as it is there.
    @Test func aSetupThatIsNotUsedSaysWhy() throws {
        for (id, words) in [
            (SdkSidecarComputePaygoSetupCard, "site_compute_paygo_refused_card"),
            (SdkSidecarComputePaygoSetupChanged, "site_compute_paygo_refused_changed"),
            // of a newer sdk
            ("paygo_setup_other", "site_compute_paygo_refused_changed"),
        ] {
            #expect(ComputePaygoPage(paygo { $0.setupRefusedId = id }, acts: Acts()).refused == sidecarText(words))
        }
        #expect(ComputePaygoPage(paygo(), acts: Acts()).refused == nil)

        let card = SdkSidecarComputePaygoSetupCard
        var asked = asking(Self.on, SdkSidecarComputeActionFailed, errorId: card)
        asked.setupRefusedId = card
        #expect(ComputePaygoPage(asked, acts: Acts()).refused == nil)
        let question = try #require(ComputePaygoQuestion(asked, acts: Acts()))
        #expect(question.isFailed)
        #expect(question.notice == sidecarText("site_compute_paygo_refused_card"))
        // another failure doesn't hide it
        asked.ask.errorId = SdkSidecarComputeErrorOffline
        #expect(ComputePaygoPage(asked, acts: Acts()).refused != nil)
    }

    @Test func aPageThatOpensOrDidNotIsSaid() {
        func page(_ stateId: String, _ errorId: String = "") -> ComputePaygoPage {
            ComputePaygoPage(paygo {
                $0.canOpenBilling = true
                $0.pageStateId = stateId
                $0.pageErrorId = errorId
            }, acts: Acts())
        }
        #expect(page(SdkSidecarComputeActionSending).isPageOpening)
        #expect(!page("").isPageOpening)
        #expect(page(SdkSidecarComputeActionFailed, SdkSidecarComputeErrorNoCustomer).pageFailed
            == sidecarText("compute_billing_none"))
        #expect(page(SdkSidecarComputeActionFailed, SdkSidecarComputeErrorNoBrowser).pageFailed
            == sidecarText("compute_manage_failed"))
    }

    // MARK: coming and going

    @Test func comingOpensItOnceAndLeavingOnlyCloses() {
        let acts = Acts()
        ComputePaygoVisit.shown(paygo { $0.isOpen = false }, acts: acts)
        #expect(acts.made == ["open"])
        ComputePaygoVisit.shown(paygo(), acts: acts)
        #expect(acts.made == ["open"])

        acts.made = []
        // whatever is on its way
        ComputePaygoVisit.left(acts: acts)
        #expect(acts.made == ["close"])
    }

    // MARK: to turn it on

    @Test func theLimitsAreAskedAsTheyBegan() throws {
        let question = try #require(ComputePaygoQuestion(asking(Self.on), acts: Acts()))
        #expect(question.title == sidecarText("compute_tier_paygo"))
        #expect(question.fields.map(\.id) == Self.limitIds)
        #expect(question.fields.map { $0.text(typed: [:]) } == ["5", "50", "100"])
        #expect(question.fields.allSatisfy { $0.note == nil })
        #expect(question.blocks == sidecarText("site_compute_paygo_blocks", dollars(10)))
        #expect(question.text == nil)
        #expect(question.notice == nil)
        #expect(question.send.label == sidecarText("site_compute_paygo_setup"))
        #expect(!question.send.isDanger)
    }

    @Test func whatThePersonTypesIsNeverFilledAgain() throws {
        // the controller's words for the limits move under it
        let question = try #require(ComputePaygoQuestion(asking(Self.on) {
            $0.texts[SdkSidecarComputePaygoCap] = "200"
        }, acts: Acts()))
        let typed = [SdkSidecarComputePaygoCap: "15", SdkSidecarComputePaygoBillAt: ""]
        #expect(question.fields.map { $0.text(typed: typed) } == ["5", "", "15"])
    }

    @Test func aLimitThatIsNotTakenSaysWhyUnderItsField() throws {
        for (reasonId, words) in [
            SdkSidecarComputePaygoLimitAmount: sidecarText("compute_paygo_limit_amount"),
            SdkSidecarComputePaygoLimitMax: sidecarText("compute_paygo_limit_max", dollars(30)),
            SdkSidecarComputePaygoLimitStep: sidecarText("site_compute_paygo_blocks", dollars(30)),
            SdkSidecarComputePaygoLimitAdded: sidecarText("compute_paygo_limit_added", dollars(30)),
            SdkSidecarComputePaygoLimitFirst: sidecarText("site_compute_paygo_first", dollars(30)),
        ] {
            for limitId in Self.limitIds {
                let question = try #require(ComputePaygoQuestion(asking(Self.on, revision: "") {
                    $0.limitId = limitId
                    $0.limitReasonId = reasonId
                    $0.limitNanoUsd = 30_000_000_000
                }, acts: Acts()))
                for field in question.fields {
                    #expect(field.note == (field.id == limitId ? words : nil))
                }
                #expect(!question.send.isEnabled)
            }
        }
    }

    @Test func itSendsTheRevisionOnTheScreen() throws {
        for (kindId, stateId) in [
            (Self.on, ""), (Self.on, SdkSidecarComputeActionOpened), (Self.on, SdkSidecarComputeActionFailed),
            (Self.off, ""), (Self.off, SdkSidecarComputeActionUnknown), (Self.off, SdkSidecarComputeActionFailed),
        ] {
            let acts = Acts()
            for revision in ["first", "second"] {
                let question = try #require(
                    ComputePaygoQuestion(asking(kindId, stateId, revision: revision), acts: acts)
                )
                #expect(question.send.isEnabled)
                question.send.run()
            }
            #expect(acts.made == ["send first", "send second"])
        }
    }

    /// The person may close the card company's page: it is on only once the
    /// page says so.
    @Test func anOpenedPageIsNeitherOnNorFailed() throws {
        let question = try #require(ComputePaygoQuestion(asking(Self.on, SdkSidecarComputeActionOpened), acts: Acts()))
        #expect(question.notice == sidecarText("compute_paygo_opened"))
        #expect(!question.isFailed)
        #expect(question.send.label == sidecarText("site_compute_paygo_setup"))
        #expect(question.close.label == String(localized: "Cancel"))
    }

    // MARK: to turn it off

    @Test func turningItOffIsAskedFirst() throws {
        let acts = Acts()
        let question = try #require(ComputePaygoQuestion(asking(Self.off), acts: acts))
        #expect(question.title == sidecarText("site_compute_paygo_stop"))
        #expect(question.text == sidecarText("site_compute_paygo_owed"))
        #expect(question.fields.isEmpty)
        #expect(question.blocks == nil)
        #expect(question.send.label == sidecarText("turn_off"))
        question.close.run()
        #expect(acts.made == ["ask "])
    }

    @Test func aLostAnswerIsNeitherOffNorFailed() throws {
        let question = try #require(ComputePaygoQuestion(
            asking(Self.off, SdkSidecarComputeActionUnknown, errorId: SdkSidecarComputeErrorUnanswered), acts: Acts()
        ))
        #expect(question.notice == sidecarText("compute_paygo_off_unknown"))
        #expect(!question.isFailed)
        #expect(question.send.label == String(localized: "Try again"))
    }

    // MARK: both

    @Test func itWaitsWhileItSends() throws {
        for kindId in [Self.on, Self.off] {
            let question = try #require(ComputePaygoQuestion(asking(kindId, SdkSidecarComputeActionSending), acts: Acts()))
            #expect(question.isSending)
            #expect(!question.close.isEnabled)
            #expect(question.notice == nil)
        }
    }

    @Test func whatIsDoneAsksNoMore() {
        for kindId in [Self.on, Self.off] {
            #expect(ComputePaygoQuestion(asking(kindId, SdkSidecarComputeActionDone), acts: Acts()) == nil)
        }
        #expect(ComputePaygoQuestion(paygo(), acts: Acts()) == nil)
    }

    /// The screen's own press (owner decision 1724): what is sent, and what
    /// the page says when it is refused.
    @Test func aPressTurnsItOnOrOffAndARefusalIsSaid() throws {
        for kindId in [Self.on, Self.off] {
            let acts = Acts()
            try #require(ComputePaygoQuestion(asking(kindId), acts: acts)).send.run()
            #expect(acts.made == ["send now"])
            let refused = try #require(ComputePaygoQuestion(asking(
                kindId, SdkSidecarComputeActionFailed, errorId: SdkSidecarComputeErrorOfferChanged
            ), acts: acts))
            #expect(refused.notice == sidecarText("compute_paygo_changed"))
        }
    }

    @Test func aTypedSpendingLimitIsSetAndARefusalIsSaidUnderIt() throws {
        let acts = Acts()
        Press.setSpendLimit(acts: acts)(SdkSidecarComputePaygoCap, "200")
        #expect(acts.made == [SdkSidecarComputePaygoCap + " 200"])
        let question = try #require(ComputePaygoQuestion(asking(Self.on, revision: "") {
            $0.limitId = SdkSidecarComputePaygoCap
            $0.limitReasonId = SdkSidecarComputePaygoLimitAmount
        }, acts: acts))
        #expect(question.fields.first { $0.id == SdkSidecarComputePaygoCap }?.note
            == sidecarText("compute_paygo_limit_amount"))
    }

    @Test func aRefusalSaysWhy() throws {
        func said(_ kindId: String, _ errorId: String) throws -> String? {
            let question = try #require(
                ComputePaygoQuestion(asking(kindId, SdkSidecarComputeActionFailed, errorId: errorId), acts: Acts())
            )
            #expect(question.isFailed)
            return question.notice
        }
        for kindId in [Self.on, Self.off] {
            for (errorId, words) in [
                SdkSidecarComputeErrorOfferChanged: sidecarText("compute_paygo_changed"),
                SdkSidecarComputeErrorMayNotBuy: sidecarText("site_compute_paygo_role"),
                SdkSidecarComputeErrorSalesClosed: sidecarText("site_compute_paygo_closed"),
                SdkSidecarComputeErrorInvoiceUnpaid: sidecarText("site_compute_paygo_failed"),
                SdkSidecarComputeErrorGuest: sidecarText("compute_pay_guest"),
                SdkSidecarComputeErrorSignInAgain: String(localized: "Sign in again, then try once more."),
                SdkSidecarComputeErrorOffline: sidecarText("compute_pay_offline"),
                SdkSidecarComputeErrorBusy: sidecarText("compute_redeem_rate_limited"),
                SdkSidecarComputeErrorNoBrowser: sidecarText("compute_manage_failed"),
            ] {
                #expect(try said(kindId, errorId) == words)
            }
        }
        #expect(try said(Self.on, "another") == sidecarText("compute_paygo_page_failed"))
        #expect(try said(Self.off, "another") == sidecarText("compute_paygo_off_failed"))
    }
}
